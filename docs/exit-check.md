# Exit check: windows (pre-run 2026-12-06; second pass 2026-12-12)

"Done when" (plan 5.8): every way in opens the same overview, tile sets come back as one unit, and the window pie's tile slices point the same way as the edges. Run on the Dell (nested, GPU, Plasma 6.7.5), main plus the crash change, deps from main: 15 of 18 e2e pass; `fallback`, `titlebar` and `reader` skip on this setup.

**Second pass (phase 7.6, 2026-12-12)** on main at b057bdc against the Dell's live build (round 24, rebuilt from every main on 2026-12-11), nested, CI defaults, `--no-tests=error`: 24 tests, 0 failed; 18 of 19 e2e pass, now including `titlebar` (context pies' host) and `reader` (AT-SPI walk); `fallback` skips there (context pies are installed in Qt's QML folder). `cards` W-02 on the GPU: see below. Rows updated in place; the 12-06 results stand where unchanged.

| Check | Result | Proof |
|---|---|---|
| Timepiece button, Windows slice (`ShowOverview`), the effect's shortcut and Alt+Tab open the same overview | pass | `e2e.ways`, `e2e.deck` |
| Four-finger swipe up opens it | hand check | Dell: swipe four fingers up on the touchpad; the overview opens with the same groups. Cannot be faked nested |
| Tile sets come back as one unit | pass | `e2e.pie` (tile two windows from the pie, pick the set, both return from minimized) |
| Pie's tile slices point the way the edges tile | pass | `e2e.pie` (Tile right at 3 o'clock, left at 9) |
| Edge tiling on, hot corners unused (shell package kwinrc) | hand check | Dell: drag a window to the left edge, then a corner (quarter at ratio 0.25); the corners do nothing else |
| Window pie in place of KWin's title bar menu (check first) | pass | `e2e.titlebar` (12-12, with context pies' host; it also runs in the shell's CI since shell#80) |
| Alt+Tab flips one card at a time | pass | `e2e.deck` |
| Audit: cards follow each window as drawn, leaning edges smooth, tile sets drawn as tiled (W-01 to W-04, W-15) | pass | `e2e.cards` (rects and pixel checks; W-02's smoothness only on the GPU run) |
| Audit: Meta+Tab is stored as the overview's key and opens it (LW-01) | pass | `e2e.ways` (`meta-tab-is-stored`, `meta-tab-opens-the-same`) |
| Audit: Close and Force close are pulled past the rim, in any direction with room (round 20's rotating pull) | pass | `e2e.pie` (`close-pulled-past-the-rim`, `force-close-ends-the-process`) |
| Audit: Group with… says which window waits, and Custom lasts for that opening only (LW-61, LW-62) | pass | `e2e.groupwith` |
| Group modes, Custom drag, speeds, theme | pass | `e2e.custom`, `speeds`, `theme`, `appnames` |
| Screen reader: list stands in for overview | pass, plus a hand check | `e2e.reader` (12-12: AT-SPI walk of the list, Alt+Tab spoken, an action acts). Hand check with a real screen reader: Dell, start Orca; Meta+Tab speaks "Pie menu"; Up/Down speak windows, Enter switches; Close needs Enter twice ("Press Enter again to Close") |
| Crash recovery (7.2) | pass | `e2e.crash` (12-12: back within 5 s, no core dump or DrKonqi, the tile set and Meta+Tab survive, the guard holds) |
| AT-SPI of the overview itself | not provable yet | Inside KWin, not on the bus (`docs/accessibility.md`) |
| TilingSpeed / DesktopSwitchSpeed act | not provable yet | Declared only (`docs/status.md`); W-26, a decision still open |

### Which checks run where (W-19, 2026-12-07)

| Where | Runs | Skips, and why |
|---|---|---|
| CI (Arch containers) | core, `qml.*`, `host.service` | every `e2e.*`: no render node in the container (exit 77; SH-01, the shell's ci.yml) |
| The shell's superbuild CI (since shell#80, vgem render node) | every `e2e.*` on the three Plasma legs | per its own environment |
| Dell, nested, CI defaults (software Qt Quick and GL) | every `e2e.*` but three | `fallback` (context pies are installed in Qt's QML folder there), `titlebar` (needs `TICKTOCK_TEST_CONTEXTPIES`), `reader` (python-gobject with Atspi is not installed); `cards` runs its rect checks, its pixel checks need spectacle and W-02 the GPU |
| Dell, nested, GPU (`TICKTOCK_TEST_QUICK_BACKEND= TICKTOCK_TEST_SOFTWARE_GL=0`) | as above, plus `cards`' W-02 smoothness checks | the same three |

So `titlebar` and `reader` ran last in M5 and the 7.3 work; rerun them where context pies' host and python-gobject are present (the shell's superbuild CI once SH-01 lands).
