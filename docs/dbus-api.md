# org.ticktock.Windows: the D-Bus API

**For other components** (The Timepiece's overview button, the home pie's Windows slice, context pies' title bar hook). The program `tick-tock-windows` (`src/host/main.cpp`) owns `org.ticktock.Windows` on the session bus, with the object `/Windows` and the interface `org.ticktock.Windows`. The session starts it with the shell's other components.

## Opening the overview

| Method | Does |
|---|---|
| `ShowOverview(s source)` | Opens the window overview (artbook rule 5.15: every way in opens the same overview). `source` names the way in, for example `"timepiece"` or `"home"`; it reaches only the reports and the `OverviewSource` property. |

Example: `dbus-send --session --dest=org.ticktock.Windows /Windows org.ticktock.Windows.ShowOverview string:timepiece`

How it works: the overview is the QML scene effect `ticktock-overview`, inside KWin. It registers the global shortcut **"Tick-Tock Window Overview"** (kglobalaccel component `kwin`, default key Meta+Tab). `ShowOverview` invokes that shortcut through `org.kde.kglobalaccel /component/kwin invokeShortcut`. The effect then asks the program for the source. A caller can invoke the shortcut directly when the program is not running; the source then reads `"shortcut"`.

| Property | Type | Meaning |
|---|---|---|
| `OverviewOpen` | b | The overview is open. For The Timepiece's button, lit while the overview is open (case study p. 54). Every change emits `org.freedesktop.DBus.Properties.PropertiesChanged` on `/Windows` for interface `org.ticktock.Windows`, carrying `OverviewOpen` and `OverviewSource`, so there is no need to poll. |
| `OverviewSource` | s | The way in of the last opening. |

## Window actions

| Method | Does |
|---|---|
| `RunAction(s json)` | Runs one window action in KWin. The object is `{"type": ..., "window": "{internalId}", ...}` with tick-tock-context-pies' window pie action types (`docs/window-pie.md` there) and their args: `window.maximize`, `window.keep-on-top` (optional `checked`), `window.tile` (`side`: `left`, `right`, `top`, `bottom`, `top-left`, `top-right`, `bottom-left`, `bottom-right`), `window.close`, `window.minimize`, `window.all-desktops` (optional `checked`), `window.to-desktop` (`desktop`), `window.to-new-desktop`, `window.to-screen` (`screen`). The window pie's categories (context pies' `docs/window-pie.md`, 2026-11-30) add `window.fullscreen`, `window.no-border` and `window.keep-below` (flips, optional `checked`), `window.force-close`, `window.shortcut` (KWin's "Setup Window Shortcut" on the window) and `window.rules` (KWin's rules page, `kcm_kwinrules`). `window.tile` takes the four corners. Two more: `window.activate`, and `window.restore-tile-set`, which brings back the window's layer as one unit: the windows tiled beside it that it can be seen together with (`docs/decisions.md`, 2026-12-15). |

| Method | Does |
|---|---|
| `Grouped(s window) → b` | Whether the window (`{internalId}`, braces optional) is in one of the overview's custom groups. For the title bar's window pie, which enables Ungroup only then. The KWin side sends its custom groups to the program on every change and whenever the program rings it (also once when the program starts), so the answer is current without a call into KWin. |
| `CanGroup(s window) → b` | Whether the window can join a group (the window pie's **Group with…**): one the overview shows, with at least one other shown window to join. For the title bar's window pie (`canGroup`); answered from the list the KWin side sends with `SetGroupable` on every window change and every doorbell. |

How it works: KWin scripts can call out over D-Bus but cannot be called. The program queues the action and invokes the shortcut **"Tick-Tock Windows: run queued actions"** of the KWin script `tick-tock-windows`. The script has no key and only fetches the queue (`TakeActions`) and runs it with KWin's scripting API (`src/kwin/qml/actions.js`).

## For the KWin side only

`TakeOverviewSource() → s`, `TakeActions() → s` (a JSON array), `Report(s event, s json)`, `Speeds() → s` (the animation speed, Plasma's `kdeglobals` `[KDE] AnimationDurationFactor` when set, else the old `[Animation] AllEffects` until `[Animation] MovedToPlasma=true`, with the `[Windows]` overrides `OverviewSpeed` and `CardFlipSpeed`, read on every call, as factors on the motion studies' authored timings: `{"overview": f, "cardFlip": f}`; Standard (1×) is 2, `off` 0, `faster` (2×) 1, `fast` (1.5×) 4/3, `slower` (0.5×) 4; an old stored `slow` reads as `slower`), `SetCustomGroups(s json)` (a JSON object window id → group name; the answer `Grouped` reads), `SetGroupable(s json)` (a JSON array of the window ids that can be grouped; the answer `CanGroup` reads), and `AppNames(s idsJson) → s`: given a JSON array of desktop file ids, a JSON object of id → the desktop entry's `Name` (ids with no entry are left out), for the group labels. The KWin side calls it asynchronously and keeps the answers. The overview effect, the Alt+Tab deck and the KWin script report what happens: `overview-opened`, `overview-flight` (the windows start on their `way` `in` or `out`, with each one's rectangle on the desktop and in the overview), `overview-view`, `overview-closed`, `deck-opened`, `deck-flip`, `deck-closed`, `window-pie-requested`, `action`, `windows`, `error`. The signal `Reported(s event, s json)` carries every report.

## The screen-reader mode

While a screen reader runs, `tick-tock-windows` shows a list in place of the overview and of Alt+Tab (`docs/decisions.md`, 2026-12-03). It reads `org.a11y.Status` on `org.a11y.Bus` (`/org/a11y/bus`): `ScreenReaderEnabled`, or `IsEnabled` where the accessibility bus has no such property (Arch Linux's at-spi2-core 2.62.2). For the KWin side only: `ScreenReader() → b`, `ShowReader(s json)` (the groups, each window with its window pie document), `ReaderAim(s window)` and `ReaderEndFlip()` (Alt+Tab), `ReaderActions(s window)` (Space). While the list is open `OverviewOpen` is true, and `overview-opened` and `overview-closed` carry `reader: true`; `reader-said` carries each announcement, and `reader-keys` (`has`) says when the list gets and loses the keyboard, which is some time after it is shown. The list's actions go through `RunAction`, with three of its own: `overview.mode` (`mode`), `overview.rename` (`key`, a group's `nameKey` from `ShowReader`, and `name`; an empty name brings the automatic one back) and `window.join-group` (`window`, `target`).

## For tests only

`ReportsJson() → s` (every report, oldest first, as `[{"event": ..., "data": {...}}]`), `ClearReports()`, the property `Reports`, and the action type `probe.windows` (reports every shown window and its state as `windows`).
