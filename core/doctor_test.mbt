///|
/// The runtimes `simctl` lists, by version: each its identifier alone.
fn runtimes_of(versions : Array[String]) -> Array[@core.Runtime] {
  let listed : Array[Json] = versions.map(version => {
    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-\{version}",
  })
  @core.runtimes({ "runtimes": Json::array(listed) })
}

///|
/// What `diagnose` finds, each finding's text alone.
fn found(
  pool : Result[@core.Pool, String],
  simctl : Result[(Array[@core.Runtime], Array[@core.Listed]), String],
  declared : @core.Declared,
) -> Array[String] {
  @core.diagnose(pool, simctl, None, declared)
  .iter()
  .map(finding => finding.finding)
  .collect()
}

///|
test "a Mac whose newest runtime keeps services off, and factorium mirrors the limit, has no finding" {
  let empty = @core.Pool::empty()
  let limit = empty.limit.get()
  assert_eq(
    found(
      Ok(empty),
      Ok((runtimes_of(["18-5", "17-4"]), [])),
      Slots(Some(limit)),
    ),
    [],
  )
  assert_eq(found(Ok(empty), Ok((runtimes_of(["27-2"]), [])), Absent), [])
}

///|
test "a newest runtime before 18.5, or none, is found with how to install one" {
  let empty = @core.Pool::empty()
  assert_eq(found(Ok(empty), Ok((runtimes_of(["18-4", "17-0"]), [])), Absent), [
    "the newest iOS runtime, `com.apple.CoreSimulator.SimRuntime.iOS-18-4`, keeps no service off past a reboot (18.5 is the first that does)",
  ])
  assert_eq(found(Ok(empty), Ok((runtimes_of(["18"]), [])), Absent).length(), 1)
  let none = @core.diagnose(Ok(empty), Ok(([], [])), None, Absent)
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
    Absent,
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
test "an unreadable pool and a failing simctl are found with their fixes, the limit read as the default" {
  let findings = @core.diagnose(
    Err("pool.json: broken"),
    Err("xcrun simctl: no Xcode"),
    None,
    Slots(None),
  )
  assert_eq(findings.iter().map(finding => finding.finding).collect(), [
    "pool.json: broken", "xcrun simctl: no Xcode", "factorium declares no resource `simhangar`, which mirrors the pool's limit of 2",
  ])
  assert_eq(
    findings[1].fix,
    "install Xcode, and select it: `sudo xcode-select -s /Applications/Xcode.app`",
  )
  assert_eq(
    findings[2].fix,
    "factorium settings --resource simhangar --slots 2 --note 'the pool of simhangar'",
  )
}

///|
test "factorium's slots that differ from the limit, or an answer that did not read, are found" {
  let three = pool(3).pool
  let simctl = Ok((runtimes_of(["27-2"]), []))
  let differ = @core.diagnose(Ok(three), simctl, None, Slots(Some(1)))
  assert_eq(differ.iter().map(finding => finding.finding).collect(), [
    "factorium's resource `simhangar` has 1 slots, and the pool's limit is 3",
  ])
  assert_eq(
    differ[0].fix,
    "factorium settings --resource simhangar --slots 3, or `simhangar limit 1`",
  )
  assert_eq(found(Ok(three), simctl, Unknown("no JSON")), [
    "factorium's resources could not be read: no JSON",
  ])
  assert_eq(found(Ok(three), simctl, Slots(Some(3))), [])
}
