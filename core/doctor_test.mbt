///|
/// The runtimes `simctl` lists, by version: each its identifier alone.
fn runtimes_of(versions : Array[String]) -> Array[@core.Runtime] {
  let listed : Array[Json] = versions.map(version => {
    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-\{version}",
  })
  @core.runtimes({ "runtimes": Json::array(listed) })
}

///|
/// Findings for the iOS runtimes installed on an otherwise healthy Mac.
fn found(versions : Array[String]) -> Array[String] {
  @core.diagnose(Ok(@core.Pool::empty()), Ok((runtimes_of(versions), [])), None)
  .iter()
  .map(finding => finding.finding)
  .collect()
}

///|
test "a Mac whose newest runtime keeps services off has no finding" {
  assert_eq(found(["18-5", "17-4"]), [])
  assert_eq(found(["27-2"]), [])
}

///|
test "a newest runtime before 18.5, or none, is found with how to install one" {
  assert_eq(found(["18-4", "17-0"]), [
    "the newest iOS runtime, `com.apple.CoreSimulator.SimRuntime.iOS-18-4`, keeps no service off past a reboot (18.5 is the first that does)",
  ])
  assert_eq(found(["18"]).length(), 1)
  let none = @core.diagnose(Ok(@core.Pool::empty()), Ok(([], [])), None)
  assert_eq(none.length(), 1)
  assert_eq(none[0].finding, "no iOS simulator runtime is installed")
  assert_eq(none[0].fix, "install one: `xcodebuild -downloadPlatform iOS`")
}

///|
test "a stray simulator and one the pool holds that simctl lost are each found by udid" {
  let pool = pool(2)
  create(pool, "A", iphone(), 10, 1)
  let stray : @core.Listed = {
    udid: "S",
    name: "simhangar iPhone 18 Pro",
    state: "Shutdown",
    available: true,
    runtime: iphone().runtime,
    device_type: iphone().device_type,
  }
  let findings = @core.diagnose(
    Ok(pool.pool),
    Ok((runtimes_of(["27-2"]), [stray, { ..stray, udid: "O", name: "mine", }])),
    None,
  )
  assert_eq(findings.iter().map(finding => finding.finding).collect(), [
    "`xcrun simctl` lists S, named by a pool of simhangar, and this pool does not hold it: another data directory's pool, or one this pool lost",
    "the pool holds A, which `xcrun simctl list` no longer lists",
  ])
  assert_eq(
    findings[0].fix,
    "if no pool leases it (`XDG_DATA_HOME=<its data directory> simhangar status`), delete it: `xcrun simctl delete S`",
  )
}

///|
test "an unreadable pool and a failing simctl are found with their fixes" {
  let findings = @core.diagnose(
    Err("pool.json: broken"),
    Err("xcrun simctl: no Xcode"),
    None,
  )
  assert_eq(findings.iter().map(finding => finding.finding).collect(), [
    "pool.json: broken", "xcrun simctl: no Xcode",
  ])
  assert_eq(
    findings[0].fix,
    "run `brew upgrade sunfmin/tap/simhangar`; if the newest does not read it either, delete the file while no lease runs",
  )
  assert_eq(
    findings[1].fix,
    "install Xcode, and select it: `sudo xcode-select -s /Applications/Xcode.app`",
  )
}
