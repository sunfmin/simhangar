# 0005: A release empties the simulator's log, by a clean restart of logd

XCTest logs each text it types (`Typing '…'`), and an app may log a secret too, so whoever types one cannot keep it out of the simulator's log. The next lease could read it with `log show`.

Every reset, a release's and a dead holder's, therefore empties the log, so no text one lease logged reaches the next. It is no option of `release`: a holder rarely knows what was logged, and what it costs is small beside the rest of a release (ADR 0003).

The reset moves the store, `data/var/db/diagnostics`, aside, restarts `logd` by `launchctl kickstart -k`, waits until the new one has made its store, and deletes the old. It does so last, once the processes it ends have logged. Moved, not deleted in place: the `logd` that ends holds the old store open, so what it still writes goes there. The simulator's other processes log on, into the new store.

## What does not work

- `log erase --all` in the simulator: logd refuses it, "Operation not permitted".
- SIGKILL, or SIGSTOP then SIGKILL: logd's job has `PanicOnConsecutiveCrash`, and launchd shut the simulator down at the second in a row. With logd stopped, `simctl spawn` hung too, seen for near a minute.
## What was not chosen

A shutdown, the store deleted and a boot empties it too, in about the time the restart of logd takes. It ends every process of the simulator, though, and a boot can run out of its time on a loaded host.

## What is left to chance

launchd gives logd 3 s to end before it kills it, and it took near 2.4 s on a loaded host, ending cleanly each time. One kill is harmless; were two to follow each other, the simulator would shut down, and the next lease would find it so, delete it and make another.

A simulator whose logd does not come back is deleted, as any that fails its reset (ADR 0002). `scripts/log.sh` checks it on a real simulator.
