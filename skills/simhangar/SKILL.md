---
name: simhangar
description: Use when running an app, its tests or screenshots in an iOS simulator, instead of `xcrun simctl`, or when a simulator lease waits.
---

# simhangar

On a Mac with `simhangar` installed, let it create and boot iOS and iPadOS simulators. It leases a trimmed simulator from the pool shared by all agents on the Mac and resets it on release.

Run `simhangar --help` first: it is the manual, and its only copy. Run `simhangar <command> --help` before a command's first run, and `simhangar doctor` first on a new host.

- Lease one simulator for the work, name each feature the app needs with `--needs` (`simhangar help needs`), and release it when done, in a `trap` so it is released on failure too.
- Never `xcrun simctl erase`, `delete` or `shutdown` a simulator simhangar leased you: release it.
- Run `simhangar limit` to see how many leases the pool allows at once. `simhangar status` shows the queue. If your lease waits, say so and wait. Never create a simulator beside the pool.
