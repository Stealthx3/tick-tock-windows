// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The interim screen-reader mode (docs/decisions.md, 2026-12-03): while a
// screen reader runs, this list stands in for the window overview and Alt+Tab,
// which live inside KWin where no screen reader reaches. It follows the pie
// engine's slice convention (its docs/accessibility.md): a Pane "Pie menu",
// each level a popup menu, each row a menu item, and the aim announced.
// Qt Quick only; the program passes the windows in and runs the actions.
// PLACEHOLDER look: the design documents draw no such list.
import QtQuick

Rectangle {
    id: list

    // From the KWin side: {mode: "overview"|"flip", groupMode, pending,
    // selected, groups: [{key, kind, name, nameKey, windows: [{id, title, app, menu}]}]}
    // where menu is the window pie's document ("" without it).
    property var payload: ({ groups: [] })
    // The levels opened below the top one: [{name, rows}].
    property var stack: []
    property var rows: []
    property int current: 0
    readonly property bool inActions: stack.length > 0
    readonly property string levelName: inActions ? stack[stack.length - 1].name : qsTr("Windows")
    property string confirming: ""
    // The group whose name is being typed, or null.
    property var renaming: null

    signal run(var action)      // a window action (org.ticktock.Windows.RunAction)
    signal dismissed()
    signal said(string text)    // what was just announced, for the tests

    // The active theme's colours (tick-tock-themes' ThemePalette), or the
    // system palette where the themes module is missing.
    property QtObject themed: null
    SystemPalette { id: system; colorGroup: SystemPalette.Active }
    readonly property QtObject colors: themed ?? system
    Component.onCompleted: {
        try {
            themed = Qt.createQmlObject("import org.ticktock.themes\nThemePalette {}", list, "TickTockReaderPalette");
        } catch (e) {
            themed = null; // the system palette
        }
    }

    readonly property var modes: ["app", "tile-sets", "custom", "ungrouped"]
    readonly property var modeNames: [qsTr("By app"), qsTr("Tile sets"), qsTr("Custom"), qsTr("Ungrouped")]

    function topRows() {
        var out = [];
        var gs = payload.groups || [];
        for (var i = 0; i < gs.length; ++i) {
            var g = gs[i];
            if (g.windows.length > 1) {
                out.push({ kind: "group", label: g.name, detail: qsTr("group of %1 windows").arg(g.windows.length), group: g });
            }
            for (var j = 0; j < g.windows.length; ++j) {
                var w = g.windows[j];
                out.push({ kind: "window", label: w.title || w.app,
                           detail: g.windows.length > 1 ? qsTr("%1, in %2").arg(w.app).arg(g.name) : w.app,
                           group: g, window: w });
            }
        }
        if (payload.mode !== "flip") {
            var m = Math.max(0, modes.indexOf(payload.groupMode));
            out.push({ kind: "mode", label: qsTr("Group mode"), detail: modeNames[m], next: modes[(m + 1) % modes.length] });
        }
        return out;
    }

    function itemRows(items) {
        return items.map(function (it) {
            var detail = [];
            if (it.control && it.control.type === "flip") {
                detail.push(it.checked ? qsTr("on") : qsTr("off"));
            }
            if (it.items && it.items.length > 0) {
                detail.push(qsTr("submenu"));
            }
            if (it.enabled === false) {
                detail.push(qsTr("unavailable"));
            }
            return { kind: "item", label: it.label, detail: detail.join(", "), item: it };
        });
    }

    function windowRowIndex(id) {
        for (var i = 0; i < rows.length; ++i) {
            if (rows[i].kind === "window" && rows[i].window.id === id) {
                return i;
            }
        }
        return -1;
    }

    function spoken(row) {
        if (!row) {
            return levelName;
        }
        return row.detail ? row.label + ", " + row.detail : row.label;
    }

    function say(text) {
        list.Accessible.announce(text);
        said(text);
    }

    function aim(index) {
        if (rows.length === 0) {
            return;
        }
        current = (index + rows.length) % rows.length;
        confirming = "";
        view.positionViewAtIndex(current, ListView.Contain);
        say(spoken(rows[current]));
    }

    /// What the list is for, as it is announced.
    function heading(data) {
        return data.pending ? qsTr("Pick a group to join") : data.mode === "flip" ? qsTr("Switch windows") : qsTr("Window overview");
    }

    /// A new list from the KWin side. It says what the list is when it opens,
    /// and when an open list becomes another one: Alt+Tab over the overview's
    /// list, or over a window's actions.
    function load(data, opening) {
        var changed = opening || inActions || heading(data) !== heading(payload);
        var before = !opening && rows[current] && rows[current].window ? rows[current].window.id : "";
        if (renaming) {
            renaming = null;
            list.forceActiveFocus();
        }
        payload = data;
        stack = [];
        rows = topRows();
        var at = windowRowIndex(data.selected || before);
        current = at >= 0 ? at : 0;
        confirming = "";
        if (changed) {
            say(heading(data) + ". " + spoken(rows[current]));
        } else if (data.mode === "flip" && rows[current] && rows[current].window && rows[current].window.id !== before) {
            say(spoken(rows[current])); // the selection moved with the refresh
        }
    }

    function aimWindow(id) {
        var at = windowRowIndex(id);
        if (!inActions && at >= 0 && at !== current) {
            aim(at);
        }
    }

    function push(name, items) {
        stack = stack.concat([{ name: name, rows: rows, current: current }]);
        rows = itemRows(items);
        current = 0;
        confirming = "";
        say(name + ". " + spoken(rows[0]));
    }

    function back() {
        if (!inActions) {
            dismissed();
            return;
        }
        var level = stack[stack.length - 1];
        stack = stack.slice(0, -1);
        rows = level.rows;
        aim(level.current);
    }

    /// The window pie's categories for the window, as a level of the list.
    function openActions(id) {
        var at = windowRowIndex(id);
        if (at < 0) {
            return false;
        }
        current = at;
        var w = rows[at].window;
        var items = [];
        try {
            items = JSON.parse(w.menu).menu.items || [];
        } catch (e) {
        }
        if (items.length === 0) {
            say(qsTr("No actions available"));
            return false;
        }
        push(qsTr("Actions for %1").arg(w.title || w.app), items.concat(renameItems(rows[at].group)));
        return true;
    }

    /// A group's one action: its name (the overview's click on it).
    function renameItems(group) {
        return group && group.nameKey ? [{ label: qsTr("Rename group %1").arg(group.name), rename: group }] : [];
    }
    function beginRename(group) {
        renaming = group;
        nameField.text = group.name;
        nameField.selectAll();
        nameField.forceActiveFocus();
        say(qsTr("Type a new name for %1, then press Enter. Escape keeps the old one.").arg(group.name));
    }
    function endRename(keep) {
        var group = renaming;
        renaming = null;
        list.forceActiveFocus();
        while (inActions) {
            back();
        }
        if (keep && nameField.text !== group.name) {
            // Said first: running an action closes the list, which opens again
            // with the new name.
            say(nameField.text.trim() !== "" ? qsTr("Renamed to %1").arg(nameField.text) : qsTr("The automatic name is back"));
            run({ type: "overview.rename", key: group.nameKey, name: nameField.text });
        }
    }

    function activate() {
        var row = rows[current];
        if (!row) {
            return;
        }
        if (row.kind === "item") {
            var it = row.item;
            if (it.rename) {
                beginRename(it.rename);
            } else if (it.enabled === false) {
                say(spoken(row));
            } else if (it.items && it.items.length > 0) {
                push(it.label, it.items);
            } else if (it.action) {
                // A pull slice never runs on one press (the engine's rule).
                if (it.control && it.control.type === "pull" && confirming !== it.id) {
                    confirming = it.id;
                    say(qsTr("Press Enter again to %1").arg(it.label));
                    return;
                }
                var a = { type: it.action.type };
                for (var k in it.action.args) {
                    a[k] = it.action.args[k];
                }
                if (it.control && it.control.type === "flip") {
                    a.checked = !it.checked;
                }
                run(a);
            }
        } else if (row.kind === "mode") {
            run({ type: "overview.mode", mode: row.next });
        } else if (payload.pending) {
            run({ type: "window.join-group", window: payload.pending, target: row.group.key });
        } else {
            var id = row.kind === "window" ? row.window.id : row.group.windows[0].id;
            run({ type: row.kind === "group" && row.group.kind === "tile-set" ? "window.restore-tile-set" : "window.activate", window: id });
        }
    }

    function key(k) {
        if (k === Qt.Key_Down || k === Qt.Key_Tab) {
            aim(current + 1);
        } else if (k === Qt.Key_Up || k === Qt.Key_Backtab) {
            aim(current - 1);
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            activate();
        } else if (k === Qt.Key_Right || k === Qt.Key_Space || k === Qt.Key_Menu) {
            var row = rows[current];
            if (row && row.kind === "window") {
                openActions(row.window.id);
            } else if (row && row.kind === "group" && renameItems(row.group).length > 0) {
                push(qsTr("Actions for %1").arg(row.group.name), renameItems(row.group));
            } else if (row && row.kind === "item" && row.item.items) {
                activate();
            }
        } else if (k === Qt.Key_F2) {
            var named = rows[current] ? rows[current].group : null;
            if (named && named.nameKey) {
                beginRename(named);
            }
        } else if (k === Qt.Key_Left || k === Qt.Key_Backspace) {
            if (inActions) {
                back();
            }
        } else if (k === Qt.Key_Escape) {
            back();
        } else {
            return false;
        }
        return true;
    }

    color: colors.window
    focus: true
    Accessible.role: Accessible.Pane
    Accessible.name: qsTr("Pie menu")
    Keys.onPressed: event => event.accepted = list.key(event.key)

    Item {
        anchors.fill: parent
        anchors.margins: 24
        Accessible.role: Accessible.PopupMenu
        Accessible.name: list.levelName

        // A group's new name (Rename group, F2).
        Rectangle {
            id: naming
            visible: list.renaming !== null
            width: parent.width
            height: visible ? nameField.implicitHeight + 20 : 0
            radius: 4
            color: list.colors.base
            border.width: 2
            border.color: list.colors.highlight
            TextInput {
                id: nameField
                objectName: "nameField"
                anchors.fill: parent
                anchors.margins: 10
                enabled: list.renaming !== null
                font.pixelSize: 18
                color: list.colors.text
                selectionColor: list.colors.highlight
                selectedTextColor: list.colors.highlightedText
                Accessible.role: Accessible.EditableText
                Accessible.name: list.renaming ? qsTr("New name for %1").arg(list.renaming.name) : ""
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        event.accepted = true;
                        list.endRename(true);
                    } else if (event.key === Qt.Key_Escape) {
                        event.accepted = true;
                        list.endRename(false);
                    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
                        event.accepted = true; // the list waits
                    }
                }
            }
        }

        ListView {
            id: view
            anchors.fill: parent
            anchors.topMargin: naming.height + (naming.visible ? 12 : 0)
            model: list.rows
            clip: true
            currentIndex: list.current
            keyNavigationEnabled: false
            delegate: Rectangle {
                id: delegate
                required property var modelData
                required property int index
                readonly property bool aimed: index === list.current
                objectName: "row" + index
                width: ListView.view.width
                height: label.implicitHeight + 16
                // The aimed row in the theme's highlight, with a 2 px outline
                // of it (a focus indicator, WCAG 2.2: 3:1 against the list).
                color: aimed ? list.colors.highlight : "transparent"
                radius: 4
                border.width: aimed ? 2 : 0
                border.color: list.colors.highlight
                Accessible.role: Accessible.MenuItem
                Accessible.name: modelData.label
                Accessible.description: modelData.detail
                Accessible.selectable: true
                Accessible.selected: aimed
                Accessible.focusable: true
                Accessible.focused: aimed
                Accessible.onPressAction: {
                    list.current = delegate.index;
                    list.activate();
                }
                Text {
                    id: label
                    objectName: "label"
                    anchors.verticalCenter: parent.verticalCenter
                    x: 12
                    width: parent.width - 24
                    elide: Text.ElideRight
                    color: delegate.aimed ? list.colors.highlightedText : list.colors.windowText
                    font.pixelSize: 18
                    text: list.spoken(delegate.modelData)
                    Accessible.ignored: true
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        list.aim(delegate.index);
                        list.activate();
                    }
                }
            }
        }
    }
}
