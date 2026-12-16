// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The overview's grouping rules (src/kwin/qml/grouping.js), with no KWin.
import QtQuick
import QtTest
import "../../src/kwin/qml/grouping.js" as Grouping

TestCase {
    name: "Grouping"

    // `place`: a tile (below), or "" for a floating window.
    function win(id, app, recency, place, custom, more) {
        var p = tiles[place] || [300, 300, 200, 200];
        return Object.assign({ id: id, appId: app, appName: app, title: id, recency: recency, customGroup: custom || "",
                               stacking: recency, tiled: !!place, minimized: false, screen: "",
                               x: p[0], y: p[1], width: p[2], height: p[3] }, more || {});
    }
    // Tiles of a 1000 x 800 screen.
    readonly property var tiles: ({
        left: [0, 0, 500, 800], right: [500, 0, 500, 800],
        topLeft: [0, 0, 500, 400], bottomLeft: [0, 400, 500, 400],
        wideLeft: [0, 0, 520, 800] // an app a little larger than its tile
    })

    // a1, a2 of app A; b1 of B; c1, c2 of C tiled side by side.
    function sample() {
        return [win("a1", "A", 5), win("b1", "B", 9), win("a2", "A", 7), win("c1", "C", 3, "left"), win("c2", "C", 1, "right")];
    }
    // The layers, top first: their windows, each layer's topmost first.
    function pile(ws) {
        return Grouping.layers(ws).map(function (l) { return l.number + ":" + l.windows.map(function (w) { return w.id; }).join(","); });
    }
    function notes(ws) {
        return Grouping.layers(ws).map(Grouping.layerNote);
    }

    function keys(groups) {
        return groups.map(function (g) { return g.key + "=" + g.windows.join(","); });
    }

    function test_byApp() {
        // Groups most recent first; windows in a group most recent first; the
        // tile set kept together as its own group (plate wov-tray).
        compare(keys(Grouping.group(sample(), "app")), ["app:B=b1", "app:A=a2,a1", "tile-set:c1+c2=c1,c2"]);
    }

    // The Tile sets tab: the workspace's layers (the maintainer, 2026-12-15;
    // the letters are the approved mockup's, "Which windows share a layer").
    function test_tileSets() {
        var g = Grouping.group(sample(), "tile-sets");
        compare(keys(g), ["window:b1=b1", "window:a2=a2", "window:a1=a1", "tile-set:c1+c2=c1,c2"]);
        compare(g.map(function (x) { return x.layer; }), [1, 2, 3, 4]);
        compare(g.map(function (x) { return x.note; }), ["floating", "floating", "floating", "2 windows"]);
    }
    function test_layerSideBySide() { // A
        compare(pile([win("f", "F", 2, "left"), win("k", "K", 1, "right")]), ["1:f,k"]);
    }
    function test_layerCovered() { // B
        var ws = [win("f", "F", 1, "left"), win("k", "K", 2, "right"), win("n", "N", 3, "left")];
        compare(pile(ws), ["1:n,k", "2:f"]);
        compare(notes(ws), ["2 windows", "covered"]);
    }
    function test_layerTwoLayouts() { // C, then F: the covered left one is raised
        var ws = [win("f", "F", 1, "left"), win("k", "K", 2, "right"), win("n", "N", 3, "left"), win("o", "O", 4, "right")];
        compare(pile(ws), ["1:o,n", "2:k,f"]);
        ws[0].stacking = 5;
        compare(pile(ws), ["1:f,o", "2:n,k"]);
    }
    function test_layerPartlyCovered() { // D: a quarter over a half
        var ws = [win("f", "F", 1, "left"), win("k", "K", 2, "right"), win("q", "Q", 3, "topLeft")];
        compare(pile(ws), ["1:q,k", "2:f"]);
        // A quarter hidden under that half lies below it, not beside the top.
        ws.push(win("h", "H", 0, "bottomLeft"));
        compare(pile(ws), ["1:q,k", "2:f", "3:h"]);
        // Two quarters and a half are one layout.
        compare(pile([win("q", "Q", 3, "topLeft"), win("h", "H", 2, "bottomLeft"), win("k", "K", 1, "right")]), ["1:q,h,k"]);
    }
    function test_layerFloatingSplitsNothing() { // E, and J: two floating ones
        var ws = [win("f", "F", 1, "left"), win("c", "C", 2), win("k", "K", 3, "right"), win("d", "D", 4)];
        compare(pile(ws), ["1:d", "2:k,f", "3:c"]);
        compare(notes(ws), ["floating", "2 windows", "floating"]);
    }
    function test_layerMinimized() { // G, H
        var ws = [win("f", "F", 9, "left", "", { minimized: true }), win("k", "K", 8, "right", "", { minimized: true }), win("c", "C", 1)];
        compare(pile(ws), ["1:c", "2:f,k"]);
        compare(notes(ws), ["floating", "minimized"]);
        ws[1].minimized = false;
        compare(pile(ws), ["1:k", "2:c", "3:f"]);
        compare(notes(ws), ["", "floating", "minimized"]);
    }
    function test_layerMaximized() { // I
        var ws = [win("f", "F", 1, "left"), win("k", "K", 2, "right"), win("m", "M", 3, "", "", { maximized: true, x: 0, y: 0, width: 1000, height: 800 })];
        compare(pile(ws), ["1:m", "2:k,f"]);
        compare(notes(ws), ["", "2 windows"]);
    }
    function test_layerIgnoresTinyOverlap() {
        compare(pile([win("f", "F", 2, "wideLeft"), win("k", "K", 1, "right")]), ["1:f,k"]);
    }
    function test_layersNeverSpanScreens() {
        var ws = [win("f", "F", 4, "left", "", { screen: "one" }), win("k", "K", 3, "right", "", { screen: "two" }), win("n", "N", 2, "right", "", { screen: "one" })];
        compare(pile(ws), ["1:f,n", "1:k"]);
    }

    // The tab's rows: in order, inside the area, not overlapping.
    function test_rows_data() {
        return [{ tag: "one", n: 1 }, { tag: "two", n: 2 }, { tag: "five", n: 5 }, { tag: "twelve", n: 12 }, { tag: "thirty", n: 30 }];
    }
    function test_rows(data) {
        var sizes = [];
        for (var i = 0; i < data.n; ++i) {
            sizes.push(i % 3 === 1 ? { width: 300, height: 420 } : { width: 1280, height: 800 });
        }
        var r = Grouping.rows(sizes, 1200, 660, 32, 56, 44, 130);
        compare(r.length, data.n);
        r.forEach(function (a, i) {
            verify(a.x >= -0.5 && a.y >= -0.5 && a.x + a.width <= 1200.5 && a.y + a.height <= 660.5, i + ": " + JSON.stringify(a));
            verify(a.width > 0 && a.height > 32, JSON.stringify(a));
            if (i > 0) {
                var p = r[i - 1];
                var sameRow = a.x > p.x;
                verify(sameRow ? a.x >= p.x + p.width + 55 : a.y >= p.y, i + " after " + JSON.stringify(p) + ": " + JSON.stringify(a));
            }
        });
        compare(Grouping.rows([], 100, 100, 1, 1, 1, 1), []);
    }

    function test_tileSetNamedByItsApps() {
        // Named by its apps, most recent first, each once (2026-12-01).
        var ws = [win("c1", "Files", 3, "topLeft"), win("d1", "Notes", 4, "right"), win("c2", "Files", 1, "bottomLeft")];
        var g = Grouping.group(ws, "app");
        compare(g.length, 1);
        compare(g[0].name, "Notes + Files");
    }

    function test_loneTiledWindowIsNoSet() {
        var ws = [win("a1", "A", 2, "left"), win("a2", "A", 1)];
        compare(keys(Grouping.group(ws, "app")), ["app:A=a1,a2"]);
    }

    function test_ungrouped() {
        compare(Grouping.group(sample(), "ungrouped").length, 5);
    }

    function test_unknownModeFallsBack() {
        compare(keys(Grouping.group(sample(), "nonsense")), keys(Grouping.group(sample(), Grouping.defaultMode)));
    }

    function test_custom() {
        var ws = sample();
        var g = Grouping.regroup({}, "a1", "window:b1", ["b1"], {});
        compare(g, { a1: "New group", b1: "New group" });
        g = Grouping.regroup(g, "c1", "custom:New group", ["a1", "b1"], {});
        g = Grouping.regroup(g, "a2", "new", [], {});
        compare(g.a2, "New group 2");
        ws.forEach(function (w) { w.customGroup = g[w.id] || ""; });
        compare(keys(Grouping.group(ws, "custom")), ["custom:New group=b1,a1,c1", "custom:New group 2=a2", "window:c2=c2"]);
        g = Grouping.leave(g, "a1", {});
        compare(g, { b1: "New group", c1: "New group", a2: "New group 2" });
    }
    // Dropping on a stack groups the whole stack (the maintainer, 2026-12-15).
    function test_dropOnAStackTakesTheWholeStack() {
        var g = Grouping.regroup({}, "b1", "app:A", ["a2", "a1"], {});
        compare(g, { a2: "New group", a1: "New group", b1: "New group" });
        // Its windows leave the groups they were in.
        g = Grouping.regroup({ a1: "Trip", x: "Trip", y: "Trip" }, "b1", "app:A", ["a2", "a1"], { Trip: true });
        compare(g, { x: "Trip", y: "Trip", a2: "New group", a1: "New group", b1: "New group" });
    }
    // One window left: a typed name keeps the group, the offered one does not.
    function test_lastWindow() {
        var g = { a1: "New group", b1: "New group", c1: "Trip", c2: "Trip" };
        compare(Grouping.leave(g, "a1", { Trip: true }), { c1: "Trip", c2: "Trip" });
        compare(Grouping.leave(g, "c1", { Trip: true }), { a1: "New group", b1: "New group", c2: "Trip" });
        compare(Grouping.leave(g, "none", {}), g);
        // Moving on to another group counts as leaving.
        compare(Grouping.regroup(g, "a1", "custom:Trip", ["c1", "c2"], {}), { a1: "Trip", c1: "Trip", c2: "Trip" });
    }
    // In Custom, the other windows keep the stacks of the tab you came from.
    function test_customKeepsTheArrangement() {
        var ws = sample();
        ws[1].customGroup = "Trip"; // b1
        compare(keys(Grouping.group(ws, "custom", "app")), ["custom:Trip=b1", "app:A=a2,a1", "tile-set:c1+c2=c1,c2"]);
        compare(keys(Grouping.group(ws, "custom", "tile-sets")), ["custom:Trip=b1", "window:a2=a2", "window:a1=a1", "tile-set:c1+c2=c1,c2"]);
        compare(keys(Grouping.group(ws, "custom", "ungrouped")), ["custom:Trip=b1", "window:a2=a2", "window:a1=a1", "window:c1=c1", "window:c2=c2"]);
        // A set with a window in a group is a set no more here.
        ws[3].customGroup = "Trip"; // c1
        compare(keys(Grouping.group(ws, "custom", "app")), ["custom:Trip=b1,c1", "app:A=a2,a1", "app:C=c2"]);
        // The other tabs build their own groups, whatever Custom holds.
        compare(keys(Grouping.group(ws, "app")), ["app:B=b1", "app:A=a2,a1", "tile-set:c1+c2=c1,c2"]);
    }
    // Pulled out: the window stands alone, still tiled if it was.
    function test_apart() {
        var ws = sample();
        ws[0].apart = true; // a1, from its app's stack
        ws[3].apart = true; // c1, from its tile set
        compare(keys(Grouping.group(ws, "app")), ["app:B=b1", "app:A=a2", "apart:a1=a1", "apart:c1=c1", "app:C=c2"]);
        compare(Grouping.group(ws, "app").map(function (g) { return g.note || ""; }), ["", "", "set apart", "set apart", ""]);
        compare(pile(ws), ["1:b1", "2:a2", "3:a1", "4:c1", "5:c2"]);
        compare(notes(ws), ["floating", "floating", "floating", "set apart", ""]);
        // Renaming it renames its app's stack.
        compare(Grouping.withNames(Grouping.group(ws, "app"), { "app:A": "Thesis" }).map(function (g) { return g.name; }), ["B", "Thesis", "Thesis", "C", "C"]);
        // It still covers what lies under it.
        ws.push(win("d1", "D", 0, "left"));
        compare(pile(ws)[5], "6:d1");
        compare(notes(ws)[5], "covered");
    }

    function test_rename() {
        var g = { a1: "New group", b1: "New group", c1: "Work" };
        var r = Grouping.rename(g, "New group", "Research");
        compare(r, { a1: "Research", b1: "Research", c1: "Work" });
        compare(Grouping.rename(r, "Research", "Work").a1, "Work 2"); // names stay unique
        compare(Grouping.rename(r, "Research", "  ").a1, "New group"); // blank: the automatic name
        compare(Grouping.rename(r, "Research", "Research"), r);
    }

    // Names given to app stacks, tile sets and layers (2026-12-15).
    function test_names() {
        var ws = sample();
        var names = Grouping.named({}, "app:A", "Thesis");
        names = Grouping.named(names, "tile-set:c1+c2", " Docs and build ");
        function shown(mode) {
            return Grouping.withNames(Grouping.group(ws, mode), names).map(function (g) { return g.name; });
        }
        compare(shown("app"), ["B", "Thesis", "Docs and build"]);
        compare(shown("tile-sets"), ["b1", "a2", "a1", "Docs and build"]);
        compare(shown("ungrouped"), ["b1", "a2", "a1", "c1", "c2"]);
        // A set's name belongs to exactly its windows, and comes back.
        ws[4].minimized = true;
        compare(shown("app"), ["B", "Thesis", "C"]);
        ws[4].minimized = false;
        compare(shown("app"), ["B", "Thesis", "Docs and build"]);
        // Blank: the automatic name.
        names = Grouping.named(names, "app:A", "");
        compare(shown("app"), ["B", "A", "Docs and build"]);
    }
    function test_whichNamesCanChange() {
        function keysOf(mode) {
            return Grouping.withNames(Grouping.group(sample(), mode), {}).map(function (g) { return g.nameKey; });
        }
        compare(keysOf("app"), ["app:B", "app:A", "tile-set:c1+c2"]);
        compare(keysOf("tile-sets"), ["tile-set:b1", "tile-set:a2", "tile-set:a1", "tile-set:c1+c2"]);
        compare(keysOf("ungrouped"), ["", "", "", "", ""]); // a window's own title
    }

    // The automatic badges leave the hand-made one's color to it.
    function test_badgeColors() {
        var ember = ["#6fa8ff", "#57c7a4", "#e58a5c", "#c79bff", "#f2c14e", "#ff8a8a"];
        var names = [];
        for (var i = 0; i < 60; ++i) {
            names.push("App " + i);
        }
        var landed = names.filter(function (n) { return Grouping.badge(n, ember, undefined) === "#c79bff"; });
        verify(landed.length > 0); // else this proves nothing
        names.forEach(function (n) {
            var before = Grouping.badge(n, ember, undefined);
            var now = Grouping.badge(n, ember, Qt.color("#C79BFF")); // the theme hands out colors
            compare(now, before === "#c79bff" ? "#f2c14e" : before, n);
        });
        // A theme's other colors are untouched, and one color is better than none.
        names.forEach(function (n) { compare(Grouping.badge(n, ember, "#123456"), Grouping.badge(n, ember, undefined)); });
        compare(Grouping.badge("App", ["#c79bff"], "#c79bff"), "#c79bff");
    }

    function test_deckOrder() {
        compare(Grouping.deckOrder(sample()), ["b1", "a2", "a1", "c1", "c2"]);
    }
}
