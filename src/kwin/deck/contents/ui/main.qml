// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// Alt+Tab opens the window overview (artbook rule 5.15), and the cards flip
// inside it (rules 5.16 and 5.17; the maintainer, 2026-12-01). This KWin window
// switcher (TabBox) package draws nothing of its own: KWin's TabBox keeps what
// it does well (Alt held, Tab and Shift+Tab, the quick tap that switches
// without showing anything, switching on releasing Alt), and this package
// hands its state to the overview effect through Shared (one QML engine).
// Select it with [TabBox] LayoutName=ticktock-deck in kwinrc.
//
// While Alt is held KWin gives the keys and the pointer to this package's
// window, not to the overview, so the window covers the screen, invisible
// under the overview, and passes on what the overview needs: Q closes the
// raised window, Space opens its window pie, a click picks a window.
import QtQuick
import QtQuick.Window
import org.kde.kwin as KWin
import org.ticktock.windows.kwin as TT

KWin.TabBoxSwitcher {
    id: tabBox

    TT.Reporter { id: reporter }

    property var order: []      // window ids, KWin's Alt+Tab order
    readonly property string selectedId: currentIndex >= 0 && currentIndex < order.length ? order[currentIndex] : ""

    function readOrder() {
        var ids = [];
        if (model) {
            for (var r = 0; r < model.rowCount(); ++r) {
                ids.push(String(model.data(model.index(r, 0), Qt.UserRole + 5))); // ClientModel::WIdRole
            }
        }
        order = ids;
        TT.Shared.flipOrder = ids;
        TT.Shared.flipSelected = selectedId;
    }
    function reportGroups() {
        var ws = [];
        var rank = {};
        for (var i = 0; i < order.length; ++i) {
            var w = TT.Actions.findWindow(KWin.Workspace, order[i]);
            if (w) {
                ws.push(w);
                rank[order[i]] = order.length - i;
            }
        }
        reporter.send("deck-groups", { groups: TT.Shared.groups(ws, TT.Shared.groupMode, rank).map(function (g) {
            return { kind: g.kind, name: g.name, windows: g.windows };
        }) });
    }

    onVisibleChanged: {
        if (visible) {
            TT.Shared.fetchSpeeds();
            readOrder();
            TT.Shared.flipping = true;
            reportGroups();
        } else {
            TT.Shared.flipping = false;
        }
        reporter.send(visible ? "deck-opened" : "deck-closed", { count: tabBox.model ? tabBox.model.rowCount() : 0 });
    }
    onCurrentIndexChanged: {
        // Read here, not from selectedId: its binding may not have caught up
        // when this handler runs.
        var selected = currentIndex >= 0 && currentIndex < order.length ? order[currentIndex] : "";
        TT.Shared.flipSelected = selected;
        if (visible) {
            reporter.send("deck-flip", { index: currentIndex, window: selected });
        }
    }
    Connections {
        target: tabBox.model
        function onModelReset() { tabBox.readOrder(); }
        function onRowsInserted() { tabBox.readOrder(); }
        function onRowsRemoved() { tabBox.readOrder(); }
    }
    // The overview asks to end the flip on a window: a click on it, or Space,
    // whose pie then stays in the overview (decision 25).
    Connections {
        target: TT.Shared
        function onFlipChoose(id) {
            var i = tabBox.order.indexOf(id);
            if (tabBox.visible && i >= 0) {
                tabBox.model.activate(i); // activates it and closes the TabBox
            }
        }
    }

    // The switcher's item, declared directly so that it is a QObject child of
    // the switcher: KWin finds the window with findChild() to hand it the keys.
    Window {
        id: bridge
        visible: tabBox.visible
        flags: Qt.BypassWindowManagerHint | Qt.FramelessWindowHint
        color: "transparent"
        x: tabBox.screenGeometry.x
        y: tabBox.screenGeometry.y
        width: tabBox.screenGeometry.width
        height: tabBox.screenGeometry.height
        // Qt Quick delivers keys only to the active window's focus item.
        onVisibleChanged: if (visible) requestActivate()

        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: event => {
                var w = TT.Actions.findWindow(KWin.Workspace, tabBox.selectedId);
                reporter.send("deck-key", { key: event.key, selected: tabBox.selectedId, found: w !== null });
                if (event.key === Qt.Key_Q && w) {
                    w.closeWindow();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Space && w) {
                    TT.Shared.flipPie(tabBox.selectedId);
                    event.accepted = true;
                }
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => TT.Shared.flipClick(Qt.point(bridge.x + mouse.x, bridge.y + mouse.y), mouse.button)
            }
        }
    }
}
