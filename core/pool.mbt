// The pool of trimmed simulators: the file every simhangar of the user
// shares, and what each command decides from it. The effect package reads
// the file under its lock, with the clock, which processes still run and
// what `simctl` lists, and does what these decide: it creates, boots,
// resets, shuts down and deletes; nothing here runs `simctl`.

///|
/// How long a released simulator stays booted and idle before it is shut
/// down, in seconds, unless `release --idle` says: 10 minutes.
pub let idle_seconds : Int32 = 600

///|
/// The pool's limit when its file names none: how many leases at once.
pub let default_limit : Int32 = 2

///|
/// The most leases at once a limit allows.
pub let most : Int32 = 64

///|
/// What the name of every simulator the pool creates starts with.
pub let named : String = "simhangar "

///|
/// How many leases the pool holds at once, from 1 to `most`: its only
/// constructor checks the bound.
#derive(Eq, Debug)
pub struct Limit {
  value : Int32
}

///|
/// The limit `value`: `moon prove` refuses one out of bounds.
pub fn Limit::new(
  value : Int32,
) -> Limit where {
  proof_require: 1 <= value && value <= 64,
} {
  { value, }
}

///|
/// The limit `value`, or none when it is out of bounds.
pub fn Limit::checked(value : Int32) -> Limit? {
  if 1 <= value && value <= 64 {
    Some(Limit::new(value))
  } else {
    None
  }
}

///|
/// The number of leases.
pub fn Limit::get(
  self : Limit,
) -> Int32 where {
  proof_ensure: result => 1 <= result && result <= 64,
} {
  if 1 <= self.value && self.value <= 64 {
    self.value
  } else {
    1
  }
}

///|
/// What a lease asks for: a runtime and a device type, each by its
/// identifier.
#derive(Eq, Debug)
pub(all) struct Kind {
  runtime : String
  device_type : String
}

///|
/// Where a simulator of the pool is in its life.
#derive(Eq, Debug)
pub(all) enum State {
  /// Taken by a lease, booting or being reset: no other lease takes it.
  Booting
  /// Handed to its holder, until it is released.
  Leased
  /// Released and reset, booted: the next lease of its kind takes it.
  Idle
  /// Shut down and kept: the next lease of its kind boots it again.
  Off
  /// A state a newer simhangar wrote, kept as its word: the simulator is
  /// that one's, never leased, changed or dropped here.
  Newer(String)
}

///|
/// One simulator of the pool, as the file and `status` hold it: a value,
/// each decision answering the pool changed.
#derive(Eq, Debug)
pub(all) struct Device {
  udid : String
  name : String
  runtime : String
  device_type : String
  state : State
  /// While booting or leased, the process it is leased to: the lease or
  /// the release at work on it, between the two its holder.
  holder : Int32?
  /// When it became idle or was shut down, in seconds since the epoch.
  since : Int64?
  /// How long it stays idle before it is shut down, in seconds.
  idle_for : Int32
  /// Its holder died before releasing it: the next lease resets it first.
  dirty : Bool
  /// The services its lease turned on, which its release turns off.
  on : FixedArray[String]
}

///|
/// A lease waiting for its turn: the process, and since when.
#derive(Eq, Debug)
pub(all) struct Waiter {
  pid : Int32
  since : Int64
}

///|
/// The pool: its limit, every simulator it holds in the order they were
/// made, and the leases waiting, first first.
#derive(Eq, Debug)
pub(all) struct Pool {
  limit : Limit
  devices : FixedArray[Device]
  queue : FixedArray[Waiter]
}

///|
/// An empty pool of the default limit.
/// An empty pool of the default limit.
pub fn Pool::empty() -> Pool {
  { limit: Limit::new(2), devices: [], queue: [], }
}

///|
/// The pool with `limit`.
pub fn Pool::limited(self : Pool, limit : Limit) -> Pool {
  { ..self, limit, }
}

///|
/// What a lease does with the pool.
#derive(Eq, Debug)
pub(all) enum Lease {
  /// The pool is at its limit, or other leases wait ahead: wait, `ahead`
  /// of this one in the queue.
  Wait(ahead~ : Int32)
  /// An idle simulator of its kind, reset at its release.
  Ready(String)
  /// An idle simulator whose holder died: reset it first.
  Reset(String)
  /// A simulator of its kind kept shut down: boot it, reset it first when
  /// `reset`, once `off` are shut down.
  Boot(String, reset~ : Bool, off~ : FixedArray[String])
  /// No simulator of its kind: create one, once `off` are shut down.
  Create(off~ : FixedArray[String])
}

///|
/// What settling the pool leaves the effect package to do: the simulators
/// to shut down, and those to delete, no longer in the pool.
#derive(Eq, Debug)
pub(all) struct Settled {
  off : FixedArray[String]
  deleted : FixedArray[String]
}

///|
/// The processes the pool waits on, holders and waiters, each once: for
/// the effect package to see which still run.
pub fn Pool::pids(self : Pool) -> Array[Int32] {
  let pids = []
  for device in self.devices {
    if device.holder is Some(pid) && !pids.contains(pid) {
      pids.push(pid)
    }
  }
  for waiter in self.queue {
    if !pids.contains(waiter.pid) {
      pids.push(waiter.pid)
    }
  }
  pids
}

///|
/// How many simulators are taken by a lease, booting or leased.
pub fn Pool::in_use(self : Pool) -> Int32 {
  let mut count = 0
  for device in self.devices {
    if device.state is (Booting | Leased) {
      count += 1
    }
  }
  count
}

///|
/// Settles the pool at `now`, `dead` the processes that no longer run,
/// `vanished` the simulators `simctl` no longer lists and `replaced` those
/// whose runtime is gone or replaced. A dead waiter leaves the queue; a
/// simulator leased to a dead holder becomes idle, to reset; one a dead
/// lease was booting is shut down, to reset; one idle past its time is
/// shut down; one vanished leaves the pool, and one free whose runtime is
/// replaced is deleted. A leased one is never deleted, nor one of a newer
/// simhangar.
pub fn Pool::settle(
  self : Pool,
  now : Int64,
  dead : Array[Int32],
  vanished : Array[String],
  replaced : Array[String],
) -> (Pool, Settled) {
  let off = []
  let deleted = []
  let kept = []
  for device in self.devices {
    let died = device.holder is Some(pid) && dead.contains(pid)
    let device = match device.state {
      Leased if died =>
        { ..device, state: Idle, holder: None, since: Some(now), dirty: true, }
      Booting if died => {
        off.push(device.udid)
        { ..device, state: Off, holder: None, since: Some(now), dirty: true, }
      }
      Idle if device.since is Some(since) &&
        since + device.idle_for.to_int64() <= now => {
        off.push(device.udid)
        { ..device, state: Off, since: Some(now), }
      }
      _ => device
    }
    if vanished.contains(device.udid) && !(device.state is Newer(_)) {
      continue
    }
    if replaced.contains(device.udid) && device.state is (Idle | Off) {
      deleted.push(device.udid)
      continue
    }
    kept.push(device)
  }
  let queue = self.queue.iter().filter(waiter => !dead.contains(waiter.pid))
  (
    {
      ..self,
      devices: FixedArray::from_array(kept),
      queue: FixedArray::from_iter(queue),
    },
    {
      off: FixedArray::from_iter(
        off.iter().filter(udid => !deleted.contains(udid)),
      ),
      deleted: FixedArray::from_array(deleted),
    },
  )
}

///|
/// A lease of a simulator of `kind` by the process `command` at `now`: an
/// idle one of its kind first, then one kept shut down, else one to create.
/// It waits, in the queue, while the pool is at its limit or another lease
/// waits ahead of it. The simulator is taken by `command` at once, so no
/// other lease takes it, until `leased` hands it over. To boot one, idle
/// simulators of other kinds are shut down, oldest first, until those
/// booted are fewer than the limit.
pub fn Pool::lease(
  self : Pool,
  kind : Kind,
  command : Int32,
  now : Int64,
) -> (Pool, Lease) {
  let mut ahead : Int32? = None
  for at, waiter in self.queue {
    if waiter.pid == command && ahead is None {
      ahead = Some(at)
    }
  }
  let first = match ahead {
    Some(at) => at == 0
    None => self.queue.is_empty()
  }
  if !first || self.in_use() >= self.limit.get() {
    return match ahead {
      Some(at) => (self, Wait(ahead=at))
      None => {
        let queue = self.queue
          .iter()
          .concat([{ pid: command, since: now, }].iter())
        (
          { ..self, queue: FixedArray::from_iter(queue), },
          Wait(ahead=self.queue.length()),
        )
      }
    }
  }
  let pool = {
    ..self,
    queue: FixedArray::from_iter(
      self.queue.iter().filter(waiter => waiter.pid != command),
    ),
  }
  for dirty in [false, true] {
    for device in pool.devices {
      if device.state is Idle && device.is_of(kind) && device.dirty == dirty {
        let taken = pool.replace(device.udid, {
          ..device,
          state: Leased,
          holder: Some(command),
          since: None,
        })
        return (
          taken,
          if dirty {
            Reset(device.udid)
          } else {
            Ready(device.udid)
          },
        )
      }
    }
  }
  let (pool, off) = pool.make_room(now)
  for device in pool.devices {
    if device.state is Off && device.is_of(kind) {
      let taken = pool.replace(device.udid, {
        ..device,
        state: Booting,
        holder: Some(command),
        since: None,
      })
      return (
        taken,
        Boot(device.udid, reset=device.dirty, off=FixedArray::from_array(off)),
      )
    }
  }
  (pool, Create(off=FixedArray::from_array(off)))
}

///|
/// Shuts down idle simulators, oldest first, until those booted (booting,
/// leased or idle) are fewer than the limit: the pool, and their udids.
fn Pool::make_room(self : Pool, now : Int64) -> (Pool, Array[String]) {
  let off = []
  let mut pool = self
  let mut booted = 0
  for device in self.devices {
    if device.state is (Booting | Leased | Idle) {
      booted += 1
    }
  }
  while booted >= self.limit.get() {
    let mut oldest : Device? = None
    for device in pool.devices {
      if device.state is Idle {
        match oldest {
          Some(other) if other.since.unwrap_or(0) <= device.since.unwrap_or(0) =>
            ()
          _ => oldest = Some(device)
        }
      }
    }
    guard oldest is Some(device) else { break }
    pool = pool.replace(device.udid, { ..device, state: Off, since: Some(now), })
    off.push(device.udid)
    booted -= 1
  }
  (pool, off)
}

///|
/// The pool with the simulator `changed` in place of the one of `udid`.
fn Pool::replace(self : Pool, udid : String, changed : Device) -> Pool {
  let devices = self.devices
    .iter()
    .map(device => if device.udid == udid { changed } else { device })
  { ..self, devices: FixedArray::from_iter(devices), }
}

///|
/// The pool with the simulator the lease `command` just created, `name`d,
/// of `kind`, booting.
pub fn Pool::booting(
  self : Pool,
  udid : String,
  name : String,
  kind : Kind,
  command : Int32,
) -> Pool {
  let device : Device = {
    udid,
    name,
    runtime: kind.runtime,
    device_type: kind.device_type,
    state: Booting,
    holder: Some(command),
    since: None,
    idle_for: idle_seconds,
    dirty: false,
    on: [],
  }
  {
    ..self,
    devices: FixedArray::from_iter(self.devices.iter().concat([device].iter())),
  }
}

///|
/// The pool with `udid`, booted, trimmed and reset by the lease `command`,
/// handed to `holder`, with the services it turned on: none, when `command`
/// no longer holds it.
pub fn Pool::leased(
  self : Pool,
  udid : String,
  command : Int32,
  holder : Int32,
  on : Array[String],
) -> Pool? {
  guard self.held(udid, command) is Some(device) else { return None }
  Some(
    self.replace(udid, {
      ..device,
      state: Leased,
      holder: Some(holder),
      dirty: false,
      on: FixedArray::from_array(on),
    }),
  )
}

///|
/// The pool with `udid` taken over from its holder by the release
/// `command`, and the services its lease turned on: none when the pool
/// holds no lease of it.
pub fn Pool::releasing(
  self : Pool,
  udid : String,
  command : Int32,
) -> (Pool, Array[String])? {
  for device in self.devices {
    if device.udid == udid && device.state is Leased {
      return Some(
        (
          self.replace(udid, { ..device, holder: Some(command), }),
          device.on.iter().collect(),
        ),
      )
    }
  }
  None
}

///|
/// The pool with `udid`, reset by the release `command`, idle from `now`
/// for `idle_for` seconds: none when `command` no longer holds it.
pub fn Pool::release(
  self : Pool,
  udid : String,
  command : Int32,
  now : Int64,
  idle_for : Int32,
) -> Pool? {
  guard self.held(udid, command) is Some(device) else { return None }
  Some(
    self.replace(udid, {
      ..device,
      state: Idle,
      holder: None,
      since: Some(now),
      idle_for,
      dirty: false,
      on: [],
    }),
  )
}

///|
/// The pool without `udid`, which failed its boot or its reset: none when
/// `command` no longer holds it, which then is not to delete it.
pub fn Pool::discard(self : Pool, udid : String, command : Int32) -> Pool? {
  guard self.held(udid, command) is Some(_) else { return None }
  let devices = self.devices.iter().filter(device => device.udid != udid)
  Some({ ..self, devices: FixedArray::from_iter(devices), })
}

///|
/// Of the simulators `simctl` lists, each `(udid, name, kind)`, those the
/// pool named and does not hold: a lease killed between creating one and
/// recording it, or a file deleted. Each joins the pool shut down, to
/// reset: the pool, and the udids adopted.
pub fn Pool::adopt(
  self : Pool,
  listed : Array[(String, String, Kind)],
  now : Int64,
) -> (Pool, Array[String]) {
  let adopted = []
  let devices = self.devices.iter().collect()
  for simulator in listed {
    let (udid, name, kind) = simulator
    if name.has_prefix(named) &&
      !devices.iter().any(device => device.udid == udid) {
      devices.push({
        udid,
        name,
        runtime: kind.runtime,
        device_type: kind.device_type,
        state: Off,
        holder: None,
        since: Some(now),
        idle_for: idle_seconds,
        dirty: true,
        on: [],
      })
      adopted.push(udid)
    }
  }
  ({ ..self, devices: FixedArray::from_array(devices), }, adopted)
}

///|
/// The simulator `udid`, while `command` holds it.
fn Pool::held(self : Pool, udid : String, command : Int32) -> Device? {
  for device in self.devices {
    if device.udid == udid &&
      device.holder == Some(command) &&
      device.state is (Booting | Leased) {
      return Some(device)
    }
  }
  None
}

///|
/// Whether it is of `kind`.
fn Device::is_of(self : Device, kind : Kind) -> Bool {
  self.runtime == kind.runtime && self.device_type == kind.device_type
}
