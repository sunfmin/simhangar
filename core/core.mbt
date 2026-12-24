///|
/// The binary's name, as its messages write it.
pub let binary : String = "simhangar"

///|
/// What `doctor` found, and the line that fixes it.
#derive(Eq, Debug)
pub(all) struct Finding {
  finding : String
  fix : String
}

///|
/// Why `simhangar` refused a command.
#derive(Eq, Debug)
pub(all) enum Refusal {
  /// The arguments do not parse.
  Usage
  /// A need names no feature.
  UnknownNeed
  /// No runtime or device type is the one asked for.
  NoSimulator
  /// `simctl` failed.
  SimulatorFailed
  /// A need's services did not come on.
  NeedsOff
  /// The pool holds no lease of the simulator.
  NotLeased
  /// The pool's file does not read.
  PoolUnreadable
  /// This Mac's own pasteboard does not answer.
  PasteboardDown
}

///|
/// How long, in seconds, a lease that needs `photos` waits for the photo
/// library's `com.apple.assetsd` to run once started.
pub let photos_within : Int32 = 120

///|
/// Every refusal, in the order the manual lists them.
pub fn Refusal::all() -> Array[Refusal] {
  [
    Usage,
    UnknownNeed,
    NoSimulator,
    SimulatorFailed,
    NeedsOff,
    NotLeased,
    PoolUnreadable,
    PasteboardDown,
  ]
}

///|
pub impl @help.Table for Refusal with fn code(self) {
  match self {
    Usage => "usage"
    UnknownNeed => "unknown_need"
    NoSimulator => "no_simulator"
    SimulatorFailed => "simulator_failed"
    NeedsOff => "needs_off"
    NotLeased => "not_leased"
    PoolUnreadable => "pool_unreadable"
    PasteboardDown => "pasteboard_down"
  }
}

///|
pub impl @help.Table for Refusal with fn help(self) {
  match self {
    Usage =>
      "The arguments do not parse: the message names what is wrong, and the command's `--help` says what it takes."
    UnknownNeed =>
      "A `--needs` names no feature: the message names it, and the fix every name a lease takes."
    NoSimulator =>
      "No installed iOS runtime, or no iPhone or iPad device type of it, is the one asked for: the fix names those `xcrun simctl` lists, or how to install a runtime."
    SimulatorFailed =>
      "`xcrun simctl` failed to create, boot, reset or shut down a simulator: the message holds what it said. A simulator that failed its boot or its reset was deleted, and the next lease makes one in its place."
    NeedsOff =>
      "A need's services were still disabled once the lease had turned them on, or the photo library took no import within \{photos_within} s of the start of its `com.apple.assetsd`: the message names them, or what `simctl addmedia` said. The simulator was released, reset, to the pool."
    NotLeased =>
      "The pool holds no lease of that udid: it was released already, or never leased, or its holder ended and the pool freed it."
    PoolUnreadable =>
      "The pool's file does not read, or its directory cannot be written: the message names the file. A newer simhangar's file reads in an older one, unless it is broken."
    PasteboardDown =>
      "This Mac's own pasteboard does not answer, so `simctl` can empty no simulator's: the fault is the Mac's, and no simulator is deleted for it. The release reset all else and kept the simulator, to be reset again before its next lease."
  }
}

///|
/// One reason a command was refused: its code, what happened, its fix.
#derive(Eq, Debug)
pub(all) struct Fault {
  code : Refusal
  message : String
  fix : String
}

///|
/// How a lease had its simulator.
#derive(Eq, Debug)
pub(all) enum Origin {
  /// Idle, reset at its release.
  WasIdle
  /// Idle, its holder dead: reset by the lease.
  WasReset
  /// Kept shut down, booted again.
  WasOff
  /// Created, and booted trimmed.
  Created
}

///|
/// Whether one feature a lease needs answers: the services of it still
/// disabled, none when it is on.
#derive(Eq, Debug)
pub(all) struct Need {
  feature : String
  off : FixedArray[String]
}

///|
/// What a command answers: the one JSON object it prints. Its lists are
/// `FixedArray`s: `moon prove` 0.1.20261207 cannot read an `Array` in an
/// enum's payload.
#derive(Eq, Debug)
pub(all) enum Answer {
  /// `lease`'s answer.
  Leased(
    udid~ : String,
    name~ : String,
    device_type~ : String,
    runtime~ : String,
    from~ : Origin,
    needs~ : FixedArray[Need],
    turned_on~ : FixedArray[String],
    untrimmed~ : FixedArray[String],
    pasteboard_left~ : Bool,
    ms~ : Int32,
  )
  /// `release`'s answer.
  Released(
    released~ : String,
    uninstalled~ : FixedArray[String],
    kept~ : FixedArray[String],
    turned_off~ : FixedArray[String],
    ms~ : Int32,
  )
  /// `status`'s answer: the pool.
  Status(Pool)
  /// `limit`'s answer: the limit, and with a count whether it changed and
  /// the line that puts it back.
  Limited(limit~ : Int32, changed~ : Bool?, undo~ : String?)
  /// `reap`'s answer.
  Reaped(shut_down~ : FixedArray[String], deleted~ : FixedArray[String])
  /// `doctor`'s answer: each finding with its fix.
  Doctor(findings~ : FixedArray[Finding])
  /// A refusal, naming every fault at once.
  Refused(error~ : String, faults~ : FixedArray[Fault])
}

///|
/// An exit code: 0 for an answer, 1 to 125 for a refusal, so it never reads
/// as a signal or a shell's own code. Its one constructor checks the bound.
#derive(Eq, Debug)
pub struct ExitCode {
  code : Int32
}

///|
/// The only way to make an exit code: `moon prove` refuses one past 125.
pub fn ExitCode::new(
  code : Int32,
) -> ExitCode where {
  proof_require: 0 <= code && code <= 125,
} {
  { code, }
}

///|
/// The code, for the process to exit with.
pub fn ExitCode::get(self : ExitCode) -> Int32 {
  self.code
}

///|
/// The exit code a command refused for this reason exits with.
pub fn Refusal::exit_code(
  self : Refusal,
) -> ExitCode where {
  proof_ensure: result => 0 <= result.code && result.code <= 125,
} {
  match self {
    Usage => ExitCode::new(2)
    UnknownNeed => ExitCode::new(3)
    NoSimulator => ExitCode::new(4)
    SimulatorFailed => ExitCode::new(5)
    NeedsOff => ExitCode::new(6)
    NotLeased => ExitCode::new(7)
    PoolUnreadable => ExitCode::new(8)
    PasteboardDown => ExitCode::new(9)
  }
}

///|
/// The answer when the arguments did not parse: `message` says why.
pub fn Answer::usage(message : String) -> Answer {
  Answer::refuse(
    Usage,
    message,
    "run `\{binary} --help`, then the command with what it takes",
  )
}

///|
/// The answer refusing for `code`: `message` says what happened, `fix` what
/// to do.
pub fn Answer::refuse(code : Refusal, message : String, fix : String) -> Answer {
  Refused(error=message, faults=[{ code, message, fix, }])
}

///|
/// The exit code: derived here, from the first fault's refusal.
pub fn Answer::exit_code(
  self : Answer,
) -> ExitCode where {
  proof_ensure: result => 0 <= result.code && result.code <= 125,
} {
  match self {
    Refused(faults~, ..) =>
      if faults.length() > 0 {
        faults[0].code.exit_code()
      } else {
        ExitCode::new(1)
      }
    _ => ExitCode::new(0)
  }
}
