// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// One group of the window overview: a stack of windows with their title bars
// peeking out above the front one (artbook rule 5.14). In the Alt+Tab deck the
// raised card's title bar rises out of the stack, leans and turns amber, and
// stays behind the front window, which never moves (rule 5.17).
//
// Every card's chrome (its edge, glow, raised title bar and badge) follows the
// window as drawn, not the card's box: a thumbnail keeps its window's shape
// inside the box (`painted`). A tile set draws its windows where they are
// tiled, scaled together (`setFrame`).
//
// Values marked PLACEHOLDER are not given by a design document.
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWin
import "gestures" // HoldArea

Item {
    id: stack

    // A single window's cell (spread view): its title, centred under it.
    property bool plain: false
    // A tile set shows its windows side by side, as they are tiled (plate
    // wov-tray), not as a stack.
    readonly property bool tiled: kind === "tile-set" && windows.length > 1
    // In the Tile sets tab: the layer's number (1 is the top one; 0 elsewhere)
    // and what its label says beside the name.
    property int layerNumber: 0
    property string note: ""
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

    // A stack shows its first four windows; a tile set all it has.
    readonly property int shown: tiled ? windows.length : Math.min(windows.length, 4)
    // PLACEHOLDER sizes.
    readonly property real peek: Math.max(10, Math.round(height * 0.06))
    readonly property real labelHeight: Math.ceil(nameText.implicitHeight) + 12
    // The artbook's attention amber (ed. 5.13): the active theme's accent.
    readonly property color amber: Look.accent
    // The lean of a raised or dragged card: "leans slightly" (plate
    // wov-alttab); PLACEHOLDER angle.
    readonly property real leanDegrees: -2

    // Where a window of w x h is drawn in a box of bw x bh: its own shape,
    // centred, as KWin's WindowThumbnail draws it.
    function fit(w, bw, bh) {
        if (!w || w.width <= 0 || w.height <= 0 || bw <= 0 || bh <= 0) {
            return Qt.rect(0, 0, Math.max(0, bw), Math.max(0, bh));
        }
        var s = Math.min(bw / w.width, bh / w.height);
        var pw = Math.round(w.width * s);
        var ph = Math.round(w.height * s);
        return Qt.rect(Math.round((bw - pw) / 2), Math.round((bh - ph) / 2), pw, ph);
    }

    // A tile set: the box around its windows on screen, and that box scaled
    // into the stack above the name.
    readonly property rect setBox: {
        if (!tiled) {
            return Qt.rect(0, 0, 0, 0);
        }
        var x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
        for (var i = 0; i < shown; ++i) {
            var w = windows[i];
            x0 = Math.min(x0, w.x);
            y0 = Math.min(y0, w.y);
            x1 = Math.max(x1, w.x + w.width);
            y1 = Math.max(y1, w.y + w.height);
        }
        return Qt.rect(x0, y0, Math.max(1, x1 - x0), Math.max(1, y1 - y0));
    }
    readonly property rect setFrame: tiled ? fit(setBox, width, Math.max(1, height - labelHeight)) : Qt.rect(0, 0, 0, 0)
    readonly property real setScale: tiled ? setFrame.width / setBox.width : 1
    // What a frame is drawn around: a tile set or, as a layer, one window.
    readonly property bool framed: tiled || (layerNumber > 0 && windows.length > 0)
    readonly property rect frameBox: tiled ? setFrame : framed ? fit(windows[0], width, Math.max(1, height - labelHeight)) : Qt.rect(0, 0, 0, 0)

    // Motion (motion studies; the maintainer's decision, 2026-12-01): a stack
    // moves from where its windows were (`fromRect`, in the overview's
    // coordinates) to its place (`origin`, the same coordinates), and its name
    // fades in once it has settled.
    property rect fromRect: Qt.rect(0, 0, 0, 0)
    property point origin: Qt.point(0, 0)
    property real moveProgress: 1
    readonly property bool moving: moveProgress < 1 && fromRect.width > 0
    property int nameFadeMs: 160
    // Its windows are on their way here (Flight.qml): the cards are in place
    // and take the pointer, but are not seen.
    property bool away: false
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

    // Any card can be grabbed, also one at the back by its title bar (the
    // approved design of 2026-12-15): positions are in the scene.
    property bool draggable: false
    signal dragBegan(var window, point position)
    signal dragMoved(point position)
    signal dragEnded()
    // The window in hand: its place stays open. And paler while the drag aims
    // at another group.
    property string heldId: ""
    property bool quiet: false
    // The card under the pointer, or -1: what a press would grab.
    property int hoverCard: -1

    signal clicked(var window, int button)
    signal pressAndHold(var window)
    // More than one finger is on the overview: no card is chosen.
    property bool severalFingers: false
    // The name (GroupName.qml).
    property bool renameable: false
    property bool editing: false
    property string draft: name
    signal rename()
    signal nameTyped(string text)
    signal nameKept(string text)
    signal nameCanceled()
    signal nameUndo()

    // For the reports: each card's window as drawn, its amber edge and its
    // raised title bar, in global coordinates ([] when not shown), and a tile
    // set's frame.
    function chrome() {
        var cards = [];
        for (var i = 0; i < cardRepeater.count; ++i) {
            var c = cardRepeater.itemAt(i);
            if (c) {
                cards.push(c.rects());
            }
        }
        return { cards: cards, setFrame: tiled ? globalRect(setFrameItem) : [], setAimed: setEdge.visible,
                 frame: layerNumber > 0 ? globalRect(dashes) : [], hoverCard: hoverCard, badge: badge.visible ? String(badge.color) : "", nameRect: globalRect(nameText) };
    }
    // Where its cards' windows are drawn at rest, in this item's coordinates:
    // not where a card is now, which may still be on its way up (Behavior on y).
    function restRects() {
        var out = [];
        for (var i = 0; i < cardRepeater.count; ++i) {
            var c = cardRepeater.itemAt(i);
            if (c) {
                out.push(Qt.rect(c.x + c.painted.x, c.restY + c.painted.y, c.painted.width, c.painted.height));
            }
        }
        return out;
    }
    function globalRect(item) {
        var p = item.mapToGlobal(0, 0);
        return [Math.round(p.x), Math.round(p.y), Math.round(item.width), Math.round(item.height)];
    }

    // A filter dims the whole stack as one picture (rendered once, then
    // faded), so the back cards don't show through the front one. The layer
    // reaches past the stack for the frames, the glow and the drop's name.
    Item {
        id: dimmer
        readonly property real pad: 48
        x: -pad
        y: -pad
        width: stack.width + 2 * pad
        height: stack.height + 2 * pad
        // A minimized layer waits, paler (the approved mockup).
        opacity: stack.dimmed ? 0.25 : stack.quiet ? 0.55 : stack.note === "minimized" ? 0.62 : 1
        Behavior on opacity { NumberAnimation { duration: 140 * stack.speed } } // motion studies: 140 ms (guess)
        layer.enabled: opacity < 1

        Item {
            id: body
            x: dimmer.pad
            y: dimmer.pad
            width: stack.width
            height: stack.height

            // A tile set's windows as they are tiled: its frame.
            Item {
                id: setFrameItem
                visible: stack.tiled
                x: stack.setFrame.x
                y: stack.setFrame.y
                width: stack.setFrame.width
                height: stack.setFrame.height
                // The gap between a tile set's windows picks the set too.
                MouseArea {
                    anchors.fill: parent
                    enabled: stack.tiled
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => stack.clicked(stack.windows[0], mouse.button)
                }
            }

            Repeater {
                id: cardRepeater
                model: stack.shown
                delegate: Item {
                    id: card
                    required property int index
                    readonly property var window: stack.windows[index]
                    readonly property bool front: index === 0
                    readonly property bool raised: stack.raisedId !== "" && window && String(window.internalId) === stack.raisedId
                    readonly property real restY: stack.tiled ? stack.setFrame.y + (window.y - stack.setBox.y) * stack.setScale
                                                              : (stack.shown - 1 - index) * stack.peek
                    readonly property bool lifted: raised && (stack.tiled || !front)
                    readonly property bool held: window && stack.heldId !== "" && String(window.internalId) === stack.heldId
                    readonly property bool pointed: stack.draggable && stack.hoverCard === index && stack.heldId === ""
                    // The window as drawn inside this card's box.
                    // One at the back keeps to the top of its box: its title
                    // bar peeks out above the front window whatever their
                    // shapes (rule 5.14), and can be grabbed there.
                    readonly property rect painted: {
                        var r = stack.fit(window, width, height);
                        return front || stack.tiled ? r : Qt.rect(r.x, 0, r.width, r.height);
                    }

                    x: stack.tiled ? stack.setFrame.x + (window.x - stack.setBox.x) * stack.setScale : 0
                    width: stack.tiled ? window.width * stack.setScale : stack.width
                    height: stack.tiled ? window.height * stack.setScale
                                        : Math.max(1, stack.height - (stack.shown - 1) * stack.peek - stack.labelHeight)
                    // Back cards rise by their title bar's height when raised;
                    // the front card never moves (rule 5.17).
                    // One under the pointer peeks out a little more.
                    y: restY - (lifted ? stack.peek * 2.5 : pointed && !front && !stack.tiled ? 4 : 0)
                    z: front ? 100 : 50 - index
                    opacity: stack.away ? 0 : 1

                    // Motion studies (alttab) and the decision log: 60 ms to
                    // rise and 60 ms to drop, overlapping by 40 ms (authored;
                    // the maintainer's decision of 2026-12-01 to build it).
                    // The drop starts at once and the rise 20 ms later, so the
                    // previous card drops first.
                    readonly property real riseDelay: raised ? 20 * stack.flipSpeed : 0
                    Behavior on y {
                        SequentialAnimation {
                            PauseAnimation { duration: card.riseDelay }
                            NumberAnimation { duration: 60 * stack.flipSpeed; easing.type: Easing.OutCubic }
                        }
                    }

                    function rects() {
                        var p = frame.mapToGlobal(frame.pad, frame.pad);
                        var drawn = [Math.round(p.x), Math.round(p.y), Math.round(face.width), Math.round(face.height)];
                        return {
                            window: String(window.internalId),
                            painted: drawn,
                            edge: edge.visible ? [drawn[0] - 2, drawn[1] - 2, drawn[2] + 4, drawn[3] + 4] : [],
                            bar: bar.visible ? [drawn[0], drawn[1], drawn[2], Math.round(bar.height)] : [],
                            lean: face.rotation
                        };
                    }

                    // Unrotated, with room for the lean, the glow and the
                    // badge: while the card leans it renders to a 4x
                    // multisampled layer here, so the rotated edges are
                    // smoothed (a layer on the rotated item itself only
                    // smooths what is inside it, and clips the glow).
                    Item {
                        id: frame
                        readonly property real pad: 8 + Math.ceil(Math.max(card.painted.width, card.painted.height) * Math.abs(Math.sin(stack.leanDegrees * Math.PI / 180)) / 2)
                        x: card.painted.x - pad
                        y: card.painted.y - pad
                        width: card.painted.width + 2 * pad
                        height: card.painted.height + 2 * pad
                        visible: !card.held
                        layer.enabled: face.rotation !== 0
                        layer.smooth: true
                        layer.samples: 4

                        Item {
                            id: face
                            x: frame.pad
                            y: frame.pad
                            width: card.painted.width
                            height: card.painted.height
                            rotation: card.lifted ? stack.leanDegrees : 0
                            transformOrigin: Item.Center
                            antialiasing: true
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
                            // The aimed or raised card: an amber edge in a soft
                            // glow (plates wov-tray, wov-spread).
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
                                // A tile set is aimed as one (its frame).
                                visible: card.raised || (stack.aimed && !stack.framed && (stack.draggable && stack.hoverCard >= 0 ? card.pointed : card.front))
                            }
                            // The raised card's title bar turns amber (rule 5.17).
                            Rectangle {
                                id: bar
                                visible: card.raised
                                width: parent.width
                                height: Math.min(parent.height, Math.max(20, stack.peek * 2))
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
                            // A kept-on-top window carries a badge that pops
                            // onto its corner (motion studies, ovspread: 160
                            // ms). PLACEHOLDER glyph.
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
                                Text { anchors.centerIn: parent; text: "▲"; font.pixelSize: 10; color: Look.onAccent }
                            }
                            HoldArea {
                                anchors.fill: parent
                                holdMs: Gestures.pressHoldMs
                                holdDistance: Gestures.pressHoldDistance
                                severalFingers: stack.severalFingers
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                hoverEnabled: stack.draggable
                                onContainsMouseChanged: {
                                    if (containsMouse) {
                                        stack.hoverCard = card.index;
                                    } else if (stack.hoverCard === card.index) {
                                        stack.hoverCard = -1;
                                    }
                                }
                                onTapped: mouse => stack.clicked(card.window, mouse.button)
                                onHeld: stack.pressAndHold(card.window)
                            }
                        }
                    }
                    DragHandler {
                        target: null
                        enabled: stack.draggable
                        acceptedButtons: Qt.LeftButton
                        dragThreshold: Gestures.pressHoldDistance // as far as a hold may move
                        onActiveChanged: {
                            if (active) {
                                stack.dragBegan(card.window, centroid.scenePosition);
                            } else {
                                stack.dragEnded();
                            }
                        }
                        onCentroidChanged: if (active) stack.dragMoved(centroid.scenePosition)
                    }
                    // Where the window in hand came from.
                    DashedBox {
                        visible: card.held
                        x: card.painted.x
                        y: card.painted.y
                        width: card.painted.width
                        height: card.painted.height
                        radius: Look.cardRadius
                        stroke: Look.alpha(Look.label, 0.4)
                        fill: Look.alpha(Look.label, 0.03)
                        lineWidth: 1.2
                    }
                }
            }

            // The tile set's frame (plate wov-tray): dashed amber; aimed, a
            // solid amber edge in the glow around the whole set.
            DashedBox {
                id: dashes
                x: stack.frameBox.x - 8
                y: stack.frameBox.y - 8
                width: stack.frameBox.width + 16
                height: stack.frameBox.height + 16
                stroke: Look.alpha(stack.amber, 0.55)
                lineWidth: 1
                visible: stack.framed && !stack.dropTarget && !setEdge.visible
            }
            Rectangle {
                x: stack.frameBox.x - 9
                y: stack.frameBox.y - 9
                width: stack.frameBox.width + 18
                height: stack.frameBox.height + 18
                color: "transparent"
                radius: Look.glowRadius
                antialiasing: true
                border.width: 5
                border.color: Look.glow
                visible: setEdge.visible
            }
            Rectangle {
                id: setEdge
                x: stack.frameBox.x - 6
                y: stack.frameBox.y - 6
                width: stack.frameBox.width + 12
                height: stack.frameBox.height + 12
                z: 150
                color: "transparent"
                radius: Look.cardRadius
                antialiasing: true
                border.width: 2
                border.color: stack.amber
                visible: stack.framed && stack.aimed && !stack.dropTarget
            }
            // The layer's number, from the top, on its frame's corner.
            Rectangle {
                visible: stack.layerNumber > 0
                x: stack.frameBox.x - 8 - width / 2
                y: stack.frameBox.y - 8 - height / 2
                z: 160
                width: 22
                height: 22
                radius: 11
                antialiasing: true
                color: Look.dim
                border.width: 1.5
                border.color: stack.amber
                Text {
                    anchors.centerIn: parent
                    font.pixelSize: 12
                    font.bold: true
                    color: stack.amber
                    text: stack.layerNumber
                }
            }
            // The drop target's frame: dashed amber (plate wov-group), the
            // drop named on an amber pill.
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
            // The group's name, and its window count on a chip (plate
            // wov-tray). A small stack (the spread's row of other groups)
            // keeps room for its name: the chip shows the count alone.
            Item {
                id: label
                readonly property bool compact: stack.width < 220
                anchors.bottom: parent.bottom
                width: parent.width
                height: nameText.implicitHeight
                Row {
                    id: labelRow
                    opacity: stack.nameOpacity
                    spacing: label.compact ? 6 : 10
                    // A layer's name starts at its frame.
                    x: stack.plain ? Math.max(0, (parent.width - width) / 2) : stack.layerNumber > 0 ? Math.max(0, Math.min(stack.frameBox.x, parent.width - width)) : 0
                    // The group's badge (plate wov-tray), in the theme's badge
                    // colors: the app's own icon (rule 1.13), or the name's
                    // first letter when it has none.
                    // A tile set's badge is two panes side by side, in amber
                    // (plate wov-tray).
                    Rectangle {
                        id: badge
                        visible: !stack.plain && Look.badges.length > 0 && stack.name !== ""
                        anchors.verticalCenter: nameText.verticalCenter
                        width: visible ? 22 : 0
                        height: 22
                        radius: 7
                        antialiasing: true
                        // A group made by hand has a badge of its own: two
                        // windows, one on the other.
                        readonly property bool byHand: stack.kind === "custom"
                        color: !visible || stack.tiled ? "transparent" : byHand ? Look.handBadge : Look.badge(stack.name)
                        Item {
                            visible: badge.byHand
                            anchors.centerIn: parent
                            width: 14
                            height: 12
                            Rectangle { width: 10; height: 8; radius: 1.5; antialiasing: true; color: "transparent"; border.width: 1.5; border.color: Look.dim }
                            Rectangle { x: 4; y: 4; width: 10; height: 8; radius: 1.5; antialiasing: true; color: badge.color; border.width: 1.5; border.color: Look.dim }
                        }
                        Row {
                            visible: stack.tiled
                            anchors.centerIn: parent
                            spacing: 2
                            Repeater {
                                model: 2
                                Rectangle {
                                    width: 7
                                    height: 14
                                    radius: 1.5
                                    antialiasing: true
                                    color: "transparent"
                                    border.width: 1.5
                                    border.color: stack.amber
                                }
                            }
                        }
                        // The theme's own icon for the app where it has one, as the
                        // pies draw it, in the ink of the badge's other glyphs.
                        Loader {
                            id: themeIcon
                            readonly property bool drawn: visible && item !== null && item.valid
                            anchors.centerIn: parent
                            width: 16
                            height: 16
                            visible: !stack.tiled && !badge.byHand && stack.windows.length > 0 && !!stack.windows[0]
                            sourceComponent: Look.appIcon
                            onLoaded: {
                                item.app = Qt.binding(() => stack.windows.length > 0 && stack.windows[0] ? stack.windows[0].desktopFileName || "" : "");
                                item.color = Qt.binding(() => Look.dim);
                            }
                        }
                        Kirigami.Icon {
                            id: appIcon
                            anchors.centerIn: parent
                            width: 16
                            height: 16
                            source: !stack.tiled && stack.windows.length > 0 && stack.windows[0] ? stack.windows[0].icon : ""
                            visible: !stack.tiled && !badge.byHand && valid && !themeIcon.drawn
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: !stack.tiled && !badge.byHand && !appIcon.valid
                            font.pixelSize: 11
                            font.bold: true
                            color: Look.dim
                            text: stack.name.charAt(0).toUpperCase()
                        }
                    }
                    GroupName {
                        id: nameText
                        // At least 60 px of name before the chip gets room.
                        available: Math.max(60, stack.width - (chip.visible ? chip.width + labelRow.spacing : 0) - (badge.visible ? badge.width + labelRow.spacing : 0))
                        color: stack.aimed ? stack.amber : Look.label
                        text: stack.name
                        renameable: stack.renameable
                        editing: stack.editing
                        draft: stack.draft
                        onClicked: {
                            if (stack.renameable) {
                                stack.rename();
                            } else if (stack.windows.length > 0) {
                                stack.clicked(stack.windows[0], Qt.LeftButton);
                            }
                        }
                        onTyped: text => stack.nameTyped(text)
                        onKept: text => stack.nameKept(text)
                        onCanceled: stack.nameCanceled()
                        onUndo: stack.nameUndo()
                    }
                    Rectangle {
                        id: chip
                        visible: stack.note !== "" || (stack.layerNumber === 0 && stack.windows.length > 1)
                        anchors.verticalCenter: nameText.verticalCenter
                        width: count.implicitWidth + (label.compact ? 12 : 18)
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
                            text: stack.note !== "" ? stack.note : label.compact ? String(stack.windows.length)
                                : (stack.tiled ? "tile set \u00B7 " : "") + stack.windows.length + " windows"
                        }
                    }
                }
            }
        }
    }
}
