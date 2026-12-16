# Click a group's name to rename it (2026-12-15)

The second of four pull requests for the approved window-overview design (`docs/decisions.md`, 2026-12-15): point 3.

- **One click** on a group's name edits it in place: Enter or a click elsewhere keeps it, Esc keeps the old one, an empty field brings the automatic name back. F2 does it for the aimed stack, or for the spread group.
- **Where:** custom groups, app stacks, tile sets, every layer in the Tile sets tab, a spread's heading and the small stacks under it. Not on a lone window in Custom or Ungrouped, where the text is the window's title; a click there now picks the window.
- **What a name belongs to:** an app stack's name to its app (a label in the overview only); a tile set's or layer's name to exactly its windows, so it is back when they are together again. Names last until logout, like custom groups.
- `GroupName.qml` is the one component for all of these. The name plate under the tabs is gone.
- **Screen-reader list:** Rename group, at the end of a group's or window's actions, or F2. It runs the new action `overview.rename`.
- The hints no longer offer a drag in By app and Ungrouped (audit W-05); the next pull request adds that drag.

Tested: `qml.grouping`, `qml.readerlist`, the new `e2e.rename`, `e2e.reader` (renaming through the list), and the whole suite:

| Where | Plasma | Result |
|---|---|---|
| The Dell, in a slot | KWin 6.7.5 | 27 tests, 0 failed; `fallback` skipped, as always there |
| The Ubuntu 26.04 image | 6.6 | 26 tests, 0 failed; `titlebar` and `reader` skipped |
| The lab's Arch image | KWin 6.8.3 | 24 tests, 0 failed; the same two skipped |

Next: grouping from any tab, pulling out and undo.

Interface needs: none.
