///|
/// The binary built for native: the path of its executable.
async fn binary() -> String {
  let built = @process.run(
    "moon",
    ["build", "--target", "native", "cmd/main"],
    stdout=Collect,
    stderr=Collect,
  )
  let path = built
    .stdout_text()
    .split("\n")
    .filter_map(line => {
      let line = line.trim()
      if line.has_suffix("main.exe") {
        line.split(" ").to_array().last().map(path => path.to_owned())
      } else {
        None
      }
    })
  guard path.next() is Some(path) else {
    fail("`moon build` named no main.exe: \{built.stdout_text()}")
  }
  path
}

///|
/// What the real binary answers `args`: its exit code, stdout and stderr.
/// `exe` is the binary already built, when a test has it.
async fn run(args : Array[String], exe? : String) -> (Int32, String, String) {
  let exe = match exe {
    Some(exe) => exe
    None => binary()
  }
  let ran = @process.run(
    exe,
    args,
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  (ran.exit_code, ran.stdout_text(), ran.stderr_text())
}

///|
async test "doctor answers its findings, exit 0" {
  let exe = binary()
  @scratch.with_dir("doctor", async fn(dir) {
    factorium_in(dir, ["--slots", "2"])
    let (code, out, err) = answer_in(exe, dir, ["doctor"])
    assert_eq((code, err), (0, ""))
    assert_eq(out, { "findings": [] })
    let (code, out, _) = answer_in(exe, dir, ["doctor"], extra=no_pasteboard)
    assert_eq(code, 0)
    assert_eq(out, {
      "findings": [
        {
          "finding": "this Mac's pasteboard does not answer: `pbpaste` failed (1)",
          "fix": @core.pasteboard_fix,
        },
      ],
    })
  })
}

///|
async test "doctor reads the resource factorium declares, not its queue" {
  let exe = binary()
  @scratch.with_dir("doctor-resource", async fn(dir) {
    let findings = async fn(extra : Map[String, String]) -> Json {
      let (code, out, err) = answer_in(exe, dir, ["doctor"], extra~)
      assert_eq((code, err), (0, ""))
      out
    }
    assert_eq(findings({}), {
      "findings": [
        {
          "finding": "factorium declares no resource `simhangar`, which mirrors the pool's limit of 2",
          "fix": "factorium settings --resource simhangar --slots 2 --note 'the pool of simhangar'",
        },
      ],
    })
    factorium_in(dir, ["--slots", "2", "--note", "the pool of simhangar"])
    assert_eq(findings({}), { "findings": [] })
    factorium_in(dir, ["--slots", "1"])
    assert_eq(findings({}), {
      "findings": [
        {
          "finding": "factorium's resource `simhangar` has 1 slots, and the pool's limit is 2",
          "fix": "factorium settings --resource simhangar --slots 2, or `simhangar limit 1`",
        },
      ],
    })
    // A worker is refused factorium's settings, and so its fix: the check
    // is the owner's.
    assert_eq(findings({ "FACTORIUM_WORKER": "a worker" }), { "findings": [] })
  })
}

///|
async test "--version names the binary and its stamped version" {
  let (code, out, err) = run(["--version"])
  assert_eq((code, err), (0, ""))
  assert_true(out.has_prefix("\{@core.binary} 0.1.0"), msg=out)
}

///|
async test "--help answers the manual's index" {
  let (code, out, err) = run(["--help"])
  assert_eq((code, err), (0, ""))
  assert_eq(out, manual().index())
}

///|
async test "a command there is not is refused: usage, exit 2" {
  let (code, out, err) = run(["nosuch"])
  assert_eq((code, err), (2, ""))
  let answer : @core.Answer = @json.from_json(@json.parse(out))
  guard answer is Refused(faults~, ..) && faults.length() == 1 else {
    fail("not one fault: \{out}")
  }
  assert_eq(faults[0].code, Usage)
  assert_eq(
    faults[0].fix,
    "run `\{@core.binary} --help`, then the command with what it takes",
  )
}

///|
test "the manual is whole" {
  @help.check(manual())
}

///|
/// The core's `Request`, as committed: generated from the manual, whose one
/// writer is the test below.
let request_path : String = "core/request.mbt"

///|
/// The command that writes `core/request.mbt` again from the manual.
let rewrite : String = "SIMHANGAR_REQUEST=write moon test --target native -p simhangar/cmd/main"

///|
async test "core/request.mbt is what the manual generates" {
  let generated = manual().request_source(rewrite~)
  if @env.get_env_var("SIMHANGAR_REQUEST") == Some("write") {
    @fs.write_text(request_path, generated)
  }
  // The skeleton's header, while it heads the file, is the skeleton's own
  // line, not the manual's.
  let committed = @fs.read_text(request_path)
  let committed = match committed.split_once("\n\n") {
    Some((first, rest)) if first.has_prefix("// tide-cli skeleton ") &&
      !first.contains("\n") => rest.to_owned()
    _ => committed
  }
  assert_true(
    committed == generated,
    msg="\{request_path} is not what the manual generates: run `\{rewrite}`",
  )
}

///|
/// The environment the binary runs in under a test, everything in `dir`:
/// the stand-ins first on `PATH`, the state of `xcrun`'s, the pool's data
/// directory and launchd's disable stores.
fn env_in(dir : String) -> Map[String, String] {
  let repo = @env.current_dir().unwrap_or(".")
  {
    "PATH": "\{repo}/tests/standins:/usr/bin:/bin",
    "HOME": dir,
    "XDG_DATA_HOME": "\{dir}/data",
    "SIMHANGAR_STORE_ROOT": "\{dir}/store",
    "FAKE_XCRUN_STATE": "\{dir}/xcrun",
    "FAKE_FACTORIUM_STATE": "\{dir}/factorium",
  }
}

///|
/// The stand-in of `factorium` itself, run in `dir`: `settings --resource
/// simhangar` with `args`, as the owner declares the resource.
async fn factorium_in(dir : String, args : Array[String]) -> Unit {
  let repo = @env.current_dir().unwrap_or(".")
  @process.run(
    "\{repo}/tests/standins/factorium",
    ["settings", "--resource", "simhangar"] + args,
    extra_env=env_in(dir),
    inherit_env=false,
    stdin=Empty,
    stdout=Discard,
    stderr=Discard,
  )
  |> ignore
}

///|
/// What the binary `exe` answers `args` in `dir`, as `env_in` sets it, with
/// `extra` beside it: its exit code, its answer and its stderr.
async fn answer_in(
  exe : String,
  dir : String,
  args : Array[String],
  extra~ : Map[String, String] = {},
) -> (Int32, Json, String) {
  let env = env_in(dir)
  for key, value in extra {
    env[key] = value
  }
  let ran = @process.run(
    exe,
    args,
    extra_env=env,
    inherit_env=false,
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  let out = ran.stdout_text()
  let json = @json.parse(out) catch {
    _ => fail("not one JSON object: \{out} \{ran.stderr_text()}")
  }
  (ran.exit_code, json, ran.stderr_text())
}

///|
/// The stand-in of `xcrun` itself, run in `dir`: what a test does in a
/// simulator.
async fn xcrun_in(dir : String, args : Array[String]) -> Unit {
  let repo = @env.current_dir().unwrap_or(".")
  @process.run(
    "\{repo}/tests/standins/xcrun",
    args,
    extra_env=env_in(dir),
    stdin=Empty,
    stdout=Discard,
    stderr=Discard,
  )
  |> ignore
}

///|
/// A holder: a process that runs until it is killed.
async fn holder() -> Int32 {
  @process.spawn_orphan(
    "/bin/sleep",
    ["600"],
    stdin=Empty,
    stdout=Discard,
    stderr=Discard,
  ).pid
}

///|
/// Kills `pid` with SIGKILL, and waits until it has ended.
async fn kill(pid : Int32) -> Unit {
  @process.run("/bin/kill", ["-9", pid.to_string()], accepted_exit_code=_ => {
    true
  })
  |> ignore
  @process.wait_pid(pid) |> ignore
}

///|
/// The text of `json`'s field `key`.
fn text(json : Json, key : String) -> String {
  guard json is Object(object) && object.get(key) is Some(String(text)) else {
    return ""
  }
  text
}

///|
/// The services the stand-in's simulator `udid` has disabled.
async fn disabled_in(dir : String, udid : String) -> Array[String] {
  @fs.readdir("\{dir}/xcrun/devices/\{udid}/disabled")
}

///|
async test "a lease creates a simulator that boots trimmed, and a release keeps it idle" {
  let exe = binary()
  @scratch.with_dir("lease", async fn(dir) {
    let holder = holder()
    defer @async.protect_from_cancel(() => kill(holder))
    let (code, leased, err) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
    ])
    assert_eq((code, err), (0, ""))
    let udid = text(leased, "udid")
    assert_eq(text(leased, "from"), "new")
    assert_eq(text(leased, "name"), "simhangar iPhone 18 Pro")
    assert_eq(at(leased, "untrimmed"), Some([]))
    // The store launchd_sim reads at the boot held every trimmed service.
    assert_eq(disabled_in(dir, udid).length(), 204)
    let (_, status, _) = answer_in(exe, dir, ["status"])
    let device = at(status, "devices") |> first
    assert_eq(text(device, "state"), "leased")
    assert_eq(at(device, "holder"), Some(Json::number(holder.to_double())))
    let (code, released, _) = answer_in(exe, dir, [
      "release", udid, "--idle", "600",
    ])
    assert_eq(code, 0)
    assert_eq(text(released, "released"), udid)
    let (_, again, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
    ])
    assert_eq((text(again, "udid"), text(again, "from")), (udid, "idle"))
  })
}

///|
async test "a lease turns on what it needs, and its release turns it off again" {
  let exe = binary()
  @scratch.with_dir("needs", async fn(dir) {
    let holder = holder()
    defer @async.protect_from_cancel(() => kill(holder))
    let (code, leased, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
      "--needs",
      "push,photos",
      "--needs",
      "push",
    ])
    assert_eq(code, 0)
    let udid = text(leased, "udid")
    assert_eq(
      at(leased, "needs"),
      Some([
        { "feature": "push", "on": true, "off": [] },
        { "feature": "photos", "on": true, "off": [] },
      ]),
    )
    let disabled = disabled_in(dir, udid)
    for
      label in [
        "com.apple.apsd", "com.apple.assetsd", "com.apple.photoanalysisd",
      ] {
      assert_false(disabled.contains(label), msg=label)
    }
    assert_eq(
      disabled.length(),
      204 - @trim.turned_on(["push", "photos"]).length(),
    )
    let (_, released, _) = answer_in(exe, dir, ["release", udid, "--idle", "0"])
    guard at(released, "turned_off") is Some(Array(off)) else {
      fail(released.stringify())
    }
    assert_true(off.contains(Json::string("com.apple.apsd")))
    assert_eq(disabled_in(dir, udid).length(), 204)
  })
}

///|
/// The photos in the stand-in's simulator `udid`'s library.
async fn photos_in(dir : String, udid : String) -> Array[String] {
  let photos = @fs.readdir(
    "\{dir}/xcrun/devices/\{udid}/data/Media/DCIM/100APPLE",
  )
  photos.sort()
  photos
}

///|
async test "a release brings back a fresh photo library after a lease that had photos on" {
  let exe = binary()
  @scratch.with_dir("photos", async fn(dir) {
    let holder = holder()
    defer @async.protect_from_cancel(() => kill(holder))
    let (_, leased, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
      "--needs",
      "photos",
    ])
    let udid = text(leased, "udid")
    let fresh = photos_in(dir, udid)
    assert_eq(fresh, ["IMG_0001.JPG"])
    @fs.write_text("\{dir}/IMG_0002.JPG", "added")
    xcrun_in(dir, ["simctl", "addmedia", udid, "\{dir}/IMG_0002.JPG"])
    assert_eq(photos_in(dir, udid), ["IMG_0001.JPG", "IMG_0002.JPG"])
    let (code, _, err) = answer_in(exe, dir, ["release", udid, "--idle", "600"])
    assert_eq((code, err), (0, ""))
    let (_, again, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
    ])
    assert_eq(text(again, "udid"), udid)
    assert_eq(photos_in(dir, udid), fresh)
    // A lease with no photos' services on leaves the library as it is, and
    // its release does not copy it, which alone asks where the runtime is.
    let before = @fs.read_text("\{dir}/xcrun/calls")
    answer_in(exe, dir, ["release", udid, "--idle", "600"]) |> ignore
    let calls = @fs.read_text("\{dir}/xcrun/calls")
    assert_false(
      calls
      .split("\n")
      .drop(before.split("\n").count() - 1)
      .any(call => call.has_suffix("SIMULATOR_ROOT")),
      msg=calls,
    )
  })
}

///|
async test "a lease that needs photos answers once its photo library takes an import" {
  let exe = binary()
  @scratch.with_dir("photos-ready", async fn(dir) {
    let holder = holder()
    defer @async.protect_from_cancel(() => kill(holder))
    let (code, leased, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
      "--needs",
      "photos",
    ])
    assert_eq(code, 0, msg=leased.stringify())
    let udid = text(leased, "udid")
    // The stand-in refuses an import while assetsd does not run, as
    // launchd_sim does (code 133): the first one, at once, imports.
    @fs.write_text("\{dir}/IMG_0002.JPG", "added")
    xcrun_in(dir, ["simctl", "addmedia", udid, "\{dir}/IMG_0002.JPG"])
    assert_eq(photos_in(dir, udid), ["IMG_0001.JPG", "IMG_0002.JPG"])
  })
}

///|
async test "a lease whose photo library's assetsd does not start is refused, and the simulator put back" {
  let exe = binary()
  @scratch.with_dir("photos-stopped", async fn(dir) {
    let holder = holder()
    defer @async.protect_from_cancel(() => kill(holder))
    let (_, leased, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
    ])
    let udid = text(leased, "udid")
    answer_in(exe, dir, ["release", udid, "--idle", "600"]) |> ignore
    // The stand-in cannot start a service when it cannot mark it running.
    let running = "\{dir}/xcrun/devices/\{udid}/running"
    chmod("555", running)
    defer @async.protect_from_cancel(() => chmod("755", running))
    let (code, refused, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
      "--needs",
      "photos",
    ])
    assert_eq(code, 6, msg=refused.stringify())
    assert_eq(text(at(refused, "faults") |> first, "code"), "needs_off")
    assert_true(text(refused, "error").contains("com.apple.assetsd"))
    let (_, status, _) = answer_in(exe, dir, ["status"])
    let device = at(status, "devices") |> first
    assert_eq((text(device, "udid"), text(device, "state")), (udid, "idle"))
  })
}

///|
/// The environment beside `env_in` in which `xcrun simctl addmedia` exits
/// `code` saying `said` on stderr, as the real one may, and every other call
/// goes to the stand-in: a wrapper of it first on `PATH`, made in `dir`.
async fn addmedia_says(
  dir : String,
  code : Int32,
  said : String,
) -> Map[String, String] {
  let repo = @env.current_dir().unwrap_or(".")
  if !@fs.exists("\{dir}/addmedia") {
    @fs.mkdir("\{dir}/addmedia")
  }
  @fs.write_text(
    "\{dir}/addmedia/xcrun",
    (
      $|#!/bin/sh
      $|[ "${2:-}" = addmedia ] && { echo "$ADDMEDIA_SAID" >&2; exit \{code}; }
      $|exec \{repo}/tests/standins/xcrun "$@"
      $|
    ),
  )
  chmod("755", "\{dir}/addmedia/xcrun")
  {
    "PATH": "\{dir}/addmedia:\{repo}/tests/standins:/usr/bin:/bin",
    "ADDMEDIA_SAID": said,
  }
}

///|
async test "a lease that needs photos takes simctl ending on the missing file as ready, and refuses an answer that is neither" {
  let exe = binary()
  @scratch.with_dir("photos-answers", async fn(dir) {
    let holder = holder()
    defer @async.protect_from_cancel(() => kill(holder))
    let lease = ["lease", "--holder", holder.to_string(), "--needs", "photos"]
    // On some simulators the library, ready, ends simctl on the missing
    // file by an uncaught exception (134).
    let crash = "*** Terminating app due to uncaught exception 'NSInvalidArgumentException'"
    let (code, leased, _) = answer_in(
      exe,
      dir,
      lease,
      extra=addmedia_says(dir, 134, crash),
    )
    assert_eq(code, 0, msg=leased.stringify())
    answer_in(exe, dir, ["release", text(leased, "udid"), "--idle", "600"])
    |> ignore
    // The same words with another code, and any other answer, is neither
    // opening nor ready: refused at once.
    let (code, refused, _) = answer_in(
      exe,
      dir,
      lease,
      extra=addmedia_says(dir, 1, crash),
    )
    assert_eq(code, 6, msg=refused.stringify())
    assert_true(
      text(refused, "error").contains("answered neither"),
      msg=refused.stringify(),
    )
  })
}

///|
async test "a release whose photo library cannot be restored is refused, and the simulator deleted" {
  let exe = binary()
  @scratch.with_dir("photos-fail", async fn(dir) {
    let holder = holder()
    defer @async.protect_from_cancel(() => kill(holder))
    let (_, leased, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
      "--needs",
      "photos",
    ])
    let udid = text(leased, "udid")
    // The fresh library cannot be copied. A file no one reads, not a
    // directory no one writes: this test killed here, a sweep still removes it.
    chmod(
      "000",
      "\{dir}/xcrun/runtime/SampleContent/Media/DCIM/100APPLE/IMG_0001.JPG",
    )
    let (code, refused, _) = answer_in(exe, dir, ["release", udid])
    assert_eq(code, 5)
    assert_eq(text(at(refused, "faults") |> first, "code"), "simulator_failed")
    let (_, status, _) = answer_in(exe, dir, ["status"])
    assert_eq(at(status, "devices"), Some([]))
  })
}

///|
async test "a lease of a simulator whose holder died brings back a fresh photo library" {
  let exe = binary()
  @scratch.with_dir("photos-dead", async fn(dir) {
    let first = holder()
    let (_, leased, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      first.to_string(),
      "--needs",
      "photos",
    ])
    let udid = text(leased, "udid")
    let fresh = photos_in(dir, udid)
    @fs.write_text("\{dir}/IMG_0002.JPG", "added")
    xcrun_in(dir, ["simctl", "addmedia", udid, "\{dir}/IMG_0002.JPG"])
    assert_eq(photos_in(dir, udid), ["IMG_0001.JPG", "IMG_0002.JPG"])
    kill(first)
    let second = holder()
    defer @async.protect_from_cancel(() => kill(second))
    let (_, again, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      second.to_string(),
    ])
    assert_eq((text(again, "udid"), text(again, "from")), (udid, "reset"))
    assert_eq(photos_in(dir, udid), fresh)
  })
}

///|
async test "a release uninstalls the lease's apps but those kept, and resets the rest" {
  let exe = binary()
  @scratch.with_dir("release", async fn(dir) {
    let holder = holder()
    defer @async.protect_from_cancel(() => kill(holder))
    let (_, leased, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
    ])
    let udid = text(leased, "udid")
    xcrun_in(dir, ["simctl", "install", udid, "com.example.tally"])
    xcrun_in(dir, ["simctl", "install", udid, "com.example.kept"])
    let (code, released, err) = answer_in(exe, dir, [
      "release", udid, "--keep-app", "com.example.kept", "--idle", "0",
    ])
    assert_eq((code, err), (0, ""))
    assert_eq(at(released, "uninstalled"), Some(["com.example.tally"]))
    assert_eq(at(released, "kept"), Some(["com.example.kept"]))
    let calls = @fs.read_text("\{dir}/xcrun/calls")
    for
      call in [
        "simctl privacy \{udid} reset all",
        "simctl keychain \{udid} reset",
        "simctl ui \{udid} appearance light",
        "simctl ui \{udid} content_size large",
        "simctl pbcopy \{udid}",
        "simctl location \{udid} clear",
        "simctl status_bar \{udid} clear",
        "simctl shutdown \{udid}",
      ] {
      assert_true(calls.contains(call), msg=call)
    }
    // Shut down at once with no idle time, and booted again by the next lease.
    let (_, again, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
    ])
    assert_eq((text(again, "udid"), text(again, "from")), (udid, "off"))
    let (code, refused, _) = answer_in(exe, dir, [
      "release", "00000000-0000-0000-0000-00000000dead",
    ])
    assert_eq(code, 7)
    assert_eq(text(at(refused, "faults") |> first, "code"), "not_leased")
  })
}

///|
async test "a system prompt left standing is gone at the next lease, its holder released or dead" {
  let exe = binary()
  @scratch.with_dir("prompt", async fn(dir) {
    let first = holder()
    let lease = async fn(holder : Int32) -> (String, String) {
      let (_, leased, _) = answer_in(exe, dir, [
        "lease",
        "--holder",
        holder.to_string(),
      ])
      (text(leased, "udid"), text(leased, "from"))
    }
    let (udid, _) = lease(first)
    let device = "\{dir}/xcrun/devices/\{udid}"
    // Gone, with the refusal its end records, and SpringBoard has started
    // again.
    let clear = async fn() {
      assert_false(@fs.exists("\{device}/prompt"))
      assert_false(@fs.exists("\{device}/starting"))
      assert_eq(@fs.readdir("\{device}/privacy"), [])
    }
    let ask = async fn() {
      xcrun_in(dir, ["simctl", "install", udid, "com.example.asker"])
      xcrun_in(dir, ["simctl", "launch", udid, "com.example.asker"])
      assert_true(@fs.exists("\{device}/prompt"))
    }
    for keep in [[], ["--keep-app", "com.example.asker"]] {
      ask()
      assert_eq(
        answer_in(exe, dir, ["release", udid, "--idle", "600"] + keep).0,
        0,
      )
      clear()
      assert_eq(lease(first), (udid, "idle"))
    }
    ask()
    kill(first)
    let second = holder()
    defer @async.protect_from_cancel(() => kill(second))
    assert_eq(lease(second), (udid, "reset"))
    clear()
    // One whose SpringBoard does not restart is not leased again.
    let (code, refused, _) = answer_in(exe, dir, ["release", udid], extra={
      "FAKE_XCRUN_FAULT": "springboard",
    })
    assert_eq(code, 5)
    assert_true(text(refused, "error").contains("com.apple.SpringBoard"))
    assert_eq(@fs.readdir("\{dir}/xcrun/devices"), [])
  })
}

///|
async test "the log of a lease is gone at the next, its holder released or dead" {
  let exe = binary()
  @scratch.with_dir("log", async fn(dir) {
    let first = holder()
    let lease = async fn(holder : Int32) -> (String, String) {
      let (_, leased, _) = answer_in(exe, dir, [
        "lease",
        "--holder",
        holder.to_string(),
      ])
      (text(leased, "udid"), text(leased, "from"))
    }
    let (udid, _) = lease(first)
    let db = "\{dir}/xcrun/devices/\{udid}/data/var/db"
    let typed = async fn() {
      @fs.write_text("\{db}/diagnostics/1.tracev3", "Typing 'a secret'")
    }
    // A store just made, and nothing of the one before beside it.
    let empty = async fn() {
      assert_eq(@fs.readdir(db), ["diagnostics"])
      assert_eq(@fs.readdir("\{db}/diagnostics"), ["version.plist"])
    }
    typed()
    // What a reset killed halfway left.
    @fs.mkdir("\{db}/diagnostics.old")
    assert_eq(answer_in(exe, dir, ["release", udid, "--idle", "600"]).0, 0)
    empty()
    assert_eq(lease(first), (udid, "idle"))
    typed()
    kill(first)
    let second = holder()
    defer @async.protect_from_cancel(() => kill(second))
    assert_eq(lease(second), (udid, "reset"))
    empty()
    // One whose logd does not restart is not leased again.
    let (code, refused, _) = answer_in(exe, dir, ["release", udid], extra={
      "FAKE_XCRUN_FAULT": "logd",
    })
    assert_eq(code, 5)
    assert_true(text(refused, "error").contains("com.apple.logd"))
    assert_eq(@fs.readdir("\{dir}/xcrun/devices"), [])
  })
}

///|
/// The environment beside `env_in` in which this Mac's pasteboard does not
/// answer, so neither `simctl pbcopy` nor `pbpaste` works.
let no_pasteboard : Map[String, String] = {
  "FAKE_XCRUN_FAULT": "pasteboard",
  "FAKE_PBPASTE_FAULT": "down",
}

///|
async test "while this Mac's pasteboard does not answer, no simulator is deleted for it, and a lease says what it left" {
  let exe = binary()
  @scratch.with_dir("pasteboard-host", async fn(dir) {
    let holder = holder()
    defer @async.protect_from_cancel(() => kill(holder))
    let lease = ["lease", "--holder", holder.to_string()]
    let (_, leased, _) = answer_in(exe, dir, lease)
    let udid = text(leased, "udid")
    assert_eq(at(leased, "pasteboard_left"), Some(false))
    let dirty = async fn() {
      let (_, status, _) = answer_in(exe, dir, ["status"])
      let device = at(status, "devices") |> first
      assert_eq((text(device, "udid"), text(device, "state")), (udid, "idle"))
      at(device, "dirty")
    }
    xcrun_in(dir, ["simctl", "install", udid, "com.example.tally"])
    let (code, refused, _) = answer_in(
      exe,
      dir,
      ["release", udid],
      extra=no_pasteboard,
    )
    assert_eq(code, 9, msg=refused.stringify())
    let fault = at(refused, "faults") |> first
    assert_eq(text(fault, "code"), "pasteboard_down")
    assert_true(
      text(fault, "message").contains("this Mac's pasteboard does not answer"),
      msg=refused.stringify(),
    )
    assert_eq(text(fault, "fix"), @core.pasteboard_fix)
    // Kept, all else reset, to be reset again before its next lease.
    assert_eq(dirty(), Some(true))
    assert_eq(@fs.read_text("\{dir}/xcrun/devices/\{udid}/apps"), "")
    // A lease refused for its needs leaves it so too.
    let disabled = "\{dir}/xcrun/devices/\{udid}/disabled"
    chmod("555", disabled)
    defer @async.protect_from_cancel(() => chmod("755", disabled))
    let (code, _, _) = answer_in(
      exe,
      dir,
      lease + ["--needs", "push"],
      extra=no_pasteboard,
    )
    assert_eq(code, 6)
    chmod("755", disabled)
    assert_eq(dirty(), Some(true))
    // The next holder has it, told that its pasteboard is not emptied.
    let (code, again, _) = answer_in(exe, dir, lease, extra=no_pasteboard)
    assert_eq(code, 0, msg=again.stringify())
    assert_eq((text(again, "udid"), text(again, "from")), (udid, "reset"))
    assert_eq(at(again, "pasteboard_left"), Some(true))
    // Once the pasteboard answers, a release empties it.
    assert_eq(answer_in(exe, dir, ["release", udid, "--idle", "600"]).0, 0)
    assert_eq(dirty(), Some(false))
  })
}

///|
async test "a simulator whose own pasteboard fails is deleted, this Mac's answering" {
  let exe = binary()
  @scratch.with_dir("pasteboard-own", async fn(dir) {
    let holder = holder()
    defer @async.protect_from_cancel(() => kill(holder))
    let (_, leased, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
    ])
    let (code, refused, _) = answer_in(
      exe,
      dir,
      ["release", text(leased, "udid")],
      extra={ "FAKE_XCRUN_FAULT": "pasteboard" },
    )
    assert_eq(code, 5, msg=refused.stringify())
    assert_true(text(refused, "error").contains("simctl pbcopy"))
    assert_eq(@fs.readdir("\{dir}/xcrun/devices"), [])
  })
}

///|
async test "at a limit of one a second lease waits, and has the simulator once its holder is killed" {
  let exe = binary()
  @scratch.with_dir("queue", async fn(dir) {
    assert_eq(answer_in(exe, dir, ["limit", "1"]).0, 0)
    let first = holder()
    let (_, leased, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      first.to_string(),
    ])
    let udid = text(leased, "udid")
    let second = holder()
    defer @async.protect_from_cancel(() => kill(second))
    let out = "\{dir}/second.json"
    @async.with_task_group(async fn(group) {
      let env = env_in(dir)
      let waiting = @process.spawn(
        group,
        exe,
        ["lease", "--holder", second.to_string()],
        extra_env=env,
        inherit_env=false,
        stdin=Empty,
        stdout=ToFile(out),
        stderr=ToFile("\{dir}/second.err"),
      )
      // The second lease waits in the queue while the first holds it.
      for _ in 0..<40 {
        let (_, status, _) = answer_in(exe, dir, ["status"])
        if at(status, "queue") is Some(Array([_])) {
          break
        }
        @async.sleep(100)
      }
      let (_, status, _) = answer_in(exe, dir, ["status"])
      guard at(status, "queue") is Some(Array([waiter])) else {
        fail("no lease waits: \{status.stringify()}")
      }
      assert_true(at(waiter, "pid") is Some(_))
      assert_true(@fs.read_text("\{dir}/second.err").contains("\"waiting\""))
      kill(first)
      assert_eq(waiting.wait(), 0)
    })
    let second_lease = @json.parse(@fs.read_text(out))
    assert_eq(
      (text(second_lease, "udid"), text(second_lease, "from")),
      (udid, "reset"),
    )
  })
}

///|
async test "a need that names no feature is refused, naming every one" {
  let exe = binary()
  @scratch.with_dir("unknown", async fn(dir) {
    let (code, refused, _) = answer_in(exe, dir, [
      "lease", "--needs", "push,pushh",
    ])
    assert_eq(code, 3)
    let fault = at(refused, "faults") |> first
    assert_eq(text(fault, "code"), "unknown_need")
    assert_eq(text(fault, "message"), "no feature is named `pushh`")
    assert_true(text(fault, "fix").contains("push, storekit"))
    let (code, refused, _) = answer_in(exe, dir, [
      "lease", "--device", "Apple Watch Ultra",
    ])
    assert_eq(code, 4)
    assert_true(text(refused, "error").contains("`iPhone`, `iPad` or one of"))
  })
}

///|
async test "a simulator that does not boot is deleted, and the lease refused" {
  let exe = binary()
  @scratch.with_dir("boot", async fn(dir) {
    let (code, refused, _) = answer_in(exe, dir, ["lease"], extra={
      "FAKE_XCRUN_FAULT": "boot",
    })
    assert_eq(code, 5)
    assert_true(text(refused, "error").contains("launchd failed to respond"))
    assert_eq(@fs.readdir("\{dir}/xcrun/devices"), [])
    let (_, status, _) = answer_in(exe, dir, ["status"])
    assert_eq(at(status, "devices"), Some([]))
  })
}

///|
async test "a boot slower than --boot-within deletes the simulator, and the lease is refused" {
  let exe = binary()
  @scratch.with_dir("slow", async fn(dir) {
    let (code, refused, _) = answer_in(exe, dir, ["lease", "--boot-within", "0"])
    assert_eq(code, 5)
    assert_true(
      text(refused, "error").contains("did not finish booting within 0s"),
      msg=refused.stringify(),
    )
    assert_eq(@fs.readdir("\{dir}/xcrun/devices"), [])
  })
}

///|
/// Sets the mode of `path` to `mode`.
async fn chmod(mode : String, path : String) -> Unit {
  @process.run("/bin/chmod", [mode, path]) |> ignore
}

///|
async test "a need whose services stay disabled is refused, and the simulator put back idle" {
  let exe = binary()
  @scratch.with_dir("stays-off", async fn(dir) {
    let holder = holder()
    defer @async.protect_from_cancel(() => kill(holder))
    let (_, leased, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
    ])
    let udid = text(leased, "udid")
    answer_in(exe, dir, ["release", udid, "--idle", "600"]) |> ignore
    // The stand-in cannot enable a service of a store it cannot write.
    let disabled = "\{dir}/xcrun/devices/\{udid}/disabled"
    chmod("555", disabled)
    defer @async.protect_from_cancel(() => chmod("755", disabled))
    let (code, refused, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
      "--needs",
      "push",
    ])
    assert_eq(code, 6, msg=refused.stringify())
    assert_eq(text(at(refused, "faults") |> first, "code"), "needs_off")
    assert_true(text(refused, "error").contains("com.apple.apsd"))
    let (_, status, _) = answer_in(exe, dir, ["status"])
    let device = at(status, "devices") |> first
    assert_eq((text(device, "udid"), text(device, "state")), (udid, "idle"))
  })
}

///|
async test "the limit is read, set with the line that undoes it, and refused out of bounds" {
  let exe = binary()
  @scratch.with_dir("limit", async fn(dir) {
    assert_eq(answer_in(exe, dir, ["limit"]).1, { "limit": 2 })
    // The scripts that parse an answer pass `--json`, or do not yet.
    assert_eq(answer_in(exe, dir, ["limit", "--json"]).1, { "limit": 2 })
    assert_eq(answer_in(exe, dir, ["limit", "3", "--dry-run"]).1, {
      "limit": 3,
      "changed": true,
      "undo": ["simhangar limit 2"],
    })
    assert_eq(answer_in(exe, dir, ["limit"]).1, { "limit": 2 })
    assert_eq(answer_in(exe, dir, ["limit", "3"]).1, {
      "limit": 3,
      "changed": true,
      "undo": ["simhangar limit 2"],
    })
    assert_eq(answer_in(exe, dir, ["limit", "3"]).1, {
      "limit": 3,
      "changed": false,
    })
    assert_eq(answer_in(exe, dir, ["limit", "65"]).0, 2)
  })
}

///|
async test "a pool with no file is reaped empty and left without one, and a broken file is refused" {
  let exe = binary()
  @scratch.with_dir("reap", async fn(dir) {
    assert_eq(answer_in(exe, dir, ["reap"]).1, {
      "shut_down": [],
      "deleted": [],
    })
    assert_false(@fs.exists("\{dir}/data"))
    @fs.mkdir("\{dir}/data/simhangar", recursive=true)
    @fs.write_text("\{dir}/data/simhangar/pool.json", "{\"limit\": \"two\"")
    let (code, refused, _) = answer_in(exe, dir, ["status"])
    assert_eq(code, 8)
    assert_true(
      text(at(refused, "faults") |> first, "fix").contains("brew upgrade"),
    )
  })
}

///|
/// The working directory of the reaper a `simhangar` in `dir` started, as
/// `lsof` names it: empty when none runs.
async fn reaper_stands_in(dir : String) -> String {
  let script =
    #|for i in 1 2 3 4 5 6 7 8 9 10; do
    #|  pid=$(pgrep -f "^$1/.*simhangar reap --after") && break
    #|  sleep 0.1
    #|done
    #|[ -n "$pid" ] && /usr/sbin/lsof -a -d cwd -p "$pid" -Fn | sed -n 's/^n//p'
  let ran = @process.run(
    "/bin/sh",
    ["-c", script, "sh", dir],
    stdin=Empty,
    stdout=Collect,
    accepted_exit_code=_ => true,
  )
  ran.stdout_text().trim().to_owned()
}

///|
async test "a released simulator is shut down once idle past its time, by a reaper that stands in `/`" {
  let exe = binary()
  @scratch.with_dir("idle", async fn(dir) {
    let holder = holder()
    defer @async.protect_from_cancel(() => kill(holder))
    let (_, leased, _) = answer_in(exe, dir, [
      "lease",
      "--holder",
      holder.to_string(),
    ])
    let udid = text(leased, "udid")
    // All the release is given is relative to where it runs: the pool's
    // directory, the search path's first entry and the binary itself. Its
    // other entries, absolute, must stay as they are: the stand-in for
    // xcrun finds its commands there.
    let repo = @env.current_dir().unwrap_or(".")
    let env = env_in(dir)
    env["XDG_DATA_HOME"] = "data"
    env["PATH"] = "bin:/usr/bin:/bin"
    let script =
      #|cd "$1" && mkdir bin && ln -s "$2" bin/xcrun && ln -s "$3" simhangar &&
      #|exec ./simhangar release "$4" --idle 3
    @process.run(
      "/bin/sh",
      ["-c", script, "sh", dir, "\{repo}/tests/standins/xcrun", exe, udid],
      extra_env=env,
      inherit_env=false,
      stdin=Empty,
      stdout=Discard,
    )
    |> ignore
    assert_eq(reaper_stands_in(dir), "/")
    let state = "\{dir}/xcrun/devices/\{udid}/state"
    assert_eq(@fs.read_text(state), "Booted")
    // The reaper `release` started shuts it down after 4 s, then writes the
    // pool: wait for the pool to say so, the state settled, not the moment
    // between the two.
    let off = () => {
      let (_, status, _) = answer_in(exe, dir, ["status"])
      text(at(status, "devices") |> first, "state")
    }
    for _ in 0..<50 {
      if off() == "off" {
        break
      }
      @async.sleep(100)
    }
    assert_eq(off(), "off")
    assert_eq(@fs.read_text(state), "Shutdown")
  })
}

///|
/// `json`'s field `key`.
fn at(json : Json, key : String) -> Json? {
  if json is Object(object) {
    object.get(key)
  } else {
    None
  }
}

///|
/// The first item of the array `json?`, `null` when it has none.
fn first(json : Json?) -> Json {
  if json is Some(Array(array)) && array.get(0) is Some(item) {
    item
  } else {
    Json::null()
  }
}
