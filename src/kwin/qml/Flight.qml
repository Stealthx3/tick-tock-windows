// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The windows on their way from where they are on the desktop to their places
// in the overview, and back (motion study "The window overview opens and
// closes", 2026-12-16; rules 5.13 to 5.15): each one's live picture moves and
// shrinks by a transform alone, so a frame of it lays nothing out. The groups'
// own cards are there all the while, unseen, and take over where it ends.
import QtQuick
import org.kde.kwin as KWin

Item {
    id: flight

    /// { window, from, to, seen }: its rectangle on the desktop and in the
    /// overview, in this item's coordinates, in the desktop's stacking order;
    /// `seen`: it is on the desktop (not minimized). `stays`: a panel or a
    /// band, which has no place in the overview and fades where it is.
    property var parts: []
    /// 0: on the desktop. 1: in the overview.
    property real progress: 0

    visible: parts.length > 0
    Repeater {
        model: flight.parts
        delegate: Item {
            required property var modelData
            readonly property rect from: modelData.from
            readonly property rect to: modelData.to
            x: from.x
            y: from.y
            width: from.width
            height: from.height
            opacity: modelData.stays ? 1 - flight.progress : modelData.seen ? 1 : flight.progress
            transform: [
                Scale {
                    xScale: 1 + (to.width / Math.max(1, from.width) - 1) * flight.progress
                    yScale: 1 + (to.height / Math.max(1, from.height) - 1) * flight.progress
                },
                Translate {
                    x: (to.x - from.x) * flight.progress
                    y: (to.y - from.y) * flight.progress
                }
            ]
            KWin.WindowThumbnail {
                anchors.fill: parent
                smooth: true
                client: modelData.window
            }
        }
    }
}
