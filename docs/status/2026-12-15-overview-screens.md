# Drag a window to any screen (2026-12-15)

The last of four pull requests for the approved window-overview design (`docs/decisions.md`, 2026-12-15): point 1.

- **Dragging** a window past the edge of its screen goes on over the next one, which lights up. On empty space the window moves there and keeps its size and its group; on a stack it moves and joins it, the overview shows Custom on every screen, and the keyboard is there for the name. Esc, or letting go where it came from, changes nothing.
- **A tiled window is untiled on the way** and has its size from before; the label says so. KWin alone would tile it again over there. A maximized window stays maximized.
- **A custom group can span screens:** each screen shows its part, with a count such as "1 of 3". A tile set never does.
- **Undo** brings the window back to its place, tiled again if it was. If that screen is gone by then, the window stays where it is.
- **Touch:** KWin sends nothing once a touch passes its screen's edge, and a finger cannot cross between two screens. There the window pie does it: Move to…, Other screen.
- **How:** the drag is in `Shared`, and the view under the pointer takes the window (`take()`). KWin keeps sending a mouse drag to the view it began in, also outside its screen; `e2e.crossing` holds it to that on each Plasma release.
- The overview now follows any window that changes screen while it is open.

Tested: the new `e2e.crossing` on the workstation's layout (scale 1 at 0,72 and scale 1.25 at 1920,0): both directions, halves, quarters, KWin's custom tiles, maximized, undo; and the whole suite:

| Where | Plasma | Result |
|---|---|---|
| The Dell, in a slot | KWin 6.7.5 | 30 tests, 0 failed; `fallback` skipped, as always there |
| The Ubuntu 26.04 image | 6.6 | 29 tests, 0 failed; `titlebar` and `reader` skipped |
| The Arch image, built on the workstation | KWin 6.8.4 | 29 tests, 0 failed; the same two skipped |

Hand check for the workstation: drag a window from each screen to the other with the real mouse, above and below the 72 px step.

Interface needs: none.
