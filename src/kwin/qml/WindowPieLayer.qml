// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The window pie inside the overview and the Alt+Tab deck (rule 5.18), behind
// a guard. KWin's QML engine loads Tick-Tock's Qt-only modules for it
// (org.ticktock.windows, org.ticktock.contextpies and through it the pie
// engine, controls and input): the maintainer's decision of 2026-11-30. They
// load on the first request, and when one is missing or fails to load, open()
// returns false and the caller falls back to reporting the request.
import QtQuick

Item {
    id: layer

    readonly property bool pieOpen: loader.item !== null && loader.item.pieOpen
    // "", "ready", "unavailable" (a module missing or failing to load).
    readonly property string state: loader.status === Loader.Ready ? (loader.item.available ? "ready" : "unavailable")
                                   : loader.status === Loader.Error ? "unavailable" : ""

    signal opened(var info)
    signal ran(var action, string result)
    signal closed()
    signal gone() // the close motion has played
    signal groupWith(var window)
    signal ungroup(var window)
    signal hostAction(var action)

    /// Opens the window pie for a KWin window at `position` (in this item).
    /// False when the pie cannot open here.
    function open(window, position) {
        loader.active = true;
        if (loader.status !== Loader.Ready || !loader.item.available) {
            return false;
        }
        return loader.item.openFor(window, position);
    }

    function dismiss() {
        if (loader.item) {
            loader.item.dismiss();
        }
    }

    Loader {
        id: loader
        anchors.fill: parent
        active: false
        asynchronous: false
        source: Qt.resolvedUrl("WindowPieInScene.qml")
        focus: true
    }
    Connections {
        target: loader.item
        ignoreUnknownSignals: true
        function onOpened(info) { layer.opened(info); }
        function onRan(action, result) { layer.ran(action, result); }
        function onPieClosed() { layer.closed(); }
        function onPieGone() { layer.gone(); }
        function onGroupWith(window) { layer.groupWith(window); }
        function onUngroup(window) { layer.ungroup(window); }
        function onHostAction(action) { layer.hostAction(action); }
    }
}
