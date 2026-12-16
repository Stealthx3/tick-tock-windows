// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The window pie's actions, run against KWin (tick-tock-context-pies,
// docs/window-pie.md: the action types and their args). Used inside KWin only,
// by the tick-tock-windows KWin script and the overview effect, with KWin's
// scripting Workspace passed in. Plain JavaScript: nothing compiled is loaded
// into KWin.
.pragma library
.import "grouping.js" as Grouping

// Edge vocabulary: a slice tiles the way the matching screen edge does
// (case study p. 56). KWin's edge tiling: left and right edges take halves,
// corners take quarters, the top edge maximizes.
var tileSlots = {
    "left": "slotWindowQuickTileLeft",
    "right": "slotWindowQuickTileRight",
    "top": "slotWindowQuickTileTop",
    "bottom": "slotWindowQuickTileBottom",
    "top-left": "slotWindowQuickTileTopLeft",
    "top-right": "slotWindowQuickTileTopRight",
    "bottom-left": "slotWindowQuickTileBottomLeft",
    "bottom-right": "slotWindowQuickTileBottomRight"
};

// Every window KWin manages. The declarative Workspace (effects, QML
// scripts, window switchers) has a `windows` list where the JavaScript one has
// windowList().
function allWindows(workspace) {
    var list = typeof workspace.windowList === "function" ? workspace.windowList() : workspace.windows;
    var out = [];
    for (var i = 0; i < list.length; ++i) {
        out.push(list[i]);
    }
    return out;
}

function idOf(window) {
    return window ? String(window.internalId) : "";
}

function findWindow(workspace, id) {
    var list = allWindows(workspace);
    for (var i = 0; i < list.length; ++i) {
        if (idOf(list[i]) === id) {
            return list[i];
        }
    }
    return null;
}

function isMaximized(window) {
    // KWin's MaximizeMode: 0 restore, 1 vertical, 2 horizontal, 3 full.
    return window.maximizeMode === 3;
}

// Brings a window back and gives it focus.
function activate(workspace, window) {
    if (window.minimized) {
        window.minimized = false;
    }
    workspace.activeWindow = window;
}

// In a tile, and drawn there: a maximized or full-screen window is not.
function isTiled(window) {
    return !!window.tile && !isMaximized(window) && !window.fullScreen;
}

// The windows set apart (Shared.apart: id -> where from). This library is one
// object for the overview and the script, so both leave such a window out of
// its tile set.
var apart = {};

// What grouping.js needs to sort a window into the workspace's layers.
function layerInfo(window) {
    return {
        id: idOf(window),
        screen: window.output ? window.output.name : "",
        x: window.x,
        y: window.y,
        width: window.width,
        height: window.height,
        stacking: window.stackingOrder,
        tiled: isTiled(window),
        maximized: isMaximized(window),
        minimized: window.minimized,
        apart: apart[idOf(window)] !== undefined
    };
}

// The windows of `window`'s layer (grouping.js, layers()): the windows tiled
// beside it on its screen, on a desktop it is on, that it can be seen together
// with. Empty for a window that is not tiled.
function tileSetOf(workspace, window) {
    if (!window || !isTiled(window)) {
        return [];
    }
    var near = allWindows(workspace).filter(function (w) {
        return w === window || (w.normalWindow && !w.deleted && w.output === window.output && sharesDesktop(w, window));
    });
    var layer = Grouping.layers(near.map(layerInfo)).filter(function (l) {
        return l.windows.some(function (w) { return w.id === idOf(window); });
    })[0];
    var members = layer ? layer.windows.map(function (w) { return w.id; }) : [];
    return near.filter(function (w) { return members.indexOf(idOf(w)) >= 0; });
}

function sharesDesktop(a, b) {
    if (a === b || a.onAllDesktops || b.onAllDesktops) {
        return true;
    }
    for (var i = 0; i < a.desktops.length; ++i) {
        if (b.desktops.indexOf(a.desktops[i]) >= 0) {
            return true;
        }
    }
    return false;
}

// Brings a tile set back as one unit (case study p. 54, "Tile sets"): every
// window in it, and no other, is restored and raised, keeping their order, and
// `front` ends up active on top.
function restoreTileSet(workspace, front) {
    var set = tileSetOf(workspace, front);
    set.sort(function (a, b) { return a.stackingOrder - b.stackingOrder; });
    for (var i = 0; i < set.length; ++i) {
        if (set[i] !== front) {
            if (set[i].minimized) {
                set[i].minimized = false;
            }
            workspace.raiseWindow(set[i]);
        }
    }
    activate(workspace, front);
    return set.length;
}

// Actions KWin's scripting cannot run, which go to org.ticktock.Windows one
// way: New window starts the app, Force close ends its process, Window rules
// opens KWin's rules for it (as KWin's own window menu does).
var hostTypes = ["window.new-window", "window.force-close", "window.rules"];

function forHost(workspace, action) {
    if (hostTypes.indexOf(action.type) < 0) {
        return null;
    }
    var out = {};
    for (var k in action) {
        out[k] = action[k];
    }
    var w = findWindow(workspace, action.window || "");
    if (w && action.type === "window.force-close") {
        out.pid = w.pid;
    }
    return out;
}

function flip(action, current) {
    return action.checked !== undefined ? !!action.checked : !current;
}

// Runs one action object; returns a short result string for the reports.
// "shortcut" means: the window is active, now invoke KWin's "Setup Window
// Shortcut" (a global shortcut; the caller does it, one way).
function run(workspace, action) {
    var w = findWindow(workspace, action.window || "");
    if (!w) {
        return "no-window";
    }
    switch (action.type) {
    case "window.activate":
        activate(workspace, w);
        return "ok";
    case "window.restore-tile-set":
        return "ok " + restoreTileSet(workspace, w);
    case "window.maximize":
        if (isMaximized(w)) {
            w.setMaximize(false, false);
        } else {
            w.setMaximize(true, true);
        }
        return "ok";
    case "window.keep-on-top":
        w.keepAbove = flip(action, w.keepAbove);
        return "ok";
    case "window.keep-below":
        w.keepBelow = flip(action, w.keepBelow);
        return "ok";
    case "window.fullscreen":
        w.fullScreen = flip(action, w.fullScreen);
        return "ok";
    case "window.no-border":
        w.noBorder = flip(action, w.noBorder);
        return "ok";
    case "window.shortcut":
        activate(workspace, w);
        return "shortcut";
    case "window.minimize":
        w.minimized = true;
        return "ok";
    case "window.close":
        w.closeWindow();
        return "ok";
    case "window.tile": {
        var slot = tileSlots[action.side];
        if (!slot) {
            return "bad-side";
        }
        // KWin's quick tiling acts on the active window.
        activate(workspace, w);
        workspace[slot]();
        return "ok";
    }
    case "window.all-desktops":
        w.onAllDesktops = flip(action, w.onAllDesktops);
        return "ok";
    case "window.to-desktop": {
        var ds = workspace.desktops;
        for (var i = 0; i < ds.length; ++i) {
            if (ds[i].id === action.desktop) {
                w.desktops = [ds[i]];
                return "ok";
            }
        }
        return "no-desktop";
    }
    case "window.to-new-desktop": {
        var count = workspace.desktops.length;
        workspace.createDesktop(count, "");
        var nd = workspace.desktops[workspace.desktops.length - 1];
        if (workspace.desktops.length === count || !nd) {
            return "no-desktop";
        }
        w.desktops = [nd];
        return "ok";
    }
    case "window.to-screen": {
        var ss = workspace.screens;
        for (var j = 0; j < ss.length; ++j) {
            if (ss[j].name === action.screen) {
                workspace.sendClientToScreen(w, ss[j]);
                return "ok";
            }
        }
        return "no-screen";
    }
    }
    return "unknown-type";
}
