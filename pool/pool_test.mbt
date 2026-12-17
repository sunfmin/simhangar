///|
/// The newest runtime and the device type `name`.
fn kind(name : String) -> @pool.Kind {
  {
    runtime: "com.apple.CoreSimulator.SimRuntime.iOS-27-3",
    device_type: "com.apple.CoreSimulator.SimDeviceType.\{name}",
  }
}

///|
fn iphone() -> @pool.Kind {
  kind("iPhone-18-Pro")
}

///|
fn ipad() -> @pool.Kind {
  kind("iPad-mini-A20-Pro")
}

///|
/// A pool of `limit` holding nothing.
fn pool(limit : Int32) -> @pool.Pool {
  let pool = @pool.Pool::empty()
  pool.limit = @pool.Limit::checked(limit).unwrap()
  pool
}

///|
/// The udids the pool holds, each with its state.
fn held(pool : @pool.Pool) -> Array[(String, @pool.State)] {
  pool.devices.iter().map(device => (device.udid, device.state)).collect()
}

///|
/// Leases `kind` to `holder` by the command `command` and creates the
/// simulator `udid` for it, leased.
fn create(
  pool : @pool.Pool,
  udid : String,
  kind : @pool.Kind,
  command : Int32,
  holder : Int32,
) -> Unit raise {
  assert_eq(pool.lease(kind, command, 100), Create(off=[]))
  pool.booting(udid, "simhangar x", kind, command)
  assert_true(pool.leased(udid, command, holder, []))
}

///|
test "a released simulator is leased again, idle, and one of another kind is created" {
  let pool = pool(2)
  create(pool, "A", iphone(), 10, 1)
  assert_eq(pool.releasing("A", 20), Some([]))
  assert_true(pool.release("A", 20, 100, 600))
  assert_eq(pool.lease(iphone(), 11, 101), Ready("A"))
  assert_eq(pool.lease(ipad(), 12, 101), Create(off=[]))
  assert_eq(pool.in_use(), 1)
}

///|
test "at its limit a lease waits in the queue, first come first served" {
  let pool = pool(1)
  create(pool, "A", iphone(), 10, 1)
  assert_eq(pool.lease(iphone(), 11, 100), Wait(ahead=0))
  assert_eq(pool.lease(iphone(), 12, 101), Wait(ahead=1))
  assert_eq(pool.lease(iphone(), 11, 102), Wait(ahead=0))
  assert_eq(pool.queue.length(), 2)
  pool.releasing("A", 20) |> ignore
  pool.release("A", 20, 103, 600) |> ignore
  // The second in line waits while the first has not had its turn.
  assert_eq(pool.lease(iphone(), 12, 104), Wait(ahead=1))
  assert_eq(pool.lease(iphone(), 11, 104), Ready("A"))
  assert_eq(pool.queue.map(waiter => waiter.pid), [12])
  assert_eq(pool.lease(iphone(), 12, 105), Wait(ahead=0))
}

///|
test "a dead waiter leaves the queue, and a dead holder's lease is reset then leased" {
  let pool = pool(1)
  create(pool, "A", iphone(), 10, 1)
  pool.devices[0].on = ["com.apple.apsd"]
  assert_eq(pool.lease(iphone(), 11, 100), Wait(ahead=0))
  assert_eq(pool.lease(iphone(), 12, 100), Wait(ahead=1))
  assert_eq(pool.pids(), [1, 11, 12])
  let settled = pool.settle(200, [1, 11], [], [])
  assert_eq(settled, { off: [], deleted: [], })
  assert_eq(pool.queue.map(waiter => waiter.pid), [12])
  assert_eq(held(pool), [("A", Idle)])
  assert_true(pool.devices[0].dirty)
  assert_eq(pool.lease(iphone(), 12, 201), Reset("A"))
  assert_true(pool.leased("A", 12, 2, []))
  assert_false(pool.devices[0].dirty)
  assert_eq(pool.queue.length(), 0)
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
  assert_eq(pool.lease(iphone(), 11, 100001), Boot("A", reset=false, off=[]))
  assert_eq(held(pool), [("A", Booting)])
  assert_true(pool.leased("A", 11, 3, ["com.apple.apsd"]))
  assert_eq(pool.releasing("A", 21), Some(["com.apple.apsd"]))
}

///|
test "a lease killed while booting leaves its simulator shut down, to reset" {
  let pool = pool(2)
  assert_eq(pool.lease(iphone(), 10, 100), Create(off=[]))
  pool.booting("A", "simhangar x", iphone(), 10)
  assert_eq(pool.settle(101, [10], [], []), { off: ["A"], deleted: [], })
  assert_eq(pool.lease(iphone(), 11, 102), Boot("A", reset=true, off=[]))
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
  assert_eq(pool.lease(ipad(), 12, 102), Create(off=["B"]))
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
  for state in [@pool.State::Leased, Newer("hibernating")] {
    let pool = pool(2)
    create(pool, "A", iphone(), 10, 1)
    pool.devices[0].state = state
    let before = ToJson::to_json(pool)
    assert_false(pool.leased("A", 20, 11, []))
    assert_false(pool.discard("A", 20))
    assert_false(pool.release("A", 20, 100, 600))
    assert_eq(ToJson::to_json(pool), before)
  }
  let pool = pool(2)
  create(pool, "A", iphone(), 10, 1)
  pool.devices[0].state = Newer("hibernating")
  assert_eq(pool.releasing("A", 20), None)
  assert_eq(pool.settle(100000, [1], ["A"], ["A"]), { off: [], deleted: [], })
  assert_eq(pool.lease(iphone(), 12, 100001), Create(off=[]))
  assert_eq(held(pool), [("A", Newer("hibernating"))])
}

///|
test "a simulator the pool named and does not hold is adopted, shut down, to reset" {
  let pool = pool(2)
  create(pool, "A", iphone(), 10, 1)
  let listed = [
    ("A", "simhangar iPhone 18 Pro", iphone()),
    ("L", "simhangar iPhone 18 Pro", iphone()),
    ("P", "iPhone 18 Pro", iphone()),
  ]
  assert_eq(pool.adopt(listed, 100), ["L"])
  assert_eq(pool.adopt(listed, 100), [])
  assert_eq(held(pool), [("A", Leased), ("L", Off)])
  assert_true(pool.devices[1].dirty)
}

///|
test "a failed simulator is discarded by the command that holds it" {
  let pool = pool(2)
  assert_eq(pool.lease(iphone(), 10, 100), Create(off=[]))
  pool.booting("A", "simhangar x", iphone(), 10)
  assert_false(pool.discard("A", 11))
  assert_true(pool.discard("A", 10))
  assert_eq(held(pool), [])
}

///|
test "the limit is from 1 to 64" {
  assert_eq(@pool.Limit::checked(0), None)
  assert_eq(@pool.Limit::checked(65), None)
  assert_eq(@pool.Limit::checked(64).map(@pool.Limit::get), Some(64))
  assert_eq(@pool.Limit::checked(1).map(@pool.Limit::get), Some(1))
}

///|
test "the file reads back, past a newer simhangar's states and fields" {
  let pool = pool(3)
  create(pool, "A", iphone(), 10, 1)
  assert_eq(pool.lease(iphone(), 11, 100), Create(off=[]))
  pool.booting("B", "simhangar y", iphone(), 11)
  pool.leased("B", 11, 2, ["com.apple.apsd"]) |> ignore
  pool.releasing("B", 21) |> ignore
  pool.release("B", 21, 7, 30) |> ignore
  let read : @pool.Pool = @json.from_json(
    @json.parse(ToJson::to_json(pool).stringify()),
  )
  assert_eq(ToJson::to_json(read), ToJson::to_json(pool))
  let newer = @json.parse(
    (
      #|{"limit": 1, "devices": [{"udid": "N", "runtime": "r", "device_type": "t",
      #|  "state": "hibernating", "holder": 9, "warmth": 3}], "queue": [{"pid": 4, "since": 5}],
      #|  "shelf": []}
    ),
  )
  let read : @pool.Pool = @json.from_json(newer)
  assert_eq(read.limit.get(), 1)
  assert_eq(read.devices[0].state, Newer("hibernating"))
  assert_eq(read.devices[0].holder, Some(9))
  assert_eq(read.devices[0].idle_for, 600)
  assert_eq(read.queue[0].pid, 4)
  let empty : @pool.Pool = @json.from_json(@json.parse("{}"))
  assert_eq(empty.limit.get(), 2)
  let bad : @pool.Pool? = Some(@json.from_json(@json.parse("{\"limit\": 0}"))) catch {
    _ => None
  }
  assert_true(bad is None)
}
