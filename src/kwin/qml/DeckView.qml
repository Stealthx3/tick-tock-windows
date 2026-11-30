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

    readonly property color amber: "#FFB23F"
    property var order: []      // window ids, most recent first
    property var windows: []    // KWin windows in that order
    property var groups: []
    readonly property string selectedId: currentIndex >= 0 && currentIndex < order.length ? order[currentIndex] : ""

    signal windowPieRequested(var window)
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
            windowPieRequested(w);
            event.accepted = true;
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: 0.55 // PLACEHOLDER: the overview's dim
    }

    ExpoLayout {
        id: layout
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
                layout: layout
                persistentKey: modelData.key
                naturalX: front ? front.x - front.output.geometry.x : 0
                naturalY: front ? front.y - front.output.geometry.y : 0
                naturalWidth: front ? front.width : 100
                naturalHeight: front ? front.height * 1.15 : 100
                contentItem: GroupStack {
                    parent: cell
                    windows: cell.members
                    name: cell.modelData.name
                    kind: cell.modelData.kind
                    raisedId: deck.selectedId
                    speed: deck.speed
                }
            }
            onObjectAdded: (index, object) => object.parent = layout
            onObjectRemoved: (index, object) => object.parent = null
        }
    }
}
