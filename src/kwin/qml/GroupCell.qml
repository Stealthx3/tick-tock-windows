// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// One group in the overview: its stack, and what the pointer does with it. The
// same in KWin's ExpoLayout (By app, Custom, Ungrouped) and in the Tile sets
// tab's ordered rows.
import QtQuick
import org.kde.kwin as KWin
import "actions.js" as Actions

GroupStack {
    id: cell

    required property var overview // the OverviewView
    required property var group    // from grouping.js

    objectName: "group:" + group.key
    windows: overview.groupWindows(group)
    name: group.name
    renameable: group.nameKey !== "" && !Shared.flipping
    editing: overview.renaming !== "" && overview.renaming === group.nameKey
    draft: overview.renameDraft
    onRename: overview.beginRename(group)
    onNameTyped: text => overview.renameDraft = text
    onNameKept: text => overview.finishRename(text)
    onNameCanceled: overview.cancelRename()
    onNameUndo: overview.undo()
    kind: group.kind
    layerNumber: group.layer || 0
    note: group.note || ""
    aimed: !Shared.flipping && overview.aimedKey === objectName
    raisedId: Shared.flipping ? Shared.flipSelected : ""
    // The card flip runs at its own speed setting (CardFlipSpeed).
    flipSpeed: Shared.speeds.cardFlip
    dimmed: !overview.matches(group)
    speed: overview.speed
    nameFadeMs: overview.nameFadeMs
    nameOpacity: overview.openFade
    away: overview.flying
    Component.onCompleted: moveFrom(overview.fromRectOf(windows), overview.moveMs)
    dropTarget: overview.dropKey === group.key
    dropText: overview.dropLabel
    quiet: overview.dropKey !== "" && !dropTarget
    heldId: overview.heldId
    draggable: overview.canDrag
    onDragBegan: (window, position) => overview.beginDrag(window, group, position)
    onDragMoved: position => overview.moveDrag(position)
    onDragEnded: overview.endDrag()
    onClicked: (window, button) => {
        if (Shared.flipping) {
            // While Alt+Tab is up the flip ends on the window.
            overview.flipClicked(windows.map(Actions.idOf), button);
        } else if (button === Qt.RightButton) {
            overview.openWindowPie(window, mapToItem(overview, width / 2, height / 2));
        } else {
            overview.pickGroup(group);
        }
    }
    severalFingers: overview.severalFingers
    onPressAndHold: window => overview.openWindowPie(window, mapToItem(overview, width / 2, height / 2))
    HoverHandler {
        onPointChanged: if (hovered) cell.overview.hoverAim(cell.objectName, point.scenePosition)
    }
}
