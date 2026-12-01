// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The overview's grouping rules (src/kwin/qml/grouping.js), with no KWin.
import QtQuick
import QtTest
import "../../src/kwin/qml/grouping.js" as Grouping

TestCase {
    name: "Grouping"

    function win(id, app, recency, tileSet, custom) {
        return { id: id, appId: app, appName: app, title: id, recency: recency, tileSet: tileSet || "", customGroup: custom || "" };
    }

    // a1, a2 of app A; b1 of B; c1, c2 of C tiled together.
    function sample() {
        return [win("a1", "A", 5), win("b1", "B", 9), win("a2", "A", 7), win("c1", "C", 3, "t"), win("c2", "C", 1, "t")];
    }

    function keys(groups) {
        return groups.map(function (g) { return g.key + "=" + g.windows.join(","); });
    }

    function test_byApp() {
        // Groups most recent first; windows in a group most recent first; the
        // tile set kept together as its own group (plate wov-tray).
        compare(keys(Grouping.group(sample(), "app")), ["app:B=b1", "app:A=a2,a1", "tile-set:t=c1,c2"]);
    }

    function test_tileSets() {
        compare(keys(Grouping.group(sample(), "tile-sets")), ["window:b1=b1", "window:a2=a2", "window:a1=a1", "tile-set:t=c1,c2"]);
    }

    function test_tileSetNamedByItsApps() {
        // Named by its apps, most recent first, each once (2026-12-01).
        var ws = [win("c1", "Files", 3, "t"), win("d1", "Notes", 4, "t"), win("c2", "Files", 1, "t")];
        var g = Grouping.group(ws, "app");
        compare(g.length, 1);
        compare(g[0].name, "Notes + Files");
        compare(g[0].apps, undefined);
    }

    function test_loneTiledWindowIsNoSet() {
        var ws = [win("a1", "A", 2, "t"), win("a2", "A", 1)];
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
        var g = Grouping.regroup({}, {}, "a1", "window:b1");
        compare(g, { a1: "New group", b1: "New group" });
        g = Grouping.regroup(g, {}, "c1", "custom:New group");
        g = Grouping.regroup(g, {}, "a2", "new");
        compare(g.a2, "New group 2");
        ws.forEach(function (w) { w.customGroup = g[w.id] || ""; });
        compare(keys(Grouping.group(ws, "custom")), ["custom:New group=b1,a1,c1", "custom:New group 2=a2", "window:c2=c2"]);
        g = Grouping.ungroup(g, "a1");
        compare(g.a1, undefined);
    }

    function test_rename() {
        var g = { a1: "New group", b1: "New group", c1: "Work" };
        var r = Grouping.rename(g, "New group", "Research");
        compare(r, { a1: "Research", b1: "Research", c1: "Work" });
        compare(Grouping.rename(r, "Research", "Work").a1, "Work 2"); // names stay unique
        compare(Grouping.rename(r, "Research", "  "), r); // blank keeps the name
    }

    function test_deckOrder() {
        compare(Grouping.deckOrder(sample()), ["b1", "a2", "a1", "c1", "c2"]);
    }
}
