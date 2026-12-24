// What `doctor` finds, pure: the effect package reads the pool's file,
// `simctl`'s runtimes and simulators and factorium's resource, and passes
// what it read in; this decides each finding and its fix.

///|
/// The factorium resource that mirrors the pool's limit.
pub let resource : String = "simhangar"

///|
/// What mends this Mac's pasteboard when it does not answer.
pub let pasteboard_fix : String = "log in to this Mac, at its screen or by Screen Sharing, as the user simhangar runs as: an account with no graphical login has no pasteboard; if that user is logged in, log out and in again. `simhangar doctor` says whether it answers"

///|
/// What factorium says of the resource that mirrors the pool, as read.
#derive(Eq, Debug)
pub(all) enum Declared {
  /// No factorium on `PATH`, or one that refuses its settings to this
  /// process, a factorium worker's: the check is the owner's, as is its fix.
  Absent
  /// Its answer did not read: why.
  Unknown(String)
  /// The resource's slots; none when it declares no such resource.
  Slots(Int32?)
}

///|
/// What is wrong on this Mac for the pool, each with its fix: `pool` the
/// pool as read, or why its file does not read; `simctl` its runtimes and
/// simulators, or why `xcrun simctl` failed; `pasteboard` why this Mac's
/// pasteboard does not answer, none when it does; `declared` factorium's
/// resource.
pub fn diagnose(
  pool : Result[Pool, String],
  simctl : Result[(Array[Runtime], Array[Listed]), String],
  pasteboard : String?,
  declared : Declared,
) -> FixedArray[Finding] {
  let findings : Array[Finding] = []
  let pool = match pool {
    Ok(pool) => pool
    Err(why) => {
      findings.push({
        finding: why,
        fix: "run `brew upgrade sunfmin/tap/simhangar`; if the newest does not read it either, delete the file while no lease runs",
      })
      Pool::empty()
    }
  }
  match simctl {
    Ok((runtimes, listed)) => {
      match newest(runtimes) {
        None =>
          findings.push({
            finding: "no iOS simulator runtime is installed",
            fix: "install one: `xcodebuild -downloadPlatform iOS`",
          })
        Some(newest) =>
          if compare(newest.version, [18, 5]) < 0 {
            findings.push({
              finding: "the newest iOS runtime, `\{newest.identifier}`, keeps no service off past a reboot (18.5 is the first that does)",
              fix: "install a newer one: `xcodebuild -downloadPlatform iOS`",
            })
          }
      }
      for udid in strays(pool, listed) {
        findings.push({
          finding: "`xcrun simctl` lists \{udid}, named by a pool of simhangar, and this pool does not hold it: another data directory's pool, or one this pool lost",
          fix: "if no pool leases it (`XDG_DATA_HOME=<its data directory> simhangar status`), delete it: `xcrun simctl delete \{udid}`",
        })
      }
      for udid in gone(pool, listed).0 {
        findings.push({
          finding: "the pool holds \{udid}, which `xcrun simctl list` no longer lists",
          fix: "nothing to do: the next lease drops it from the pool",
        })
      }
    }
    Err(why) =>
      findings.push({
        finding: why,
        fix: "install Xcode, and select it: `sudo xcode-select -s /Applications/Xcode.app`",
      })
  }
  if pasteboard is Some(why) {
    findings.push({ finding: why, fix: pasteboard_fix, })
  }
  let limit = pool.limit.get()
  match declared {
    Absent => ()
    Unknown(why) =>
      findings.push({
        finding: "factorium's resources could not be read: \{why}",
        fix: "run `factorium settings --resource \{resource}` and see that it answers",
      })
    Slots(None) =>
      findings.push({
        finding: "factorium declares no resource `\{resource}`, which mirrors the pool's limit of \{limit}",
        fix: "factorium settings --resource \{resource} --slots \{limit} --note 'the pool of simhangar'",
      })
    Slots(Some(slots)) =>
      if slots != limit {
        findings.push({
          finding: "factorium's resource `\{resource}` has \{slots} slots, and the pool's limit is \{limit}",
          fix: "factorium settings --resource \{resource} --slots \{limit}, or `simhangar limit \{slots}`",
        })
      }
  }
  FixedArray::from_array(findings)
}
