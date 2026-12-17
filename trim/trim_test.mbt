///|
test "the trim turns off tide-xcode's 204 services, none of those kept on" {
  let off = @trim.trimmed()
  assert_eq(off.length(), 204)
  assert_true(off.contains("com.apple.chronod"))
  assert_true(off.contains("com.apple.apsd"))
  for kept in @trim.kept {
    assert_false(off.contains(kept.0), msg=kept.0)
  }
  let once = []
  for label in off {
    assert_false(once.contains(label), msg=label)
    once.push(label)
  }
}

///|
test "a lease's needs turn on each feature's trimmed services, once" {
  assert_eq(@trim.turned_on(["push"]), [
    "com.apple.apsd", "com.apple.usernotificationsd", "com.apple.bulletindistributord",
  ])
  let siri = @trim.turned_on(["siri"])
  assert_eq(siri[0:2].to_owned(), [
    "com.apple.assistantd", "com.apple.corespeechd",
  ])
  assert_true(siri.contains("com.apple.siriactionsd"))
  assert_eq(
    @trim.turned_on(["photos", "push", "photos"]).length(),
    @trim.turned_on(["photos"]).length() + 3,
  )
  assert_eq(@trim.turned_on(["location"]), [
    "com.apple.locationd", "com.apple.routined",
  ])
  assert_eq(@trim.turned_on([]), [])
}

///|
test "every name a service serves is a need, and an unknown one is named once" {
  let names = @trim.names()
  assert_true(names.contains("push"))
  assert_true(names.contains("contacts"))
  assert_true(names.contains("notifications"))
  for name in names {
    assert_true(@trim.needed(name).length() > 0, msg=name)
  }
  assert_eq(@trim.unknown(["push", "pushh", "pushh", "photos"]), ["pushh"])
}

///|
test "print-disabled is read in either form launchd writes" {
  let said =
    #|disabled services = {
    #|	"com.apple.apsd" => disabled
    #|	"com.apple.chronod" => enabled
    #|	"com.apple.old" => true
    #|	"com.apple.older" => false
    #|}
  assert_eq(@trim.disabled(said), ["com.apple.apsd", "com.apple.old"])
  assert_eq(@trim.disabled(""), [])
}

///|
test "what is to turn off is every trimmed service on, but the lease's own" {
  let all = @trim.trimmed()
  assert_eq(@trim.to_turn_off(all, []), [])
  let disabled = all.filter(label => {
    label != "com.apple.apsd" && label != "com.apple.chronod"
  })
  assert_eq(@trim.to_turn_off(disabled, ["com.apple.apsd"]), [
    "com.apple.chronod",
  ])
  assert_eq(
    @trim.still_off(["com.apple.apsd", "com.apple.chronod"], disabled),
    [],
  )
  assert_eq(@trim.still_off(["com.apple.apsd"], all), ["com.apple.apsd"])
}

///|
test "the disable store keeps every other entry, and is written the same twice" {
  let theirs =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<plist version="1.0">
    #|<dict>
    #|	<key>com.apple.runtime.own</key>
    #|	<false/>
    #|	<key>com.apple.apsd</key>
    #|	<false/>
    #|	<key>a&amp;b</key>
    #|	<true/>
    #|</dict>
    #|</plist>
  assert_eq(@trim.store_entries(theirs), [
    ("com.apple.runtime.own", false),
    ("com.apple.apsd", false),
    ("a&b", true),
  ])
  let written = @trim.trimmed_store(theirs)
  let entries = @trim.store_entries(written)
  assert_eq(entries.length(), 204 + 2)
  assert_true(entries.contains(("com.apple.runtime.own", false)))
  assert_true(entries.contains(("com.apple.apsd", true)))
  assert_true(entries.contains(("a&b", true)))
  assert_true(written.contains("<key>a&amp;b</key>"))
  assert_eq(@trim.trimmed_store(written), written)
  assert_eq(@trim.store_entries(@trim.trimmed_store("")).length(), 204)
}

///|
test "each name `--needs` takes is listed once" {
  let names = @trim.names()
  let once = []
  for name in names {
    if !once.contains(name) {
      once.push(name)
    }
  }
  assert_eq(names, once)
}
