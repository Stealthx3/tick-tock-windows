# tick-tock-windows

Windows for Tick-Tock, the pie-driven shell for KDE Plasma. Release 1, component 8.

The window overview with its group modes, the Alt+Tab deck, the window pie, and screen-edge tiling.

| | |
|---|---|
| Depends on | tick-tock-pie-engine, tick-tock-context-pies, tick-tock-timepiece (overview button). |
| Builds on | A copy of KWin's Overview effect QML in a QML scene effect, TabBox window-switcher packages, libtaskmanager proxy models, KWin edge tiling and tiles. |
| First prototype | The Alt+Tab deck as a KWin window switcher package, and KWin's edge tiling switched on with hot corners unused. |
| Done when | Every way in opens the same overview, tile sets come back as one unit, and the window pie's tile slices point the same way as the edges. |
| Check first | The window pie in place of KWin's title bar menu. |
| Design sources | Artbook rules 5.12 to 5.18 (pp. 120 to 128); case study pp. 53 to 56; KDE foundations p. 9. |

License: GPL-2.0-or-later.

Visibility: public on GitHub (decided 29 Nov 2026) until the project owner says otherwise.
