---
name: simhangar
description: Use when a task runs an app, its tests or its screenshots in an iOS or iPadOS simulator on a Mac where simhangar is installed, or needs a simulator with push, photos or another system feature on, instead of creating, booting or erasing one with `xcrun simctl`; or asks why a simulator lease waits, or how many simulators run at once.
---

# simhangar

simhangar leases a booted, trimmed simulator from a pool shared by every agent on the Mac, and resets it when released.

Run `simhangar --help` first: it is the manual, and its only copy. Run `simhangar <command> --help` before a command's first run, and `simhangar doctor` first on a new host.

- Lease one simulator for the work, name each feature the app needs with `--needs` (`simhangar help needs`), and release it when done, in a `trap` so it is released on failure too.
- Never `xcrun simctl erase`, `delete` or `shutdown` a simulator simhangar leased you: release it.
- A lease that waits is the pool at its limit: say so, and wait; never create a simulator beside the pool.
