// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The overview's and the deck's colors, from the active theme: tick-tock-themes'
// ThemePalette (ActiveTheme), so they follow the theme and its source (Tick-Tock
// or Plasma) live. The themes module is loaded at run time: without it KWin
// still loads the overview and the deck, in Ember's colors (the values below,
// from tick-tock-themes' themes/ember/theme.json).
//
// The overview's own tokens are the theme's `overview` section (themes#64:
// ActiveTheme.theme.overview). Without it, and with the Plasma colors, they are
// derived from the accent, text (windowText) and surface (window).
pragma Singleton

import QtQuick
import "grouping.js" as Grouping

QtObject {
    id: look

    // The themes module's objects, or null when it is missing.
    property QtObject theme: null
    readonly property bool themed: theme !== null

    readonly property color accent: theme ? theme.palette.accent : "#ffb23f"
    readonly property color label: theme ? theme.palette.windowText : "#e9edf3"
    readonly property color surface: theme ? theme.palette.window : "#0e1118"

    // The theme's `overview` section, {} without one.
    readonly property var tokens: theme ? theme.overview : ({})
    readonly property color dim: tokens.dim !== undefined ? tokens.dim : surface
    readonly property color plate: tokens.card !== undefined ? tokens.card : alpha(surface, 0.9)
    readonly property color plateBorder: tokens.cardBorder !== undefined ? tokens.cardBorder : alpha(label, 0.1)
    readonly property color glow: tokens.glow !== undefined ? tokens.glow : alpha(accent, 0.22)
    readonly property color chip: tokens.chip !== undefined ? tokens.chip : alpha(label, 0.1)
    readonly property color onAccent: tokens.dim !== undefined && theme.accentLabel !== undefined ? theme.accentLabel : surface
    readonly property var badges: tokens.badges !== undefined ? tokens.badges : []
    readonly property real cardRadius: tokens.cardRadius !== undefined ? tokens.cardRadius : 10
    readonly property real glowRadius: tokens.glowRadius !== undefined ? tokens.glowRadius : 14
    readonly property real dropFrameRadius: tokens.dropFrameRadius !== undefined ? tokens.dropFrameRadius : 16

    // The badge of a group made by hand (`overview.handBadge`, themes#144; its
    // glyph is drawn in `dim`). The fallback is for the Plasma colors, a theme
    // without the key and an older themes module. PLACEHOLDER, as Ember's.
    readonly property color handBadge: tokens.handBadge !== undefined ? tokens.handBadge : "#c79bff"

    // An automatic group's badge color: the same name, the same color, but
    // never the one the theme keeps for groups made by hand.
    function badge(name) {
        return Grouping.badge(name, badges, tokens.handBadge);
    }

    // The theme's own icon for an app (Ember's app icons), by its desktop file
    // id; `valid` is false where it has none. Null without the themes module.
    readonly property Component appIcon: theme && theme.appIcon !== undefined ? theme.appIcon : null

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
                + "    readonly property Component appIcon: Component { ThemeIcon {} }\n"
                + "    function setSource(s) { ActiveTheme.source = s; }\n"
                + "    readonly property var t: ActiveTheme.source === 'plasma' ? undefined : ActiveTheme.theme\n"
                + "    readonly property var overview: t && t.overview ? t.overview : ({})\n"
                + "    readonly property var accentLabel: t && t.colors ? t.colors.accentLabel : undefined\n"
                + "}\n", look, "TickTockWindowsLook");
        } catch (e) {
            console.info("tick-tock-windows: no org.ticktock.themes, Ember's colors:", e.message || e);
        }
    }
}
