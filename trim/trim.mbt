// What a trimmed simulator runs without, and what a lease turns on: pure,
// from the table in services.mbt and simslim's features. The effect package
// reads launchd's answers and the disable store, and passes them in.

///|
/// What every label of the table begins with.
let prefix : String = "com.apple."

///|
/// simslim's features, each the services it needs, as simslim's `doctor`
/// checks them, after `com.apple.`. `push` also needs the notification
/// services simslim keeps on and this pool turns off.
let features : FixedArray[(String, FixedArray[String])] = [
  ("push", ["apsd", "usernotificationsd", "bulletindistributord"]),
  (
    "storekit",
    [
      "storekitd", "itunesstored", "amsaccountsd", "amsengagementd", "amsondevicestoraged",
      "passd", "financed",
    ],
  ),
  ("app-store", ["appstored", "itunesstored"]),
  ("universal-links", ["swcd"]),
  ("spotlight", ["searchd", "searchtoold"]),
  ("files-recents", ["searchd"]),
  ("siri", ["assistantd", "corespeechd"]),
  ("icloud", ["cloudd"]),
  ("keychain-sync", ["akd"]),
  ("contacts", ["contactsd"]),
  ("calendar", ["calaccessd"]),
  ("reminders", ["remindd"]),
  ("mail", ["email.maild"]),
  ("photos", ["assetsd", "photoanalysisd"]),
  ("health", ["healthd"]),
  ("homekit", ["homed"]),
  ("imessage", ["identityservicesd"]),
  ("widgets", ["chronod", "liveactivitiesd", "navd"]),
  ("wallet", ["passd"]),
  ("maps", ["Maps.mapssyncd"]),
  ("weather", ["weatherd"]),
  ("news", ["newsd"]),
  ("game-center", ["gamed"]),
  ("find-my", ["findmy.findmylocated"]),
  ("mdm", ["remotemanagementd", "RemoteManagementAgent"]),
  ("app-clips", ["ClipServices.clipserviced"]),
  ("screen-time", ["ScreenTimeAgent"]),
]

///|
/// The services that stay on, though the trim could reach them, and why:
/// tide-xcode found each needed by a boot, a keyboard, the log or a map.
pub let kept : FixedArray[(String, String)] = [
  ("com.apple.nanoregistryd", "without it the boot stops in Data Migration"),
  (
    "com.apple.InputUI", "without it SpringBoard restarts the keyboard 40 times a second",
  ),
  (
    "com.apple.diagnosticd", "without it each log line retries a lookup, 11000 in 30 s",
  ),
  ("com.apple.sleepd", "without it SpringBoard retries it without end"),
  ("com.apple.geod", "without it an app's map picture fails"),
  ("com.apple.MapKit.SnapshotService", "without it an app's map picture fails"),
]

///|
/// Every service the pool turns off, as launchd names it.
pub fn trimmed() -> Array[String] {
  let labels = []
  for service in services {
    labels.push(prefix + service.0)
  }
  labels
}

///|
/// Every name `--needs` takes: each feature's, then each other name a
/// service of the table serves, each once.
pub fn names() -> Array[String] {
  let names = []
  for feature in features {
    names.push(feature.0)
  }
  for service in services {
    if !names.contains(service.1) {
      names.push(service.1)
    }
  }
  names
}

///|
/// The services `name` needs, as launchd names them: a feature's own
/// services, and every service of the table that serves `name`. Empty for a
/// name `names` does not hold.
pub fn needed(name : String) -> Array[String] {
  let labels = []
  for feature in features {
    if feature.0 == name {
      for service in feature.1 {
        labels.push(prefix + service)
      }
    }
  }
  for service in services {
    let label = prefix + service.0
    if service.1 == name && !labels.contains(label) {
      labels.push(label)
    }
  }
  labels
}

///|
/// Of `asked`, the names `names` does not hold, each once.
pub fn unknown(asked : Array[String]) -> Array[String] {
  let known = names()
  let unknown = []
  for name in asked {
    if !known.contains(name) && !unknown.contains(name) {
      unknown.push(name)
    }
  }
  unknown
}

///|
/// The services the features `asked` need that the trim turns off: what a
/// lease turns on, each once, in the order asked.
pub fn turned_on(asked : Array[String]) -> Array[String] {
  let off = trimmed()
  let on = []
  for name in asked {
    for label in needed(name) {
      if off.contains(label) && !on.contains(label) {
        on.push(label)
      }
    }
  }
  on
}

///|
/// The labels `launchctl print-disabled system` says are disabled: its lines
/// `"<label>" => disabled`, or `=> true` from an older launchd.
pub fn disabled(said : String) -> Array[String] {
  let labels = []
  for line in said.split("\n") {
    let parts = line.split("\"").to_array()
    guard parts.length() >= 3 else { continue }
    let value = parts[2].trim()
    guard value.has_prefix("=>") else { continue }
    let value = value[2:].trim()
    if value.has_prefix("disabled") || value.has_prefix("true") {
      labels.push(parts[1].to_owned())
    }
  }
  labels
}

///|
/// The services to turn off now, in a booted simulator whose disabled
/// services are `disabled`: each trimmed one not disabled, but those of
/// `on`, which its lease turned on.
pub fn to_turn_off(
  disabled : Array[String],
  on : Array[String],
) -> Array[String] {
  let off = []
  for label in trimmed() {
    if !disabled.contains(label) && !on.contains(label) {
      off.push(label)
    }
  }
  off
}

///|
/// Of `labels`, those `disabled` holds: services a lease asked on that are
/// still off.
pub fn still_off(
  labels : Array[String],
  disabled : Array[String],
) -> Array[String] {
  labels.filter(label => disabled.contains(label))
}

///|
/// The entries of the disable store launchd_sim keeps for a simulator, the
/// flat property list it writes, `<key>label</key><true/>` or `<false/>`:
/// each label and whether it is disabled. Anything else is passed over.
pub fn store_entries(plist : String) -> Array[(String, Bool)] {
  let entries : Array[(String, Bool)] = []
  let mut label : String? = None
  let mut rest = plist
  while rest.find("<") is Some(at) {
    rest = rest[at:].to_owned()
    if rest.has_prefix("<key>") {
      let after = rest[5:].to_owned()
      guard after.find("</key>") is Some(end) else { break }
      label = Some(unescape(after[:end].to_owned()))
      rest = after[end + 6:].to_owned()
    } else {
      let value = if rest.has_prefix("<true/>") {
        Some(true)
      } else if rest.has_prefix("<false/>") {
        Some(false)
      } else {
        None
      }
      if value is Some(value) && label is Some(name) {
        entries.push((name, value))
        label = None
      }
      rest = rest[1:].to_owned()
    }
  }
  entries
}

///|
/// The disable store `plist` (empty when there is none) with every trimmed
/// service disabled and every other entry as it was, written as launchd_sim
/// writes it, sorted, so writing it again changes nothing.
pub fn trimmed_store(plist : String) -> String {
  let entries = Map([])
  for entry in store_entries(plist) {
    entries[entry.0] = entry.1
  }
  for label in trimmed() {
    entries[label] = true
  }
  let labels = entries.keys().to_array()
  labels.sort()
  let lines = StringBuilder()
  lines.write_string(
    (
      #|<?xml version="1.0" encoding="UTF-8"?>
      #|<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
      #|<plist version="1.0">
      #|<dict>
      #|
    ),
  )
  for label in labels {
    let value = if entries.get(label) is Some(true) { "true" } else { "false" }
    lines.write_string("\t<key>\{escape(label)}</key>\n\t<\{value}/>\n")
  }
  lines.write_string("</dict>\n</plist>\n")
  lines.to_string()
}

///|
/// `text` as XML writes it in an element.
fn escape(text : String) -> String {
  text
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
}

///|
/// `text` as XML wrote it, read back.
fn unescape(text : String) -> String {
  text
  .replace_all(old="&lt;", new="<")
  .replace_all(old="&gt;", new=">")
  .replace_all(old="&amp;", new="&")
}
