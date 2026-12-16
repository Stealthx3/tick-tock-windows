// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// Tick-Tock's window overview, a QML scene effect (no compiled KWin plugin).
// Every way in opens this one overview (artbook rule 5.15):
// - the shortcut "Tick-Tock Window Overview", which org.ticktock.Windows'
//   ShowOverview invokes for The Timepiece's button and the home pie's
//   Windows slice (docs/dbus-api.md);
// - a four-finger swipe up on a touchpad (KWin's own Overview gesture, which
//   the session reassigns by leaving KWin's Overview effect off);
// - Alt+Tab, through the deck (the ticktock-deck window switcher), which
//   draws the same groups with the same components.
import QtQuick
import org.kde.kwin as KWin
import org.ticktock.windows.kwin as TT

KWin.SceneEffect {
    id: effect

    property string source: ""
    // The Window overview speed setting (Shared.speeds).
    readonly property real speed: TT.Shared.speeds.overview

    delegate: TT.OverviewView {
        effect: KWin.SceneView.effect
        screen: KWin.SceneView.screen
        speed: effect.speed
        still: effect.source === "alttab"
        onDone: effect.close()
        onWindowPieRequested: (window, position) => effect.windowPie(window, position, KWin.SceneView.screen)
        onPieEvent: (event, data) => reporter.send(event, data)
        onHostActionRequested: action => effect.runInHost(action)
    }

    function open(way) {
        if (visible) {
            return;
        }
        TT.Shared.fetchScreenReader(); // for the next opening
        if (TT.Shared.screenReader) {
            readerBridge.flipping = way === "alttab";
            readerBridge.show(way);
            return;
        }
        openHere(way);
    }

    function openHere(way) {
        source = way;
        TT.Shared.forget(); // undo reaches back to this opening
        TT.Shared.fetchSpeeds();
        visible = true;
        reporter.send("overview-opened", {
            source: way,
            mode: TT.Shared.groupMode,
            windows: TT.Shared.shownWindows(null, KWin.Workspace.currentDesktop).length,
            groups: TT.Shared.groups(TT.Shared.shownWindows(null, KWin.Workspace.currentDesktop)).map(function (g) {
                return { kind: g.kind, name: g.name, windows: g.windows };
            })
        });
    }

    property bool leaving: false
    /// `now`: without the windows' flight back.
    function close(now) {
        if (!visible) {
            return;
        }
        var views = now === true ? [] : Object.keys(TT.Shared.views).map(name => TT.Shared.views[name]);
        if (leaving && views.length > 0) {
            return; // on its way
        }
        if (views.length > 0) {
            leaving = true;
            var left = views.length;
            views.forEach(v => v.leave(() => {
                if (--left === 0) {
                    effect.close(true);
                }
            }));
            return;
        }
        leaving = false;
        visible = false;
        TT.Shared.forget();
        TT.Shared.endGroupWithMode(); // a Group with… left unpicked, and its Custom mode
        reporter.send("overview-closed", { source: source });
    }

    // The window pie opens inside the overview (WindowPieLayer); this is the
    // fallback when Tick-Tock's QML modules are missing: the request is
    // reported (PLACEHOLDER).
    function windowPie(window, position, screen) {
        reporter.send("window-pie-requested", {
            window: String(window.internalId),
            x: Math.round(position.x + (screen ? screen.geometry.x : 0)),
            y: Math.round(position.y + (screen ? screen.geometry.y : 0)),
            from: "overview"
        });
    }

    TT.Reporter { id: reporter }

    // While a screen reader runs, the host's list instead of the overview
    // (docs/decisions.md, 2026-12-03).
    TT.ReaderBridge {
        id: readerBridge
        onFailed: way => effect.openHere(way)
    }

    // Alt+Tab opens this overview and its cards flip here (rules 5.15 to
    // 5.17): KWin's TabBox runs the keys, the TabBox package (src/kwin/deck)
    // says when. The overview closes with it, unless a window pie opened from
    // the flip is still up (decision 25); it then closes with the pie.
    Connections {
        target: TT.Shared
        function onFlippingChanged() {
            if (TT.Shared.flipping) {
                TT.Shared.flipPieOpen = false;
                effect.open("alttab");
            } else if (!TT.Shared.flipPieOpen) {
                effect.close(true);
            }
        }
    }

    // One-way: actions KWin cannot run itself (New window starts the app
    // again), for org.ticktock.Windows. The reply is not waited for.
    KWin.DBusCall {
        id: hostAction
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "RunAction"
    }
    function runInHost(action) {
        hostAction.arguments = [JSON.stringify(action)];
        hostAction.call();
    }

    KWin.DBusCall {
        id: takeSource
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "TakeOverviewSource"
        onFinished: returnValue => effect.open(returnValue.length > 0 && returnValue[0] !== "" ? returnValue[0] : "shortcut")
        onFailed: effect.open("shortcut")
    }

    KWin.ShortcutHandler {
        name: "Tick-Tock Window Overview"
        text: "Tick-Tock: window overview"
        // Meta+Tab (the maintainer's decision 29/30, 2026-12-01; agreed with
        // tick-tock-input, which only documents it). Plasma binds Meta+Tab to
        // "Walk through activities"; the Tick-Tock session's shortcut defaults
        // unbind that (tick-tock-shell).
        sequence: "Meta+Tab"
        onActivated: effect.visible ? effect.close() : takeSource.call()
    }

    KWin.SwipeGestureHandler {
        direction: KWin.SwipeGestureHandler.Direction.Up
        fingerCount: 4
        onActivated: effect.open("gesture")
    }
}
