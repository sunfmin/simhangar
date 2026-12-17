// What `xcrun simctl list -j` answers, read: the iOS runtimes and their
// iPhone and iPad device types, the simulators, and from them the kind a
// lease asks for and the simulators of the pool whose runtime is gone or
// replaced. The effect package runs `simctl` and passes its JSON in.

///|
/// What every iOS runtime's identifier starts with.
let ios_runtime : String = "com.apple.CoreSimulator.SimRuntime.iOS-"

///|
/// A device type an iOS runtime runs.
#derive(Eq, Debug)
pub(all) struct DeviceType {
  identifier : String
  name : String
  /// `iPhone` or `iPad`.
  family : String
}

///|
/// An iOS runtime installed: its identifier, its version, its root on this
/// Mac and the iPhone and iPad device types it runs, as it lists them. A
/// plain one (`iOS-27-2`) runs a release's devices; one of a single device
/// (`iOS-27-2-iPhone19-4`) beside it runs that device alone.
#derive(Eq, Debug)
pub(all) struct Runtime {
  identifier : String
  version : FixedArray[Int32]
  root : String
  types : FixedArray[DeviceType]
}

///|
/// A simulator `simctl` lists.
#derive(Eq, Debug)
pub(all) struct Listed {
  udid : String
  name : String
  state : String
  /// False when its runtime is gone.
  available : Bool
  runtime : String
  device_type : String
}

///|
/// The version of an iOS runtime, `iOS-27-2` read as `[27, 2]`, as is one
/// of a single device, `iOS-27-2-iPhone19-4`; none for any other runtime.
pub fn version_of(identifier : String) -> FixedArray[Int32]? {
  guard identifier.strip_prefix(ios_runtime) is Some(rest) else { return None }
  let version = []
  for part in rest.split("-") {
    guard part.length() > 0 && part.iter().all(c => c >= '0' && c <= '9') else {
      break
    }
    version.push(@string.parse_int(part)) catch {
      _ => return None
    }
  }
  if version.is_empty() {
    None
  } else {
    Some(FixedArray::from_array(version))
  }
}

///|
/// Whether `runtime` is plain, a release's, not one of a single device.
pub fn Runtime::plain(self : Runtime) -> Bool {
  self.identifier ==
  ios_runtime + self.version.iter().map(part => part.to_string()).join("-")
}

///|
/// The newest plain runtime of `runtimes`, as `runtimes` orders them.
pub fn newest(runtimes : Array[Runtime]) -> Runtime? {
  runtimes.iter().find_first(runtime => runtime.plain())
}

///|
/// The iOS runtimes of `simctl list -j runtimes available`, newest first,
/// a plain one before one of a single device of its version, each with its
/// iPhone and iPad device types.
pub fn runtimes(json : Json) -> Array[Runtime] {
  let runtimes = []
  guard json is Object({ "runtimes": Array(listed), .. }) else { return [] }
  for runtime in listed {
    guard runtime is Object(runtime) &&
      runtime.get("identifier") is Some(String(identifier)) &&
      version_of(identifier) is Some(version) else {
      continue
    }
    let types = []
    if runtime.get("supportedDeviceTypes") is Some(Array(supported)) {
      for kind in supported {
        if kind is Object(kind) &&
          kind.get("identifier") is Some(String(identifier)) &&
          kind.get("name") is Some(String(name)) &&
          kind.get("productFamily") is Some(String("iPhone" | "iPad" as family)) {
          types.push({ identifier, name, family, })
        }
      }
    }
    let root = if runtime.get("runtimeRoot") is Some(String(root)) {
      root
    } else {
      ""
    }
    runtimes.push({
      identifier,
      version,
      root,
      types: FixedArray::from_array(types),
    })
  }
  runtimes.sort_by((a, b) => {
    match compare(b.version, a.version) {
      0 => b.plain().compare(a.plain())
      order => order
    }
  })
  runtimes
}

///|
/// `a` against `b`, part by part.
fn compare(a : FixedArray[Int32], b : FixedArray[Int32]) -> Int32 {
  for i in 0..<@cmp.minimum(a.length(), b.length()) {
    if a[i] != b[i] {
      return a[i].compare(b[i])
    }
  }
  a.length().compare(b.length())
}

///|
/// The simulators of `simctl list -j devices`.
pub fn listed(json : Json) -> Array[Listed] {
  let listed = []
  guard json is Object({ "devices": Object(by_runtime), .. }) else { return [] }
  for runtime, devices in by_runtime {
    guard devices is Array(devices) else { continue }
    for device in devices {
      if device is Object(device) &&
        device.get("udid") is Some(String(udid)) &&
        device.get("name") is Some(String(name)) {
        listed.push({
          udid,
          name,
          state: if device.get("state") is Some(String(state)) {
            state
          } else {
            ""
          },
          available: !(device.get("isAvailable") is Some(False)),
          runtime,
          device_type: if device.get("deviceTypeIdentifier")
            is Some(String(kind)) {
            kind
          } else {
            ""
          },
        })
      }
    }
  }
  listed
}

///|
/// The kind a lease of `device` on `runtime` asks for, and its device
/// type's name: of the newest plain runtime when `runtime` is none, else the
/// one whose identifier it is, or the plain one whose version it is; `device` a family (`iPhone`, `iPad`),
/// whose first device type the runtime lists is taken, a device type's
/// name, or its identifier. Else why none is.
pub fn kind_of(
  runtimes : Array[Runtime],
  device : String,
  runtime : String?,
) -> Result[(Kind, String), String] {
  let chosen = match runtime {
    None => newest(runtimes)
    Some(asked) =>
      runtimes
      .iter()
      .find_first(runtime => {
        runtime.identifier == asked ||
        (
          runtime.plain() &&
          runtime.version.iter().map(part => part.to_string()).join(".") ==
          asked
        )
      })
  }
  guard chosen is Some(chosen) else {
    let installed = runtimes.map(runtime => "`\{runtime.identifier}`")
    return Err(
      match runtime {
        None => "no iOS simulator runtime is installed"
        Some(asked) =>
          "no installed iOS runtime is `\{asked}`; installed: \{installed.join(", ")}"
      },
    )
  }
  let found = match
    chosen.types
    .iter()
    .find_first(kind => kind.identifier == device || kind.name == device) {
    Some(kind) => Some(kind)
    None => chosen.types.iter().find_first(kind => kind.family == device)
  }
  if found is Some(kind) {
    return Ok(
      ({ runtime: chosen.identifier, device_type: kind.identifier, }, kind.name),
    )
  }
  let names = chosen.types.iter().map(kind => "`\{kind.name}`").join(", ")
  Err(
    "`\{chosen.identifier}` runs no iPhone or iPad device type `\{device}`: `iPhone`, `iPad` or one of \{names}",
  )
}

///|
/// Of the pool's simulators, those `simctl` no longer lists, and those it
/// lists unavailable: their runtime is gone, or replaced by an Xcode that
/// no longer runs it. One of an older runtime still installed beside a
/// newer one stays: a lease may name it with `--runtime`.
pub fn gone(
  pool : Pool,
  listed : Array[Listed],
) -> (Array[String], Array[String]) {
  let vanished = []
  let replaced = []
  for device in pool.devices {
    match listed.iter().find_first(simulator => simulator.udid == device.udid) {
      None => vanished.push(device.udid)
      Some(simulator) => if !simulator.available { replaced.push(device.udid) }
    }
  }
  (vanished, replaced)
}

///|
/// The simulators of `listed` a pool named that this pool does not hold:
/// another pool's (another data directory's), or this one's, lost with its
/// file or by a lease killed between creating one and recording it. No
/// pool takes them: `doctor` names them.
pub fn strays(pool : Pool, listed : Array[Listed]) -> Array[String] {
  listed
  .iter()
  .filter(simulator => {
    simulator.name.has_prefix(named) &&
    !pool.devices.iter().any(device => device.udid == simulator.udid)
  })
  .map(simulator => simulator.udid)
  .collect()
}
