// `xcrun simctl`, the one place that builds its command lines: what the
// pool asks of a simulator, each call raising what it said when it fails.

///|
/// What a program the pool runs said when it failed.
priv suberror Failed {
  Failed(String)
}

///|
/// How many `launchctl` calls run at once in one simulator.
let lanes : Int32 = 8

///|
/// Runs `program` with `args`: its exit code, stdout and stderr.
async fn run(
  program : String,
  args : Array[String],
) -> (Int32, String, String) raise Failed {
  let ran = @process.run(
    program,
    args,
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  ) catch {
    error => raise Failed("`\{line(program, args)}` could not run: \{error}")
  }
  let out = ran.stdout_text() catch { _ => "" }
  let err = ran.stderr_text() catch { _ => "" }
  (ran.exit_code, out, err)
}

///|
/// `program` and `args` as a shell would write them, for a message.
fn line(program : String, args : Array[String]) -> String {
  ([program] + args).join(" ")
}

///|
/// `xcrun simctl <args>`'s stdout; raises what it said when it fails,
/// unless it says the simulator is `already` in that state.
async fn simctl(args : Array[String], already? : String) -> String raise Failed {
  let (code, out, err) = run("xcrun", ["simctl"] + args)
  let done = already is Some(state) &&
    (err + out).contains("current state: \{state}")
  if code != 0 && !done {
    raise Failed(
      "`\{line("xcrun simctl", args)}` failed (\{code}): \{(err + out).trim()}",
    )
  }
  out
}

///|
/// `xcrun simctl list -j <what>`, read as JSON.
async fn listing(what : Array[String]) -> Json raise Failed {
  let out = simctl(["list", "-j"] + what)
  @json.parse(out) catch {
    error =>
      raise Failed(
        "`xcrun simctl list -j \{what.join(" ")}` is not JSON: \{error}",
      )
  }
}

///|
/// The iOS runtimes installed, newest first.
async fn runtimes() -> Array[@core.Runtime] raise Failed {
  @core.runtimes(listing(["runtimes", "available"]))
}

///|
/// Every simulator `simctl` lists.
async fn listed() -> Array[@core.Listed] raise Failed {
  @core.listed(listing(["devices"]))
}

///|
/// Creates a simulator named `name` of `kind`: its udid.
async fn create(name : String, kind : @core.Kind) -> String raise Failed {
  let udid = simctl(["create", name, kind.device_type, kind.runtime]).trim()
  if udid.is_empty() {
    raise Failed("`xcrun simctl create` answered no udid")
  }
  udid.to_owned()
}

///|
/// Boots `udid` unless it runs, and waits until it has booted, at most
/// `within` seconds.
async fn boot(udid : String, within : Int32) -> Unit raise Failed {
  simctl(["boot", udid], already="Booted") |> ignore
  let waited = @async.with_timeout_opt(within * 1000, () => {
    simctl(["bootstatus", udid, "-b"])
  }) catch {
    Failed(why) => raise Failed(why)
    error =>
      raise Failed("`xcrun simctl bootstatus \{udid} -b` failed: \{error}")
  }
  if waited is None {
    raise Failed(
      "\{udid} did not finish booting within \{within}s (`xcrun simctl bootstatus \{udid} -b` was still waiting; a loaded host boots slowly)",
    )
  }
}

///|
/// Shuts `udid` down, unless it is shut down.
async fn shutdown(udid : String) -> Unit raise Failed {
  simctl(["shutdown", udid], already="Shutdown") |> ignore
}

///|
/// Shuts each of `udids` down, as far as `simctl` can: one it fails to is
/// left to the next settle.
async fn shut_down(udids : FixedArray[String]) -> Unit {
  for udid in udids {
    shutdown(udid) catch {
      _ => ()
    }
  }
}

///|
/// Shuts `udid` down, if it runs, and deletes it.
async fn delete(udid : String) -> Unit raise Failed {
  shutdown(udid) catch {
    _ => ()
  }
  simctl(["delete", udid]) |> ignore
}

///|
/// `launchctl <args>` in the simulator `udid`: its exit code and what it
/// said.
async fn launchctl(
  udid : String,
  args : Array[String],
) -> (Int32, String) raise Failed {
  let (code, out, err) = run(
    "xcrun",
    ["simctl", "spawn", udid, "launchctl"] + args,
  )
  (code, err + out)
}

///|
/// The services disabled in `udid`, as `launchctl print-disabled system`
/// says. Right after a boot launchd refuses for a few seconds ("Domain is
/// tearing down", code 124): asked again after 1, 2, 4 and 8 seconds.
async fn disabled(udid : String) -> Array[String] raise Failed {
  for wait in [1000, 2000, 4000, 8000, 0] {
    let (code, said) = launchctl(udid, ["print-disabled", "system"])
    if code == 0 {
      return @trim.disabled(said)
    }
    let settling = code == 124 ||
      said.contains("code=124") ||
      said.contains("Domain is tearing down")
    if !settling || wait == 0 {
      raise Failed(
        "`launchctl print-disabled system` failed in \{udid} (\{code}): \{said.trim()}",
      )
    }
    @async.sleep(wait)
  }
  []
}

///|
/// Turns each of `labels` off in the booted `udid`, live: its disable
/// override set, and its job booted out of the running boot session.
async fn turn_off(udid : String, labels : Array[String]) -> Unit {
  let calls = labels.map(label => {
    async fn() {
      launchctl(udid, ["disable", "system/\{label}"]) |> ignore
      // 3, "No such process": not loaded, which is what is wanted.
      launchctl(udid, ["bootout", "system/\{label}"]) |> ignore
    }
  })
  @async.all(calls, max_concurrency=lanes) |> ignore
}

///|
/// Turns each of `labels` on in the booted `udid`, live: its override
/// lifted, and its job, where the runtime at `root` has one, loaded into
/// the running boot session. A service with none is started by launchd
/// when asked.
async fn turn_on(udid : String, labels : Array[String], root : String) -> Unit {
  let calls = labels.map(label => {
    async fn() {
      launchctl(udid, ["enable", "system/\{label}"]) |> ignore
      for folder in ["LaunchDaemons", "LaunchAgents"] {
        let plist = "\{root}/System/Library/\{folder}/\{label}.plist"
        if root != "" && @fs.exists(plist) {
          // 37, already loaded: what is wanted.
          launchctl(udid, ["bootstrap", "system", plist]) |> ignore
          break
        }
      }
    }
  })
  @async.all(calls, max_concurrency=lanes) |> ignore
}

///|
/// The photo library's service, which every import goes through.
let assetsd : String = "com.apple.assetsd"

///|
/// A path no file is at, which `simctl addmedia` is asked to import to see
/// whether the photo library takes an import.
let no_photo : String = "/nonexistent/simhangar-photo-library-probe.jpg"

///|
/// Starts the photo library's `assetsd` in `udid` and waits, at most
/// `@core.photos_within` seconds from its start, until the library takes an
/// import: none when it does, else why not.
///
/// Even started, the first import asked of `assetsd` fails at once
/// (PHPhotosErrorDomain 3301, launchd_sim's code 133), adding nothing, as it
/// opens the library; the next waits while the library migrates (up to 25 s
/// measured), then imports. So it asks `simctl addmedia` to import a file
/// that is not there: 3301, not ready; 3302, the missing file, ready; or,
/// ready on some simulators, simctl ends on the missing file by an uncaught
/// exception (134), having added nothing, and macOS keeps that crash's
/// report.
async fn start_photos(udid : String) -> String? raise Failed {
  let (code, said) = launchctl(udid, ["kickstart", "system/\{assetsd}"])
  if code != 0 {
    return Some(
      "`launchctl kickstart system/\{assetsd}` failed (\{code}): \{said.trim()}",
    )
  }
  let start = now_ms()
  let mut last = ""
  while now_ms() - start < @core.photos_within.to_int64() * 1000 {
    let (code, out, err) = run("xcrun", ["simctl", "addmedia", udid, no_photo])
    let said = (err + out).trim().to_owned()
    if said.contains("PHPhotosErrorDomain] 3302") ||
      (code == 134 && said.contains("NSInvalidArgumentException")) {
      return None
    }
    if !said.contains("PHPhotosErrorDomain] 3301") {
      return Some(
        "`xcrun simctl addmedia` of a missing file answered neither that the library is opening (3301) nor that the file is missing (3302) (\{code}): \{said}",
      )
    }
    last = said
    @async.sleep(500)
  }
  Some("it still answered: \{last}")
}

///|
/// The bundle ids of the apps installed in `udid` beside the system's.
async fn user_apps(udid : String) -> Array[String] raise Failed {
  let said = simctl(["listapps", udid])
  // listapps answers an old-style property list; plutil reads it as JSON.
  let (_, json, err) = run("/bin/sh", [
    "-c", "printf '%s' \"$1\" | plutil -convert json -o - -", "sh", said,
  ])
  let apps = @json.parse(json) catch {
    _ =>
      raise Failed(
        "`xcrun simctl listapps \{udid}` answered no property list: \{err.trim()}",
      )
  }
  guard apps is Object(apps) else { return [] }
  let user = []
  for bundle, app in apps {
    if app is Object({ "ApplicationType": String("User"), .. }) {
      user.push(bundle)
    }
  }
  user.sort()
  user
}

///|
/// The home screen's service, which every system prompt is drawn by.
let springboard : String = "com.apple.SpringBoard"

///|
/// How long, in seconds, SpringBoard may take to start again.
let home_within : Int32 = 60

///|
/// Restarts SpringBoard in `udid`, which takes away every system prompt
/// left standing, whichever service asked for it, and waits until it has
/// started: the home screen shows about 0.7 s after (measured on iOS 27.2
/// and 27.3).
async fn restart_springboard(udid : String) -> Unit raise Failed {
  // Its state is the pid of the SpringBoard that started, 0 while none has.
  let started = async fn() -> String raise Failed {
    let said = simctl([
      "spawn", udid, "notifyutil", "-g", "com.apple.springboard.finishedstartup",
    ])
    said.trim().split(" ").to_array().last().unwrap_or("0").to_owned()
  }
  let before = started()
  let (code, said) = launchctl(udid, [
    "kickstart",
    "-k",
    "user/foreground/\{springboard}",
  ])
  if code != 0 {
    raise Failed(
      "`launchctl kickstart -k user/foreground/\{springboard}` failed in \{udid} (\{code}): \{said.trim()}",
    )
  }
  let start = now_ms()
  while now_ms() - start < home_within.to_int64() * 1000 {
    let now = started()
    if now != "0" && now != before {
      return
    }
    @async.sleep(100)
  }
  raise Failed(
    "\{springboard} did not start again in \{udid} within \{home_within}s",
  )
}

///|
/// Why this Mac's own pasteboard, which `simctl pbcopy` goes through, does
/// not answer: none when it does. It reads it, so what the user copied
/// stays, and `pbpaste` fails only when there is none to read, not when it
/// is empty.
async fn pasteboard_down() -> String? raise Failed {
  let (code, _, err) = run("/bin/sh", ["-c", "pbpaste >/dev/null"])
  if code == 0 {
    None
  } else {
    Some(
      "this Mac's pasteboard does not answer: `pbpaste` failed (\{code}) \{err.trim()}"
      .trim()
      .to_owned(),
    )
  }
}

///|
/// Resets `udid` to what a fresh simulator has, but its apps: every
/// privacy grant revoked, the keychain emptied, the light appearance, the
/// text size `large`, no increased contrast, no status bar override, no
/// simulated location, an empty pasteboard, a `testmanagerd` just started
/// and every service of the trim turned off again; and, when `photos` (the
/// lease had the photo library's services on, which alone write it), the
/// photo library of a fresh simulator; and, last, an empty log. Answers the
/// services it turned off, and why the pasteboard alone is left as it was,
/// when this Mac's own, not the simulator, kept it from being emptied.
async fn reset(udid : String, photos : Bool) -> (Array[String], String?) {
  for
    args in [
      ["privacy", udid, "reset", "all"],
      ["keychain", udid, "reset"],
      ["ui", udid, "appearance", "light"],
      ["ui", udid, "content_size", "large"],
      ["ui", udid, "increase_contrast", "disabled"],
      ["status_bar", udid, "clear"],
      ["location", udid, "clear"],
    ] {
    simctl(args) |> ignore
  }
  let left = try {
    // Its new contents, read on stdin: none.
    simctl(["pbcopy", udid]) |> ignore
    None
  } catch {
    error => {
      let down = pasteboard_down()
      if down is None {
        raise error
      }
      down
    }
  }
  // The simulator's launchd keeps the service in the domain of the host's
  // user.
  let (_, user, _) = run("id", ["-u"])
  launchctl(udid, [
    "kickstart",
    "-k",
    "user/\{user.trim()}/com.apple.testmanagerd",
  ])
  |> ignore
  let off = @trim.to_turn_off(disabled(udid), [])
  turn_off(udid, off)
  if photos {
    restore_photos(udid)
  }
  // Last: what the reset itself ended has logged by then.
  empty_log(udid)
  (off, left)
}

///|
/// The service that keeps the simulator's log, and alone writes its store.
let logd : String = "com.apple.logd"

///|
/// How long, in seconds, logd may take to make its new store.
let log_within : Int32 = 60

///|
/// Empties the log of the booted `udid`: its store moved aside, logd
/// restarted, which makes a new one, and the old one deleted. What the logd
/// that ends still writes goes to the store it holds open, the old one.
/// Never by SIGKILL: launchd shuts the simulator down at the second in a row
/// (ADR 0005).
async fn empty_log(udid : String) -> Unit {
  let data = simctl(["getenv", udid, "HOME"]).trim()
  let store = "\{data}/var/db/diagnostics"
  // One moved aside is there already when a reset was killed halfway.
  shell(
    "the log of \{udid} could not be moved aside",
    "rm -rf \"$1.old\"; [ ! -e \"$1\" ] || mv \"$1\" \"$1.old\"",
    [store],
  )
  let (code, said) = launchctl(udid, ["kickstart", "-k", "system/\{logd}"])
  if code != 0 {
    raise Failed(
      "`launchctl kickstart -k system/\{logd}` failed in \{udid} (\{code}): \{said.trim()}",
    )
  }
  until(
    "\{logd} made no new store in \{udid} within \{log_within}s of its restart",
    log_within,
    () => @fs.exists("\{store}/version.plist"),
  )
  shell("the old log of \{udid} could not be deleted", "rm -rf \"$1.old\"", [
    store,
  ])
}

///|
/// Waits until `ready`, asked every 50 ms, answers true; raises `failure`
/// when it has not within `within` seconds.
async fn until(
  failure : String,
  within : Int32,
  ready : async () -> Bool,
) -> Unit {
  let start = now_ms()
  while !ready() {
    if now_ms() - start >= within.to_int64() * 1000 {
      raise Failed(failure)
    }
    @async.sleep(50)
  }
}

///|
/// Runs `script` in `/bin/sh` with `args` as its `$1` and on, stopping at
/// its first failure, which raises `failure` and what it said.
async fn shell(
  failure : String,
  script : String,
  args : Array[String],
) -> Unit raise Failed {
  let (code, _, err) = run("/bin/sh", ["-ec", script, "sh"] + args)
  if code != 0 {
    raise Failed("\{failure} (\{code}): \{err.trim()}")
  }
}

///|
/// Puts the photo library of a fresh simulator back in `udid`, its
/// services turned off, so none holds it open: its `data/Media` (the
/// library, its albums and the runtime's sample photos) copied again from
/// the runtime's `SampleContent/Media`, as `simctl create` copies it.
async fn restore_photos(udid : String) -> Unit raise Failed {
  let data = simctl(["getenv", udid, "HOME"]).trim()
  let root = simctl(["getenv", udid, "SIMULATOR_ROOT"]).trim()
  // Copied beside it and renamed over it: a kill leaves the old library or
  // the fresh one.
  shell(
    "the photo library of \{udid} could not be restored",
    "fresh=\"$1/../SampleContent/Media\"; media=\"$2/Media\"; [ -d \"$fresh\" ] || { echo \"the runtime holds no $fresh\" >&2; exit 1; }; rm -rf \"$media.new\" \"$media.old\"; cp -R -p \"$fresh\" \"$media.new\"; if [ -e \"$media\" ]; then mv \"$media\" \"$media.old\"; fi; mv \"$media.new\" \"$media\"; rm -rf \"$media.old\"",
    [root.to_owned(), data.to_owned()],
  )
}
