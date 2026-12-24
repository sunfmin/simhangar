# 0004: A Mac whose pasteboard does not answer costs no simulator

`simctl pbcopy`, which a reset (ADR 0002) empties a simulator's pasteboard with, goes through the Mac's own pasteboard. An account with no graphical login has none: `simctl pbcopy` then ends by signal 11 for every simulator. Seen on macOS 27.3, from the minute the user's graphical login ended, while the pool's callers ran on.

So when `simctl pbcopy` fails, the reset asks the Mac's own pasteboard. It asks by `pbpaste`, which changes nothing and fails only with no pasteboard to read, never on an empty one; `pbcopy` would write over what the user copied.

- It answers: the fault is the simulator's, which is deleted as any that fails its reset.
- It does not answer: no simulator is deleted for it. All else is reset; a release keeps the simulator, marked to be reset again, and refuses (`pasteboard_down`) with what mends the Mac.

A lease meanwhile resets that simulator again and hands it over, saying its pasteboard still holds what the last holder left (`pasteboard_left`). Refusing it was the other way: that would stop every user of the pool until someone logs in to the Mac, when few read a pasteboard.
