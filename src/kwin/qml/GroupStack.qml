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
    readonly property real labelHeight: label.implicitHeight + 6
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

    Repeater {
        model: stack.shown
        delegate: Item {
            id: card
            required property int index
            readonly property var window: stack.windows[index]
            readonly property bool front: index === 0
            readonly property bool raised: stack.raisedId !== "" && window && String(window.internalId) === stack.raisedId
            readonly property real restY: (stack.shown - 1 - index) * stack.peek

            x: 0
            width: stack.width
            height: Math.max(1, stack.height - (stack.shown - 1) * stack.peek - stack.labelHeight)
            // Back cards rise by their title bar's height when raised; the
            // front card never moves (rule 5.17).
            y: restY - (raised && !front ? stack.peek * 2.5 : 0)
            rotation: raised && !front ? -2 : 0 // "leans slightly" (plate wov-alttab); PLACEHOLDER angle
            z: front ? 100 : 50 - index
            transformOrigin: Item.BottomLeft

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
                client: card.window
            }
            Rectangle {
                anchors.fill: parent
                anchors.margins: -3
                color: "transparent"
                radius: 4
                border.width: 3
                border.color: stack.amber
                visible: card.raised || (card.front && stack.aimed)
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => stack.clicked(card.window, mouse.button)
                onPressAndHold: stack.pressAndHold(card.window)
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: -8
        z: 200
        color: "transparent"
        radius: 8
        border.width: 3
        border.color: stack.amber
        visible: stack.dropTarget
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.top
            anchors.bottomMargin: 4
            color: stack.amber
            text: stack.dropText
        }
    }

    Text {
        id: label
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        color: Look.alpha(Look.label, stack.nameOpacity)
        text: stack.windows.length > 1 ? stack.name + "  ·  " + stack.windows.length : stack.name
        MouseArea {
            anchors.fill: parent
            onDoubleClicked: stack.labelDoubleClicked()
        }
    }
}
