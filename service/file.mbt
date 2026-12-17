// The pool's file, `pool.json` in simhangar's data directory, which every
// simhangar of the user shares: changed only under the lock of its own file
// beside it, `pool.lock`, and written whole, beside itself and renamed over
// it, so a kill leaves the old pool or the new one.

///|
/// Why the pool's file could not be read or written.
priv suberror Unreadable {
  Unreadable(String)
}

///|
extern "c" fn pid() -> Int32 = "simhangar_pid"

///|
extern "c" fn parent() -> Int32 = "simhangar_parent"

///|
extern "c" fn alive_c(pid : Int32) -> Int32 = "simhangar_alive"

///|
extern "c" fn reap_detached(seconds : Int32) -> Int32 = "simhangar_reap_detached"

///|
/// Whether the process `pid` runs.
fn alive(pid : Int32) -> Bool {
  alive_c(pid) == 1
}

///|
/// Seconds since the epoch.
fn now() -> Int64 {
  (@env.now() / 1000).reinterpret_as_int64()
}

///|
/// Milliseconds since the epoch.
fn now_ms() -> Int64 {
  @env.now().reinterpret_as_int64()
}

///|
/// simhangar's data directory: `$XDG_DATA_HOME/simhangar`, else
/// `~/.local/share/simhangar`.
fn directory() -> String {
  let data = match @env.get_env_var("XDG_DATA_HOME") {
    Some(data) if data != "" => data
    _ => @env.get_env_var("HOME").unwrap_or("") + "/.local/share"
  }
  data + "/simhangar"
}

///|
/// The pool's file.
fn file() -> String {
  directory() + "/pool.json"
}

///|
/// The pool as its file holds it: empty when there is none.
async fn read_pool() -> @core.Pool {
  let path = file()
  if !@fs.exists(path) {
    return @core.Pool::empty()
  }
  let text = @fs.read_text(path) catch {
    error =>
      raise Unreadable("the pool's file \{path} could not be read: \{error}")
  }
  @json.from_json(@json.parse(text)) catch {
    error =>
      raise Unreadable(
        "the pool's file \{path} is not one this simhangar reads: \{error}",
      )
  }
}

///|
/// Runs `change` on the pool under its lock, and writes the pool it
/// answers back whole when it differs.
async fn[T] locked(change : async (@core.Pool) -> (@core.Pool, T)) -> T {
  let dir = directory()
  @fs.mkdir(dir, recursive=true, allow_existing=true) catch {
    error => raise Unreadable("\{dir} could not be made: \{error}")
  }
  let lock = @fs.open(
    dir + "/pool.lock",
    mode=ReadWrite,
    create_mode=OpenOrCreate,
  ) catch {
    error => raise Unreadable("\{dir}/pool.lock could not be opened: \{error}")
  }
  defer lock.close()
  lock.lock(Exclusive) catch {
    error => raise Unreadable("\{dir}/pool.lock could not be locked: \{error}")
  }
  let before = read_pool()
  let (after, answer) = change(before)
  if ToJson::to_json(after) != ToJson::to_json(before) || !@fs.exists(file()) {
    let beside = file() + ".new"
    @fs.write_text(beside, ToJson::to_json(after).stringify(indent=2) + "\n") catch {
      error => raise Unreadable("\{beside} could not be written: \{error}")
    }
    @fs.rename(beside, file()) catch {
      error => raise Unreadable("\{file()} could not be written: \{error}")
    }
  }
  answer
}

///|
/// Settles `pool` now: frees the leases of holders that ended and drops
/// waiters that ended, shuts down what is idle past its time, deletes a
/// free simulator whose runtime is gone or replaced, and adopts those the
/// pool named and lost. With `listing`, it asks `simctl` what it lists;
/// without, only which processes run. Answers the pool, and the simulators
/// it shut down and deleted.
async fn settle(
  pool : @core.Pool,
  listing~ : Bool,
) -> (@core.Pool, Array[String], Array[String]) {
  let dead = pool.pids().filter(pid => !alive(pid))
  let (vanished, replaced, adoptable) = if listing {
    try {
      let listed = listed()
      let (vanished, replaced) = @core.gone(pool, listed, runtimes())
      (vanished, replaced, @core.named_by_the_pool(listed))
    } catch {
      _ => ([], [], [])
    }
  } else {
    ([], [], [])
  }
  let (pool, settled) = pool.settle(now(), dead, vanished, replaced)
  let (pool, _) = pool.adopt(adoptable, now())
  for udid in settled.off {
    shutdown(udid) catch {
      _ => ()
    }
  }
  for udid in settled.deleted {
    delete(udid) catch {
      _ => ()
    }
  }
  (pool, settled.off.iter().collect(), settled.deleted.iter().collect())
}
