// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// One group of the window overview: a stack of windows with their title bars
// peeking out above the front one (artbook rule 5.14). In the Alt+Tab deck the
// raised card's title bar rises out of the stack, leans and turns amber, and
// stays behind the front window, which never moves (rule 5.17).
//
// Values marked PLACEHOLDER are not given by a design document.
import QtQuick
import org.kde.kwin as KWin

Item {
    id: stack

    // A single window's cell (spread view): its title, centred under it.
    property bool plain: false
    // A tile set shows its windows side by side, as they are tiled (plate
    // wov-tray), not as a stack.
    readonly property bool tiled: kind === "tile-set" && windows.length > 1
    readonly property var tileOrder: tiled ? windows.slice(0, 4).sort((a, b) => a.x - b.x || a.y - b.y).map(w => String(w.internalId)) : []
    // KWin windows, front (most recent) first.
    property var windows: []
    property string name: ""
    property string kind: "app"
    // The deck's selected window (an internalId string), or "".
    property string raisedId: ""
    // Aimed in the overview (hover or keyboard).
    property bool aimed: false
    // Dimmed while a filter leaves no window of this group (motion studies,
    // ovtray: "groups with no match dim to a quarter").
    property bool dimmed: false
    // Speed factor for every timing (the default shell speed is 2x authored).
    property real speed: 1
    // The card flip's own speed (rule 5.17; CardFlipSpeed); the rest of the
    // stack's motion runs at `speed`.
    property real flipSpeed: speed
    // Custom mode: a dragged window is aimed at this group (plate wov-group:
    // "outlines it in amber and names the drop").
    property bool dropTarget: false
    property string dropText: ""

    readonly property int shown: Math.min(windows.length, 4)
    // PLACEHOLDER sizes.
    readonly property real peek: Math.max(10, Math.round(height * 0.06))
    readonly property real labelHeight: Math.ceil(nameText.implicitHeight) + 12
    // The artbook's attention amber (ed. 5.13): the active theme's accent.
    readonly property color amber: Look.accent

    // Motion (motion studies; the maintainer's decision, 2026-12-01): a stack
    // moves from where its windows were (`fromRect`, in the overview's
    // coordinates) to its place (`origin`, the same coordinates), and its name
    // fades in once it has settled.
    property rect fromRect: Qt.rect(0, 0, 0, 0)
    property point origin: Qt.point(0, 0)
    property real moveProgress: 1
    readonly property bool moving: moveProgress < 1 && fromRect.width > 0
    property int nameFadeMs: 160
    // The overview's own fade-in of every name when it opens.
    property real nameOpacity: 1

    function moveFrom(r, ms) {
        if (!r || ms <= 0 || r.width <= 0) {
            return;
        }
        fromRect = r;
        mover.duration = ms * speed;
        label.opacity = 0;
        mover.restart();
    }
    NumberAnimation {
        id: mover
        target: stack
        property: "moveProgress"
        from: 0
        to: 1
        easing.type: Easing.InOutCubic
        onFinished: nameFade.restart()
    }
    NumberAnimation {
        id: nameFade
        target: label
        property: "opacity"
        to: 1
        duration: stack.nameFadeMs * stack.speed
    }
    transform: [
        Scale {
            xScale: stack.moving ? 1 + (stack.fromRect.width / Math.max(1, stack.width) - 1) * (1 - stack.moveProgress) : 1
            yScale: stack.moving ? 1 + (stack.fromRect.height / Math.max(1, stack.height) - 1) * (1 - stack.moveProgress) : 1
        },
        Translate {
            x: stack.moving ? (stack.fromRect.x - stack.origin.x) * (1 - stack.moveProgress) : 0
            y: stack.moving ? (stack.fromRect.y - stack.origin.y) * (1 - stack.moveProgress) : 0
        }
    ]

    signal clicked(var window, int button)
    signal pressAndHold(var window)
    signal labelDoubleClicked()

    opacity: dimmed ? 0.25 : 1
    Behavior on opacity { NumberAnimation { duration: 140 * stack.speed } } // motion studies: 140 ms (guess)

    // The gap between a tile set's windows picks the set too.
    MouseArea {
        anchors.fill: parent
        anchors.bottomMargin: stack.labelHeight
        enabled: stack.tiled
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => stack.clicked(stack.windows[0], mouse.button)
    }

    Repeater {
        model: stack.shown
        delegate: Item {
            id: card
            required property int index
            readonly property var window: stack.windows[index]
            readonly property bool front: index === 0
            readonly property bool raised: stack.raisedId !== "" && window && String(window.internalId) === stack.raisedId
            readonly property real restY: stack.tiled ? 0 : (stack.shown - 1 - index) * stack.peek
            readonly property int slot: stack.tiled && window ? Math.max(0, stack.tileOrder.indexOf(String(window.internalId))) : 0
            readonly property bool lifted: raised && (stack.tiled || !front)

            x: stack.tiled ? slot * (width + 4) : 0
            width: stack.tiled ? (stack.width - (stack.shown - 1) * 4) / Math.max(1, stack.shown) : stack.width
            height: Math.max(1, stack.height - (stack.tiled ? 0 : (stack.shown - 1) * stack.peek) - stack.labelHeight)
            // Back cards rise by their title bar's height when raised; the
            // front card never moves (rule 5.17).
            y: restY - (lifted ? stack.peek * 2.5 : 0)
            rotation: lifted ? -2 : 0 // "leans slightly" (plate wov-alttab); PLACEHOLDER angle
            z: front ? 100 : 50 - index
            transformOrigin: Item.Center
            antialiasing: true
            // The lean rotates the thumbnail's quad, whose edges Qt does not
            // smooth: while leaning the card renders to a 4x multisampled
            // layer of its own (card only, never the window).
            layer.enabled: rotation !== 0
            layer.smooth: true
            layer.samples: 4

            // Motion studies (alttab) and the decision log: 60 ms to rise and
            // 60 ms to drop, overlapping by 40 ms (authored; the maintainer's
            // decision of 2026-12-01 to build it). The drop starts at once and
            // the rise 20 ms later, so the previous card drops first.
            readonly property real riseDelay: raised ? 20 * stack.flipSpeed : 0
            Behavior on y {
                SequentialAnimation {
                    PauseAnimation { duration: card.riseDelay }
                    NumberAnimation { duration: 60 * stack.flipSpeed; easing.type: Easing.OutCubic }
                }
            }
            Behavior on rotation {
                SequentialAnimation {
                    PauseAnimation { duration: card.riseDelay }
                    NumberAnimation { duration: 60 * stack.flipSpeed }
                }
            }

            KWin.WindowThumbnail {
                anchors.fill: parent
                smooth: true
                antialiasing: true
                client: card.window
            }
            // The aimed or raised card: an amber edge in a soft glow (plates
            // wov-tray, wov-spread).
            Rectangle {
                anchors.fill: parent
                anchors.margins: -5
                color: "transparent"
                radius: Look.glowRadius
                antialiasing: true
                border.width: 5
                border.color: Look.glow
                visible: edge.visible
            }
            Rectangle {
                id: edge
                anchors.fill: parent
                anchors.margins: -2
                color: "transparent"
                radius: Look.cardRadius
                antialiasing: true
                border.width: 2
                border.color: stack.amber
                visible: card.raised || (card.front && stack.aimed)
            }
            // The raised card's title bar turns amber (rule 5.17).
            Rectangle {
                visible: card.raised
                width: parent.width
                height: Math.max(20, stack.peek * 2)
                radius: Look.cardRadius
                antialiasing: true
                color: stack.amber
                Text {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    font.bold: true
                    font.pixelSize: 12
                    color: Look.onAccent
                    text: card.window ? card.window.caption : ""
                }
            }
            // A kept-on-top window carries a badge that pops onto its corner
            // (motion studies, ovspread: 160 ms). PLACEHOLDER glyph.
            Rectangle {
                width: 22
                height: 22
                radius: 11
                antialiasing: true
                x: parent.width - 16
                y: -6
                color: stack.amber
                scale: card.window && card.window.keepAbove ? 1 : 0
                visible: scale > 0
                Behavior on scale { NumberAnimation { duration: 160 * stack.speed; easing.type: Easing.OutBack } }
                Text { anchors.centerIn: parent; text: "\u25B2"; font.pixelSize: 10; color: Look.onAccent }
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => stack.clicked(card.window, mouse.button)
                onPressAndHold: stack.pressAndHold(card.window)
            }
        }
    }

    // The tile set's frame, and the drop target's: dashed amber (plates
    // wov-tray, wov-group), the drop named on an amber pill.
    DashedBox {
        anchors.fill: parent
        anchors.margins: -8
        anchors.bottomMargin: stack.labelHeight - 8
        stroke: Look.alpha(stack.amber, 0.55)
        lineWidth: 1
        visible: stack.tiled && !stack.dropTarget
    }
    DashedBox {
        anchors.fill: parent
        anchors.margins: -12
        z: 200
        radius: Look.dropFrameRadius
        antialiasing: true
        stroke: stack.amber
        fill: Look.alpha(stack.amber, 0.06)
        lineWidth: 2.5
        visible: stack.dropTarget
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.top
            anchors.bottomMargin: 4
            width: dropName.implicitWidth + 24
            height: dropName.implicitHeight + 8
            radius: height / 2
            antialiasing: true
            color: stack.amber
            Text { id: dropName; anchors.centerIn: parent; font.bold: true; color: Look.onAccent; text: stack.dropText }
        }
    }

    // The group's name, and its window count on a chip (plate wov-tray).
    Item {
        id: label
        anchors.bottom: parent.bottom
        width: parent.width
        height: nameText.implicitHeight
        Row {
            opacity: stack.nameOpacity
            spacing: 10
            x: stack.plain ? Math.max(0, (parent.width - width) / 2) : 0
            // The group's badge (plate wov-tray), in the theme's badge colors.
            Rectangle {
                id: badge
                visible: !stack.plain && Look.badges.length > 0 && stack.name !== ""
                anchors.verticalCenter: nameText.verticalCenter
                width: visible ? 22 : 0
                height: 22
                radius: 7
                antialiasing: true
                color: visible ? Look.badge(stack.name) : "transparent"
                Text {
                    anchors.centerIn: parent
                    font.pixelSize: 11
                    font.bold: true
                    color: Look.dim
                    text: stack.name.charAt(0).toUpperCase()
                }
            }
            Text {
                id: nameText
                width: Math.min(implicitWidth, stack.width - (chip.visible ? chip.width + 10 : 0) - (badge.visible ? badge.width + 10 : 0))
                elide: Text.ElideRight
                font.pixelSize: 15
                font.weight: Font.DemiBold
                color: stack.aimed ? stack.amber : Look.label
                text: stack.name
            }
            Rectangle {
                id: chip
                visible: stack.windows.length > 1
                anchors.verticalCenter: nameText.verticalCenter
                width: count.implicitWidth + 18
                height: count.implicitHeight + 4
                radius: height / 2
                antialiasing: true
                color: Look.chip
                Text {
                    id: count
                    anchors.centerIn: parent
                    font.pixelSize: 12
                    font.bold: true
                    color: Look.label
                    text: (stack.tiled ? "tile set \u00B7 " : "") + stack.windows.length + " windows"
                }
            }
        }
        MouseArea {
            anchors.fill: parent
            onDoubleClicked: stack.labelDoubleClicked()
        }
    }
}
