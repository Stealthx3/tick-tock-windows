# Exit check: windows (pre-run, 2026-12-06)

"Done when" (plan 5.8): every way in opens the same overview, tile sets come back as one unit, and the window pie's tile slices point the same way as the edges. Run on the Dell (nested, GPU, Plasma 6.7.5), main plus the crash change, deps from main: 15 of 18 e2e pass; `fallback`, `titlebar` and `reader` skip on this setup.

| Check | Result | Proof |
|---|---|---|
| Timepiece button, Windows slice (`ShowOverview`), the effect's shortcut and Alt+Tab open the same overview | pass | `e2e.ways`, `e2e.deck` |
| Four-finger swipe up opens it | hand check | Dell: swipe four fingers up on the touchpad; the overview opens with the same groups. Cannot be faked nested |
| Tile sets come back as one unit | pass | `e2e.pie` (tile two windows from the pie, pick the set, both return from minimized) |
| Pie's tile slices point the way the edges tile | pass | `e2e.pie` (Tile right at 3 o'clock, left at 9) |
| Edge tiling on, hot corners unused (shell package kwinrc) | hand check | Dell: drag a window to the left edge, then a corner (quarter at ratio 0.25); the corners do nothing else |
| Window pie in place of KWin's title bar menu (check first) | pass where tested / skipped here | `e2e.titlebar` needs context pies' host; it skipped on this run; passed in M5 |
| Alt+Tab flips one card at a time | pass | `e2e.deck` |
| Group modes, Custom drag, speeds, theme | pass | `e2e.custom`, `speeds`, `theme`, `appnames` |
| Screen reader: list stands in for overview | hand check | Dell: start Orca; Meta+Tab speaks "Pie menu"; Up/Down speak windows, Enter switches. `e2e.reader` skipped (python-gobject missing here) |
| Crash recovery (7.2) | pass | `e2e.crash` |
| AT-SPI of the overview itself | not provable yet | Inside KWin, not on the bus (`docs/accessibility.md`) |
| TilingSpeed / DesktopSwitchSpeed act | not provable yet | Declared only (`docs/status.md`) |
