///|
/// What mends this Mac's pasteboard when it does not answer.
pub let pasteboard_fix : String = "log in to this Mac, at its screen or by Screen Sharing, as the user simhangar runs as: an account with no graphical login has no pasteboard; if that user is logged in, log out and in again. `simhangar doctor` says whether it answers"

///|
/// Finds problems with the pool and suggests a fix for each. `pool` and
/// `simctl` hold what was read or why it failed. `pasteboard` is None
/// when this Mac's pasteboard answers.
pub fn diagnose(
  pool : Result[Pool, String],
  simctl : Result[(Array[Runtime], Array[Listed]), String],
  pasteboard : String?,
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
  FixedArray::from_array(findings)
}
