// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The screen-reader list (src/host/ReaderList.qml): rows, what is said, and
// what each key runs. No KWin.
import QtQuick
import QtTest
import "../../src/host"

TestCase {
    id: test
    name: "ReaderList"
    when: windowShown
    width: 400
    height: 400

    ReaderList {
        id: list
        anchors.fill: parent
    }
    SignalSpy { id: ran; target: list; signalName: "run" }
    SignalSpy { id: said; target: list; signalName: "said" }
    SignalSpy { id: gone; target: list; signalName: "dismissed" }

    readonly property string menu: JSON.stringify({ menu: { items: [
        { id: "keep-on-top", label: "Keep on top", control: { type: "flip" }, checked: false,
          action: { type: "window.keep-on-top", args: { window: "{a}" } } },
        { id: "close", label: "Close", items: [
            { id: "close", label: "Close", control: { type: "pull" }, action: { type: "window.close", args: { window: "{a}" } } }
        ] }
    ] } })

    function data_(extra) {
        var d = { mode: "overview", groupMode: "app", pending: "", selected: "", groups: [
            { key: "app:alpha", kind: "app", name: "Alpha", nameKey: "app:alpha", windows: [
                { id: "{a}", title: "One", app: "Alpha", menu: menu }, { id: "{b}", title: "Two", app: "Alpha", menu: "" } ] },
            { key: "window:{c}", kind: "single", name: "Three", nameKey: "", windows: [ { id: "{c}", title: "Three", app: "Beta", menu: "" } ] }
        ] };
        return Object.assign(d, extra || {});
    }

    function init() {
        list.load(data_(), true);
        ran.clear();
        said.clear();
        gone.clear();
    }

    function lastSaid() {
        return said.signalArguments[said.count - 1][0];
    }

    function test_groupsAndWindowsAreSpoken() {
        compare(list.rows.length, 5); // a group, its two windows, one window, the mode
        list.key(Qt.Key_Down);
        compare(lastSaid(), "One, Alpha, in Alpha");
        list.key(Qt.Key_Up);
        compare(lastSaid(), "Alpha, group of 2 windows");
        list.key(Qt.Key_Up);
        compare(lastSaid(), "Group mode, By app");
        list.key(Qt.Key_Return);
        compare(ran.signalArguments[0][0].mode, "tile-sets");
    }

    function test_enterSwitches() {
        list.aimWindow("{c}");
        list.key(Qt.Key_Return);
        compare(ran.signalArguments[0][0].type, "window.activate");
        compare(ran.signalArguments[0][0].window, "{c}");
    }

    function test_actionsAndPullNeedsTwoPresses() {
        list.aimWindow("{a}");
        list.key(Qt.Key_Space);
        compare(list.levelName, "Actions for One");
        list.key(Qt.Key_Down);
        list.key(Qt.Key_Return); // into Close
        list.key(Qt.Key_Return);
        compare(ran.count, 0);
        compare(lastSaid(), "Press Enter again to Close");
        list.key(Qt.Key_Return);
        compare(ran.signalArguments[0][0].type, "window.close");
    }

    function test_flipSendsTheNewState() {
        verify(list.openActions("{a}"));
        compare(lastSaid(), "Actions for One. Keep on top, off");
        list.key(Qt.Key_Return);
        compare(ran.signalArguments[0][0].checked, true);
    }

    function test_pickingAGroupToJoin() {
        list.load(data_({ pending: "{c}" }), true);
        list.current = 0;
        list.key(Qt.Key_Return);
        compare(ran.signalArguments[0][0].type, "window.join-group");
        compare(ran.signalArguments[0][0].target, "app:alpha");
    }

    // An open list that becomes another one says so (Alt+Tab over the
    // overview's list, or over a window's actions); a refresh does not.
    function test_anOpenListSaysWhatItBecomes() {
        list.aimWindow("{b}");
        list.load(data_({ mode: "flip", selected: "{b}" }), false); // the row it was on
        compare(lastSaid(), "Switch windows. Two, Alpha, in Alpha");
        said.clear();
        list.load(data_({ mode: "flip", selected: "{b}" }), false);
        compare(said.count, 0);
        list.load(data_({ mode: "flip", selected: "{c}" }), false);
        compare(lastSaid(), "Three, Beta");
        verify(list.openActions("{a}"));
        list.load(data_({ mode: "flip", selected: "{c}" }), false);
        compare(lastSaid(), "Switch windows. Three, Beta");
        list.load(data_({ selected: "{c}" }), false);
        compare(lastSaid(), "Window overview. Three, Beta");
        said.clear();
        list.load(data_({ selected: "{c}" }), false);
        compare(said.count, 0);
    }

    // A group's name: from its row's actions, a window's, or F2.
    function test_renamingAGroup() {
        list.current = 0;
        list.key(Qt.Key_Right);
        compare(lastSaid(), "Actions for Alpha. Rename group Alpha");
        list.key(Qt.Key_Return);
        var field = findChild(list, "nameField");
        verify(field.activeFocus);
        compare(field.selectedText, "Alpha");
        compare(field.Accessible.name, "New name for Alpha");
        field.text = "Thesis";
        keyClick(Qt.Key_Return);
        compare(ran.signalArguments[0][0], { type: "overview.rename", key: "app:alpha", name: "Thesis" });
        compare(lastSaid(), "Renamed to Thesis");
        compare(list.inActions, false);
        verify(list.activeFocus);
    }
    function test_renamingCanBeLeft() {
        list.aimWindow("{a}");
        keyClick(Qt.Key_F2);
        verify(findChild(list, "nameField").activeFocus);
        keyClick(Qt.Key_X);
        keyClick(Qt.Key_Escape);
        compare(ran.count, 0);
        compare(gone.count, 0); // Esc left the field, not the list
        // A lone window's title is not a group's name.
        list.aimWindow("{c}");
        keyClick(Qt.Key_F2);
        compare(list.renaming, null);
        // A window's actions end with its group's name.
        list.aimWindow("{a}");
        list.key(Qt.Key_Space);
        compare(list.rows[list.rows.length - 1].label, "Rename group Alpha");
    }

    function test_escapeGoesBackThenCloses() {
        list.openActions("{a}");
        list.key(Qt.Key_Escape);
        compare(gone.count, 0);
        compare(list.levelName, "Windows");
        list.key(Qt.Key_Escape);
        compare(gone.count, 1);
    }

    // W-17: the theme's colours (or the system's), and long titles elided.
    function test_aimedRowInThemeColours() {
        list.key(Qt.Key_Down);
        var row = findChild(list, "row1");
        verify(row !== null);
        compare(String(row.color), String(list.colors.highlight));
        compare(String(findChild(row, "label").color), String(list.colors.highlightedText));
        compare(String(list.color), String(list.colors.window));
        var other = findChild(list, "row0");
        compare(String(findChild(other, "label").color), String(list.colors.windowText));
        verify(row.border.width >= 2);
    }

    function test_longTitlesAreElided() {
        var d = data_();
        d.groups[1].windows[0].title = "A very long title ".repeat(30);
        list.load(d, true);
        wait(50);
        var found = null;
        for (var i = 0; i < list.rows.length; ++i) {
            var row = findChild(list, "row" + i);
            var label = row ? findChild(row, "label") : null;
            if (label && label.truncated) {
                found = label;
                verify(label.x + label.width <= row.width);
            }
        }
        verify(found !== null, "the long title is elided");
    }
}
