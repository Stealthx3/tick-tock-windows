# tick-tock-windows

Windows for Tick-Tock, the pie-driven shell for KDE Plasma. Release 1, component 8.

Part of the Tick-Tock release 1 candidate: install the [.deb from tick-tock-shell](https://github.com/Stealthx3/tick-tock-shell/releases/tag/v0.1.0-rc.20261212).

The window overview with its group modes, the Alt+Tab deck, the window pie, and screen-edge tiling.

<table>
<tr>
<td width="50%"><img src="docs/readme/overview.png" alt="The window overview in By app mode: two app groups, alpha with two windows and beta with one, the group mode switch above them, the typed filter &quot;beta&quot; keeping only the beta group lit, and the hint pill at the bottom."></td>
<td width="50%"><img src="docs/readme/alt-tab.png" alt="Alt+Tab in Tile sets mode: two windows tiled side by side shown as one tile set in a dashed frame, the raised card leaning with its amber title bar, a third window on its own, and the hint &quot;Release Alt to switch to the raised window&quot;."></td>
</tr>
<tr>
<td>The window overview, grouped by app, with the type-to-filter plate.</td>
<td>Alt+Tab: the raised card leans forward; a tile set comes back as one unit.</td>
</tr>
</table>

Screenshots: a nested KWin session (Ember look) running windows' own end-to-end test, with its test windows.

| | |
|---|---|
| Depends on | tick-tock-pie-engine, tick-tock-context-pies, tick-tock-timepiece (overview button). |
| Builds on | A copy of KWin's Overview effect QML in a QML scene effect, TabBox window-switcher packages, libtaskmanager proxy models, KWin edge tiling and tiles. |
| First prototype | The Alt+Tab deck as a KWin window switcher package, and KWin's edge tiling switched on with hot corners unused. |
| Done when | Every way in opens the same overview, tile sets come back as one unit, and the window pie's tile slices point the same way as the edges. |
| Check first | The window pie in place of KWin's title bar menu. |
| Design sources | Artbook rules 5.12 to 5.18 (pp. 120 to 128); case study pp. 53 to 56; KDE foundations p. 9. |

## Roadmap

Tick-Tock grows one form factor at a time, on the same pie engine. Every release keeps the earlier ones working.

| Release | What it adds | First hardware |
|---|---|---|
| **Release 1** (release candidate now) | The desktop and laptop shell on KDE Plasma 6 (Wayland): the home pie and search, controls inside the pie, context pies, the Timepiece, notifications, the window overview, the Table and widgets, and themes. Mouse, touchpad, keyboard, pen and touch screen. Shipped as a `.deb` for Ubuntu 26.04. | A Linux desktop and a 2016 laptop as the low-end floor |
| **Release 1.5** | Gestures and game controllers on the desktop: shared hold timings, a gesture vocabulary in the input layer, and SDL3 controllers working alongside KWin. | The same machines, plus a desktop controller |
| **Release 2** | PC handhelds: a 10-foot-friendly layout driven by the controls and the touch screen. | Steam Deck |
| **Release 3** | The living room: TV and remote, with a game mode. | A home theater PC |
| **Release 4** | Tablets. | A Linux tablet |
| **Later** | Phones, watches and XR, on thin hosts around the same portable core. | |

Alongside the releases, **Tick-Tock OS** is planned: an Ubuntu 26.04 LTS based distribution with Tick-Tock as its default session, starting after the first package release.

License: GPL-2.0-or-later.

Visibility: public on GitHub (decided 29 Nov 2026) until the project owner says otherwise.
