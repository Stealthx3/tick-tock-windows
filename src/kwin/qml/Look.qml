// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The overview's and the deck's colors, from the active theme: tick-tock-themes'
// ThemePalette (ActiveTheme), so they follow the theme and its source (Tick-Tock
// or Plasma) live. The themes module is loaded at run time: without it KWin
// still loads the overview and the deck, in Ember's colors (the values below,
// from tick-tock-themes' themes/ember/theme.json).
//
// PLACEHOLDER mapping (no document gives the overview's tokens yet): the
// attention amber is the theme's accent, text is its label, and the dim behind
// the overview and the deck is its surface.
pragma Singleton

import QtQuick

QtObject {
    id: look

    // The themes module's objects, or null when it is missing.
    property QtObject theme: null
    readonly property bool themed: theme !== null

    readonly property color accent: theme ? theme.palette.accent : "#ffb23f"
    readonly property color label: theme ? theme.palette.windowText : "#e9edf3"
    readonly property color surface: theme ? theme.palette.window : "#0e1118"

    // A token at another opacity.
    function alpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a);
    }

    /// For tests and, later, the shell's Theme setting where KWin has no other
    /// way to it: the "ticktock" source's theme (ActiveTheme.source).
    function setSource(source) {
        if (theme) {
            theme.setSource(source);
        }
    }

    Component.onCompleted: {
        try {
            theme = Qt.createQmlObject(
                "import QtQuick\n"
                + "import org.ticktock.themes\n"
                + "QtObject {\n"
                + "    readonly property QtObject palette: ThemePalette {}\n"
                + "    function setSource(s) { ActiveTheme.source = s; }\n"
                + "}\n", look, "TickTockWindowsLook");
        } catch (e) {
            console.info("tick-tock-windows: no org.ticktock.themes, Ember's colors:", e.message || e);
        }
    }
}
