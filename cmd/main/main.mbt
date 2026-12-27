///|
/// Who runs a command: the agent.
let by_the_agent : String = "Run by the agent"

///|
/// Who runs a command: simhangar itself.
let by_simhangar : String = "Run by simhangar itself"

///|
/// The binary's commands, each answering its help.
enum Command {
  Lease
  Release
  Status
  Limit
  Doctor
  Reap
  Help
}

///|
/// The topic that lists every need and the services it turns on.
fn needs_topic() -> @help.Topic {
  let lines = StringBuilder()
  lines.write_string(
    (
      #|The features a lease names with `--needs`, each with the services it turns on: simslim's features and categories, by their names, and the few names simhangar adds.
      #|
      #|A trimmed simulator runs without 204 launchd services, so a feature they serve does not answer until its lease turns them on. `lease --needs push --needs photos` turns on both features' services in the booted simulator, live, with no reboot, and checks each is no longer disabled, as simslim's `doctor` checks a feature, and for `photos` that its library takes an import; its release turns them off again. A need's services that the trim leaves on are on already and not listed.
      #|
      #|## Needs
      #|
      #|
    ),
  )
  for name in @trim.names() {
    let labels = @trim.turned_on([name])
    lines.write_string(
      "- `\{name}`: \{labels.map(label => "`\{label}`").join(", ")}\n",
    )
  }
  lines.write_string(
    (
      #|
      #|## What stays on
      #|
      #|These are never turned off, though a trim could reach them:
      #|
      #|
    ),
  )
  for kept in @trim.kept {
    lines.write_string("- `\{kept.0}`: \{kept.1}.\n")
  }
  @help.Topic::new("needs", lines.to_string())
}

///|
impl @help.Command for Command with fn help(self) {
  match self {
    Lease =>
      @help.CommandHelp::new(
        "lease",
        group=by_the_agent,
        text=(
          #|Leases a booted, trimmed simulator of the pool to the process that runs it, with the services it needs turned on.
          #|
          #|Run it before a test or a capture that needs a simulator, and `release` its `udid` when done, in the same script's `trap … EXIT`. It reads and writes the pool's file, `$XDG_DATA_HOME/simhangar/pool.json` (`~/.local/share/simhangar/pool.json` when unset), under its lock, and runs `xcrun simctl` on this Mac.
          #|
          #|It takes an idle simulator of the kind asked; else one of that kind kept shut down, which it boots; else it creates one, named `simhangar <device type>`, and boots it trimmed: the disable store of its launchd written while it is shut down, so its first boot already runs without the 204 services ([needs](help:needs) lists each, and those kept on), each checked once it has booted. One whose holder died is reset first, as a release resets it. When the pool holds as many leases as its limit (`simhangar limit`), or other leases wait ahead of it, it waits in the queue, first come first served, saying so once on stderr as `{"waiting": "…"}`; a holder that dies frees its lease for the next. To boot a simulator, it first shuts down the oldest idle ones of other kinds until those booted are fewer than the limit.
          #|
          $|Then it turns on, live, the services of each `--needs` ([needs](help:needs)), and checks each is no longer disabled. For `photos` it also starts the photo library's `com.apple.assetsd` and answers once the library takes an import, at most \{@core.photos_within} s from that start, so the first `xcrun simctl addmedia` imports: it asks `addmedia` for a file that is not there, which adds nothing, until the answer is that the file is missing, not that the library is opening; the library migrates meanwhile (a photos lease takes 7 to 17 s). On some simulators that answer ends `simctl` itself, whose crash report macOS keeps. The simulator is leased to `--holder`, its parent process when not given: the shell of the script that ran it. When the holder ends without a release, the next command of the pool frees the lease, and the simulator is reset before its next lease.
          #|
          #|Answers `{"udid": "…", "name": "simhangar iPhone 18 Pro", "device_type": "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro", "runtime": "com.apple.CoreSimulator.SimRuntime.iOS-27-3", "from": "idle", "needs": [{"feature": "push", "on": true, "off": []}], "turned_on": ["com.apple.apsd", …], "untrimmed": [], "pasteboard_left": false, "ms": 812}`. `from` is how it was had: `idle`, `reset` (idle, its holder died or its pasteboard could not be emptied), `off` (booted again) or `new` (created). `untrimmed` names the trimmed services still running, which cost memory alone. `pasteboard_left` is true when the simulator's pasteboard still holds what its last holder left: this Mac's own does not answer, without which `simctl` can neither empty nor fill one (`simhangar doctor` names the fix). `ms` is the time the lease took, its wait in the queue among it.
          #|
          #|A leased simulator may have a hardware keyboard attached or not: simhangar neither sets nor resets it, so it is as an earlier lease left it, through a release too. An app linked with today's SDK gives an iPad's windows a focus system only with one, so a list's selected row draws grey without. A test that depends on it sets it itself and puts it back before its release: a program built for the simulator and run by `xcrun simctl spawn <udid>` reads it with `GSEventIsHardwareKeyboardAttached()` and sets it with `GSEventSetHardwareKeyboardAttached(bool, unsigned char)`, the second argument 0, both private, of the simulator's `GraphicsServices.framework`.
          #|
          #|It may refuse `unknown_need`, `no_simulator`, `simulator_failed`, `needs_off` or `pool_unreadable`; a simulator that fails its boot or its reset is deleted, and the next lease makes one in its place.
        ),
        args=[
          @help.Arg::option(
            "device",
            help="The device type: `iPhone` or `iPad` for the first of that family the runtime lists, a device type's name (`iPhone 17`) or its identifier.",
            value_name="TYPE",
            default="iPhone",
            field=Text,
          ),
          @help.Arg::option(
            "runtime",
            help="The iOS runtime: its identifier, a single device's own (`…iOS-27-2-iPhone19-4`) among them, or its version (`27.2`) for the plain one; the newest plain one installed when not given.",
            value_name="RUNTIME",
            field=Optional(Text),
          ),
          @help.Arg::option(
            "needs",
            help="A feature whose services the lease turns on ([needs](help:needs)), once each; `--needs push --needs photos`, or `--needs push,photos`.",
            value_name="FEATURE",
            repeatable=true,
            field=List(Text),
          ),
          @help.Arg::option(
            "holder",
            help="The process whose end frees the lease. Defaults to the parent process. In a pipeline, pass the PID of the script that uses the simulator (`--holder \"$$\"`).",
            value_name="PID",
            field=Optional(Whole),
          ),
          @help.Arg::option(
            "boot-within",
            help="How long a boot may take, in seconds, before the simulator is deleted as failed.",
            value_name="SECONDS",
            default="300",
            field=Whole,
          ),
        ],
      )
    Release =>
      @help.CommandHelp::new(
        "release",
        group=by_the_agent,
        text=(
          #|Releases a leased simulator: resets it and keeps it booted, idle, for the next lease.
          #|
          #|Run it with the `udid` `lease` answered, once, when the work in the simulator is done. It reads and writes the pool's file under its lock and runs `xcrun simctl` on this Mac. The reset: each app installed during the lease is uninstalled, but those `--keep-app` names, which the next lease finds installed; the home screen (SpringBoard) is started again, which takes away any system prompt left standing, such as an app's ask for the contacts, and is most of the time a release takes; every privacy grant is revoked, the keychain emptied, the pasteboard emptied, the appearance light, the text size `large`, no increased contrast, no status bar override, no simulated location, `testmanagerd` started again; and the services its lease turned on are turned off again, as is any other trimmed service found running. Last, the simulator's own log is emptied, on disk and to `log show`, so a text the lease typed (XCTest logs each) or an app logged never reaches the next: read what you want of it before the release. The simulator's services log on, in a new store. After a lease that turned on the photo library's services (`--needs photos`), which alone write it, the library is a fresh simulator's again: the photos and albums added during the lease gone, the runtime's sample photos kept. The reset of a simulator whose holder died does all of this, the library always.
          #|
          #|The simulator then stays booted and idle for `--idle` seconds, after which it is shut down and kept: a process it starts, `simhangar reap`, does it, as does any command of the pool run later. It is never deleted, but when its runtime is gone or replaced by a newer one of the same major version.
          #|
          #|Answers `{"released": "<udid>", "uninstalled": ["com.example.app"], "kept": [], "turned_off": ["com.apple.apsd"], "ms": 1830}`. It may refuse `not_leased` (the pool holds no lease of that udid), `simulator_failed` (it could not be reset, so it was deleted), `pasteboard_down` (this Mac's own pasteboard does not answer: all else was reset, and the simulator is kept, to be reset again before its next lease) or `pool_unreadable`.
        ),
        args=[
          @help.Arg::positional(
            "udid",
            help="The simulator's udid, as `lease` answered it.",
            field=Text,
          ),
          @help.Arg::option(
            "keep-app",
            help="The bundle id of an app installed during the lease to keep installed for the next one.",
            value_name="BUNDLE_ID",
            repeatable=true,
            field=List(Text),
          ),
          @help.Arg::option(
            "idle",
            help="How long it stays booted and idle before it is shut down, in seconds.",
            value_name="SECONDS",
            default="600",
            field=Whole,
          ),
        ],
      )
    Status =>
      @help.CommandHelp::new(
        "status",
        group=by_the_agent,
        text=(
          #|Answers the pool as its file holds it: its limit, each simulator, and the leases waiting.
          #|
          #|It reads the pool's file and changes nothing. Answers `{"limit": 2, "devices": [{"udid": "…", "name": "simhangar iPhone 18 Pro", "runtime": "…", "device_type": "…", "state": "leased", "holder": 4242, "since": null, "idle_for": 600, "dirty": false, "on": []}], "queue": [{"pid": 4300, "since": 1797500000}]}`. A `state` is `booting`, `leased`, `idle` or `off`, or a word a newer simhangar wrote, whose simulator this one leaves alone. `holder` is the process it is leased to; `since`, in seconds since the epoch, when it became idle or was shut down; `dirty`, that it is reset before its next lease, its holder having died or its pasteboard been left unemptied; `on`, the services its lease turned on.
        ),
      )
    Limit =>
      @help.CommandHelp::new(
        "limit",
        group=by_the_agent,
        text=(
          #|Answers how many leases the pool holds at once, or sets it.
          #|
          #|All workers in a `ringmaster` crew that use this pool share one limit. The pool keeps it in its file, `{const:limit_default}` until set, from 1 to `{const:limit_most}`. A lease past it waits in the queue.
          #|
          #|With no `count` it reads and answers `{"limit": 2}`. With one it writes under the pool's lock and answers `{"limit": 3, "changed": true, "undo": ["simhangar limit 2"]}`. Setting the current limit answers `"changed": false` and no `undo`. Lowering the limit leaves existing leases in place until their holders release them.
        ),
        args=[
          @help.Arg::positional(
            "count",
            help="The new limit, from 1 to the most it allows.",
            required=false,
            field=Optional(Whole),
          ),
          @help.Arg::flag(
            "dry-run",
            help="Writes nothing: answers what setting it would.",
            field=Switch,
          ),
        ],
      )
    Doctor =>
      @help.CommandHelp::new(
        "doctor",
        group=by_the_agent,
        text=(
          #|Says whether this Mac can run the pool: reads everything, changes nothing.
          #|
          #|It checks that `xcrun simctl` runs and lists an iOS runtime new enough for a trim to outlast a reboot (18.5 or later). It reads the pool's file and compares its simulators with those `simctl` lists. It also checks that this Mac's pasteboard answers `pbpaste` without keeping its contents. Answers `{"findings": [{"finding": "…", "fix": "…"}]}`, empty when there is nothing to fix.
        ),
      )
    Reap =>
      @help.CommandHelp::new(
        "reap",
        group=by_simhangar,
        text=(
          #|Shuts down the simulators idle past their time, after waiting `--after` seconds.
          #|
          #|`release` starts it, detached, so a simulator idle for its `--idle` time is shut down with no command run after. It settles the pool as every command does: frees the leases of holders that ended and drops waiters that ended, shuts down what is idle past its time and deletes a free simulator whose runtime is gone or replaced. A pool with no file holds nothing and is left without one. Answers `{"shut_down": ["<udid>"], "deleted": []}`.
        ),
        args=[
          @help.Arg::option(
            "after",
            help="How long to wait first, in seconds.",
            value_name="SECONDS",
            default="0",
            field=Whole,
          ),
        ],
      )
    Help =>
      @help.CommandHelp::new(
        "help",
        group=by_the_agent,
        text="Shows one topic of this manual, or all of it.",
        args=[
          @help.Arg::positional(
            "topic",
            help="The topic, or `all` for the whole manual; none answers the index.",
            required=false,
          ),
        ],
        request=false,
      )
  }
}

///|
/// The binary's manual, assembled from the help written on each type.
fn manual() -> @help.Help[Command] {
  @help.Help::new(
    @core.binary,
    text=(
      #|`simhangar` keeps the iOS and iPadOS simulators agents test and draw in, on this Mac: each trimmed of the 204 system services nothing needs, a service turned on only for the lease that names it, and a pool that leases them out, one lease a simulator, as many at once as its limit.
      #|
      #|It needs Xcode and an iOS runtime (`xcodebuild -downloadPlatform iOS`), nothing else. Run `simhangar doctor` first on a new host, and `simhangar <command> --help` before a command's first run.
      #|
      #|In a `ringmaster` crew, run as the same user and keep the same `XDG_DATA_HOME` (or leave it unset) to share one pool. Each worker that needs a simulator runs `simhangar lease` and releases only the `udid` it gets. When the pool reaches `simhangar limit`, simhangar queues leases in order. `simhangar status` shows who is waiting.
      #|
      #|Keep the lease for the life of the script, even when `lease` runs in a pipeline.
      #|
      #|```sh
      #|udid=$(simhangar lease --json --holder "$$" --needs push | sed -n 's/.*"udid":"\([^"]*\)".*/\1/p')
      #|[ -n "$udid" ] || exit 1
      #|trap 'simhangar release "$udid" >/dev/null' EXIT
      #|xcrun simctl install "$udid" MyApp.app
      #|```
      #|
      #|Every command answers one JSON object on stdout, with `--json` or without: none answers in words yet, so a script that parses an answer passes `--json`. A refusal is `{"error": "…", "faults": [{"code": "…", "message": "…", "fix": "…"}]}`, its exit code the first fault's; each code is one of:
      #|
      #|{table:refusal}
    ),
    commands=[Lease, Release, Status, Limit, Doctor, Reap, Help],
  )
  .table("refusal", @core.Refusal::all())
  .constant("limit_default", @core.default_limit)
  .constant("limit_most", @core.most)
  .topic(needs_topic())
}

///|
/// Prints `answer` and exits with its code.
fn finish(answer : @core.Answer) -> Unit {
  @output.answer(ToJson::to_json(answer))
  exit(answer)
}

///|
/// Exits with `answer`'s code, once it is printed.
fn exit(answer : @core.Answer) -> Unit {
  let code = answer.exit_code().get()
  if code != 0 {
    @env.exit(code)
  }
}

///|
/// Answers `help`: the index with no topic, else the topic, `all` the whole
/// manual.
fn help(manual : @help.Help[Command], args : @argparse.Matches) -> Unit {
  let topic = value(args, "topic")
  let answer = try {
    if topic == "" {
      manual.index()
    } else {
      manual.topic_help(topic)
    }
  } catch {
    Faults(faults) => return finish(@core.Answer::usage(faults.join("; ")))
  }
  @output.markdown(answer)
}

///|
/// Entry point: parse argv into a `Request`, carry it to `handle`, print its
/// `Answer` with the exit code it derives.
async fn main {
  let argv = @env.args()[1:].to_owned()
  if argv == ["--version"] {
    @output.markdown("\{@core.binary} \{version}")
    return
  }
  let manual = manual()
  match manual.parse(argv, env=@env.get_env_vars()) {
    Answer(text) => @output.markdown(text)
    Refused(why) => finish(@core.Answer::usage(why))
    Run(Help, args) => help(manual, args)
    // Every other command: its `Request`, read as its help declares it.
    Run(command, args) => {
      guard request(manual, command, args) is Some(request) else { return }
      finish(@service.handle(request))
    }
  }
}

///|
/// `command`'s `Request`, read from `args` as its help declares each
/// field; `None` once the refusal of what it lacks is printed.
fn request(
  manual : @help.Help[Command],
  command : Command,
  args : @argparse.Matches,
) -> @core.Request? {
  let refused = match manual.request(command, args) {
    Ok(json) =>
      try {
        return Some(@json.from_json(json))
      } catch {
        error => error.to_string()
      }
    Err(why) => why
  }
  finish(@core.Answer::usage(refused))
  None
}

///|
/// The one value an argument was given; empty when it was given none.
fn value(args : @argparse.Matches, name : String) -> String {
  match args.values.get(name) {
    Some([value, ..]) => value
    _ => ""
  }
}
