// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// A group's name, wherever it shows in the overview. One click edits it in
// place (plate wov-group; the approved design of 2026-12-15, point 3): Enter
// or a click elsewhere keeps the new name, Esc the old one, and an empty field
// brings the automatic name back. A window's own title is not a group's name:
// it is only shown, and a click on it does what a click on the window does.
import QtQuick

Item {
    id: label

    property string text: ""
    property color color: Look.label
    property real pixelSize: 15
    property int weight: Font.DemiBold
    // The most room there is for the name, or for its field.
    property real available: 400
    property bool renameable: false
    property bool editing: false
    // What was typed so far, kept by the overview while the groups refresh.
    property string draft: text
    readonly property bool hovered: hover.containsMouse && renameable && !editing
    readonly property alias input: field
    // In Sora Light, Ember's display face (the maintainer, 2026-12-26: the
    // window overview's group names), where it is installed; else the system
    // font at `weight` as before. Sora by its style name: Ubuntu's fonts-sora
    // carries wrong weights (tick-tock-themes docs/fonts.md).
    readonly property bool sora: Qt.fontFamilies().indexOf("Sora") >= 0

    signal clicked()
    signal typed(string text)
    signal kept(string text)
    signal canceled()
    signal undo() // Ctrl+Z with nothing typed yet

    // The field's room around the text, and the pencil's beside the name.
    readonly property real padding: 10
    implicitWidth: Math.min(available, editing ? Math.max(96, sizer.implicitWidth + 2 * padding + 6)
                                               : shown.implicitWidth + (hovered ? 18 : 0))
    implicitHeight: shown.implicitHeight
    width: implicitWidth
    height: implicitHeight

    Text {
        id: shown
        visible: !label.editing
        width: Math.min(implicitWidth, label.width - (label.hovered ? 18 : 0))
        elide: Text.ElideRight
        font.pixelSize: label.pixelSize
        font.family: label.sora ? "Sora" : Qt.application.font.family
        font.styleName: label.sora ? "Light" : ""
        font.weight: label.sora ? Font.Light : label.weight
        color: label.hovered ? Look.accent : label.color
        text: label.text
    }
    // Under the pointer: a dashed line and a pencil say it can be edited.
    Row {
        visible: label.hovered
        y: shown.height - 1
        spacing: 3
        clip: true
        width: shown.width
        Repeater {
            model: label.hovered ? Math.ceil(shown.width / 6) : 0
            Rectangle { width: 3; height: 1.5; color: Look.accent }
        }
    }
    Text {
        visible: label.hovered
        anchors.left: shown.right
        anchors.leftMargin: 5
        anchors.verticalCenter: shown.verticalCenter
        font.pixelSize: label.pixelSize * 0.85
        color: Look.accent
        text: "✎" // PLACEHOLDER glyph: a pencil
    }
    MouseArea {
        id: hover
        anchors.fill: parent
        anchors.margins: -3
        enabled: !label.editing
        hoverEnabled: label.renameable
        cursorShape: label.renameable ? Qt.IBeamCursor : Qt.ArrowCursor
        onClicked: label.clicked()
    }

    Rectangle {
        visible: label.editing
        anchors.fill: parent
        anchors.topMargin: -4
        anchors.bottomMargin: -4
        radius: height / 2
        antialiasing: true
        color: Look.dim
        border.width: 1.5
        border.color: Look.accent
        clip: true
        // Keys the field does not use stay here: the arrows must not step the
        // aim behind it.
        Keys.onPressed: event => event.accepted = true
        Keys.onReleased: event => event.accepted = true
        TextInput {
            id: field
            anchors.fill: parent
            anchors.leftMargin: label.padding
            anchors.rightMargin: label.padding
            clip: true
            enabled: label.editing // a hidden field must not keep the keyboard
            verticalAlignment: TextInput.AlignVCenter
            font.pixelSize: label.pixelSize
            font.family: label.sora ? "Sora" : Qt.application.font.family
            font.styleName: label.sora ? "Light" : ""
            font.weight: label.sora ? Font.Light : label.weight
            color: Look.label
            // The theme's selection, not Qt's default (LW-25).
            selectionColor: Look.accent
            selectedTextColor: Look.onAccent
            selectByMouse: true
            onTextEdited: label.typed(text)
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    event.accepted = true;
                    label.kept(text);
                } else if (event.key === Qt.Key_Escape) {
                    event.accepted = true;
                    label.canceled();
                } else if (event.key === Qt.Key_Z && (event.modifiers & Qt.ControlModifier) && text === label.text) {
                    event.accepted = true;
                    label.undo();
                }
            }
        }
    }
    Text {
        id: sizer
        visible: false
        font: field.font
        text: field.text
    }

    function begin() {
        field.text = draft;
        if (draft === text) {
            field.selectAll();
        }
        field.forceActiveFocus();
    }
    onEditingChanged: if (editing) begin()
    Component.onCompleted: if (editing) begin()
}
