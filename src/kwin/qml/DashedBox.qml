// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// A dashed, rounded frame (plates wov-tray and wov-group).
import QtQuick
import QtQuick.Shapes

Item {
    id: box
    property color stroke: Look.accent // every user sets its own
    property color fill: "transparent"
    property real lineWidth: 2
    property real radius: 14

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true
        ShapePath {
            strokeColor: box.stroke
            strokeWidth: box.lineWidth
            strokeStyle: ShapePath.DashLine
            dashPattern: [4, 4]
            fillColor: box.fill
            PathRectangle { width: box.width; height: box.height; radius: box.radius }
        }
    }
}
