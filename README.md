# simhangar

`simhangar` keeps a pool of iOS and iPadOS simulators on a Mac for AI agents that test and draw apps: each simulator trimmed of the system services nothing needs, a service turned on only for the lease that names it, leased to one process at a time and reset when it is released. It needs Xcode alone.

## Use

```sh
brew install sunfmin/tap/simhangar
simhangar doctor
```

`simhangar --help` is the manual, and its only copy: it lists every command, and `simhangar <command> --help` says what one reads, writes and answers. Every command answers one JSON object on stdout.

An agent that works with the tool is sent to its help by [the skill](skills/simhangar/SKILL.md).

## What it keeps where

- `trim/`: which services the trim turns off, the feature each serves, and the disable store it writes (ADR 0001). Taken from simslim, as `NOTICE` says.
- `core/`: the pool's decisions, its file's form, the commands' answers (ADR 0002).
- `service/`: the commands run against `xcrun simctl` and the pool's file.
- `cmd/main/`: the binary and its manual.
- `tests/standins/xcrun`: the stand-in of `xcrun simctl` the binary's tests run against, under a truefit contract (`truefit.toml`).
- `tests/standins/pbpaste`: the stand-in of the Mac's pasteboard, under one too.
- `scripts/prompt.sh`: checks on a real simulator that a system prompt left standing is gone at the next lease (ADR 0002).
- `scripts/log.sh`: checks on a real simulator that no text one lease logged is in the next one's log (ADR 0005).
- `scripts/measure.sh`: measures a trimmed simulator and the pool's timings (ADR 0003).

## Develop

The `ringmaster` crew works in one directory on one branch. The director runs `./gate.sh` once before landing the pull request. Track remaining work in GitHub issues. See `tide-cli help all` for build instructions.
