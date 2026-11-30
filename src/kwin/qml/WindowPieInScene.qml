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
    signal groupWith(var window)
    signal ungroup(var window)
    signal newWindow(var action)

    function openFor(window, position) {
        var json = TTW.WindowPie.document(Shared.pieState(window));
        if (json === "") {
            return false;
        }
        target = window;
        if (!cp.openMenu(json, position.x, position.y)) {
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
            window: target ? Actions.idOf(target) : "",
            hub: cp.controller.hubLabel,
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
        case "window.new-window":
            newWindow(a);
            return;
        }
        ran(a, Actions.run(KWin.Workspace, a));
    }

    ContextPie {
        id: cp
        anchors.fill: parent
        visible: open
        onActivated: (path, actionType, args) => scene.run(actionType, args, undefined)
        onToggled: (path, checked, actionType, args) => scene.run(actionType, args, checked)
        onClosed: {
            scene.target = null;
            scene.pieClosed();
        }
    }
}
