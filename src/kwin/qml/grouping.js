// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// How the window overview gathers windows into groups (artbook rule 5.14;
// case study p. 54, the four group modes). Pure JavaScript with no KWin types,
// so it is unit-tested without KWin (tests/qml/tst_grouping.qml) and shared by
// the overview effect and the Alt+Tab deck.
//
// A window is a plain object:
//   { id, appId, appName, title, recency, customGroup,
//     screen, x, y, width, height, stacking, tiled, minimized, apart }
// where recency is larger for more recently used windows, stacking is larger
// for windows nearer the top, tiled is true for a window in a tile (and not
// maximized), customGroup is the key of its group in Custom mode ("" when
// none), and apart is true for a window pulled out of its app's stack or its
// tile set: it stands alone, still tiled if it was.
//
// The result is a list of groups, most recent first:
//   { key, kind: "app" | "tile-set" | "custom" | "single", name, windows: [ids] }
// with each group's windows most recent first (the front window first). In the
// Tile sets mode the groups are the workspace's layers, top first (layers()),
// and also carry `layer` (1 is the top) and `note`.
.pragma library

var modes = ["app", "tile-sets", "custom", "ungrouped"];

// PLACEHOLDER (plan section 10, "Default group mode and set of modes"): the
// case study draws By app as the default, still open.
var defaultMode = "app";

function byRecency(a, b) {
    return b.recency - a.recency;
}

// Tiled windows overlapping by less than this share of the smaller one still
// lie side by side: some apps are a little larger than their tile.
// PLACEHOLDER, to be tuned.
var ignoredOverlap = 0.1;

function covers(a, b) {
    var w = Math.min(a.x + a.width, b.x + b.width) - Math.max(a.x, b.x);
    var h = Math.min(a.y + a.height, b.y + b.height) - Math.max(a.y, b.y);
    return w > 0 && h > 0 && w * h > ignoredOverlap * Math.min(a.width * a.height, b.width * b.height);
}

// The layers of the workspace, top first (the maintainer, 2026-12-15: "treat
// tile sets as, effectively, individual layers in the workspace"), screen by
// screen: a layer never spans screens.
// - Tiled windows that do not overlap share a layer; one under another tiled
//   window is at least one layer below it.
// - Any other window (floating, maximized) is a layer of its own and splits
//   nothing.
// - A layer sits where its topmost window sits. Minimized windows come last
//   and only share a layer with each other.
// Each layer: { key, number, windows (topmost first), tiled, covered, minimized }.
function layers(windows) {
    var byScreen = {};
    var screens = [];
    var sorted = windows.slice().sort(function (a, b) { return b.stacking - a.stacking; });
    sorted.forEach(function (w) {
        var s = w.screen || "";
        if (!byScreen[s]) {
            byScreen[s] = [];
            screens.push(s);
        }
        byScreen[s].push(w);
    });
    var out = [];
    screens.forEach(function (s) {
        var found = [];
        [false, true].forEach(function (minimized) {
            var list = [];
            var tiled = []; // { window, depth }, from the top
            var byDepth = {};
            byScreen[s].forEach(function (w) {
                if (!!w.minimized !== minimized) {
                    return;
                }
                if (!w.tiled) {
                    list.push({ windows: [w], tiled: false, covered: false, minimized: minimized });
                    return;
                }
                var depth = 1;
                tiled.forEach(function (t) {
                    if (covers(t.window, w)) {
                        depth = Math.max(depth, t.depth + 1);
                    }
                });
                tiled.push({ window: w, depth: depth });
                if (w.apart) {
                    list.push({ windows: [w], tiled: true, apart: true, covered: depth > 1, minimized: minimized });
                    return;
                }
                if (!byDepth[depth]) {
                    byDepth[depth] = { windows: [], tiled: true, covered: depth > 1, minimized: minimized };
                    list.push(byDepth[depth]);
                }
                byDepth[depth].windows.push(w);
            });
            // Found from the top, so each list is in the order of its
            // layers' topmost windows.
            found = found.concat(list);
        });
        found.forEach(function (l, i) {
            l.number = i + 1;
            l.key = layerKey(l.windows.map(function (w) { return w.id; }));
        });
        out = out.concat(found);
    });
    return out;
}

// A layer is known by exactly its windows.
function layerKey(ids) {
    return ids.slice().sort().join("+");
}

// What a layer's label says beside its name.
function layerNote(layer) {
    if (layer.minimized) {
        return "minimized";
    }
    if (layer.apart) {
        return "set apart";
    }
    if (layer.covered) {
        return "covered";
    }
    if (layer.windows.length > 1) {
        return layer.windows.length + " windows";
    }
    return layer.windows[0].tiled || layer.windows[0].maximized ? "" : "floating";
}

// Items of the given natural sizes in rows, in their order (reading order),
// all at one scale, as large as fits a width x height area: the Tile sets
// tab, whose numbers read left to right (KWin's ExpoLayout keeps no order).
// `label` is the fixed height under each item, `gapX` and `gapY` the room
// between them. Returns a rect per item, `label` included.
function rows(sizes, width, height, label, gapX, gapY, minWidth) {
    var best = null;
    var total = 0;
    sizes.forEach(function (s) { total += s.width; });
    for (var n = 1; n <= sizes.length; ++n) {
        // Fill n rows evenly, in order.
        var list = [[]];
        var used = 0;
        sizes.forEach(function (s, i) {
            var left = sizes.length - i;
            var row = list[list.length - 1];
            if (row.length > 0 && list.length < n && (used + s.width / 2 > total * list.length / n || left <= n - list.length)) {
                row = [];
                list.push(row);
            }
            row.push(i);
            used += s.width;
        });
        var tall = 0;
        var scale = 1;
        list.forEach(function (row) {
            var w = 0;
            var h = 0;
            row.forEach(function (i) {
                w += sizes[i].width;
                h = Math.max(h, sizes[i].height);
            });
            tall += h;
            scale = Math.min(scale, (width - (row.length - 1) * gapX) / Math.max(1, w));
        });
        scale = Math.min(scale, (height - n * label - (n - 1) * gapY) / Math.max(1, tall));
        if (!best || scale > best.scale) {
            best = { scale: scale, rows: list, tall: tall };
        }
    }
    var out = [];
    if (!best) {
        return out;
    }
    var scale = Math.max(0.01, best.scale);
    var y = (height - best.tall * scale - best.rows.length * label - (best.rows.length - 1) * gapY) / 2;
    best.rows.forEach(function (row) {
        var h = 0;
        var w = (row.length - 1) * gapX;
        row.forEach(function (i) {
            h = Math.max(h, sizes[i].height * scale);
            w += Math.max(minWidth, sizes[i].width * scale);
        });
        // Small windows keep room for their name; a row of many squeezes it.
        var squeeze = w > width ? (width - (row.length - 1) * gapX) / (w - (row.length - 1) * gapX) : 1;
        var x = (width - Math.min(w, width)) / 2;
        row.forEach(function (i) {
            var iw = Math.max(minWidth, sizes[i].width * scale) * squeeze;
            var ih = sizes[i].height * scale;
            out[i] = { x: x, y: y + (h - ih) / 2, width: iw, height: ih + label };
            x += iw + gapX;
        });
        y += h + label + gapY;
    });
    return out;
}

// A tile set is named by its apps (the maintainer, 2026-12-01), most recent
// first, each once. PLACEHOLDER separator " + ".
function setName(windows) {
    var apps = [];
    windows.slice().sort(byRecency).forEach(function (w) {
        var n = w.appName || w.appId || w.title;
        if (n && apps.indexOf(n) < 0) {
            apps.push(n);
        }
    });
    return apps.join(" + ");
}

function ids(windows) {
    return windows.slice().sort(byRecency).map(function (w) { return w.id; });
}

// `arrangement`: in Custom mode, how the windows in no group are shown: as in
// the tab the overview came from (the maintainer, 2026-12-15), "app",
// "tile-sets" or "ungrouped".
function group(windows, mode, arrangement) {
    if (modes.indexOf(mode) < 0) {
        mode = defaultMode;
    }
    var rest = mode === "custom" ? arrangement || "ungrouped" : mode;
    var found = rest === "app" || rest === "tile-sets" ? layers(windows) : [];
    if (mode === "tile-sets") {
        return found.map(function (l) {
            var one = l.windows.length === 1;
            return {
                key: one ? "window:" + l.windows[0].id : "tile-set:" + l.key,
                kind: one ? "single" : "tile-set",
                name: one ? l.windows[0].title || l.windows[0].appName : setName(l.windows),
                windows: ids(l.windows),
                layer: l.number,
                note: layerNote(l)
            };
        });
    }
    function inCustom(w) {
        return mode === "custom" && !!w.customGroup;
    }
    // Here only a layer of two or more windows is a group of its own.
    var setOf = {};
    found.forEach(function (l) {
        var left = l.windows.filter(function (w) { return !inCustom(w); });
        if (left.length > 1) {
            var set = { key: layerKey(left.map(function (w) { return w.id; })), name: setName(left) };
            left.forEach(function (w) { setOf[w.id] = set; });
        }
    });
    var sorted = windows.slice().sort(byRecency);
    var groups = [];
    var index = {};

    function add(key, kind, name, w) {
        if (index[key] === undefined) {
            index[key] = groups.length;
            groups.push({ key: key, kind: kind, name: name, windows: [] });
        }
        groups[index[key]].windows.push(w.id);
    }

    for (var i = 0; i < sorted.length; ++i) {
        var w = sorted[i];
        if (inCustom(w)) {
            add("custom:" + w.customGroup, "custom", w.customGroup, w);
        } else if (setOf[w.id]) {
            add("tile-set:" + setOf[w.id].key, "tile-set", setOf[w.id].name, w);
        } else if (rest === "app" && w.apart) {
            add("apart:" + w.id, "app", w.appName || w.appId || w.title, w);
            groups[groups.length - 1].note = "set apart";
            groups[groups.length - 1].app = "app:" + (w.appId || w.id);
        } else if (rest === "app") {
            add("app:" + (w.appId || w.id), "app", w.appName || w.appId || w.title, w);
        } else {
            add("window:" + w.id, "single", w.title || w.appName, w);
        }
    }
    return groups;
}

// The groups with the names they were given (`names`: name key -> name). An app
// stack keeps its name by its app; a tile set or a layer by exactly its
// windows, so the name is back when they are together again; a custom group is
// its name. A lone window in Custom or Ungrouped shows its own title, which is
// not a group's name: its nameKey is "".
function withNames(groups, names) {
    return groups.map(function (g) {
        var key = g.kind === "single" ? (g.layer > 0 ? "tile-set:" + layerKey(g.windows) : "") : g.app || g.key;
        return Object.assign({}, g, { nameKey: key, autoName: g.name, name: key && names[key] ? names[key] : g.name });
    });
}

// `names` with the group's new name; an empty one brings the automatic name
// back.
function named(names, nameKey, name) {
    var out = Object.assign({}, names);
    name = name.trim();
    if (name === "") {
        delete out[nameKey];
    } else {
        out[nameKey] = name;
    }
    return out;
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

var defaultGroupName = "New group";

// Makes a custom group, or adds to one: `id` goes onto `targetKey`, a group
// whose windows are `members`. A custom group is joined; any other stack or
// window becomes a new group, the whole of it, with `id` (the maintainer,
// 2026-12-15); "new" is a group of `id` alone. Returns the new custom-group
// map (window id -> group name). `named` holds the names that were typed.
function regroup(customGroups, id, targetKey, members, named) {
    var moving = targetKey.indexOf("custom:") === 0 || targetKey === "new" ? [id] : members.concat([id]);
    var out = customGroups;
    moving.forEach(function (w) { out = leave(out, w, named); });
    out = Object.assign({}, out);
    var name = targetKey.indexOf("custom:") === 0 ? targetKey.substring(7) : uniqueName(out, defaultGroupName);
    moving.forEach(function (w) { out[w] = name; });
    return out;
}

// `id` leaves its custom group. A group left with one window ends, unless its
// name was typed. Returns the new map.
function leave(customGroups, id, named) {
    var name = customGroups[id];
    var out = {};
    var left = [];
    for (var k in customGroups) {
        if (k !== id) {
            out[k] = customGroups[k];
            if (customGroups[k] === name) {
                left.push(k);
            }
        }
    }
    if (name !== undefined && left.length === 1 && !(named && named[name])) {
        delete out[left[0]];
    }
    return out;
}

// Renames a Custom-mode group; the new name is made unique. A blank one brings
// back the name a new group gets. Returns the new map.
function rename(customGroups, oldName, newName) {
    var name = newName.trim();
    if (name === "") {
        name = defaultGroupName;
    }
    if (name === oldName) {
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

// A name's color among `badges`. One equal to `kept` (the theme's color for
// groups made by hand, or undefined) gives way to the next, so every other
// name keeps its color.
function badge(name, badges, kept) {
    var h = 0;
    for (var i = 0; i < name.length; ++i) {
        h = (h * 31 + name.charCodeAt(i)) % 65521;
    }
    for (var step = 0; step < badges.length; ++step) {
        var color = badges[(h + step) % badges.length];
        if (kept === undefined || !Qt.colorEqual(color, kept)) {
            return color;
        }
    }
    return badges[h % badges.length]; // it is the only one there is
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
