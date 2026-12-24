# 0002: One pool a user, kept in one file, read past what a newer simhangar adds

## The pool

simhangar leases a booted simulator to a process, its holder (the caller's parent, unless `--holder` names one). The pool holds as many leases at once as its limit, which `simhangar limit` sets and the pool's file keeps (2 when unset); a lease past it waits in the queue, first come first served, and has the simulator a release frees.

A lease takes, in order: an idle simulator of its kind, already reset; one whose holder died, reset at the lease; one shut down, booted again; else a new one, created trimmed (ADR 0001). The pool keeps as many booted as its limit: a lease that needs room shuts down the idle one released longest ago.

A release uninstalls the apps installed during the lease (but each `--keep-app`), and resets what agent-xcode's reset does: privacy, keychain, pasteboard, appearance, text size, location, status bar.

It first restarts SpringBoard, which draws every system prompt, so a prompt left standing never reaches the next lease (a restart of `tccd` ends only the privacy ones), and waits until it has started. A prompt ended so is recorded as a refusal of its app, which `simctl privacy reset all` clears only for an app it names: an uninstall clears it, and each kept app is reset by name. `scripts/prompt.sh` checks it on a real simulator.

After a lease that had the photo library's services on, which alone write it, the library is copied again from its runtime's `SampleContent/Media`, as `simctl create` copies it, so photos a lease added never reach the next; a release that turned them off copies nothing, as nothing could change it.

A simulator idle for ten minutes is shut down by a reaper the release starts, and kept: one is deleted only when `simctl` lists it unavailable (its runtime gone, or replaced by an Xcode that no longer runs it), or when it failed its boot or its reset. One of an older runtime installed beside a newer one stays, for a lease that names it.

## A holder that ends frees its lease

Each step of the pool runs under the exclusive lock of pool.lock, beside the file: read the file, decide, write it whole beside itself and rename it over. A holder or a waiter whose process ended is found at the next step: its lease is freed, its simulator reset by the next lease, and a waiter's place given up.

## The file, shared across versions

The pool's file, simhangar/pool.json under `$XDG_DATA_HOME` (`~/.local/share` when unset), is one for every simhangar the user runs, as agent-xcode does for its own shared file: an older simhangar reads a newer one's file, keeps the fields it does not know of a simulator as a state of its own (`newer`), never leases or deletes such a simulator, and drops the fields it does not know.

## factorium mirrors the limit

On a host factorium runs, the resource `simhangar` declares as many slots as the pool's limit, so a gate that holds one finds the pool with room. `simhangar doctor` names a resource whose slots differ, and the command that aligns it.
