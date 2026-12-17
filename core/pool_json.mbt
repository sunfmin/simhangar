// The pool's file, which every version of simhangar reads: a state it does
// not know is kept as the newer one's word, a field it does not know is
// dropped, and a field it lacks has a default. So the file only grows: a
// new state is a new word, a new field has a default, and none is removed
// or given another meaning.

///|
pub impl ToJson for State with fn to_json(self) {
  Json::string(
    match self {
      Booting => "booting"
      Leased => "leased"
      Idle => "idle"
      Off => "off"
      Newer(word) => word
    },
  )
}

///|
/// A state read back: a word this simhangar does not know is a newer one's.
pub fn State::read(word : String) -> State {
  match word {
    "booting" => Booting
    "leased" => Leased
    "idle" => Idle
    "off" => Off
    word => Newer(word)
  }
}

///|
pub impl ToJson for Device with fn to_json(self) {
  {
    "udid": ToJson::to_json(self.udid),
    "name": ToJson::to_json(self.name),
    "runtime": ToJson::to_json(self.runtime),
    "device_type": ToJson::to_json(self.device_type),
    "state": ToJson::to_json(self.state),
    "holder": nullable(self.holder),
    "since": match self.since {
      Some(since) => ToJson::to_json(since.to_double())
      None => Json::null()
    },
    "idle_for": ToJson::to_json(self.idle_for),
    "dirty": ToJson::to_json(self.dirty),
    "on": ToJson::to_json(self.on),
  }
}

///|
pub impl @json.FromJson for Device with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("udid") is Some(String(udid)) &&
    object.get("runtime") is Some(String(runtime)) &&
    object.get("device_type") is Some(String(device_type)) &&
    object.get("state") is Some(String(state)) else {
    raise path.error(
      "a simulator of the pool is `{\"udid\", \"runtime\", \"device_type\", \"state\", …}`",
    )
  }
  let on = []
  if object.get("on") is Some(Array(labels)) {
    for label in labels {
      if label is String(label) {
        on.push(label)
      }
    }
  }
  {
    udid,
    name: if object.get("name") is Some(String(name)) {
      name
    } else {
      ""
    },
    runtime,
    device_type,
    state: State::read(state),
    holder: whole(object.get("holder")),
    since: whole(object.get("since")).map(Int32::to_int64),
    idle_for: whole(object.get("idle_for")).unwrap_or(idle_seconds),
    dirty: object.get("dirty") is Some(True),
    on: FixedArray::from_array(on),
  }
}

///|
pub impl ToJson for Waiter with fn to_json(self) {
  {
    "pid": ToJson::to_json(self.pid),
    "since": ToJson::to_json(self.since.to_double()),
  }
}

///|
pub impl ToJson for Pool with fn to_json(self) {
  {
    "limit": ToJson::to_json(self.limit.get()),
    "devices": ToJson::to_json(self.devices),
    "queue": ToJson::to_json(self.queue),
  }
}

///|
pub impl @json.FromJson for Pool with fn from_json(json, path) {
  guard json is Object(object) else {
    raise path.error("the pool is `{\"limit\", \"devices\", \"queue\"}`")
  }
  let limit = match object.get("limit") {
    None => Limit::new(2)
    Some(limit) =>
      match whole(Some(limit)).bind(Limit::checked) {
        Some(limit) => limit
        None =>
          raise path.error(
            "the pool's limit is a whole number from 1 to \{most}",
          )
      }
  }
  let devices : Array[Device] = []
  if object.get("devices") is Some(Array(listed)) {
    for device in listed {
      devices.push(@json.from_json(device, path~))
    }
  }
  let queue = []
  if object.get("queue") is Some(Array(waiting)) {
    for waiter in waiting {
      if waiter is Object(waiter) && whole(waiter.get("pid")) is Some(pid) {
        queue.push({
          pid,
          since: whole(waiter.get("since")).map(Int32::to_int64).unwrap_or(0),
        })
      }
    }
  }
  {
    limit,
    devices: FixedArray::from_array(devices),
    queue: FixedArray::from_array(queue),
  }
}

///|
/// A whole number of the file, when `json` is one.
fn whole(json : Json?) -> Int32? {
  guard json is Some(Number(number, ..)) else { return None }
  let int = number.to_int()
  if int.to_double() == number {
    Some(int)
  } else {
    None
  }
}

///|
/// `value`, or `null`.
fn nullable(value : Int32?) -> Json {
  match value {
    Some(value) => ToJson::to_json(value)
    None => Json::null()
  }
}
