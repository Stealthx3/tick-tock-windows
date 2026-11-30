# Status

## Milestone M5 (windows): in progress

Brief: Prompt 10 of `tick-tock-shell/docs/handoff/starting-prompts.md`.

| Task | State |
|---|---|
| 1. Check first: a QML scene effect from KWin's Overview QML, group modes over libtaskmanager, KWin's tiles as one unit | **Reported below, measured in the lab** (branch `m5-check-first`). One decision needed: the window pie inside the overview. |
| 2. The window overview: every way in, group modes, spread a group, a window pie on a window | First version in `m5-check-first`: the effect, By app and Tile sets grouping, spreading, filtering, the mode switch, `ShowOverview`. Custom mode's drag, and the pie, to come. |
| 3. The Alt+Tab deck (TabBox package) | First version in `m5-check-first`: loads, flips, takes Q and Space. |
| 4. The window pie from context pies' model, run against KWin | The actions run in KWin (`RunAction`, every action type of `docs/window-pie.md` there). The pie itself: next. |
| 5. Screen-edge tiling | kwinrc lines below, to propose to tick-tock-shell. |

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
  - API notes: `workspace.tilingForScreen()` is deprecated since 6.3 in favour of `workspace.rootTile(output, desktop)`, and both exist in 6.6.7 and 6.8.3. `window.tile` gives the window's tile, quick or custom.
- **Measured:** "Alpha one" tiled left and "Beta one" tiled right form one set; the untiled "Alpha two" is in none.
- **KWin does not restore a set:** with both minimized, activating one leaves the other minimized. Nothing in KWin's tiles raises the others.
- **The overview does it:** picking a tile set brings each of its windows back and raises it, in stacking order, then activates the front one (`restoreTileSet`). Measured: both come back, the chosen one active.

### The Alt+Tab deck as a window switcher (TabBox) package: works

- `src/kwin/deck` (`KWin/WindowSwitcher`, selected with `[TabBox] LayoutName=ticktock-deck`) draws the overview's groups with the same QML components (`GroupStack`) and KWin's own Alt+Tab order. KWin moves the selection on Tab and Shift+Tab, and switches on releasing Alt.
- **Q and Space reach the deck:** KWin hands keys it does not use to the switcher's window while Alt is held (`TabBox::keyPress`, `grabbedKeyEvent`). Two conditions:
  - the window must be a QObject child of the switcher (KWin finds it with `findChild`), so it is declared directly, not in an `Instantiator`;
  - it activates itself on show.
  - Measured: Space reports the window pie request for the raised window.

### The window pie inside the overview: needs a decision (see Open points)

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

## Proposed for tick-tock-shell's session (task 5, and the overview)

kwinrc lines for the shell package (not yet proposed as a pull request):

```ini
[Plugins]
ticktock-overviewEnabled=true
tick-tock-windowsEnabled=true
overviewEnabled=false

[TabBox]
LayoutName=ticktock-deck

[ElectricBorders]
ElectricBorderTiling=true
ElectricBorderMaximize=true
ElectricBorderCornerRatio=0.25
```

KWin's hot-corner actions (`[ElectricBorders]` `Top`, `TopRight`, …) stay at their default `None`: unused (case study p. 55).

## Interfaces

- **`org.ticktock.Windows.ShowOverview(s source)`**, for The Timepiece's overview button (`source` "timepiece") and the home pie's Windows slice ("home"). See `docs/dbus-api.md`. The property `OverviewOpen` says whether the overview is open, for the lit button.
- **`org.ticktock.Windows.RunAction(s json)`** runs a window pie action in KWin, for the title bar hook's pie host.

## Next

- The decision on the window pie inside the overview; then the pie in the overview and the deck.
- The window pie over a window outside the overview, from context pies' model, behind `org.ticktock.WindowPie.ContextTrigger` (see Interface needs).
- Custom mode: drag to regroup, the drop slot, renaming.
- The kwinrc proposal to tick-tock-shell.
- End-to-end tests for every way in, the deck switching windows, the pie's slices and tile sets.

## Open points

- **The window pie inside the overview and the deck** (above): (a), (b) or (c). For the maintainer, through the integration session.
- Group modes (PLACEHOLDER interpretations, plan section 10 "Default group mode and set of modes"):
  - By app is the default.
  - By app also keeps a tile set together as its own group, as plate wov-tray draws ("here by app, with the Research tile set kept together").
  - Tile sets mode groups only the tile sets; every other window is on its own.
  - Custom mode leaves windows nobody grouped on their own.
- A tile set's name: plate wov-tray names one "Research", but nothing says where the name comes from. PLACEHOLDER "Tile set".
- App names: KWin scripting has no app name, so the group label is the desktop file id's last part (PLACEHOLDER) until the overview reads the desktop entry.
- The overview has no key of its own besides Alt+Tab (PLACEHOLDER: none; users can bind "Tick-Tock Window Overview").
- Speeds: the overview's timings run at the motion studies' authored speed (PLACEHOLDER factor 1) until the shell's speed setting reaches KWin effects.
- From before: the placeholder names chosen at M0 (`TickTockWindows`, `TickTock::WindowsCore`/`WindowsHost`, `org.ticktock.windows`); the toolchain minimums.

## Interface needs

- **From tick-tock-shell:** the kwinrc lines above in the shell package; `tick-tock-windows` started with the session.
- **From tick-tock-timepiece and tick-tock-home-search:** call `ShowOverview` (routed by the integration session).
- **From tick-tock-context-pies:** the title bar hook (`ticktock-titlebar`, from the context pies thread) reports the title bar's context trigger to `org.ticktock.WindowPie /WindowPie ContextTrigger(window, input, x, y, state)`. Context pies owns that name for now and opens the window pie; this project may take it over later. The interface will be in context pies' `docs/window-pie.md`. The window pie's actions here are planned against it (`RunAction` runs them in KWin), and this project builds no hook of its own.

## Milestone M0 (Groundwork): done

CMake skeleton with the layer split, exported package, CI (`plasma-free`, `with-plasma`, REUSE), merged in #1.
