# Status

Per-PR entries are in docs/status/, newest first by file name.

## Audit fix pass (2026-12-07)

The pre-checklist audit (Planning phase, Audit-2026-12-06, `windows.md`) found 3 major, 18 minor and 5 polish issues; integration routed in more from the live walk and the other threads' audits.

- Merged: #40, overview cards (W-01, W-02, W-03, W-04, W-06, W-15, W-23, LW-24): the chrome follows each window as drawn, leaning edges are smooth, tile sets are drawn as tiled. New e2e case `cards` (rects; pixel checks with spectacle, W-02 only with Qt Quick on the GPU).
- Open and tested together on the Dell (GPU, 2026-12-07): #41 LW-01 (Meta+Tab read back), #42 host (W-07, W-08, W-09, W-10, W-11, W-18, W-25; unit test `host.service`), #43 input (IN-17, W-13, W-14, W-20, W-24, LW-25), #44 reader list colours (W-17), #45 capability flags and `CanGroup` (F-16), #46 tile sets per desktop (W-16), #47 Group with… (LW-61, LW-62).
- Design questions, left open: the By app hint offers a drag that works only in Custom (W-05; plate 1 prints that hint, plate 4 says Custom only); whether unrelated quick tiles form a set (W-16); TilingSpeed and DesktopSwitchSpeed, declared but unused (W-26).
- Elsewhere: the Meta+Tab repair at login (LW-01, tick-tock-shell); the kwinrc edge-tiling keys in `[Windows]` (W-12, shell); the title bar pie's app name (LW-41, context pies); the hub's Home click (LW-14, pie engine).
- Polish not done: thumbnails have no mipmaps at small sizes (W-21; KWin's WindowThumbnail has no option); subpixel fringes in the nested session (W-22; check live first); the dragged card's deeper shadow (needs a themes `overview` token).
- CI runs no e2e test: no render node in the containers (SH-01, the shell fixes ci.yml). Until then the e2e run on the Dell; see `docs/exit-check.md` for which ran where.

## Speed keys for tiling and desktop switching (2026-12-04, check 6.4)

`[Windows] TilingSpeed` and `DesktopSwitchSpeed` are in `windowssettings.kcfg` (default "all": follow `[Animation] AllEffects`). **Declared only:** Tick-Tock animates neither. Screen-edge tiling and the pie's tile actions are KWin's quick tiling, and desktop switching is KWin's own effect, so changing these keys does nothing yet. Making them act needs KWin's effects to be driven by them (open point, for the integration session).

## Screen readers: the interim mode (2026-12-03)

Decided by the maintainer (`docs/decisions.md`). Built: while a screen reader runs, the overview and Alt+Tab are a list (`src/host/ReaderList.qml`, on a layer-shell surface) that follows the pie engine's slice convention (Pane "Pie menu", popup menu, menu items, announcements).

- Keys: Up, Down and Tab move; Enter switches (a tile set comes back as one unit); Right, Space or Menu opens the window pie's categories for the window; Esc or Left goes back; Close and Force close need Enter twice. The last row changes the group mode. Group with… reopens the list, and the next row picked is the group joined.
- Alt+Tab: KWin's TabBox keeps the keys; the list speaks each selection and closes on release. Space opens that window's actions, which stay.
- Tested: `tests/qml/tst_readerlist.qml`, and the end-to-end case `reader` with pie engine's `atspi-walk.py` (opt-in: needs python-gobject, else skipped), on Plasma 6.8.3 and 6.6 LTS.
- Not tested with a real screen reader (Orca). The Arch lab run switches `IsEnabled` (that image has no `ScreenReaderEnabled`); check that Orca on the Dell turns the mode on: Linux machine checklist.
- Not in the list: type-to-filter, renaming and drag in Custom mode, and a refresh when windows open or close while it is up (Alt+Tab does refresh).
- The host layer now needs LayerShellQt.
- Fixed on the way: after a second Tab, the raised Alt+Tab card lagged one window behind the one KWin switches to.

## Milestone M5 (windows): done, signed off by the maintainer (2026-12-01)

Brief: Prompt 10 of `tick-tock-shell/docs/handoff/starting-prompts.md`.

| Task | State |
|---|---|
| 1. Check first: a QML scene effect from KWin's Overview QML, group modes over libtaskmanager, KWin's tiles as one unit | Done (#3, merged). Reported below. |
| 2. The window overview: every way in, group modes, spread a group, a window pie on a window | Done, with Custom mode's drag to regroup (`m5-custom-drag`). |
| 3. The Alt+Tab deck (TabBox package) | Done, rebuilt inside the overview (2026-12-01): Alt+Tab opens the overview and the cards flip there; switches windows, Q closes, Space opens the window pie. |
| 4. The window pie from context pies' model, run against KWin | Done inside the overview and the deck (maintainer decision below), with the categories (maintainer decision 2026-11-30): Maximize holds Fullscreen and No border; Keep on top, Keep below; Tile right and left, their quarters; Close, Force close; New window, Shortcut… and Window rules; Minimize stays plain. Outside the overview, the pie belongs to context pies' title bar hook for now (Interface needs). |
| 5. Screen-edge tiling | kwinrc lines in tick-tock-shell#23 (approved). The pie's tile slices point the way the edges tile (tested). |

## Exit check (Prompt 10, this project's share of M5): passes on all three, 2026-11-30

In a nested KWin, all tests on each (8 since `custom` joined):

| System | Plasma | Rendering | Pie open/close ×30: KWin memory, longest gap on KWin's thread (10 ms timer) |
|---|---|---|---|
| Lab guest, Arch container | 6.8.3 | software (llvmpipe) | +0 KB, 23 ms |
| Lab guest, Ubuntu 26.04 container | 6.6.7 LTS | software (llvmpipe) | +56 KB, 32 ms |
| The Dell lab (Ubuntu 26.10, Intel HD 530) | 6.7.5 | GPU, Qt Quick's default renderer | +0 KB, 41 ms |

**The "pointer bug" on 6.6.7 was the test harness, not the pie.** Each run of the fake-input tool is a new input device for KWin. On KWin 6.6.7, the pointer of a device that connects after the pie has opened never reaches Tick-Tock's pie inside KWin, in the overview effect and in the deck's window alike, while the device that opened the pie keeps working (diagnostic case `input_probe`, run by hand). KWin 6.8.3 passed the same tests with a new device per step; 6.7.5 was only run the new way. A real session has its devices from the start, so users should not meet it; a mouse plugged in while the overview is open is on the Linux machine checklist. The tests now drive one fake device for the whole session (`fakeinput.c`'s stdin mode).

On the Dell, the deck works with Qt Quick's GPU renderer, so the lab's `QT_QUICK_BACKEND=software` is a lab-only workaround.

The cases (`tests/e2e/driver.py`):

- **`ways`: every way in opens the same overview.** `ShowOverview("timepiece")`, `ShowOverview("home")`, the effect's own shortcut and Alt+Tab all show the same groups. `OverviewOpen` follows it, and every change emits `PropertiesChanged`. The four-finger swipe cannot be faked in a nested session (Linux machine checklist).
- **`deck`: Alt+Tab opens the overview, flips the cards inside it and switches windows.** The overview opens with source `alttab` and raises the selected window's card in its own groups, then closes when Alt is let go. One Tab switches to the previous window, two cross into another group. Space opens the window pie on the raised card, the pie stays in the overview, and its slice acts. Q closes the raised window.
- **`pie`: the window pie's slices act on the window, inside the overview.**
  - Eight slices clockwise from the top in the artbook's order. Tile right at 3 o'clock and Tile left at 9 tile the right and left halves, as the edges do.
  - Maximize, Keep on top (a flip: the pie stays open), Minimize, New window (the app starts again), and Close pulled past the rim all act. The overview stays open.
  - The categories' items: the top-left quarter tile, Keep below, Fullscreen, and Force close pulled past the rim (the process ends). Shortcut… (KWin's own "Setup Window Shortcut") and Window rules (`kcm_kwinrules`, as KWin's menu opens it) run but are not tested: each opens a dialog.
  - **Tile sets come back as one unit:** the two windows tiled from the pie form one tile-set group, and picking it brings both back from minimized.
- **`custom`: drag to regroup** (plate wov-group).
  - In Custom mode, a window dropped on another window starts a group with it, named "New group" with the name ready to edit. Typing a name and Enter renames it.
  - A window dropped on a group joins it.
  - The empty slot starts a new group.
  - The Alt+Tab deck shows the same groups.
- **`fallback`:** with Tick-Tock's QML modules missing, the overview still opens, a pie request is reported instead, and Esc closes it.
- **`check`:** the check-first measurements, below.

## The window pie inside KWin (maintainer decision, 2026-11-30)

**Decision (the maintainer's, option (a) of the check-first report):** KWin's QML engine loads Tick-Tock's Qt-only QML modules for the window pie inside the overview and the Alt+Tab deck. These are the pie engine, controls, input, context pies' renderer and this project's `org.ticktock.windows`. This is compiled code inside the compositor, but not a KWin plugin: no KWin API and no KWin ABI.

How the integration session's guardrails are kept:

- **Qt-only modules only.** `org.ticktock.windows` (this project's renderer) links Qt and context pies' C++ standard-library core (`windowPieDocument`). No Plasma and no host-layer code is loaded into KWin; the host program stays outside.
- **No blocking calls and no D-Bus round trips on KWin's thread.** The pie's menu is computed in place (`WindowPie.document()`). Chosen actions run at once through KWin's own window API (`actions.js`). Only New window leaves KWin, as a one-way D-Bus call to `org.ticktock.Windows`, which starts the app.
- **A missing module falls back.** `WindowPieLayer.qml` loads the pie on first use through a Loader. If a module is missing or fails, it reports the request instead (`window-pie-requested`, PLACEHOLDER), and the overview keeps working (test `fallback`).
- **Measured, no leak and no stall** (test `pie`, 30 openings and closings of the pie inside the overview after 5 to warm up, Arch 6.8.3, software rendering):
  - KWin's resident memory grew by 40 KB (195,588 to 195,628 KB).
  - The longest gap between ticks of a 10 ms timer on KWin's thread, while the pie was open, was 25 ms (median 21 ms). This is the timer's resolution under software rendering, not a stall.
  - Not measured: the one-time cost of loading the modules at the first opening (the probe restarts when the pie opens). Linux machine checklist.

## Check first (task 1): measured 2026-11-30

In the lab guest, in a headless nested KWin, on Arch with Plasma 6.8.3 and Ubuntu 26.04 with Plasma 6.6.7 LTS: `tick-tock-windows.e2e.check` passes on both (14 checks). The KWin sources read are the `v6.8.3` and `v6.6.7` tags.

### A Tick-Tock QML scene effect, from KWin's Overview QML: works

- **No compiled code.** `src/kwin/overview` is a KWin effect package (`KWin/Effect`, `X-Plasma-API: declarativescript`) with a `SceneEffect` root, KWin's supported QML effect API (KWin's `examples/quick-effect`).
- **Started from the Overview effect's QML.** Group cells are placed by KWin's own `ExpoLayout` and `ExpoCell` (`org.kde.kwin.private.effects`), the way KWin's `WindowHeap.qml` places window cells.
  - That module is KWin's private QML API. Its properties are the same in 6.6.7 and 6.8.3. It may still change in a later Plasma, so the supported-range CI has to cover it.
- **The way in from other components:** the effect registers the global shortcut "Tick-Tock Window Overview". `org.ticktock.Windows.ShowOverview` invokes it through kglobalaccel's `invokeShortcut` (`docs/dbus-api.md`). Measured: it opens with the source "timepiece", its view loads on the screen with the groups, and Esc closes it.
- **Effects, KWin scripts and window switchers share one QML engine** (`EffectsHandler::qmlEngine()` is the scripting engine; TabBox uses it too). So one QML module, `org.ticktock.windows.kwin` (QML and JavaScript only), serves the overview, the Alt+Tab deck and the KWin script. Its singleton keeps the group mode and Custom mode's groups for all of them.

### Group modes over libtaskmanager's proxy models: not inside KWin

- **Measured:** libtaskmanager's QML `TasksModel` loads inside KWin's engine but sees **0 windows** while 3 are open. libtaskmanager is a client of KWin's plasma-window-management Wayland protocol, and KWin's own process is not a Wayland client of itself.
- **So the overview groups KWin's own window list** (the scripting `Workspace`), in plain JavaScript (`src/kwin/qml/grouping.js`). By app uses the key libtaskmanager's `TaskGroupingProxyModel` uses: the app id, which is the window's desktop file name.
  - This differs from plan section 5.8 ("Builds on: libtaskmanager's proxy models"). libtaskmanager stays for the host side, outside KWin.
- **Measured:** two windows of one app and one of another make two groups, of 2 and 1.

### KWin's tiles and tile sets: a set is found, but KWin does not bring it back as one unit

- **Finding a set:** a window tiled at a screen edge (KWin's quick tiling) sits in a tile of the quick-tile layout of its screen and desktop. A custom-tiled window sits in the custom layout. Every tile's parent chain ends at that layout's root. **A tile set is every window under one root tile** (`tileSetOf` in `src/kwin/qml/actions.js`).
  - API notes: `workspace.tilingForScreen()` is deprecated since 6.3 in favour of `workspace.rootTile(output, desktop)`, and both exist in 6.6.7 and 6.8.3; KWin's master removed `tilingForScreen()` on 2026-12-16 (16abbd9b5a, for 6.9), and the test probe uses `rootTile()` since (docs/status/2026-12-22-custom-tile-roottile.md). `window.tile` gives the window's tile, quick or custom.
- **Measured:** "Alpha one" tiled left and "Beta one" tiled right form one set; the untiled "Alpha two" is in none.
- **KWin does not restore a set:** with both minimized, activating one leaves the other minimized. Nothing in KWin's tiles raises the others.
- **The overview does it:** picking a tile set brings each of its windows back and raises it, in stacking order, then activates the front one (`restoreTileSet`). Measured: both come back, the chosen one active.

### Alt+Tab inside the overview (2026-12-01)

The maintainer: "The deck flip animation is supposed to happen *within* the window overview space." Artbook rule 5.15 says the same: Alt+Tab opens the same overview. The separate full-screen deck (`DeckView.qml`) is gone, and so is the long-Alt+Tab glide idea.

- **KWin's TabBox still runs the keys:** Alt held, Tab and Shift+Tab, the quick tap that switches without showing anything (decision 26), and switching when Alt is let go. KWin calls its TabBox input filter before the effects filter, so while Alt is held the keys go to the TabBox, not to the overview.
- **`src/kwin/deck` is now a bridge.** It draws nothing; it is still selected with `[TabBox] LayoutName=ticktock-deck`.
  - It sets `Shared.flipping`, `flipOrder` and `flipSelected`. The overview effect opens on them (source `alttab`) and raises the selected window's card in its own groups, ordered by KWin's Alt+Tab order. The overview closes with the TabBox.
  - Its invisible full-screen window takes the keys KWin hands on: Q closes the raised window, and Space opens its window pie in the overview (`Shared.flipPie`).
- **Ending the flip from the overview:** the overview ends the flip through `Shared.flipChoose`, which calls the TabBox model's `activate(index)`: KWin activates that window and closes the TabBox.
  - A click on a group switches to its raised (or front) window; a right-click opens that window's pie. Clicks reach the overview because KWin's effects filter comes before its internal-window filter.
  - After Space, the flip ends on the raised window, as letting go of Alt would (decision 25). The pie stays in the overview with the keyboard and the pointer, and the overview closes with the pie.
- No compiled code: KWin's own way for an effect to replace the TabBox (`EffectsHandler::refTabBox`) is C++ only.

### The Alt+Tab deck as a window switcher (TabBox) package: works (superseded above)

- `src/kwin/deck` (`KWin/WindowSwitcher`, selected with `[TabBox] LayoutName=ticktock-deck`) draws the overview's groups with the same QML components (`GroupStack`) and KWin's own Alt+Tab order. KWin moves the selection on Tab and Shift+Tab, and switches on releasing Alt.
- **Q and Space reach the deck:** KWin hands keys it does not use to the switcher's window while Alt is held (`TabBox::keyPress`, `grabbedKeyEvent`). Two conditions:
  - the window must be a QObject child of the switcher (KWin finds it with `findChild`), so it is declared directly, not in an `Instantiator`;
  - it activates itself on show.
  - Measured: Space reports the window pie request for the raised window.

### The window pie inside the overview: decided (see "The window pie inside KWin" above)

The overview grabs all input. `QuickSceneEffect` takes the keyboard and intercepts the pointer while it runs (`effect/quickeffect.cpp`, `startInternal`), so a pie on its own layer-shell surface gets no input over it. Drawing the pie inside the overview needs one of three things:

- **(a) Recommended:** load Tick-Tock's Qt-only QML modules (the pie engine, controls, input's `PieInputArea`, context pies' `ContextPie`) into KWin's QML engine, for the overview and the deck.
  - This is not a KWin plugin: no KWin API and no KWin ABI, like the Kirigami, Milou and Plasma Components that KWin's own Overview loads.
  - It is compiled code inside the compositor, though, so a crash there takes the session down.
- **(b)** The overview closes and the pie opens over the window on the desktop. Rule 5.18 says "without leaving the overview".
- **(c)** A pure-QML pie inside KWin. That duplicates the engine's geometry and state machine.

Until then the overview and the deck **report** the request (`window-pie-requested`, with the window and the point; PLACEHOLDER).

### The four-finger swipe up

- The effect registers a four-finger upward touchpad swipe (`SwipeGestureHandler`), KWin's own Overview gesture.
- The session must leave KWin's Overview effect off (`overviewEnabled=false`) so that the gesture is ours.
- KWin's fake-input protocol has no touchpad gestures, so the nested session cannot test it. It goes on the Linux machine checklist.

### Lab finding: KWin's own windows and Qt Quick in the lab

- In the lab, KWin's internal windows (the deck's window) get no GPU buffers: `DRM_IOCTL_MODE_CREATE_DUMB` is denied on the render node, Qt Quick's RHI fails ("Failed to initialize graphics backend for OpenGL"), and **KWin aborts**.
- The tests therefore run KWin with `QT_QUICK_BACKEND=software` (`TICKTOCK_TEST_QUICK_BACKEND=software`).
- On real hardware this cannot happen in the same way, but the stock switchers' windows work there; to check on the Linux machine.
- The effect's own scene renders through KWin's context and is not affected.

## Alt+Tab in the real session: the global theme shadowed the deck (fixed, 2026-11-30)

**Found by the maintainer on the Dell** (the Tick-Tock session at tick-tock-shell `593a18b`): Alt+Tab opened Plasma's usual switcher.

- KWin logged `Could not load window switcher package "org.kde.breeze.desktop". Falling back to default`.
- **Cause:** Plasma's startplasma puts `~/.config/kdedefaults` first in `XDG_CONFIG_DIRS`, ahead of the session's own folder. The global theme's `kdedefaults/kwinrc` sets `[TabBox] LayoutName=org.kde.breeze.desktop`, which shadowed the session's `LayoutName=ticktock-deck`.
- **What else the theme sets there:** on the Dell, only `[TabBox] LayoutName` and the window decoration (`[org.kde.kdecoration2]`). The session's `[Plugins]` keys (the overview effect, the KWin script, KWin's Overview off, so the four-finger swipe is ours) and `[ElectricBorders]` (tiling) are not shadowed.
- **Fix (tick-tock-shell):** `LayoutName[$i]=ticktock-deck`. KConfig reads lower-priority files first, and an entry marked immutable there cannot be overridden by files read later: `kdedefaults`, and the user's own `kwinrc` too (checked with `kreadconfig6` on the Dell). Only the Tick-Tock session reads that folder, so a plain Plasma session on the same account is untouched, and nothing is written to the user's config.
- **Tests:** the e2e harness now builds a real session's config stack: a `kdedefaults` folder with Breeze's switcher, ahead of the session's folder. With the marker dropped (`TICKTOCK_TEST_TABBOX_IMMUTABLE=0`), `deck` fails with KWin's same message; with it, all 8 tests pass on the Dell.

## The Dell, live (2026-11-30): the deck drew nothing; the title bar's pie ran nothing (both fixed)

**Found by the maintainer** in the real Tick-Tock session on the Dell (tick-tock-shell `593a18b`, which still pins this project at `840b546`): Alt+Tab showed a grey box in a corner of the Table, and the window pie opened from a title bar did nothing on Maximize.

- **The deck:** the ExpoLayout in `DeckView.qml` had the id `layout`, and each cell's `layout: layout` bound ExpoCell's own `layout` property to itself (null). No cell ever joined the layout, so every group stayed 0×0 in the corner, its labels piled up there, over the deck's dim. The tests checked the deck's logic (flips, switching, keys), never where it drew. **Fix:** the id is `deckLayout` (the overview's are `groupLayout` and `spreadLayout`, and were right). New checks: `deck-covers-the-screen` and `deck-groups-are-laid-out` (each group at least 100×100 px, inside the screen). Seen on the Dell's GPU in a nested KWin, before and after, with the new `TICKTOCK_TEST_SHOTS` screenshots.
- **The title bar's window pie:** it is context pies' host (`org.ticktock.WindowPie`, opened by its `ticktock-titlebar` hook), not this project's pie inside KWin. Its `run()` handled DBusMenu, QMenu and `file.*` actions and dropped every `window.*` one. **Fix (tick-tock-context-pies):** `window.*` actions go to `org.ticktock.Windows.RunAction` as one JSON object (type, arguments, `checked` for flips), which this project's KWin script runs. New e2e case `titlebar`: opens that host's pie with `ContextTrigger` as the hook does, then chooses every command on a window and checks the window in KWin. All 17 pass on the Dell with the fix (Maximize, Fullscreen, No border, Keep on top, Keep below, the four tiles tried, Minimize, Shortcut…, Window rules…, New window, Close, Force close, All desktops, New desktop); with the installed host, every one fails, as the maintainer saw. It skips without `TICKTOCK_TEST_CONTEXTPIES=<tick-tock-context-pies program>`.
- **The harness on the Dell:** it forced Mesa's software GL (`LIBGL_ALWAYS_SOFTWARE=1`) even with Qt Quick's default renderer, so the "GPU" row of the exit check was llvmpipe. `TICKTOCK_TEST_SOFTWARE_GL=0` now renders on the GPU; all cases pass on the Dell both ways. `fallback` skips where the shell is installed (context pies' modules are then in Qt's own QML folder, so the pie cannot be missing).
- **For the Dell:** the deck fix reaches the session with the next pin round and reinstall; the title bar's pie needs the context pies fix pinned too.

## Colors from the active theme (themes audit, 2026-11-30)

The overview and the deck drew a hard-coded amber, white and black. They now take their colors from tick-tock-themes' active theme (`ActiveTheme`, through `ThemePalette`), so they follow the theme and its source (Tick-Tock or Plasma) live, like the window pie already did.

- `Look` (a singleton in `src/kwin/qml`) creates the theme's `ThemePalette` at run time. Without `org.ticktock.themes`, KWin still loads the overview and the deck, in Ember's colors (the guardrail of the maintainer's decision: a fallback when a module is missing).
- **Mapping** (the maintainer's decision, 2026-12-01, until the artbook names the overview's tokens): the attention amber is the theme's `accent`; text is `label`; the dim behind the overview and the deck, and the rename plate, are `surface`; the filter plate and the empty slot are `label` at low opacity.
- **Tests:** e2e case `theme` checks Ember's accent, switches `ActiveTheme.source` to a version 3 theme with a blue accent, sees the overview follow, and switches back. `fallback` checks Ember's colors without the themes module. `tests/e2e/lab-deps.sh` now builds tick-tock-themes. Passes on Arch 6.8.3, Ubuntu 6.6.7 and the Dell 6.7.5.

## The window pie's remembered zoom (pie engine #10, 2026-12-01)

Every pie remembers its own zoom, an accessibility setting (the maintainer's decision; tick-tock-pie-engine `docs/zoom.md`). The window pie inside the overview and the deck passes the key `window` to context pies' `ContextPie.openMenu` (context-pies#19), the key the title bar's window pie uses, so both share one size. Without a key, `openMenu` summons under the key "undefined" (seen on the Dell), so it is always passed. **Test:** e2e case `zoom` stores `window=1.4` in `ticktockrc [Pie][Zoom]` and checks that the pie opens with that key and zoom, in the overview and in the deck. Needs pie-engine#10 and context-pies#19, both on main.

## The overview from the keyboard (fixed, 2026-12-01)

The arrows stepped through the groups' list order, not the order on screen; in a spread, the arrows and Enter still acted on the groups behind it; and after typing, Enter could pick a group the filter had dimmed. Now the aim is a cell (its key, reported as `aimed`), in reading order (rows top to bottom, left to right) of whatever is shown: the groups, or a spread group's windows. Typing aims the first match, the arrows skip dimmed groups, Enter picks the aimed group or switches to the aimed window, and the Menu key's pie opens on the aimed cell. No document gives the overview's keys beyond Esc; these follow the pie's own (rule 2.35: the arrows step, Enter selects). e2e case `keys`.

## In tick-tock-shell's session (task 5, and the overview)

kwinrc lines for the shell package, in tick-tock-shell#23 (with an autostart entry for `tick-tock-windows`):

```ini
[Plugins]
ticktock-overviewEnabled=true
tick-tock-windowsEnabled=true
overviewEnabled=false

[TabBox]
LayoutName[$i]=ticktock-deck

[ElectricBorders]
ElectricBorderTiling=true
ElectricBorderMaximize=true
ElectricBorderCornerRatio=0.25
```

KWin's hot-corner actions (`[ElectricBorders]` `Top`, `TopRight`, …) stay at their default `None`: unused (case study p. 55).

## Interfaces

- **`org.ticktock.Windows.ShowOverview(s source)`**, for The Timepiece's overview button (`source` "timepiece") and the home pie's Windows slice ("home"). See `docs/dbus-api.md`. The property `OverviewOpen` says whether the overview is open, for the lit button, and emits `PropertiesChanged` when it changes.
- **`org.ticktock.Windows.RunAction(s json)`** runs a window pie action in KWin, for the title bar hook's pie host (tick-tock-context-pies sends every `window.*` choice there once its fix is merged).

## Next

- Standing by. M5 is signed off (2026-12-01), and its tasks and decisions are on main; `docs/decisions.md` lists the decisions. The four open defaults were accepted: the window pie stays in context pies, Group with… joins the next group picked, tile sets are named "App + App", and the overview's colours are the theme's accent, label and surface.

## Windows that come and go while the overview is open

e2e case `live`: a window opened while the overview is up appears in it; a spread group follows a close, and goes back to the groups when its last window closes; no QML errors. **Fixed:** a window pie stayed open on a window that had closed underneath it (by its app, or from elsewhere); it now closes with its window, in the overview and in the deck.

## Linux machine checklist (not visible in the headless lab)

- Two screens are now covered headless (e2e case `screens`, two virtual outputs): an overview per screen with only its windows, `window.to-screen`, the pie's Other screen, the deck. Still for a real machine: screens of different sizes and scales, and which screen the overview takes Alt+Tab's keys on (the TabBox's screen).

- The overview, Alt+Tab's flips inside it and the pie as drawn: thumbnails, stacks, the amber raised card, the pie over the overview, and the motion (to be tuned by the maintainer).
- The four-finger swipe up on a touchpad.
- On Plasma 6.6: a mouse plugged in while the overview's pie is open (see "The pointer bug on 6.6.7").
- Alt+Tab's switcher window with Qt Quick's default (GPU) renderer: done on the Dell (6.7.5) for the old deck. In GPU-less containers every switcher window, KWin's own included, makes KWin 6.8.3 abort without `QT_QUICK_BACKEND=software` (checked 2026-12-01 for shell#35's CI).
- Alt+Tab inside the overview and the title bar's pie in the real session (the maintainer, on the Dell).
- The first opening of the pie inside KWin: how long loading the modules takes.

## Open points

- **The Alt+Tab pie after Alt is let go** (decision 25, kept): the pie stays open. Since Alt+Tab runs inside the overview (2026-12-01), Space ends the flip on the raised window, as letting go of Alt would, and the pie stays in the overview with the keyboard and the pointer. A right-click on its hub closes it at the top level (rule 1.12), and the overview with it. This replaces the old deck's limit, where the keyboard went to the activated window.
- **A child slice pointing back at its parent node** (Force close, straight above the Close category's node): fixed in the pie engine (decision 32; tick-tock-pie-engine#34, main ac3e412). The Back slice was dropped ("remove the back option for now"), and such a slice is offset so that it starts at the back direction: Force close's centre is now at 45°. Tested here: e2e case `pie` pulls straight along its centre line, and the window's process ends.
- **Custom mode (PLACEHOLDER look and wording, kept until the artbook draws them: decision 31, 2026-12-01):**
  - the empty slot is an outlined "New group" card at the bottom centre;
  - the drop names itself "Join <group>", or "New group with <window>";
  - a name is edited on a plate under the mode switch, and a double-click on a custom group's name edits it;
  - the dragged window is the group's front window;
  - the drop's slide-in: built (260 ms, see Overview motion below).
- **Group with…** switches the overview to Custom mode; the next group picked is the one joined (the maintainer's decision, 2026-12-01).
- **Group with… and Ungroup from the title bar's pie:** built. The KWin script runs both from `RunAction`: Group with… switches to Custom mode, marks the window as waiting (`Shared.pendingGroupWith`, now shared by every screen's overview) and opens the overview (`ShowOverview("group-with")`), where the next group picked is joined, as from the overview's own pie; Esc drops the wait, and closing the overview too. Ungroup takes the window out of its custom group. e2e case `groupwith` (and `titlebar` for Group with…).
- **Group with… in the title bar's pie:** enabled only when the window can be grouped, `org.ticktock.Windows.CanGroup(s window) → b` (#45, F-16). The Custom mode Group with… switches to lasts for that opening (#47, LW-62), and a prompt names the waiting window (LW-61).
- **Ungroup in the title bar's pie:** `org.ticktock.Windows.Grouped(s window) → b` (decided by the integration session, 2026-11-30). The KWin side mirrors the custom groups to the host (`SetCustomGroups`) on every change and on every doorbell; the host rings the doorbell once when it starts. Context pies' host reads `Grouped` before it builds the pie. e2e case `groupwith`.
- **Alt+Tab quick tap and Shift+Tab** (case study p. 54; plan section 10): KWin's own TabBox behaviour, kept (the maintainer's decision 26, 2026-12-01).
  - A quick Alt+Tab switches to the previous window, and the deck shows only if Alt is held past KWin's delay.
  - Shift+Tab flips backward, as plate wov-alttab's input line says.
- **Card-flip timing:** built (the maintainer's decision, 2026-12-01; to be tuned on the Dell). 60 ms rise and 60 ms drop authored, overlapping by 40 ms: the drop starts at once and the rise 20 ms later, so the previous card drops first, also across groups.
- Group modes (PLACEHOLDER interpretations, plan section 10 "Default group mode and set of modes"):
  - By app is the default.
  - By app also keeps a tile set together as its own group, as plate wov-tray draws ("here by app, with the Research tile set kept together").
  - Tile sets mode groups only the tile sets; every other window is on its own.
  - Custom mode leaves windows nobody grouped on their own.
- A tile set's name: named by its apps, most recent first, each once, joined with " + ", for example "Notes + Files" (the maintainer's decisions, 2026-12-01).
- App names: done. Group labels are the desktop entry's `Name`, which the host looks up (`AppNames`, asynchronous; KWin scripting has none). Until it answers, or for a window with no desktop entry, the desktop file id's last part stands in. e2e case `appnames`.
- **Meta+Tab** opens the overview: the default key of "Tick-Tock Window Overview" (decision 29/30, 2026-12-01; agreed with tick-tock-input, whose matrix documents it). Two other bindings hold Meta+Tab first and must let go of it (see Interface needs). e2e case `ways`.
- **Overview motion:** built as the motion studies write it (the maintainer's decision, 2026-12-01; to be tuned on the Dell). Every stack moves from where its windows were to its new place: 260 ms when windows regroup, 320 ms when a group spreads or closes again (the other groups shrinking into the row below), 380 ms when Ungrouped deals the stacks out into single cards. The names fade in over 160 ms once a stack settles, and the mode switch and names over 160 ms when the overview opens. `OverviewView.qml` (`regroupMs`, `spreadMs`, `dealMs`, `nameFadeMs`) and `GroupStack.qml` (`moveFrom`).
- **Speeds:** the overview and the card flip run at the shell's speed settings in `~/.config/ticktockrc`, following tick-tock-themes' `docs/settings-conventions.md`:
  - `[Animation] AllEffects` is shared and owned by themes; this project reads it and never writes it.
  - `[Windows] OverviewSpeed` and `CardFlipSpeed` override it per effect; an absent key follows AllEffects.
  - The values are `off`, `faster`, `fast`, `standard`, `slow` and `slower` (0, 0.5, 0.75, 1, 1.5 and 2 times Standard), with PLACEHOLDER steps.
  - Standard is today's feel: twice the motion studies' authored timings (the maintainer, 2026-12-01).
  - The host reads the file with KConfigXT (`src/host/windowssettings.kcfg`; decision 18) and answers `Speeds()`. The KWin side asks whenever the overview or the deck opens, so a change applies from the next opening. Without the host, the speed is Standard.
  - If tiling or desktop switching is ever timed here: `TilingSpeed` and `DesktopSwitchSpeed`.
  - e2e case `speeds`.
- From before: the placeholder names chosen at M0 (`TickTockWindows`, `TickTock::WindowsCore`/`WindowsHost`, `org.ticktock.windows`); the toolchain minimums.

## Interface needs

- **Meta+Tab for the overview, repaired at every login (tick-tock-shell, LW-01):** the effect's ShortcutHandler sets no default, and kglobalaccel keeps the `none` it stored if the effect registered while Meta+Tab was still taken. The session should write `Tick-Tock Window Overview=Meta+Tab,Meta+Tab,Tick-Tock: window overview` whenever the stored value is empty or `none,none` (proposal in the shared notes, `windows-fixpass-answers.md`). `e2e.ways` reads the stored key back (#41).
- **From tick-tock-context-pies:** read `CanGroup` with `Grouped` for the title bar pie's Group with… (F-16), and show the app's display name on the hub (LW-41; `AppNames` here, or KService).
- **Meta+Tab for the overview (tick-tock-shell's session setup; done in shell#34, which writes these on the first Tick-Tock login):** KWin's own "Walk Through Windows" defaults to Meta+Tab as well as Alt+Tab, and registers before our effect, so Meta+Tab opens the deck. Plasma's "Walk through activities" (plasmashell) also takes Meta+Tab. kglobalaccel reads only the user's `~/.config/kglobalshortcutsrc` (an XDG `session/xdg` copy is ignored, tried in the lab), so the session must write these entries there, for example on first login or with a kconf_update script. The e2e harness (`tests/e2e/run-e2e.sh`) writes exactly these lines:
  - `[kwin] Walk Through Windows=Alt+Tab,Meta+Tab\tAlt+Tab,Walk Through Windows`
  - `[kwin] Walk Through Windows (Reverse)=Alt+Shift+Tab,Meta+Shift+Tab\tAlt+Shift+Tab,Walk Through Windows (Reverse)`
  - `[plasmashell] next activity=none,Meta+Tab,Walk through activities`

- **From tick-tock-shell:** the kwinrc lines above in the shell package; `tick-tock-windows` started with the session.
- **From tick-tock-shell (2026-12-03):** the host layer now needs LayerShellQt (build and run). The screen-reader mode needs nothing else from the session.
- **From tick-tock-timepiece and tick-tock-home-search:** call `ShowOverview` (routed by the integration session).
- **Version pins (tick-tock-shell):** round 7 pins every component at main (this project at `0e060da`). The e2e test needs tick-tock-input's matrix (`TICKTOCK_INPUT_MATRIX`, or the prefix that `tests/e2e/lab-deps.sh` installs).
- **From tick-tock-context-pies:** the title bar hook (`ticktock-titlebar`, from the context pies thread) reports the title bar's context trigger to `org.ticktock.WindowPie /WindowPie ContextTrigger(window, input, x, y, state)`. Context pies owns that name and opens the window pie; it stays there (the maintainer's decision, 2026-12-01). The interface will be in context pies' `docs/window-pie.md`. The window pie's actions here are planned against it (`RunAction` runs them in KWin), and this project builds no hook of its own.

## Milestone M0 (Groundwork): done

CMake skeleton with the layer split, exported package, CI (`plasma-free`, `with-plasma`, REUSE), merged in #1.
