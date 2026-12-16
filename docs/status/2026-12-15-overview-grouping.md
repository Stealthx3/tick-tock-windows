# Group from any tab, pull windows out, undo (2026-12-15)

The third of four pull requests for the approved window-overview design (`docs/decisions.md`, 2026-12-15): points 2 and 4.

- **Dragging** works in every tab and in a spread, with any card of a stack: one at the back is grabbed by its title bar. Where it is let go decides: on a stack, the whole stack and the window become a group; in a spread, on the window beside it, just those two; on empty space, it stands on its own; where it came from, or with Esc, nothing changes. A label says what will happen before letting go.
- **Custom:** making a group goes there from any tab, with the name ready to type. Windows in no group keep the stacks of the tab you came from (`Shared.arrangement`). By app and Tile sets build their own groups, whatever Custom holds.
- **One window left:** a group whose name was typed stays; one with the offered name ends.
- **Set apart:** a window pulled out of its app's stack or its tile set stands alone in By app and Tile sets, marked "set apart". Out of a tile set it stays tiled where it is, and picking the set no longer brings it along. The mark ends when the window goes back on its stack or set, changes screen or closes and, out of a tile set, when it is tiled again, untiled or maximized. (Decision Q12: not asked on its own; it was in the approved mockups.)
- **Undo:** Ctrl+Z, step by step, back to the opening of the overview. A note offers it after each change.
- **Without dragging:** the pie's Ungroup now also takes a window out of its app's stack or tile set in the overview.
- **Group with…** (changes LW-62): once a group is made, Custom stays. Left with Esc, the next opening is back in the tab before it.
- The badge for groups made by hand is new. PLACEHOLDER colour until a theme names one.

Tested: `qml.grouping`, the new `e2e.grouping` and `e2e.apart`, and the whole suite:

| Where | Plasma | Result |
|---|---|---|
| The Dell, in a slot | KWin 6.7.5 | 29 tests, 0 failed; `fallback` skipped, as always there |
| The Ubuntu 26.04 image | 6.6 | 28 tests, 0 failed; `titlebar` and `reader` skipped |
| The lab's Arch image | KWin 6.8.3 | 26 tests, 0 failed; the same two skipped |

Cards at the back of a stack now keep to its top, so a small window behind a tall one still shows its title bar (rule 5.14).

Settles audit W-05 and LW-25's hint: the hints now say what works.

Next: dragging to other screens. Until then a drag stops at its own screen.

Interface needs: none. For tick-tock-themes, when convenient: an `overview` token for the hand-made badge.
