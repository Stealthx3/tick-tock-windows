// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// How the window overview gathers windows into groups (artbook rule 5.14;
// case study p. 54, the four group modes). Pure JavaScript with no KWin types,
// so it is unit-tested without KWin (tests/qml/tst_grouping.qml) and shared by
// the overview effect and the Alt+Tab deck.
//
// A window is a plain object:
//   { id, appId, appName, title, recency, tileSet, customGroup }
// where recency is larger for more recently used windows, tileSet is a key
// shared by every window of one tile layout ("" when the window is not tiled),
// and customGroup is the key of its group in Custom mode ("" when none).
//
// The result is a list of groups, most recent first:
//   { key, kind: "app" | "tile-set" | "custom" | "single", name, windows: [ids] }
// with each group's windows most recent first (the front window first).
.pragma library

var modes = ["app", "tile-sets", "custom", "ungrouped"];

// PLACEHOLDER (plan section 10, "Default group mode and set of modes"): the
// case study draws By app as the default, still open.
var defaultMode = "app";

function byRecency(a, b) {
    return b.recency - a.recency;
}

// Tile sets with at least two windows; a lone tiled window is not a set.
function tileSets(windows) {
    var count = {};
    for (var i = 0; i < windows.length; ++i) {
        var k = windows[i].tileSet;
        if (k) {
            count[k] = (count[k] || 0) + 1;
        }
    }
    var sets = {};
    for (var key in count) {
        if (count[key] >= 2) {
            sets[key] = true;
        }
    }
    return sets;
}

function group(windows, mode) {
    if (modes.indexOf(mode) < 0) {
        mode = defaultMode;
    }
    var sorted = windows.slice().sort(byRecency);
    var sets = (mode === "app" || mode === "tile-sets") ? tileSets(sorted) : {};
    var groups = [];
    var index = {};

    function add(key, kind, name, w) {
        if (index[key] === undefined) {
            index[key] = groups.length;
            groups.push({ key: key, kind: kind, name: name, windows: [] });
        }
        groups[index[key]].windows.push(w.id);
    }

    // A tile set is named by its apps (the maintainer, 2026-12-01), most
    // recent first, each once. PLACEHOLDER separator " + ".
    function addAppName(g, w) {
        var n = w.appName || w.appId || w.title;
        g.apps = g.apps || [];
        if (n && g.apps.indexOf(n) < 0) {
            g.apps.push(n);
            g.name = g.apps.join(" + ");
        }
    }

    for (var i = 0; i < sorted.length; ++i) {
        var w = sorted[i];
        if (w.tileSet && sets[w.tileSet]) {
            add("tile-set:" + w.tileSet, "tile-set", "", w);
            addAppName(groups[index["tile-set:" + w.tileSet]], w);
        } else if (mode === "app") {
            add("app:" + (w.appId || w.id), "app", w.appName || w.appId || w.title, w);
        } else if (mode === "custom" && w.customGroup) {
            add("custom:" + w.customGroup, "custom", w.customGroup, w);
        } else {
            add("window:" + w.id, "single", w.title || w.appName, w);
        }
    }
    groups.forEach(function (g) { delete g.apps; });
    return groups;
}

// The Alt+Tab order (rule 5.16): every window, most recent first, crossing
// between groups.
function deckOrder(windows) {
    return windows.slice().sort(byRecency).map(function (w) { return w.id; });
}

// Which group holds a window, or -1.
function groupOf(groups, id) {
    for (var i = 0; i < groups.length; ++i) {
        if (groups[i].windows.indexOf(id) >= 0) {
            return i;
        }
    }
    return -1;
}

// Custom mode: drops `id` onto the group `targetKey` (a custom group's key, or
// a single window's key to start a new group with it), or into a new group of
// its own when targetKey is "new". Returns the new custom-group map
// (window id -> group name). `newName` names a group made here; PLACEHOLDER
// default "New group" from the motion studies (ovgroup).
function regroup(customGroups, windowsById, id, targetKey, newName) {
    var out = {};
    for (var k in customGroups) {
        out[k] = customGroups[k];
    }
    var name = newName || "New group";
    if (targetKey === "new") {
        out[id] = uniqueName(out, name);
    } else if (targetKey.indexOf("custom:") === 0) {
        out[id] = targetKey.substring(7);
    } else if (targetKey.indexOf("window:") === 0) {
        var other = targetKey.substring(7);
        if (other !== id) {
            var n = uniqueName(out, name);
            out[other] = n;
            out[id] = n;
        }
    }
    return out;
}

// Renames a Custom-mode group; the new name is made unique. Returns the new map.
function rename(customGroups, oldName, newName) {
    var name = newName.trim();
    if (name === "" || name === oldName) {
        return customGroups;
    }
    var others = {};
    for (var k in customGroups) {
        if (customGroups[k] !== oldName) {
            others[k] = customGroups[k];
        }
    }
    name = uniqueName(others, name);
    var out = {};
    for (var j in customGroups) {
        out[j] = customGroups[j] === oldName ? name : customGroups[j];
    }
    return out;
}

function ungroup(customGroups, id) {
    var out = {};
    for (var k in customGroups) {
        if (k !== id) {
            out[k] = customGroups[k];
        }
    }
    return out;
}

function uniqueName(map, name) {
    var used = {};
    for (var k in map) {
        used[map[k]] = true;
    }
    if (!used[name]) {
        return name;
    }
    var i = 2;
    while (used[name + " " + i]) {
        ++i;
    }
    return name + " " + i;
}
