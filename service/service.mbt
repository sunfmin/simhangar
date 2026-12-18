// `handle`: each command read from the world, decided by the pure
// packages, and done through `simctl` and the pool's file.

///|
/// How many simulators one lease tries before it refuses: one that fails
/// its boot or its reset is deleted and replaced, once.
let tries : Int32 = 2

///|
/// The factorium resource that mirrors the pool's limit.
let resource : String = "simhangar"

///|
/// Answers every command: the one function the binary carries a `Request`
/// to.
pub async fn handle(request : @core.Request) -> @core.Answer {
  try {
    match request {
      Lease(device~, runtime~, needs~, holder~, boot_within~) =>
        lease(device, runtime, needs, holder, boot_within)
      Release(udid~, keep_app~, idle~) => release(udid, keep_app, idle)
      Status => @core.Answer::Status(read_pool())
      Limit(count~, dry_run~) => limit(count, dry_run)
      Doctor => doctor()
      Reap(after~) => reap(after)
    }
  } catch {
    Unreadable(why) => unreadable(why)
    Failed(why) => failed(why)
    error => failed("\{error}")
  }
}

///|
/// The `pool_unreadable` refusal: `why`.
fn unreadable(why : String) -> @core.Answer {
  @core.Answer::refuse(
    PoolUnreadable,
    why,
    "a newer simhangar may have written it: run `brew upgrade sunfmin/tap/simhangar`, then this again; if the newest does not read it either, delete the file while no lease runs: the next lease starts an empty pool, and `simhangar doctor` names the simulators the old one held",
  )
}

///|
/// The `simulator_failed` refusal: `why`.
fn failed(why : String) -> @core.Answer {
  @core.Answer::refuse(
    SimulatorFailed,
    why,
    "see that `xcrun simctl list` and `xcrun simctl boot` work here (`simhangar doctor`); on a loaded host give a boot longer with `--boot-within <seconds>`",
  )
}

///|
/// The names a lease's `--needs` gave, each split at commas, each once.
fn needs_of(given : Array[String]) -> Array[String] {
  let needs = []
  for value in given {
    for part in value.split(",") {
      let name = part.trim().to_owned()
      if name != "" && !needs.contains(name) {
        needs.push(name)
      }
    }
  }
  needs
}

///|
/// Leases a simulator of `device` on `runtime` with `needs` on to `holder`.
async fn lease(
  device : String,
  runtime : String?,
  given : Array[String],
  holder : Int32?,
  boot_within : Int32,
) -> @core.Answer {
  let start = now_ms()
  let needs = needs_of(given)
  let unknown = @trim.unknown(needs)
  if !unknown.is_empty() {
    return @core.Answer::refuse(
      UnknownNeed,
      "no feature is named \{unknown.map(name => "`\{name}`").join(", ")}",
      "name one of \{@trim.names().join(", ")} (`simhangar help needs`)",
    )
  }
  let runtimes = runtimes()
  let (kind, type_name) = match @core.kind_of(runtimes, device, runtime) {
    Ok(found) => found
    Err(why) =>
      return @core.Answer::refuse(
        NoSimulator,
        why,
        "install an iOS runtime (`xcodebuild -downloadPlatform iOS`), or name one `xcrun simctl list runtimes available` lists, with a device type it lists",
      )
  }
  let root = runtimes
    .iter()
    .find_first(listed => listed.identifier == kind.runtime)
    .map(listed => listed.root)
    .unwrap_or("")
  let me = pid()
  let holder = holder.unwrap_or(parent())
  let said = []
  for _ in 0..<tries {
    let (udid, from) = take(kind, "\{@core.named}\{type_name}", me)
    let ready = try {
      let untrimmed = ready(udid, from, boot_within)
      let on = @trim.turned_on(needs)
      turn_on(udid, on, root)
      let found = disabled(udid)
      let states = needs.map(name => {
        let off = @trim.still_off(@trim.turned_on([name]), found)
        @core.Need::{ feature: name, off: FixedArray::from_array(off), }
      })
      Ok((untrimmed, on, states))
    } catch {
      Failed(why) => Err(why)
      error => Err("\{error}")
    }
    match ready {
      Err(why) => {
        said.push(why)
        discard(udid, me)
      }
      Ok((untrimmed, on, states)) => {
        let off = states.iter().flat_map(state => state.off.iter()).collect()
        let photos = if off.is_empty() && needs.contains("photos") {
          start_photos(udid)
        } else {
          None
        }
        if photos is Some(why) {
          put_back(udid, me, on)
          return @core.Answer::refuse(
            NeedsOff,
            "\{udid}: the photo library took no import within \{@core.photos_within}s of the start of its \{assetsd}: \{why}",
            "run the lease again; `simhangar doctor` checks `xcrun simctl` works here; the simulator was released to the pool, reset",
          )
        }
        if !off.is_empty() {
          put_back(udid, me, on)
          return @core.Answer::refuse(
            NeedsOff,
            "\{udid}: these services were still disabled once turned on: \{off.join(", ")}",
            "see `simhangar help needs`; the simulator was released to the pool, reset",
          )
        }
        let recorded = locked(pool => {
          match pool.leased(udid, me, holder, on) {
            Some(pool) => (pool, true)
            None => (pool, false)
          }
        })
        if !recorded {
          return failed(
            "\{udid} left the pool while it was leased: run `simhangar lease` again",
          )
        }
        return @core.Answer::Leased(
          udid~,
          name=read_pool().devices
            .iter()
            .find_first(device => device.udid == udid)
            .map(device => device.name)
            .unwrap_or(""),
          device_type=kind.device_type,
          runtime=kind.runtime,
          from~,
          needs=FixedArray::from_array(states),
          turned_on=FixedArray::from_array(on),
          untrimmed=FixedArray::from_array(untrimmed),
          ms=(now_ms() - start).to_int(),
        )
      }
    }
  }
  failed(
    "no simulator of the pool booted and answered: \{said.join("; ")}; each that failed was deleted",
  )
}

///|
/// A simulator of `kind` taken from the pool for the lease `me`, waiting in
/// the queue while the pool is full: its udid and how it was had. One to
/// create is created, `name`d, under the pool's lock.
async fn take(
  kind : @core.Kind,
  name : String,
  me : Int32,
) -> (String, @core.Origin) {
  let mut told = false
  for polls = 0; ; polls = polls + 1 {
    let taken = locked(async fn(pool) {
      let (pool, _, _) = settle(pool, listing=polls % 20 == 0)
      let (pool, lease) = pool.lease(kind, me, now())
      match lease {
        Create(off~) => {
          shut_down(off)
          let udid = create(name, kind)
          (
            pool.booting(udid, name, kind, me),
            Some((udid, @core.Origin::Created)),
          )
        }
        Boot(udid, off~, reset~) => {
          shut_down(off)
          (pool, Some((udid, if reset { WasReset } else { WasOff })))
        }
        Ready(udid) => (pool, Some((udid, WasIdle)))
        Reset(udid) => (pool, Some((udid, WasReset)))
        Wait(ahead~) => {
          if !told {
            told = true
            let waiting : Json = {
              "waiting": "the pool is at its limit of \{pool.limit.get()}, or \{ahead} leases wait ahead of this one: it waits for a release",
            }
            @stdio.stderr.write(@utf8.encode(waiting.stringify() + "\n"))
          }
          (pool, None)
        }
      }
    })
    if taken is Some(taken) {
      return taken
    }
    @async.sleep(500)
  }
  abort("unreachable")
}

///|
/// Makes `udid`, had `from` the pool, ready for its lease: boots one shut
/// down, trimmed from its first boot; resets one whose holder died; and
/// turns off any trimmed service running. Answers those still running.
async fn ready(
  udid : String,
  from : @core.Origin,
  boot_within : Int32,
) -> Array[String] {
  match from {
    Created | WasOff => {
      write_store(udid)
      boot(udid, boot_within)
    }
    WasReset => {
      // One whose holder died while booting it is shut down.
      if listed()
        .iter()
        .any(simulator => simulator.udid == udid && simulator.state != "Booted") {
        write_store(udid)
        boot(udid, boot_within)
      }
      // The dead holder's lease may have changed the photo library.
      clean(udid, [], photos=true) |> ignore
    }
    WasIdle => ()
  }
  let found = disabled(udid)
  let off = @trim.to_turn_off(found, [])
  if off.is_empty() {
    return []
  }
  turn_off(udid, off)
  @trim.to_turn_off(disabled(udid), [])
}

///|
/// Uninstalls every app installed in `udid` but `keep`, then resets it,
/// its photo library too when `photos`: the apps uninstalled, those kept
/// and the services turned off.
async fn clean(
  udid : String,
  keep : Array[String],
  photos~ : Bool,
) -> (Array[String], Array[String], Array[String]) {
  let kept = []
  let uninstalled = []
  for app in user_apps(udid) {
    (if keep.contains(app) { kept } else { uninstalled }).push(app)
  }
  for app in uninstalled {
    simctl(["uninstall", udid, app]) |> ignore
  }
  let off = reset(udid, photos)
  (uninstalled, kept, off)
}

///|
/// The disable store launchd_sim reads as `udid` boots, under
/// `SIMHANGAR_STORE_ROOT` (`/private/var/tmp` when unset), written with
/// every trimmed service disabled, so the simulator boots trimmed.
async fn write_store(udid : String) -> Unit {
  let root = match @env.get_env_var("SIMHANGAR_STORE_ROOT") {
    Some(root) if root != "" => root
    _ => "/private/var/tmp"
  }
  let dir = "\{root}/com.apple.CoreSimulator.SimDevice.\{udid}"
  let path = dir + "/disabled.plist"
  let before = if @fs.exists(path) { @fs.read_text(path) } else { "" }
  let after = @trim.trimmed_store(before)
  if after == before {
    return
  }
  @fs.mkdir(dir, recursive=true, allow_existing=true)
  @fs.write_text(path + ".new", after)
  @fs.rename(path + ".new", path)
}

///|
/// Drops `udid`, which failed, from the pool, and deletes it if `me` still
/// held it.
async fn discard(udid : String, me : Int32) -> Unit {
  let held = locked(pool => {
    match pool.discard(udid, me) {
      Some(pool) => (pool, true)
      None => (pool, false)
    }
  })
  if held {
    delete(udid) catch {
      _ => ()
    }
  }
}

///|
/// Gives `udid` back to the pool idle, its services `on` turned off again.
async fn put_back(udid : String, me : Int32, on : Array[String]) -> Unit {
  turn_off(udid, on)
  locked(pool => {
    (pool.release(udid, me, now(), @core.idle_seconds).unwrap_or(pool), ())
  })
}

///|
/// Releases `udid`: resets it and marks it idle for `idle` seconds.
async fn release(
  udid : String,
  keep : Array[String],
  idle : Int32,
) -> @core.Answer {
  let start = now_ms()
  let me = pid()
  let taken = locked(async fn(pool) {
    let (pool, _, _) = settle(pool, listing=true)
    match pool.releasing(udid, me) {
      Some((pool, on)) => (pool, Some(on))
      None => (pool, None)
    }
  })
  guard taken is Some(on) else {
    return @core.Answer::refuse(
      NotLeased,
      "the pool holds no lease of \{udid}",
      "release only the udid `simhangar lease` answered, once; `simhangar status` lists the pool",
    )
  }
  let done = try {
    let photos = @trim.turned_on(["photos"])
      .iter()
      .any(label => on.contains(label))
    Ok(clean(udid, keep, photos~))
  } catch {
    Failed(why) => Err(why)
    error => Err("\{error}")
  }
  match done {
    Err(why) => {
      discard(udid, me)
      @core.Answer::refuse(
        SimulatorFailed,
        "\{udid} could not be reset, so it was deleted: \{why}",
        "nothing to do: the next lease makes a simulator in its place",
      )
    }
    Ok((uninstalled, kept, off)) => {
      let idle = if idle < 0 { 0 } else { idle }
      locked(async fn(pool) {
        let pool = pool.release(udid, me, now(), idle).unwrap_or(pool)
        let (pool, _, _) = settle(pool, listing=false)
        (pool, ())
      })
      if idle > 0 {
        reap_detached(idle + 1) |> ignore
      }
      Released(
        released=udid,
        uninstalled=FixedArray::from_array(uninstalled),
        kept=FixedArray::from_array(kept),
        turned_off=FixedArray::from_array(off),
        ms=(now_ms() - start).to_int(),
      )
    }
  }
}

///|
/// Answers the limit, or sets it to `count`.
async fn limit(count : Int32?, dry_run : Bool) -> @core.Answer {
  let current = read_pool().limit.get()
  guard count is Some(count) else {
    return Limited(limit=current, changed=None, undo=None)
  }
  guard @core.Limit::checked(count) is Some(wanted) else {
    return @core.Answer::usage(
      "the limit is a whole number from 1 to \{@core.most}, not \{count}",
    )
  }
  let before = if dry_run {
    current
  } else {
    locked(pool => (pool.limited(wanted), pool.limit.get()))
  }
  let changed = before != count
  Limited(
    limit=count,
    changed=Some(changed),
    undo=if changed { Some("simhangar limit \{before}") } else { None },
  )
}

///|
/// Waits `after` seconds, then settles the pool.
async fn reap(after : Int32) -> @core.Answer {
  if after > 0 {
    @async.sleep(after * 1000)
  }
  if !@fs.exists(file()) {
    return Reaped(shut_down=[], deleted=[])
  }
  let (off, deleted) = locked(async fn(pool) {
    let (pool, off, deleted) = settle(pool, listing=true)
    (pool, (off, deleted))
  })
  Reaped(
    shut_down=FixedArray::from_array(off),
    deleted=FixedArray::from_array(deleted),
  )
}

///|
/// What is wrong on this Mac for the pool, each with its fix.
async fn doctor() -> @core.Answer {
  let findings : Array[@core.Finding] = []
  let pool = read_pool() catch {
    Unreadable(why) => {
      findings.push({
        finding: why,
        fix: "run `brew upgrade sunfmin/tap/simhangar`; if the newest does not read it either, delete the file while no lease runs",
      })
      @core.Pool::empty()
    }
    _ => @core.Pool::empty()
  }
  try {
    let runtimes = runtimes()
    match @core.newest(runtimes) {
      None =>
        findings.push({
          finding: "no iOS simulator runtime is installed",
          fix: "install one: `xcodebuild -downloadPlatform iOS`",
        })
      Some(newest) =>
        if newest.version[0] < 18 ||
          (newest.version[0] == 18 && newest.version.get(1).unwrap_or(0) < 5) {
          findings.push({
            finding: "the newest iOS runtime, `\{newest.identifier}`, keeps no service off past a reboot (18.5 is the first that does)",
            fix: "install a newer one: `xcodebuild -downloadPlatform iOS`",
          })
        }
    }
    let listed = listed()
    for udid in @core.strays(pool, listed) {
      findings.push({
        finding: "`xcrun simctl` lists \{udid}, named by a pool of simhangar, and this pool does not hold it: another data directory's pool, or one this pool lost",
        fix: "if no pool leases it (`XDG_DATA_HOME=<its data directory> simhangar status`), delete it: `xcrun simctl delete \{udid}`",
      })
    }
    let (vanished, _) = @core.gone(pool, listed)
    for udid in vanished {
      findings.push({
        finding: "the pool holds \{udid}, which `xcrun simctl list` no longer lists",
        fix: "nothing to do: the next lease drops it from the pool",
      })
    }
  } catch {
    Failed(why) =>
      findings.push({
        finding: why,
        fix: "install Xcode, and select it: `sudo xcode-select -s /Applications/Xcode.app`",
      })
  }
  match factorium_slots() {
    Absent => ()
    Unknown(why) =>
      findings.push({
        finding: "factorium's resources could not be read: \{why}",
        fix: "run `factorium settings --resource \{resource}` and see that it answers",
      })
    Slots(None) =>
      findings.push({
        finding: "factorium declares no resource `\{resource}`, which mirrors the pool's limit of \{pool.limit.get()}",
        fix: "factorium settings --resource \{resource} --slots \{pool.limit.get()} --note 'the pool of simhangar'",
      })
    Slots(Some(slots)) =>
      if slots != pool.limit.get() {
        findings.push({
          finding: "factorium's resource `\{resource}` has \{slots} slots, and the pool's limit is \{pool.limit.get()}",
          fix: "factorium settings --resource \{resource} --slots \{pool.limit.get()}, or `simhangar limit \{slots}`",
        })
      }
  }
  Doctor(findings=FixedArray::from_array(findings))
}

///|
/// What factorium says of the resource that mirrors the pool.
priv enum Factorium {
  /// No factorium on `PATH`, or one that refuses its settings to this
  /// process, a factorium worker's: the check is the owner's, as is its fix.
  Absent
  /// Its answer did not read.
  Unknown(String)
  /// The resource's slots; none when it declares no such resource.
  Slots(Int32?)
}

///|
/// The slots of factorium's resource `simhangar`, as `factorium settings
/// --resource` declares it: that answers every resource declared, at once,
/// where `factorium doctor`'s `resources` is its heavy queue's, which learns
/// of one only later.
async fn factorium_slots() -> Factorium {
  let asked = "factorium settings --resource \{resource}"
  let (code, out, err) = run("/bin/sh", [
    "-c",
    "command -v factorium >/dev/null || exit 127; \{asked}",
  ]) catch {
    Failed(why) => return Unknown(why)
  }
  if code == 127 {
    return Absent
  }
  let json = @json.parse(out) catch {
    error =>
      return Unknown(
        "`\{asked}` answered no JSON (\{code}): \{err.trim()} \{error}",
      )
  }
  match json {
    Object({ "error": Object({ "code": String("guarded"), .. }), .. }) => Absent
    Object({ "resources": Object(resources), .. }) if code == 0 =>
      match resources.get(resource) {
        None => Slots(None)
        Some(Object({ "slots": Number(slots, ..), .. })) =>
          Slots(Some(slots.to_int()))
        Some(_) => Unknown("factorium's resource `\{resource}` has no slots")
      }
    _ => Unknown("`\{asked}` answered no `resources` (\{code}): \{out.trim()}")
  }
}
