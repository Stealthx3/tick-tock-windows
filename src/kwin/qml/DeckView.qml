// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The Alt+Tab deck (artbook rules 5.16 and 5.17; plate wov-alttab): the same
// groups as the overview, each a stack of cards. Each Tab flips one card: the
// selected window's title bar rises out of its group's stack, leans and turns
// amber, and stays behind the group's front window, which never moves. The
// order is KWin's own Alt+Tab order, most recent first, across every group.
//
// The deck reads KWin's TabBox model; KWin moves the selection on Tab and
// Shift+Tab and switches on releasing Alt. Q closes the raised window; Space
// asks for its window pie (case study p. 54).
import QtQuick
import org.kde.kwin as KWin
import org.kde.kwin.private.effects
import "actions.js" as Actions

FocusScope {
    id: deck
    focus: true

    // KWin's TabBox ClientModel and its current row.
    property var model: null
    property int currentIndex: -1
    property real speed: 1

    readonly property color amber: Look.accent // the active theme's accent
    property var order: []      // window ids, most recent first
    property var windows: []    // KWin windows in that order
    property var groups: []
    readonly property string selectedId: currentIndex >= 0 && currentIndex < order.length ? order[currentIndex] : ""

    readonly property bool pieOpen: pieLayer.pieOpen
    // The pie could not open here (a module is missing): reported instead.
    signal windowPieRequested(var window)
    signal pieEvent(string event, var data)
    signal hostActionRequested(var action)
    signal keyPressed(int key, string selected, bool found)

    function refresh() {
        var ids = [];
        if (model) {
            for (var r = 0; r < model.rowCount(); ++r) {
                ids.push(String(model.data(model.index(r, 0), Qt.UserRole + 5))); // ClientModel::WIdRole
            }
        }
        order = ids;
        var ws = [];
        var rank = {};
        for (var i = 0; i < ids.length; ++i) {
            var w = Actions.findWindow(KWin.Workspace, ids[i]);
            if (w) {
                ws.push(w);
                rank[ids[i]] = ids.length - i;
            }
        }
        windows = ws;
        groups = Shared.groups(ws, Shared.groupMode, rank);
    }

    function windowById(id) {
        for (var i = 0; i < windows.length; ++i) {
            if (Actions.idOf(windows[i]) === id) {
                return windows[i];
            }
        }
        return null;
    }

    onModelChanged: refresh()
    Component.onCompleted: refresh()
    Connections {
        target: Shared
        function onAppNamesChanged() { deck.refresh(); }
    }
    Connections {
        target: deck.model
        function onModelReset() { deck.refresh(); }
        function onRowsInserted() { deck.refresh(); }
        function onRowsRemoved() { deck.refresh(); }
    }

    Keys.onPressed: event => {
        var w = windowById(selectedId);
        keyPressed(event.key, selectedId, w !== null);
        if (event.key === Qt.Key_Q && w) {
            w.closeWindow();
            event.accepted = true;
        } else if (event.key === Qt.Key_Space && w) {
            if (!pieLayer.open(w, Qt.point(deck.width / 2, deck.height / 2))) {
                windowPieRequested(w);
            }
            event.accepted = true;
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Look.surface
        opacity: 0.55 // PLACEHOLDER: the overview's dim
    }

    // Not "layout": ExpoCell's own property of that name would shadow it.
    ExpoLayout {
        id: deckLayout
        anchors.fill: parent
        anchors.margins: 60
        placementMode: ExpoLayout.Rows

        Instantiator {
            model: deck.groups
            delegate: ExpoCell {
                id: cell
                required property var modelData
                readonly property var members: modelData.windows.map(deck.windowById).filter(function (w) { return w !== null; })
                readonly property var front: members.length > 0 ? members[0] : null
                layout: deckLayout
                persistentKey: modelData.key
                naturalX: front ? front.x - front.output.geometry.x : 0
                naturalY: front ? front.y - front.output.geometry.y : 0
                naturalWidth: front ? front.width : 100
                naturalHeight: front ? front.height * 1.15 : 100
                contentItem: GroupStack {
                    parent: cell
                    objectName: "group:" + cell.modelData.key
                    windows: cell.members
                    name: cell.modelData.name
                    kind: cell.modelData.kind
                    raisedId: deck.selectedId
                    speed: deck.speed
                }
            }
            onObjectAdded: (index, object) => object.parent = deckLayout
            onObjectRemoved: (index, object) => object.parent = null
        }
    }

    // For tests: where the groups landed, once the layout has settled.
    function cells() {
        var out = [];
        var kids = deckLayout.children;
        for (var i = 0; i < kids.length; ++i) {
            var c = kids[i].contentItem;
            if (c && c.objectName.indexOf("group:") === 0) {
                var p = c.mapToItem(deck, 0, 0);
                out.push({ key: c.objectName.substring(6), rect: [Math.round(p.x), Math.round(p.y), Math.round(c.width), Math.round(c.height)] });
            }
        }
        return { layout: [Math.round(deckLayout.x), Math.round(deckLayout.y), Math.round(deckLayout.width), Math.round(deckLayout.height)], cells: out };
    }
    Timer {
        interval: 300
        running: deck.visible && deck.groups.length > 0
        onTriggered: deck.pieEvent("deck-cells", deck.cells())
    }

    // The window pie on the raised card (case study p. 54: Space opens it).
    WindowPieLayer {
        id: pieLayer
        anchors.fill: parent
        z: 1000
        onOpened: info => deck.pieEvent("window-pie-opened", info)
        onRan: (action, result) => deck.pieEvent("action", { type: action.type, window: action.window, side: action.side || "", checked: action.checked, result: result, from: "deck" })
        onClosed: deck.pieEvent("window-pie-closed", {})
        onUngroup: window => Shared.ungroup(Actions.idOf(window))
        onHostAction: action => deck.hostActionRequested(action)
    }
}
