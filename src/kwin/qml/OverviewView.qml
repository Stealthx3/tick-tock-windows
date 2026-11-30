// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The window overview on one screen (artbook rules 5.13 to 5.18; plates
// wov-tray, wov-spread, wov-group): every window, gathered into groups, laid
// out in the spirit of Exposé. Started from KWin's Overview effect: the group
// cells are placed by KWin's own ExpoLayout (org.kde.kwin.private.effects), as
// KWin's WindowHeap.qml places window cells.
//
// - Choosing a group with one window switches to it; a tile set comes back as
//   one unit; any other group spreads into its windows, most recent first,
//   and the other groups shrink to a row of small stacks below (plate wov-spread).
// - The switch at the top changes the group mode; typing filters (plate wov-tray).
// - Right-click, or press and hold, on a window asks for its window pie (rule 5.18).
//
// Values marked PLACEHOLDER are not given by a design document.
import QtQuick
import org.kde.kwin as KWin
import org.kde.kwin.private.effects
import "actions.js" as Actions

FocusScope {
    id: view
    focus: true

    // Set by the effect.
    property var effect: null
    property var screen: null
    property real speed: 1

    property var windows: []
    property var groups: []
    property string spreadKey: ""
    property int aimedIndex: 0
    property string filterText: ""

    readonly property color amber: "#FFB23F"
    readonly property var spreadGroup: {
        for (var i = 0; i < groups.length; ++i) {
            if (groups[i].key === spreadKey) {
                return groups[i];
            }
        }
        return null;
    }

    // The pie could not open here (a module is missing): the effect reports it.
    signal windowPieRequested(var window, point position)
    signal pieEvent(string event, var data)
    signal hostActionRequested(var action)
    signal done()

    // Group with… (window pie, Move to…): the window waiting for the group it
    // joins; the next group picked is the target.
    property string pendingGroupWith: ""

    function openWindowPie(window, position) {
        if (!pieLayer.open(window, position)) {
            windowPieRequested(window, position);
        }
    }

    function refresh() {
        windows = Shared.shownWindows(screen, KWin.Workspace.currentDesktop);
        groups = Shared.groups(windows);
        if (spreadKey !== "" && !spreadGroup) {
            spreadKey = "";
        }
        aimedIndex = Math.max(0, Math.min(aimedIndex, groups.length - 1));
    }

    function windowById(id) {
        for (var i = 0; i < windows.length; ++i) {
            if (Actions.idOf(windows[i]) === id) {
                return windows[i];
            }
        }
        return null;
    }

    function groupWindows(group) {
        return group ? group.windows.map(windowById).filter(function (w) { return w !== null; }) : [];
    }

    function matches(group) {
        if (filterText === "") {
            return true;
        }
        var f = filterText.toLowerCase();
        return groupWindows(group).some(function (w) {
            return w.caption.toLowerCase().indexOf(f) >= 0 || Shared.appName(w).toLowerCase().indexOf(f) >= 0;
        });
    }

    function switchTo(window) {
        Actions.activate(KWin.Workspace, window);
        done();
    }

    function pickGroup(group) {
        if (pendingGroupWith !== "") {
            var joining = pendingGroupWith;
            pendingGroupWith = "";
            Shared.regroup(joining, group.key, windows);
            pieEvent("grouped", { window: joining, target: group.key });
            return;
        }
        var ws = groupWindows(group);
        if (ws.length === 0) {
            return;
        }
        if (group.kind === "tile-set") {
            Actions.restoreTileSet(KWin.Workspace, ws[0]);
            done();
        } else if (ws.length === 1) {
            switchTo(ws[0]);
        } else {
            spreadKey = group.key;
        }
    }

    function setMode(mode) {
        Shared.groupMode = mode;
        spreadKey = "";
        refresh();
    }

    // Where every group (or spread window) sits on screen, for the reports.
    function snapshot() {
        var cells = [];
        var layouts = [groupLayout, spreadLayout];
        for (var l = 0; l < layouts.length; ++l) {
            if (!layouts[l].visible) {
                continue;
            }
            var kids = layouts[l].children;
            for (var i = 0; i < kids.length; ++i) {
                var c = kids[i].contentItem;
                if (!c || c.objectName === "") {
                    continue;
                }
                var p = c.mapToGlobal(0, 0);
                cells.push({ key: c.objectName, windows: c.windows.map(Actions.idOf),
                             rect: [Math.round(p.x), Math.round(p.y), Math.round(c.width), Math.round(c.height)] });
            }
        }
        return { screen: screen ? screen.name : "", mode: Shared.groupMode, spread: spreadKey,
                 groups: groups.length, cells: cells };
    }
    Timer {
        id: settle
        interval: 400
        onTriggered: view.pieEvent("overview-view", view.snapshot())
    }
    onGroupsChanged: settle.restart()
    onSpreadKeyChanged: settle.restart()

    // Stall probe (docs/status.md, "The window pie inside KWin"): a 10 ms
    // timer on KWin's thread; the longest gap between its ticks shows whether
    // anything blocked that thread. Reported with every pie closing.
    property real lastTick: 0
    property real longestGap: 0
    Timer {
        interval: 10
        repeat: true
        running: true
        onTriggered: {
            var now = Date.now();
            if (view.lastTick > 0) {
                view.longestGap = Math.max(view.longestGap, now - view.lastTick);
            }
            view.lastTick = now;
        }
    }

    Component.onCompleted: refresh()
    Connections {
        target: KWin.Workspace
        function onWindowAdded() { view.refresh(); }
        function onWindowRemoved() { view.refresh(); }
    }
    Connections {
        target: Shared
        function onGroupModeChanged() { view.refresh(); }
        function onCustomGroupsChanged() { view.refresh(); }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            if (pendingGroupWith !== "") {
                pendingGroupWith = "";
            } else if (filterText !== "") {
                filterText = "";
            } else if (spreadKey !== "") {
                spreadKey = "";
            } else {
                done();
            }
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
            aimedIndex = Math.min(groups.length - 1, aimedIndex + 1);
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
            aimedIndex = Math.max(0, aimedIndex - 1);
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (groups[aimedIndex]) {
                pickGroup(groups[aimedIndex]);
            }
        } else if (event.key === Qt.Key_Backspace) {
            filterText = filterText.slice(0, -1);
        } else if (event.key === Qt.Key_Menu) {
            var g = groups[aimedIndex];
            var w = g ? windowById(g.windows[0]) : null;
            if (w) {
                openWindowPie(w, Qt.point(view.width / 2, view.height / 2));
            }
        } else if (event.text.length === 1 && event.text >= " " && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            filterText += event.text;
        } else {
            return;
        }
        event.accepted = true;
    }

    // The desktop, dimmed behind the overview. PLACEHOLDER dim.
    KWin.DesktopBackground {
        anchors.fill: parent
        activity: KWin.Workspace.currentActivity
        desktop: KWin.Workspace.currentDesktop
        outputName: view.screen ? view.screen.name : ""
    }
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: 0.55
    }
    MouseArea {
        anchors.fill: parent
        onClicked: view.spreadKey !== "" ? (view.spreadKey = "") : view.done()
    }

    // The group mode switch (plate wov-tray). Labels from the case study, p. 54.
    Row {
        id: modeSwitch
        anchors.top: parent.top
        anchors.topMargin: 24
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 28
        Repeater {
            model: [["app", "By app"], ["tile-sets", "Tile sets"], ["custom", "Custom"], ["ungrouped", "Ungrouped"]]
            delegate: Column {
                required property var modelData
                spacing: 4
                Text {
                    text: modelData[1]
                    color: "white"
                    font.pixelSize: 15
                    MouseArea { anchors.fill: parent; onClicked: view.setMode(modelData[0]) }
                }
                Rectangle {
                    width: parent.width; height: 3; radius: 1.5
                    color: view.amber
                    visible: Shared.groupMode === modelData[0]
                }
            }
        }
    }
    // The search plate under the switch (motion studies, ovtray).
    Rectangle {
        anchors.top: modeSwitch.bottom
        anchors.topMargin: 10
        anchors.horizontalCenter: parent.horizontalCenter
        visible: view.filterText !== ""
        width: Math.max(160, filterLabel.implicitWidth + 32)
        height: filterLabel.implicitHeight + 14
        radius: height / 2
        color: Qt.rgba(1, 1, 1, 0.12)
        Text { id: filterLabel; anchors.centerIn: parent; color: "white"; text: view.filterText }
    }

    // The groups, placed by KWin's ExpoLayout.
    ExpoLayout {
        id: groupLayout
        anchors.fill: parent
        anchors.topMargin: 90
        anchors.bottomMargin: view.spreadKey !== "" ? parent.height * 0.75 : 40
        anchors.leftMargin: 40
        anchors.rightMargin: 40
        placementMode: ExpoLayout.Rows
        visible: view.spreadKey === ""

        Instantiator {
            model: view.spreadKey === "" ? view.groups : []
            delegate: ExpoCell {
                id: cell
                required property var modelData
                required property int index
                readonly property var members: view.groupWindows(modelData)
                readonly property var front: members.length > 0 ? members[0] : null
                layout: groupLayout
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
                    aimed: view.aimedIndex === cell.index
                    dimmed: !view.matches(cell.modelData)
                    speed: view.speed
                    objectName: "group:" + cell.modelData.key
                    onClicked: (window, button) => {
                        if (button === Qt.RightButton) {
                            view.openWindowPie(window, mapToItem(view, width / 2, height / 2));
                        } else {
                            view.pickGroup(cell.modelData);
                        }
                    }
                    onPressAndHold: window => view.openWindowPie(window, mapToItem(view, width / 2, height / 2))
                }
            }
            onObjectAdded: (index, object) => object.parent = groupLayout
            onObjectRemoved: (index, object) => object.parent = null
        }
    }

    // A spread group: its windows in a row, most recent first (plate wov-spread).
    ExpoLayout {
        id: spreadLayout
        anchors.fill: parent
        anchors.topMargin: 90
        anchors.bottomMargin: parent.height * 0.25
        anchors.leftMargin: 40
        anchors.rightMargin: 40
        placementMode: ExpoLayout.Rows
        visible: view.spreadKey !== ""

        Instantiator {
            model: view.spreadGroup ? view.groupWindows(view.spreadGroup) : []
            delegate: ExpoCell {
                id: wcell
                required property var modelData
                layout: spreadLayout
                persistentKey: Actions.idOf(modelData)
                naturalX: modelData.x - modelData.output.geometry.x
                naturalY: modelData.y - modelData.output.geometry.y
                naturalWidth: modelData.width
                naturalHeight: modelData.height
                contentItem: GroupStack {
                    parent: wcell
                    windows: [wcell.modelData]
                    name: wcell.modelData.caption
                    speed: view.speed
                    objectName: "window:" + Actions.idOf(wcell.modelData)
                    onClicked: (window, button) => {
                        if (button === Qt.RightButton) {
                            view.openWindowPie(window, mapToItem(view, width / 2, height / 2));
                        } else {
                            view.switchTo(window);
                        }
                    }
                    onPressAndHold: window => view.openWindowPie(window, mapToItem(view, width / 2, height / 2))
                }
            }
            onObjectAdded: (index, object) => object.parent = spreadLayout
            onObjectRemoved: (index, object) => object.parent = null
        }
    }

    // The other groups, shrunk to a row of small stacks below (plate wov-spread).
    Row {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 30
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 24
        visible: view.spreadKey !== ""
        Repeater {
            model: view.spreadKey !== "" ? view.groups.filter(function (g) { return g.key !== view.spreadKey; }) : []
            delegate: GroupStack {
                required property var modelData
                width: 160
                height: 120
                windows: view.groupWindows(modelData)
                name: modelData.name
                kind: modelData.kind
                speed: view.speed
                onClicked: (window, button) => view.pickGroup(modelData)
            }
        }
    }

    // The window pie, over everything else in the overview (rule 5.18).
    WindowPieLayer {
        id: pieLayer
        anchors.fill: parent
        z: 1000
        onOpened: info => {
            view.longestGap = 0;
            view.lastTick = 0;
            view.pieEvent("window-pie-opened", info);
        }
        onRan: (action, result) => view.pieEvent("action", { type: action.type, window: action.window, side: action.side || "", checked: action.checked, result: result, from: "overview" })
        onClosed: {
            view.pieEvent("window-pie-closed", { longestGap: Math.round(view.longestGap) });
            view.forceActiveFocus();
            view.refresh();
        }
        onGroupWith: window => {
            view.setMode("custom");
            view.pendingGroupWith = Actions.idOf(window);
            view.pieEvent("group-with", { window: view.pendingGroupWith });
        }
        onUngroup: window => {
            Shared.ungroup(Actions.idOf(window));
            view.pieEvent("ungrouped", { window: Actions.idOf(window) });
        }
        onHostAction: action => view.hostActionRequested(action)
    }
}
