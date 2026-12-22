<!-- SPDX-FileCopyrightText: Tick-Tock contributors -->
<!-- SPDX-License-Identifier: GPL-2.0-or-later -->

# 2026-12-22: the custom-tile probe uses rootTile() (branch fix/custom-tile-roottile)

`tick-tock-windows.e2e.layers` failed at `custom-tile-covered` in the nightly (KDE neon unstable) on 2026-12-20 and 2026-12-21; not a one-off.

## Cause

KWin's master removed the scripting call `workspace.tilingForScreen()` on 2026-12-16 ("scripting: Remove TileManager from public api", 16abbd9b5a), for Plasma 6.9. It had been deprecated since 6.3 for `workspace.rootTile(output, desktop)`. Our only use was the test probe `probe.custom-tile` in the KWin script; it threw ("tilingForScreen is not a function"), so no window was put in a custom tile. The product itself does not use it.

The probe's failure went unnoticed by the test: `custom-tiles-share-a-layer` still passed, because Notes and Paper were already side by side from an earlier step.

## Done

- `probe.custom-tile` takes the tiles from `KWin.Workspace.rootTile(window.output, KWin.Workspace.currentDesktop)` (the same root tile `tilingForScreen(output).rootTile` gave, for the current desktop; in 6.6 and later).
- The layers case checks that each probe put its window in a tile (`custom-tile-notes`, `custom-tile-paper`), so a probe that fails fails the test where it happens.

## Tests

- In the whole shell with this branch: `e2e.layers` passes on KDE neon unstable (KWin of 2026-12-21) and on Arch (Plasma 6.8.4), headless KWin in local containers.
- With the old call put back, on neon: `custom-tile-notes` and `custom-tile-paper` fail ("null"), then `custom-tile-covered`, while `custom-tiles-share-a-layer` passes as before.
