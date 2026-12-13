// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The window pie drawn inside KWin's scene (loaded by WindowPieLayer.qml,
// which guards the imports below). The menu is tick-tock-context-pies' window
// pie (docs/window-pie.md there), built by org.ticktock.windows' WindowPie;
// the pie is context pies' ContextPie. Chosen actions run at once through
// KWin's own window API (actions.js): no D-Bus round trip and no blocking call
// on KWin's thread. Only New window leaves KWin, as a one-way D-Bus call.
import QtQuick
import QtQuick.Window
import org.kde.kwin as KWin
import org.ticktock.windows as TTW
import org.ticktock.contextpies
import "actions.js" as Actions

Item {
    id: scene

    readonly property bool available: TTW.WindowPie.available
    readonly property bool pieOpen: cp.open
    property var target: null

    signal opened(var info)
    signal ran(var action, string result)
    signal pieClosed()
    // The pie's close motion has played (the engine's PieView.closeFinished):
    // only now may its surface go. Not emitted if it is summoned again first.
    signal pieGone()
    signal groupWith(var window)
    signal ungroup(var window)
    signal hostAction(var action)

    function openFor(window, position) {
        var json = TTW.WindowPie.document(Shared.pieState(window));
        if (json === "") {
            return false;
        }
        target = window;
        // The remembered zoom's key (pie engine docs/zoom.md), passed at
        // summon: it wins over the controller's.
        if (!cp.openMenu(json, position.x, position.y, "window")) {
            target = null;
            return false;
        }
        opened(describe());
        return true;
    }

    function dismiss() {
        cp.dismiss();
    }

    // Where each slice of the newest level is, for the reports and the tests.
    function describe() {
        var levels = cp.controller.levels;
        var l = levels.length > 0 ? levels[levels.length - 1] : null;
        var origin = scene.mapToGlobal(0, 0);
        var slices = [];
        if (l) {
            var r = (l.hubRadius + l.radius) / 2;
            for (var i = 0; i < l.slices.length; ++i) {
                var s = l.slices[i];
                var a = s.center * Math.PI / 180;
                slices.push({
                    id: s.id, label: s.label, angle: Math.round(s.center), enabled: s.enabled,
                    flip: s.flip, checked: s.checked, control: s.control,
                    point: [Math.round(origin.x + l.x + r * Math.sin(a)), Math.round(origin.y + l.y - r * Math.cos(a))],
                    rim: [Math.round(origin.x + l.x + l.radius * 1.6 * Math.sin(a)), Math.round(origin.y + l.y - l.radius * 1.6 * Math.cos(a))]
                });
            }
        }
        return {
            level: levels.length,
            window: target ? Actions.idOf(target) : "",
            hub: cp.controller.hubLabel,
            zoomKey: cp.controller.activeZoomKey || "",
            zoom: cp.controller.zoom || 1,
            dpr: Screen.devicePixelRatio, // drawn in the overview's scene, at its output's scale
            center: l ? [Math.round(origin.x + l.x), Math.round(origin.y + l.y)] : [],
            slices: slices
        };
    }

    function run(actionType, args, checked) {
        var a = { type: actionType };
        for (var k in args) {
            a[k] = args[k];
        }
        if (checked !== undefined) {
            a.checked = checked;
        }
        var w = Actions.findWindow(KWin.Workspace, a.window || "");
        switch (actionType) {
        case "window.group-with":
            if (w) {
                groupWith(w);
            }
            return;
        case "window.ungroup":
            if (w) {
                ungroup(w);
            }
            return;
        }
        var forHost = Actions.forHost(KWin.Workspace, a);
        if (forHost) {
            hostAction(forHost); // one way, to org.ticktock.Windows
            return;
        }
        var result = Actions.run(KWin.Workspace, a);
        if (result === "shortcut") {
            // KWin's own dialog for the window's activation shortcut, on the
            // window just activated. One way: nothing waits for it.
            setupShortcut.call();
            result = "ok";
        }
        ran(a, result);
    }

    KWin.DBusCall {
        id: setupShortcut
        service: "org.kde.kglobalaccel"
        path: "/component/kwin"
        dbusInterface: "org.kde.kglobalaccel.Component"
        method: "invokeShortcut"
        arguments: ["Setup Window Shortcut"]
    }

    // The window went away under its pie (closed by its app or elsewhere):
    // nothing on the pie can act any more, so it closes.
    Connections {
        target: KWin.Workspace
        function onWindowRemoved(window) {
            if (scene.target && window === scene.target) {
                cp.dismiss();
            }
        }
    }

    // A category opens its items as a new level: report it like an opening.
    property int shownLevels: 0
    Connections {
        target: cp.controller
        function onChanged() {
            var n = cp.open ? cp.controller.levels.length : 0;
            if (n > scene.shownLevels && scene.shownLevels > 0) {
                scene.opened(scene.describe());
            }
            scene.shownLevels = n;
        }
    }

    // The pie's PieView. INTERIM: ContextPie does not forward closing and
    // closeFinished yet, so it is found among its children. With an engine
    // that has neither, the pie goes as soon as it closes.
    readonly property Item view: {
        for (var i = 0; i < cp.children.length; ++i) {
            if (cp.children[i].closeFinished !== undefined) {
                return cp.children[i];
            }
        }
        return null;
    }
    Connections {
        target: scene.view
        ignoreUnknownSignals: true
        function onCloseFinished() { scene.pieGone(); }
    }

    ContextPie {
        id: cp
        anchors.fill: parent
        visible: open || (scene.view !== null && scene.view.closing)
        onActivated: (path, actionType, args) => scene.run(actionType, args, undefined)
        onToggled: (path, checked, actionType, args) => scene.run(actionType, args, checked)
        onClosed: {
            scene.target = null;
            scene.pieClosed();
            if (!scene.view) {
                scene.pieGone();
            }
        }
    }
}
