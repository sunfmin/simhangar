///|
/// A pool a test changes: each decision's pool kept in place of the last.
struct Held {
  mut pool : @core.Pool
}

///|
fn Held::lease(
  self : Held,
  kind : @core.Kind,
  command : Int32,
  now : Int64,
) -> @core.Lease {
  let (pool, lease) = self.pool.lease(kind, command, now)
  self.pool = pool
  lease
}

///|
fn Held::booting(
  self : Held,
  udid : String,
  name : String,
  kind : @core.Kind,
  command : Int32,
) -> Unit {
  self.pool = self.pool.booting(udid, name, kind, command)
}

///|
fn Held::kept(self : Held, changed : @core.Pool?) -> Bool {
  guard changed is Some(pool) else { return false }
  self.pool = pool
  true
}

///|
fn Held::leased(
  self : Held,
  udid : String,
  command : Int32,
  holder : Int32,
  on : Array[String],
) -> Bool {
  self.kept(self.pool.leased(udid, command, holder, on))
}

///|
fn Held::releasing(
  self : Held,
  udid : String,
  command : Int32,
) -> Array[String]? {
  guard self.pool.releasing(udid, command) is Some((pool, on)) else {
    return None
  }
  self.pool = pool
  Some(on)
}

///|
fn Held::release(
  self : Held,
  udid : String,
  command : Int32,
  now : Int64,
  idle_for : Int32,
) -> Bool {
  self.kept(self.pool.release(udid, command, now, idle_for, dirty=false))
}

///|
fn Held::discard(self : Held, udid : String, command : Int32) -> Bool {
  self.kept(self.pool.discard(udid, command))
}

///|
fn Held::settle(
  self : Held,
  now : Int64,
  dead : Array[Int32],
  vanished : Array[String],
  replaced : Array[String],
) -> @core.Settled {
  let (pool, settled) = self.pool.settle(now, dead, vanished, replaced)
  self.pool = pool
  settled
}

///|
/// The pool with its first simulator `changed`.
fn Held::change_first(
  self : Held,
  changed : (@core.Device) -> @core.Device,
) -> Unit {
  let devices = self.pool.devices.copy()
  devices[0] = changed(devices[0])
  self.pool = { ..self.pool, devices, }
}

///|
/// The newest runtime and the device type `name`.
fn kind(name : String) -> @core.Kind {
  {
    runtime: "com.apple.CoreSimulator.SimRuntime.iOS-27-3",
    device_type: "com.apple.CoreSimulator.SimDeviceType.\{name}",
  }
}

///|
fn iphone() -> @core.Kind {
  kind("iPhone-18-Pro")
}

///|
fn ipad() -> @core.Kind {
  kind("iPad-mini-A20-Pro")
}

///|
/// A pool of `limit` holding nothing.
fn pool(limit : Int32) -> Held {
  { pool: @core.Pool::empty().limited(@core.Limit::checked(limit).unwrap()), }
}

///|
/// The udids the pool holds, each with its state.
fn held(pool : Held) -> Array[(String, @core.State)] {
  pool.pool.devices.iter().map(device => (device.udid, device.state)).collect()
}

///|
/// Leases `kind` to `holder` by the command `command` and creates the
/// simulator `udid` for it, leased.
fn create(
  pool : Held,
  udid : String,
  kind : @core.Kind,
  command : Int32,
  holder : Int32,
) -> Unit raise {
  assert_eq(pool.lease(kind, command, 100), @core.Lease::Create(off=[]))
  pool.booting(udid, "simhangar x", kind, command)
  assert_true(pool.leased(udid, command, holder, []))
}

///|
test "a released simulator is leased again, idle, and one of another kind is created" {
  let pool = pool(2)
  create(pool, "A", iphone(), 10, 1)
  assert_eq(pool.releasing("A", 20), Some([]))
  assert_true(pool.release("A", 20, 100, 600))
  assert_eq(pool.lease(iphone(), 11, 101), @core.Lease::Ready("A"))
  assert_eq(pool.lease(ipad(), 12, 101), @core.Lease::Create(off=[]))
  assert_eq(pool.pool.in_use(), 1)
}

///|
test "at its limit a lease waits in the queue, first come first served" {
  let pool = pool(1)
  create(pool, "A", iphone(), 10, 1)
  assert_eq(pool.lease(iphone(), 11, 100), @core.Lease::Wait(ahead=0))
  assert_eq(pool.lease(iphone(), 12, 101), @core.Lease::Wait(ahead=1))
  assert_eq(pool.lease(iphone(), 11, 102), @core.Lease::Wait(ahead=0))
  assert_eq(pool.pool.queue.length(), 2)
  pool.releasing("A", 20) |> ignore
  pool.release("A", 20, 103, 600) |> ignore
  // The second in line waits while the first has not had its turn.
  assert_eq(pool.lease(iphone(), 12, 104), @core.Lease::Wait(ahead=1))
  assert_eq(pool.lease(iphone(), 11, 104), @core.Lease::Ready("A"))
  assert_eq(pool.pool.queue.map(waiter => waiter.pid), [12])
  assert_eq(pool.lease(iphone(), 12, 105), @core.Lease::Wait(ahead=0))
}

///|
test "a dead waiter leaves the queue, and a dead holder's lease is reset then leased" {
  let pool = pool(1)
  create(pool, "A", iphone(), 10, 1)
  pool.change_first(device => { ..device, on: ["com.apple.apsd"], })
  assert_eq(pool.lease(iphone(), 11, 100), @core.Lease::Wait(ahead=0))
  assert_eq(pool.lease(iphone(), 12, 100), @core.Lease::Wait(ahead=1))
  assert_eq(pool.pool.pids(), [1, 11, 12])
  let settled = pool.settle(200, [1, 11], [], [])
  assert_eq(settled, { off: [], deleted: [], })
  assert_eq(pool.pool.queue.map(waiter => waiter.pid), [12])
  assert_eq(held(pool), [("A", Idle)])
  assert_true(pool.pool.devices[0].dirty)
  assert_eq(pool.lease(iphone(), 12, 201), @core.Lease::Reset("A"))
  assert_true(pool.leased("A", 12, 2, []))
  assert_false(pool.pool.devices[0].dirty)
  assert_eq(pool.pool.queue.length(), 0)
}

///|
test "an idle simulator is shut down past its time and kept, then booted again" {
  let pool = pool(2)
  create(pool, "A", iphone(), 10, 1)
  pool.releasing("A", 20) |> ignore
  pool.release("A", 20, 100, 600) |> ignore
  assert_eq(pool.settle(699, [], [], []), { off: [], deleted: [], })
  assert_eq(pool.settle(700, [], [], []), { off: ["A"], deleted: [], })
  assert_eq(held(pool), [("A", Off)])
  assert_eq(pool.settle(100000, [], [], []), { off: [], deleted: [], })
  assert_eq(
    pool.lease(iphone(), 11, 100001),
    @core.Lease::Boot("A", reset=false, off=[]),
  )
  assert_eq(held(pool), [("A", Booting)])
  assert_true(pool.leased("A", 11, 3, ["com.apple.apsd"]))
  assert_eq(pool.releasing("A", 21), Some(["com.apple.apsd"]))
}

///|
test "a lease killed while booting leaves its simulator shut down, to reset" {
  let pool = pool(2)
  assert_eq(pool.lease(iphone(), 10, 100), @core.Lease::Create(off=[]))
  pool.booting("A", "simhangar x", iphone(), 10)
  assert_eq(pool.settle(101, [10], [], []), { off: ["A"], deleted: [], })
  assert_eq(
    pool.lease(iphone(), 11, 102),
    @core.Lease::Boot("A", reset=true, off=[]),
  )
}

///|
test "to boot another kind at the limit, the oldest idle one is shut down" {
  let pool = pool(2)
  create(pool, "A", iphone(), 10, 1)
  create(pool, "B", kind("iPhone-17"), 11, 1)
  for udid in ["B", "A"] {
    pool.releasing(udid, 20) |> ignore
  }
  pool.release("B", 20, 100, 600) |> ignore
  pool.release("A", 20, 101, 600) |> ignore
  assert_eq(pool.lease(ipad(), 12, 102), @core.Lease::Create(off=["B"]))
  assert_eq(held(pool), [("A", Idle), ("B", Off)])
  pool.booting("C", "simhangar x", ipad(), 12)
  assert_eq(
    pool.lease(kind("iPhone-17"), 13, 103),
    Boot("B", reset=false, off=["A"]),
  )
}

///|
test "a vanished simulator leaves the pool; only a free one of a replaced runtime is deleted" {
  let pool = pool(2)
  create(pool, "A", iphone(), 10, 1)
  create(pool, "B", iphone(), 11, 1)
  pool.releasing("B", 20) |> ignore
  pool.release("B", 20, 100, 600) |> ignore
  assert_eq(pool.settle(101, [], [], ["A", "B"]), { off: [], deleted: ["B"], })
  assert_eq(held(pool), [("A", Leased)])
  assert_eq(pool.settle(102, [], ["A"], []), { off: [], deleted: [], })
  assert_eq(held(pool), [])
}

///|
test "a command changes no simulator it does not hold, nor a newer simhangar's" {
  for state in [@core.State::Leased, Newer("hibernating")] {
    let pool = pool(2)
    create(pool, "A", iphone(), 10, 1)
    pool.change_first(device => { ..device, state, })
    let before = ToJson::to_json(pool.pool)
    assert_false(pool.leased("A", 20, 11, []))
    assert_false(pool.discard("A", 20))
    assert_false(pool.release("A", 20, 100, 600))
    assert_eq(ToJson::to_json(pool.pool), before)
  }
  let pool = pool(2)
  create(pool, "A", iphone(), 10, 1)
  pool.change_first(device => { ..device, state: Newer("hibernating"), })
  assert_eq(pool.releasing("A", 20), None)
  assert_eq(pool.settle(100000, [1], ["A"], ["A"]), { off: [], deleted: [], })
  assert_eq(pool.lease(iphone(), 12, 100001), @core.Lease::Create(off=[]))
  assert_eq(held(pool), [("A", Newer("hibernating"))])
}

///|
test "a failed simulator is discarded by the command that holds it" {
  let pool = pool(2)
  assert_eq(pool.lease(iphone(), 10, 100), @core.Lease::Create(off=[]))
  pool.booting("A", "simhangar x", iphone(), 10)
  assert_false(pool.discard("A", 11))
  assert_true(pool.discard("A", 10))
  assert_eq(held(pool), [])
}

///|
test "the limit is from 1 to 64" {
  assert_eq(@core.Limit::checked(0), None)
  assert_eq(@core.Limit::checked(65), None)
  assert_eq(@core.Limit::checked(64).map(@core.Limit::get), Some(64))
  assert_eq(@core.Limit::checked(1).map(@core.Limit::get), Some(1))
}

///|
test "the file reads back, past a newer simhangar's states and fields" {
  let pool = pool(3)
  create(pool, "A", iphone(), 10, 1)
  assert_eq(pool.lease(iphone(), 11, 100), @core.Lease::Create(off=[]))
  pool.booting("B", "simhangar y", iphone(), 11)
  pool.leased("B", 11, 2, ["com.apple.apsd"]) |> ignore
  pool.releasing("B", 21) |> ignore
  pool.release("B", 21, 7, 30) |> ignore
  let read : @core.Pool = @json.from_json(
    @json.parse(ToJson::to_json(pool.pool).stringify()),
  )
  assert_eq(ToJson::to_json(read), ToJson::to_json(pool.pool))
  let newer = @json.parse(
    (
      #|{"limit": 1, "devices": [{"udid": "N", "runtime": "r", "device_type": "t",
      #|  "state": "hibernating", "holder": 9, "warmth": 3}], "queue": [{"pid": 4, "since": 5}],
      #|  "shelf": []}
    ),
  )
  let read : @core.Pool = @json.from_json(newer)
  assert_eq(read.limit.get(), 1)
  assert_eq(read.devices[0].state, Newer("hibernating"))
  assert_eq(read.devices[0].holder, Some(9))
  assert_eq(read.devices[0].idle_for, 600)
  assert_eq(read.queue[0].pid, 4)
  let empty : @core.Pool = @json.from_json(@json.parse("{}"))
  assert_eq(empty.limit.get(), 2)
  let bad : @core.Pool? = Some(@json.from_json(@json.parse("{\"limit\": 0}"))) catch {
    _ => None
  }
  assert_true(bad is None)
}

///|
test "a simulator another pool named is a stray, never taken" {
  let pool = pool(2)
  create(pool, "A", iphone(), 10, 1)
  let listed : Array[@core.Listed] = ["A", "L"].map(udid => {
    udid,
    name: "simhangar iPhone 18 Pro",
    state: "Booted",
    available: true,
    runtime: iphone().runtime,
    device_type: iphone().device_type,
  })
  listed.push({ ..listed[0], udid: "P", name: "iPhone 18 Pro", })
  assert_eq(@core.strays(pool.pool, listed), ["L"])
  assert_eq(held(pool), [("A", Leased)])
}

///|
test "a simulator of an older runtime still installed stays; one simctl lists unavailable goes" {
  let pool = pool(3)
  create(pool, "A", iphone(), 10, 1)
  create(pool, "B", iphone(), 10, 2)
  create(pool, "C", iphone(), 10, 3)
  let listed : Array[@core.Listed] = ["A", "B"].map(udid => {
    udid,
    name: "simhangar iPhone 18 Pro",
    state: "Booted",
    available: udid == "A",
    runtime: "com.apple.CoreSimulator.SimRuntime.iOS-27-2",
    device_type: iphone().device_type,
  })
  assert_eq(@core.gone(pool.pool, listed), (["C"], ["B"]))
}

///|
test "a simulator shut down counts against no limit: none idle is shut down for it" {
  let pool = pool(2)
  create(pool, "A", iphone(), 10, 1)
  create(pool, "B", kind("iPhone-17"), 11, 1)
  pool.releasing("A", 20) |> ignore
  pool.release("A", 20, 100, 10) |> ignore
  pool.releasing("B", 21) |> ignore
  pool.release("B", 21, 100, 600) |> ignore
  assert_eq(pool.settle(200, [], [], []), { off: ["A"], deleted: [], })
  assert_eq(pool.lease(ipad(), 12, 201), @core.Lease::Create(off=[]))
  assert_eq(held(pool), [("A", Off), ("B", Idle)])
}

///|
test "a number of the file that is not whole is read as none" {
  let read : @core.Pool = @json.from_json(
    @json.parse(
      (
        #|{"devices": [{"udid": "N", "runtime": "r", "device_type": "t",
        #|  "state": "idle", "holder": 9.5, "idle_for": 30.5}]}
      ),
    ),
  )
  assert_eq(read.devices[0].holder, None)
  assert_eq(read.devices[0].idle_for, 600)
  let bad : @core.Pool? = Some(@json.from_json(@json.parse("{\"limit\": 1.5}"))) catch {
    _ => None
  }
  assert_true(bad is None)
}

///|
test "the runtimes are newest first, by every part of their version" {
  let json = @json.parse(
    (
      #|{"runtimes": [
      #|  {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-2"},
      #|  {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-26-4"},
      #|  {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-3"}]}
    ),
  )
  assert_eq(@core.runtimes(json).map(runtime => runtime.identifier), [
    "com.apple.CoreSimulator.SimRuntime.iOS-27-3", "com.apple.CoreSimulator.SimRuntime.iOS-27-2",
    "com.apple.CoreSimulator.SimRuntime.iOS-26-4",
  ])
}

///|
test "a runtime of its own device leases by its identifier; a version or none names the plain one" {
  let json = @json.parse(
    (
      #|{"runtimes": [
      #|  {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-2",
      #|   "supportedDeviceTypes": [{"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-18",
      #|     "name": "iPhone 18", "productFamily": "iPhone"}]},
      #|  {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4",
      #|   "supportedDeviceTypes": [{"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo",
      #|     "name": "iPhone Duo", "productFamily": "iPhone"}]}]}
    ),
  )
  let runtimes = @core.runtimes(json)
  let duo = "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4"
  assert_eq(
    @core.kind_of(
      runtimes,
      "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo",
      Some(duo),
    ),
    Ok(
      (
        {
          runtime: duo,
          device_type: "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo",
        },
        "iPhone Duo",
      ),
    ),
  )
  let plain = "com.apple.CoreSimulator.SimRuntime.iOS-27-2"
  assert_eq(
    @core.kind_of(runtimes, "iPhone", Some("27.2")).map(found => found.0.runtime),
    Ok(plain),
  )
  assert_eq(
    @core.kind_of(runtimes, "iPhone", None).map(found => found.0.runtime),
    Ok(plain),
  )
}

///|
test "simctl's simulators are read under their runtime; one whose runtime is gone is unavailable" {
  let json = @json.parse(
    (
      #|{"devices": {
      #|  "com.apple.CoreSimulator.SimRuntime.iOS-27-2": [
      #|    {"udid": "A", "name": "simhangar iPhone 18", "state": "Booted",
      #|     "isAvailable": true,
      #|     "deviceTypeIdentifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-18"},
      #|    {"name": "no udid"}],
      #|  "com.apple.CoreSimulator.SimRuntime.iOS-26-4": [
      #|    {"udid": "B", "name": "simhangar iPad", "isAvailable": false}],
      #|  "broken": {}}}
    ),
  )
  assert_eq(@core.listed(json), [
    {
      udid: "A",
      name: "simhangar iPhone 18",
      state: "Booted",
      available: true,
      runtime: "com.apple.CoreSimulator.SimRuntime.iOS-27-2",
      device_type: "com.apple.CoreSimulator.SimDeviceType.iPhone-18",
    },
    {
      udid: "B",
      name: "simhangar iPad",
      state: "",
      available: false,
      runtime: "com.apple.CoreSimulator.SimRuntime.iOS-26-4",
      device_type: "",
    },
  ])
  assert_eq(@core.listed(@json.parse("{\"runtimes\": []}")), [])
}

///|
test "a runtime not installed is refused naming those that are; none installed says so" {
  let json = @json.parse(
    (
      #|{"runtimes": [
      #|  {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-2"},
      #|  {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-26-4"}]}
    ),
  )
  assert_eq(
    @core.kind_of(@core.runtimes(json), "iPhone", Some("25.0")).map(found => {
      found.1
    }),
    Err(
      "no installed iOS runtime is `25.0`; installed: `com.apple.CoreSimulator.SimRuntime.iOS-27-2`, `com.apple.CoreSimulator.SimRuntime.iOS-26-4`",
    ),
  )
  assert_eq(
    @core.kind_of([], "iPhone", None).map(found => found.1),
    Err("no iOS simulator runtime is installed"),
  )
}
