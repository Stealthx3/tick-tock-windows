# Tile sets are the layers of the workspace (2026-12-15)

The first of four pull requests for the approved window-overview design (`docs/decisions.md`, 2026-12-15): point 5.

- **The rule** is in `src/kwin/qml/grouping.js` (`layers()`), with no KWin in it. The overview, Alt+Tab, the screen-reader list and Restore tile set all use it. Overlaps under a tenth of the smaller window are ignored (PLACEHOLDER, to be tuned).
- **The Tile sets tab** shows one frame per layer, numbered from the top and reading left to right, each with a short note: the number of windows, "floating", "covered" or "minimized". KWin's ExpoLayout keeps no order, so this tab has its own rows (`rows()`).
- **Picking a layer** raises its windows and no others.
- **By app** keeps only sets of two or more windows, as before. Two sets on one screen are now two groups.
- `GroupCell.qml` is new: one group and what the pointer does with it, shared by both layouts.

Tested: `qml.grouping` (the mockup's cases A to J, and the rows), the new `e2e.layers` (halves, quarters, KWin's custom tiles, maximized, minimized, picking) and the whole suite on three Plasma releases:

| Where | Plasma | Result |
|---|---|---|
| The Dell, in a slot (CI defaults; `cards` and `layers` also on the GPU) | KWin 6.7.5 | 26 tests, 0 failed; `fallback` skipped, as always there |
| The Ubuntu 26.04 image | 6.6 | 25 tests, 0 failed; `titlebar` and `reader` skipped (no context pies host or AT-SPI walk script) |
| The lab's Arch image | KWin 6.8.3 | 23 tests, 0 failed; the same two skipped |

`e2e.check` now minimizes both windows of a pair before it expects a set: with one minimized there is none (decision Q9).

Next: renaming, then grouping, pulling out and undo, then other screens.

Interface needs: none. `RunAction`'s `window.restore-tile-set` keeps its form; it now brings back only the window's own layer.
