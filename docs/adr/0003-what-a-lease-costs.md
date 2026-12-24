# 0003: What a lease costs, measured

Measured 2026-12-18 on the Mac Studio factorium runs, macOS 27.3, a debug build, through `factorium worker exclusive` on a host loaded by other work, with:

```sh
scripts/measure.sh <simhangar> iPhone|iPad [<runtime>]
```

It runs a pool of its own and deletes what it made. Footprint and log are read 120 s after a restart, past a first boot's one-time work, as tide-xcode read them for its trimmed simulators; the footprint is `footprint`'s, summed over the simulator's processes (MiB, shared memory counted more than once); the log is the lines of `log show --last 30s`.

## A trimmed simulator

| | runtime | processes | footprint | idle CPU | log lines in 30 s |
|---|---|---|---|---|---|
| iPhone 18 Pro | iOS 27.2 | 32 | 246 MiB | 0.3 % | 43 |
| iPad mini (A20 Pro) | iOS 27.2 | 35 | 269 MiB | 3.1 % | 57 |
| iPhone 18 Pro | iOS 27.3 | 37 | 271 MiB | 0.4 % | 44 |
| iPad mini (A20 Pro) | iOS 27.3, two runs | 41, 42 | 304, 307 MiB | 5.4, 0.7 % | 84, 44 |

tide-xcode's 204 on iOS 27.2: iPhone 281 MB and 44 lines, iPad 301 MB and 80 lines. On iOS 27.2, the runtime tide-xcode measured, the pool's are at or under both. On iOS 27.3 an iPad held 3 to 6 MiB more than tide-xcode's on 27.2; which services make the difference is not measured.

## The pool's steps

| | iPhone, 27.2 | iPad, 27.2 | iPhone, 27.3 | iPad, 27.3 |
|---|---|---|---|---|
| lease, created | 17.7 s | 17.9 s | 17.9 s | 14.7, 16.7 s |
| lease, shut down | 2.4 s | 2.1 s | 2.3 s | 2.1, 2.2 s |
| lease, idle | 0.8 s | 0.7 s | 1.4 s | 0.9, 0.7 s |
| release, before it restarted SpringBoard | 2.5 s | 2.0 s | 3.7 s | 2.4, 2.4 s |
| trimmed boot, `simctl boot` and `bootstatus` | 1.6 s | 1.8 s | 1.4 s | 1.5, 1.3 s |

A lease that creates is most of its time in the first boot's one-time work; one from a simulator shut down is a trimmed boot and a reset. So the pool keeps released simulators booted for ten minutes, and shut down, not deleted, after.

A release that restarts SpringBoard (ADR 0002) takes 3.2 to 4.4 s more, most of it SpringBoard's start. Measured 2026-12-24 on iOS 27.3, the two releases by turns on one simulator, a prompt up at each: iPhone 1.9 and 2.2 s before, 6.3 and 5.6 s after; iPad 2.0 and 2.2 s before, 6.2 and 5.4 s after. A release within 10 s of the last, by either, takes about 5 s longer: launchd starts `testmanagerd` at most once in 10 s.

A release that empties the log (ADR 0005) takes about 2.4 s more, the restart of logd. Measured 2026-12-25 on an iPhone, iOS 27.3, the two releases by turns on two simulators at a load of 40 to 55, `simctl pbcopy` left out of both (the Mac's pasteboard service was down): 5.7, 5.8, 7.1 and 8.9 s before, 7.8, 8.2, 9.3 and 9.7 s after.
