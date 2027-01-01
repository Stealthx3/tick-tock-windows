// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The shared press and hold of the gesture vocabulary, from tick-tock-input's
// GestureValues. As the theme in Look.qml it is loaded at run time: without the
// input module, or with one from before matrix format 16, the overview works
// with the same numbers, written here.
pragma Singleton

import QtQuick

QtObject {
    id: gestures

    property QtObject shared: null
    readonly property int pressHoldMs: shared ? shared.ms : 500
    readonly property real pressHoldDistance: shared ? shared.distance : 12

    Component.onCompleted: {
        try {
            const found = Qt.createQmlObject(
                "import QtQuick\n"
                + "import org.ticktock.input\n"
                + "QtObject {\n"
                + "    readonly property int ms: typeof GestureValues === 'undefined' ? 0 : GestureValues.pressHoldMs\n"
                + "    readonly property real distance: typeof GestureValues === 'undefined' ? 0 : GestureValues.pressHoldDistance\n"
                + "}\n", gestures, "TickTockWindowsGestures");
            if (found.ms > 0 && found.distance > 0) {
                shared = found;
            }
        } catch (e) {
            console.info("tick-tock-windows: no org.ticktock.input, its press and hold as written here:", e.message || e);
        }
    }
}
