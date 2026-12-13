// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The overview effect's side of the screen-reader mode: hands the windows,
// the Alt+Tab selection and Space to the host's list (org.ticktock.Windows).
// All calls are one way; nothing waits on KWin's thread.
import QtQuick
import org.kde.kwin as KWin

Item {
    id: bridge

    // The list was asked for and cannot be shown: open the overview instead.
    signal failed(string way)
    property string way: ""

    function show(source) {
        way = source;
        menus.active = true;
        var payload = Shared.readerPayload(menus.item);
        payload.source = source;
        payload.toggle = source === "shortcut";
        // The output the list goes on, chosen here: the host binds its
        // layer-shell surface to it before the surface is made, so the
        // surface is drawn at that output's own (fractional) scale.
        payload.screen = KWin.Workspace.activeScreen ? KWin.Workspace.activeScreen.name : "";
        // The list holds a Group with… from here; leaving it drops it, as
        // closing the overview does.
        Shared.pendingGroupWith = "";
        showCall.arguments = [JSON.stringify(payload)];
        showCall.call();
    }

    Loader {
        id: menus
        active: false
        source: Qt.resolvedUrl("ReaderMenus.qml")
    }
    KWin.DBusCall {
        id: showCall
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "ShowReader"
        onFailed: {
            Shared.screenReader = false;
            bridge.failed(bridge.way);
        }
    }
    KWin.DBusCall {
        id: aimCall
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "ReaderAim"
    }
    KWin.DBusCall {
        id: actionsCall
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "ReaderActions"
    }
    KWin.DBusCall {
        id: endCall
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "ReaderEndFlip"
    }

    property bool flipping: false // a flip the list stands in for
    Connections {
        target: Shared
        function onFlippingChanged() {
            if (!Shared.flipping && bridge.flipping) {
                bridge.flipping = false;
                endCall.call();
            }
        }
        function onFlipSelectedChanged() {
            if (bridge.flipping) {
                aimCall.arguments = [Shared.flipSelected];
                aimCall.call();
            }
        }
        // Q closed a window during the flip.
        function onFlipOrderChanged() {
            if (bridge.flipping) {
                bridge.show("alttab");
            }
        }
        // Space: the window's actions, which stay once the flip ends on it.
        function onFlipPie(id) {
            if (bridge.flipping) {
                actionsCall.arguments = [id];
                actionsCall.call();
                Shared.flipChoose(id);
            }
        }
    }
}
