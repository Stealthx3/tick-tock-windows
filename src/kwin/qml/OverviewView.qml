// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The window overview on one screen (artbook rules 5.13 to 5.18; plates
// wov-tray, wov-spread, wov-group): every window, gathered into groups, laid
// out in the spirit of Exposé. Started from KWin's Overview effect: the group
// cells are placed by KWin's own ExpoLayout (org.kde.kwin.private.effects), as
// KWin's WindowHeap.qml places window cells.
//
// - Choosing a group with one window switches to it; a tile set comes back as
//   one unit; any other group spreads into its windows, most recent first,
//   and the other groups shrink to a row of small stacks below (plate wov-spread).
// - The switch at the top changes the group mode; typing filters (plate wov-tray).
// - Right-click, or press and hold, on a window asks for its window pie (rule 5.18).
//
// Values marked PLACEHOLDER are not given by a design document.
import QtQuick
import QtQuick.Window
import org.kde.kwin as KWin
import org.kde.kwin.private.effects
import "actions.js" as Actions
import "grouping.js" as Grouping
import "gestures" // Fingers

FocusScope {
    id: view
    focus: true

    // Set by the effect.
    property var effect: null
    property var screen: null
    property real speed: 1

    property var windows: []
    property var groups: []
    // The same, for the layout that shows them: the Tile sets tab shows the
    // workspace's layers in their order, the other tabs use KWin's layout.
    property var expoGroups: []
    property var layerGroups: []
    property string spreadKey: ""
    // The aimed cell (keyboard): its objectName, "group:<key>" or, in a
    // spread, "window:<id>". Empty: none yet (the first one in reading order).
    property string aimedKey: ""
    property string filterText: ""

    readonly property color amber: Look.accent // the active theme's accent

    // Motion (motion studies, ovtray, ovspread and ovgroup; built as written,
    // the maintainer's decision of 2026-12-01, to be tuned on hardware). Every
    // timing runs at `speed`.
    readonly property int regroupMs: 260  // a window joins or leaves a group
    readonly property int spreadMs: 320   // a group spreads, or closes again
    readonly property int dealMs: 380     // Ungrouped: the stacks deal out
    readonly property int nameFadeMs: 160 // the names, once the stacks settle
    // Where each window's stack was before the last change, by window id, in
    // this item's coordinates; and how long the move from there takes.
    property var lastRects: ({})
    property int moveMs: 0
    property string lastMode: ""
    property real openFade: 0
    SequentialAnimation {
        id: opening
        PauseAnimation { duration: view.still ? 0 : view.flightMs * view.speed * 2 / 3 }
        NumberAnimation { target: view; property: "openFade"; from: 0; to: 1; duration: view.nameFadeMs * view.speed }
    }
    NumberAnimation { id: closing; target: view; property: "openFade"; to: 0; duration: 60 * view.speed }

    // The flight: the windows go from their places on the desktop to their
    // groups, and back when the overview closes (Flight.qml; motion study
    // "The window overview opens and closes", 2026-12-16).
    readonly property int flightMs: 240
    /// Nothing flies: Alt+Tab, whose quick tap has to switch at once, and
    /// with effects off.
    property bool still: false
    /// 0: everything as on the desktop. 1: the overview.
    property real landed: 0
    readonly property bool flying: flight.parts.length > 0
    property bool leaving: false
    property var afterLeaving: null
    NumberAnimation {
        id: flyer
        target: view
        property: "landed"
        duration: view.flightMs * view.speed
        easing.type: Easing.InOutCubic
        onFinished: {
            if (view.leaving) {
                view.afterLeaving();
            } else {
                flight.parts = [];
            }
        }
    }
    /// Where each window is drawn in the overview, by its id; one that its
    /// stack does not show is behind the stack's last card.
    function places() {
        var out = {};
        (spreadKey !== "" ? cellsIn(spreadLayout).concat(shrunkCells()) : groupCells()).forEach(function (st) {
            if (!st.windows || st.windows.length === 0 || st.width <= 1) {
                return;
            }
            var cards = st.restRects();
            st.windows.forEach(function (w, i) {
                var c = cards[Math.min(i, cards.length - 1)];
                if (c) {
                    out[Actions.idOf(w)] = st.mapToItem(view, c.x, c.y, c.width, c.height);
                }
            });
        });
        return out;
    }
    function shrunkCells() {
        var out = [];
        for (var i = 0; i < shrunkRepeater.count; ++i) {
            out.push(shrunkRepeater.itemAt(i));
        }
        return out;
    }
    /// The windows with both their places, and the panels and bands, which
    /// fade; null while a place is not known yet (KWin's layout comes a frame
    /// later). `there` null: everything as it is on the desktop.
    function partsTo(there) {
        var order = KWin.Workspace.stackingOrder;
        var g = screen.geometry;
        var out = [];
        for (var i = 0; i < order.length; ++i) {
            var w = order[i];
            var stays = w.dock && w.output === screen && !w.minimized;
            if (!stays && windows.indexOf(w) < 0) {
                continue;
            }
            var from = Qt.rect(w.x - g.x, w.y - g.y, w.width, w.height);
            var to = stays || there === null ? from : there[Actions.idOf(w)];
            if (!to) {
                return null;
            }
            out.push({ window: w, from: from, to: to, seen: !w.minimized, stays: stays });
        }
        return out;
    }
    function takeOff() {
        var parts = partsTo(places());
        if (parts === null) {
            return false;
        }
        flight.parts = parts;
        tellFlight("in");
        flyer.to = 1;
        flyer.restart();
        opening.restart();
        return true;
    }
    Timer {
        id: untilLaidOut
        property int tries: 0
        interval: 1
        repeat: true
        onTriggered: {
            if (view.takeOff()) {
                stop();
            } else if (++tries > 50) { // no layout: the overview as it is
                stop();
                flight.parts = [];
                view.landed = 1;
                opening.restart();
            }
        }
    }
    function tellFlight(way) {
        var list = r => [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)];
        pieEvent("overview-flight", { way: way, ms: flyer.duration, screen: screen.name,
            windows: flight.parts.map(p => ({ window: Actions.idOf(p.window), from: list(p.from), to: list(p.to), stays: p.stays })) });
    }
    /// Back to the desktop, then `then()`.
    function leave(then) {
        afterLeaving = then;
        var parts = still || leaving ? null : flying ? flight.parts : partsTo(places());
        if (parts === null) {
            then();
            return;
        }
        leaving = true;
        untilLaidOut.stop();
        opening.stop();
        closing.restart();
        flight.parts = parts;
        tellFlight("out");
        flyer.to = 0;
        flyer.restart();
    }
    /// A key or a click while it leaves: at the end at once.
    function hurry() {
        if (leaving) {
            flyer.complete();
        }
    }

    // The groups' stacks (GroupCell), in KWin's layout or in the Tile sets
    // tab's rows; a spread group's windows.
    function cellsIn(layout) {
        var out = [];
        for (var i = 0; i < layout.children.length; ++i) {
            if (layout.children[i].contentItem) {
                out.push(layout.children[i].contentItem);
            }
        }
        return out;
    }
    function groupCells() {
        return cellsIn(groupLayout).concat(cellsIn(layerLayout));
    }
    function stacksNow() {
        var out = groupCells().concat(cellsIn(spreadLayout));
        for (var j = 0; j < shrunkRepeater.count; ++j) {
            out.push(shrunkRepeater.itemAt(j));
        }
        return out;
    }
    function remember(ms) {
        var rects = {};
        stacksNow().forEach(function (st) {
            if (!st || !st.visible || !st.windows) {
                return;
            }
            var r = st.mapToItem(view, 0, 0, st.width, st.height);
            st.windows.forEach(function (w) {
                rects[Actions.idOf(w)] = Qt.rect(r.x, r.y, r.width, r.height);
            });
        });
        lastRects = rects;
        moveMs = ms;
    }
    function fromRectOf(windows) {
        return windows && windows.length > 0 ? lastRects[Actions.idOf(windows[0])] : undefined;
    }
    function setSpread(key) {
        if (key !== spreadKey) {
            remember(spreadMs);
            spreadKey = key;
        }
    }
    readonly property var spreadGroup: {
        for (var i = 0; i < groups.length; ++i) {
            if (groups[i].key === spreadKey) {
                return groups[i];
            }
        }
        return null;
    }

    // The pie could not open here (a module is missing): the effect reports it.
    signal windowPieRequested(var window, point position)
    signal pieEvent(string event, var data)
    signal hostActionRequested(var action)
    signal done()

    // Dragging a window (the approved design of 2026-12-15): from any tab, any
    // card of a stack or a spread, one window at a time. Where it is let go
    // decides what happens: on a stack or a window, they become a group; on
    // empty space, it stands on its own; where it came from, nothing.
    readonly property bool customMode: Shared.groupMode === "custom" && spreadKey === ""
    // Not under an open pie: a pull on one of its slices would drag the card
    // below it instead.
    readonly property bool canDrag: !Shared.flipping && renaming === "" && !pieLayer.pieOpen
    // On another screen the window moves there, and joins the stack it lands
    // on. The drag is shared by the views of all screens (Shared).
    readonly property var dragWindow: Shared.dragWindow
    readonly property string heldId: dragWindow ? Actions.idOf(dragWindow) : ""
    readonly property point dragPos: view.mapFromGlobal(Shared.dragAt.x, Shared.dragAt.y)
    // The window in hand comes from another screen, and is over this one.
    readonly property bool welcoming: dragWindow !== null && Shared.dropView === view && dragWindow.output !== screen
    // What letting go here would do: { key, label, group, members, back, out,
    // move }, or null for nothing.
    readonly property var drop: Shared.dropView === view ? Shared.drop : null
    readonly property string dropKey: drop && !drop.out && !drop.move ? drop.key : ""
    readonly property string dropLabel: drop ? drop.label : ""
    // The group whose name is being edited, by its nameKey (grouping.js), and
    // what was typed so far.
    property string renaming: ""
    property string renameDraft: ""
    readonly property var renamingGroup: groups.filter(function (g) { return renaming !== "" && g.nameKey === renaming; })[0] || null

    // The drop of the window in hand at `pos` (this item's coordinates).
    function dropAt(pos) {
        var here = dropHere(pos);
        return here || dragWindow.output === screen ? here
            : { key: "", move: true, label: "Move to this screen" + (Actions.isTiled(dragWindow) ? " \u00B7 untile" : "") };
    }
    function dropHere(pos) {
        function over(item) {
            return item && item.visible && item.contains(item.mapFromItem(view, pos.x, pos.y));
        }
        if (over(newSlot)) {
            return { key: "new", label: "", members: [] };
        }
        if (spreadKey !== "") {
            for (var i = 0; i < shrunkRepeater.count; ++i) {
                if (over(shrunkRepeater.itemAt(i))) {
                    return dropOn(shrunkRepeater.itemAt(i).modelData);
                }
            }
            // A window beside it: just those two.
            var beside = cellsIn(spreadLayout).filter(over)[0];
            if (beside) {
                var w = beside.windows[0];
                return w === dragWindow ? null : { key: "window:" + Actions.idOf(w), label: "New group with " + w.caption, members: [Actions.idOf(w)] };
            }
            return over(otherRow) ? dropOut() : null;
        }
        var cell = groupCells().filter(over)[0];
        return cell ? dropOn(cell.group) : dropOut();
    }
    function dropOn(group) {
        var id = heldId;
        if (group.windows.indexOf(id) >= 0) {
            return null; // where it came from
        }
        var back = Shared.backInto(id, group, windows);
        if (back) {
            return { key: group.key, label: "Back to " + back.name, group: group, back: true };
        }
        if (group.kind === "custom") {
            // Its own group, seen on another screen: only the move.
            return Shared.customGroups[id] === group.autoName ? null : { key: group.key, label: "Add to " + group.name, group: group };
        }
        return { key: group.key, label: "New group with " + group.name + (group.windows.length > 1 ? " (" + group.windows.length + ")" : ""), group: group };
    }
    function dropOut() {
        var dragFrom = Shared.dragFrom;
        if (dragWindow.output !== screen || !dragFrom || (dragFrom.windows.length < 2 && dragFrom.kind !== "custom")) {
            return null; // it stands alone already
        }
        return { key: "", out: true, label: dragFrom.kind === "tile-set" ? "On its own \u00B7 stays tiled" : "On its own" };
    }
    function beginDrag(window, from, scenePos) {
        if (!canDrag) {
            return;
        }
        Shared.dragFrom = from;
        Shared.dragWindow = window;
        moveDrag(scenePos);
    }
    function moveDrag(scenePos) {
        if (!dragWindow) {
            return;
        }
        var at = view.mapFromItem(null, scenePos.x, scenePos.y);
        Shared.dragAt = view.mapToGlobal(at.x, at.y);
        var over = Shared.viewAt(Shared.dragAt);
        var was = Shared.drop;
        Shared.dropView = over;
        Shared.drop = over ? over.dropAt(over.mapFromGlobal(Shared.dragAt.x, Shared.dragAt.y)) : null;
        var now = Shared.drop;
        if ((now ? now.label + now.key : "") !== (was ? was.label + was.key : "")) {
            pieEvent("drop-target", { key: now ? now.key : "", label: now ? now.label : "", out: !!now && !!now.out, move: !!now && !!now.move, screen: over ? over.screen.name : "" });
        }
    }
    function cancelDrag() {
        Shared.endDrag();
    }
    function endDrag() {
        if (!dragWindow) {
            return; // let go with Esc before
        }
        var id = heldId;
        var title = dragWindow.caption;
        var to = Shared.drop;
        var there = Shared.dropView;
        cancelDrag();
        if (!to) {
            return;
        }
        if (there !== view) {
            there.take(id, title, to);
        } else if (to.out) {
            pullOut(id, title);
        } else if (to.back) {
            Shared.putBack(id);
            tell(title + " is back in its group");
            pieEvent("put-back", { window: id });
        } else {
            makeGroup(id, title, to);
        }
    }
    // A window dropped here from another screen's view.
    function take(id, title, to) {
        // The keyboard comes along, for the new group's name and for undo.
        if (effect && effect.activateView) {
            effect.activateView(effect.viewForScreen(screen));
        }
        view.forceActiveFocus();
        Shared.moveToScreen(id, screen, to.move ? null : function () { view.makeGroup(id, title, to); });
        if (to.move) {
            tell(title + " moved to this screen");
        }
        pieEvent("moved-to-screen", { window: id, screen: screen.name, group: Shared.customGroups[id] || "" });
    }
    function pullOut(id, title) {
        if (Shared.pullOut(id)) {
            if (spreadGroup && spreadGroup.windows.length < 2) {
                setSpread(""); // one window left: nothing to spread
            }
            tell(title + " taken out");
            pieEvent("pulled-out", { window: id, apart: Shared.apart[id] || "" });
        }
    }
    function makeGroup(id, title, to) {
        var joined = to.key.indexOf("custom:") === 0;
        // The switch slides to Custom once the group has closed up.
        thumb.wait = Shared.groupMode !== "custom" ? regroupMs : 0;
        setSpread("");
        Shared.regroup(id, to.key, windows, to.members || to.group.windows);
        var name = Shared.customGroups[id] || "";
        pieEvent("regrouped", { window: id, target: to.key, group: name });
        if (joined) {
            tell(title + " added to " + name);
        } else {
            // A group made here has its name ready to edit (plate wov-group).
            renameDraft = name;
            renamingIsNew = true;
            renameOld = name;
            renaming = "custom:" + name;
        }
    }
    // Ctrl+Z: one change at a time, back to this opening of the overview.
    function undo() {
        if (Shared.undo()) {
            renaming = "";
            note = "";
            pieEvent("undone", { mode: Shared.groupMode, left: Shared.history.length });
            Qt.callLater(view.forceActiveFocus);
        }
    }
    // What just changed, for a few seconds, and that it can be undone.
    property string note: ""
    function tell(what) {
        note = what + " \u00B7 Ctrl+Z undoes";
        noteTime.restart();
    }
    Timer {
        id: noteTime
        interval: 4000 // PLACEHOLDER
        onTriggered: view.note = ""
    }
    function beginRename(group) {
        if (!group || group.nameKey === "" || Shared.flipping || pieLayer.pieOpen) {
            return;
        }
        renameDraft = group.name;
        renamingIsNew = false;
        renameAuto = group.kind === "custom" ? Grouping.defaultGroupName : group.autoName;
        renaming = group.nameKey;
    }
    function finishRename(text) {
        if (renaming !== "") {
            var key = renaming;
            var was = renamingGroup ? renamingGroup.name : "";
            renaming = "";
            if (text !== was) {
                Shared.rename(key, text);
                if (text.trim() !== "") {
                    tell("Renamed to " + text.trim());
                }
            }
            pieEvent("renamed", { key: key, from: was, to: text });
        }
        Qt.callLater(view.forceActiveFocus);
    }
    function cancelRename() {
        renaming = "";
        Qt.callLater(view.forceActiveFocus);
    }
    // F2: the aimed stack's name, or in a spread the spread group's.
    function renameAimed() {
        var key = spreadKey !== "" ? spreadKey : aimedCell() ? aimedCell().key.substring(6) : "";
        beginRename(groups.filter(function (g) { return g.key === key; })[0] || null);
    }

    function openWindowPie(window, position) {
        if (!pieLayer.open(window, position)) {
            windowPieRequested(window, position);
        }
    }

    // The cells the keyboard can aim, in reading order (rows top to bottom,
    // left to right): the groups, or a spread group's windows. Groups a
    // filter dims are skipped.
    function aimables() {
        var out = [];
        var cells = spreadKey !== "" ? cellsIn(spreadLayout) : groupCells();
        for (var i = 0; i < cells.length; ++i) {
            var c = cells[i];
            if (c.objectName === "" || c.dimmed || c.windows.length === 0) {
                continue;
            }
            var p = c.mapToItem(view, 0, 0);
            out.push({ key: c.objectName, item: c, x: p.x, y: p.y, w: c.width, h: c.height, windows: c.windows });
        }
        out.sort(function (a, b) {
            var sameRow = Math.abs((a.y + a.h / 2) - (b.y + b.h / 2)) < Math.min(a.h, b.h) / 2;
            return sameRow ? a.x - b.x : a.y - b.y;
        });
        return out;
    }
    function aimedCell() {
        var list = aimables();
        for (var i = 0; i < list.length; ++i) {
            if (list[i].key === aimedKey) {
                return list[i];
            }
        }
        return null;
    }
    // After a change (a filter, a spread, a window gone): keep the aim on an
    // aimable cell, else the first one.
    function keepAim() {
        if (!aimedCell()) {
            var list = aimables();
            aimedKey = list.length > 0 ? list[0].key : "";
        }
    }
    function stepAim(delta) {
        var list = aimables();
        if (list.length === 0) {
            return;
        }
        var at = -1;
        for (var i = 0; i < list.length; ++i) {
            if (list[i].key === aimedKey) {
                at = i;
            }
        }
        aimedKey = list[at < 0 ? 0 : Math.max(0, Math.min(list.length - 1, at + delta))].key;
    }
    // Up and Down: the cell in the row above or below whose centre is
    // nearest the aimed one's.
    function stepRow(dir) {
        var list = aimables();
        var at = aimedCell();
        if (list.length === 0 || !at) {
            stepAim(0);
            return;
        }
        var rows = [];
        list.forEach(function (c) {
            var row = rows.length > 0 ? rows[rows.length - 1] : null;
            if (row && Math.abs((row[0].y + row[0].h / 2) - (c.y + c.h / 2)) < Math.min(row[0].h, c.h) / 2) {
                row.push(c);
            } else {
                rows.push([c]);
            }
        });
        var r = -1;
        for (var i = 0; i < rows.length; ++i) {
            if (rows[i].some(function (c) { return c.key === at.key; })) {
                r = i;
            }
        }
        var target = rows[r + dir];
        if (!target) {
            return;
        }
        var cx = at.x + at.w / 2;
        var best = target[0];
        target.forEach(function (c) {
            if (Math.abs(c.x + c.w / 2 - cx) < Math.abs(best.x + best.w / 2 - cx)) {
                best = c;
            }
        });
        aimedKey = best.key;
    }
    // The pointer aims what it moves over (GroupStack: "hover or keyboard").
    // Only a move counts: the first position seen, and a cell that comes to
    // lie under a resting pointer, leave the aim where the keys put it.
    property point lastHover: Qt.point(-1, -1)
    function hoverAim(key, scenePos) {
        var first = lastHover.x < 0;
        var moved = scenePos.x !== lastHover.x || scenePos.y !== lastHover.y;
        lastHover = scenePos;
        if (first || !moved || Shared.flipping || dragWindow !== null || pieLayer.pieOpen || renaming !== "") {
            return;
        }
        aimedKey = key;
    }
    // The aimed cell's window pie, at the cell (Menu, Shift+F10).
    function aimedPie() {
        var a = aimedCell();
        var w = a ? a.windows[0] : null;
        if (w) {
            openWindowPie(w, a.item.mapToItem(view, a.item.width / 2, a.item.height / 2));
        }
    }
    function pickAimed() {
        var a = aimedCell();
        if (!a) {
            return;
        }
        if (a.key.indexOf("window:") === 0) {
            switchTo(a.windows[0]);
            return;
        }
        var key = a.key.substring(6);
        for (var i = 0; i < groups.length; ++i) {
            if (groups[i].key === key) {
                pickGroup(groups[i]);
                return;
            }
        }
    }
    onFilterTextChanged: {
        // Typing aims the first group that matches (reading order).
        aimedKey = "";
        Qt.callLater(view.keepAim);
    }
    Timer {
        id: aimLater
        interval: 50
        onTriggered: view.keepAim()
    }

    // Not while a window is in hand: that would take the card it is dragged
    // by away. Done once it is let go.
    property bool stale: false
    onDragWindowChanged: {
        if (dragWindow === null && stale) {
            refresh();
        }
    }
    function refresh() {
        stale = dragWindow !== null;
        if (stale) {
            return;
        }
        remember(Shared.groupMode === "ungrouped" && lastMode !== "" && lastMode !== "ungrouped" ? dealMs : regroupMs);
        lastMode = Shared.groupMode;
        windows = Shared.shownWindows(screen, KWin.Workspace.currentDesktop);
        // While Alt+Tab flips, groups and cards follow KWin's Alt+Tab order.
        groups = Shared.groups(windows, Shared.groupMode, Shared.flipping ? Shared.flipRank : undefined);
        var layered = Shared.groupMode === "tile-sets";
        expoGroups = layered ? [] : groups;
        layerGroups = layered ? groups : [];
        if (spreadKey !== "" && !spreadGroup) {
            spreadKey = "";
        }
        aimLater.restart(); // after the cells are laid out
    }

    function windowById(id) {
        for (var i = 0; i < windows.length; ++i) {
            if (Actions.idOf(windows[i]) === id) {
                return windows[i];
            }
        }
        return null;
    }

    function groupWindows(group) {
        return group ? group.windows.map(windowById).filter(function (w) { return w !== null; }) : [];
    }

    // The room a group takes on its screen: a tile set that of its windows
    // together, as they are tiled; any other group that of its front window.
    function naturalRect(group) {
        var members = groupWindows(group);
        if (members.length === 0) {
            return Qt.rect(0, 0, 100, 100);
        }
        var x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
        members.slice(0, group.kind === "tile-set" ? members.length : 1).forEach(function (w) {
            x0 = Math.min(x0, w.x);
            y0 = Math.min(y0, w.y);
            x1 = Math.max(x1, w.x + w.width);
            y1 = Math.max(y1, w.y + w.height);
        });
        var g = members[0].output.geometry;
        return Qt.rect(x0 - g.x, y0 - g.y, x1 - x0, y1 - y0);
    }

    function matches(group) {
        if (filterText === "") {
            return true;
        }
        var f = filterText.toLowerCase();
        return groupWindows(group).some(function (w) {
            return w.caption.toLowerCase().indexOf(f) >= 0 || Shared.appName(w).toLowerCase().indexOf(f) >= 0;
        });
    }

    function switchTo(window) {
        Actions.activate(KWin.Workspace, window);
        done();
    }

    function pickGroup(group) {
        if (Shared.pendingGroupWith !== "") {
            var joining = Shared.pendingGroupWith;
            Shared.pendingGroupWith = "";
            Shared.regroup(joining, group.key, windows, group.windows);
            pieEvent("grouped", { window: joining, target: group.key });
            return;
        }
        var ws = groupWindows(group);
        if (ws.length === 0) {
            return;
        }
        if (group.kind === "tile-set") {
            Actions.restoreTileSet(KWin.Workspace, ws[0]);
            done();
        } else if (ws.length === 1) {
            switchTo(ws[0]);
        } else {
            setSpread(group.key);
        }
    }

    function setMode(mode) {
        spreadKey = "";
        if (mode !== Shared.groupMode) {
            Shared.groupMode = mode; // refreshes once, with the deal-out's timing for Ungrouped
        } else {
            refresh();
        }
    }

    // Where every group (or spread window) sits on screen, for the reports.
    function snapshot() {
        var cells = [];
        (spreadKey !== "" ? cellsIn(spreadLayout) : groupCells()).forEach(function (c) {
            if (c.objectName === "") {
                return;
            }
            var p = c.mapToGlobal(0, 0);
            var ch = c.chrome();
            cells.push({ key: c.objectName, name: c.name, windows: c.windows.map(Actions.idOf),
                         rect: [Math.round(p.x), Math.round(p.y), Math.round(c.width), Math.round(c.height)],
                         cards: ch.cards, setFrame: ch.setFrame, setAimed: ch.setAimed,
                         layer: c.layerNumber, note: c.note, frame: ch.frame, nameRect: ch.nameRect, badge: ch.badge });
        });
        var modes = [];
        for (var m = 0; m < modeRepeater.count; ++m) {
            var it = modeRepeater.itemAt(m);
            var q = it.mapToGlobal(0, 0);
            modes.push({ mode: it.mode, rect: [Math.round(q.x), Math.round(q.y), Math.round(it.width), Math.round(it.height)] });
        }
        var slot = newSlot.mapToGlobal(0, 0);
        var drag = dragged.visible ? dragged.mapToGlobal(dragged.pad, dragged.pad) : null;
        // The output this view is drawn on and the scale it is drawn at:
        // KWin draws a scene effect itself, per output, at that output's own
        // scale (no Wayland surface, so no buffer-scale rounding).
        return { screen: screen ? screen.name : "", dpr: Screen.devicePixelRatio,
                 screenRect: screen && screen.geometry ? [screen.geometry.x, screen.geometry.y, screen.geometry.width, screen.geometry.height] : [],
                 mode: Shared.groupMode, spread: spreadKey, speed: speed, flipping: Shared.flipping, raised: Shared.flipping ? Shared.flipSelected : "",
                 groups: groups.length, cells: cells, modes: modes, filter: filterText,
                 newSlot: newSlot.visible ? [Math.round(slot.x), Math.round(slot.y), Math.round(newSlot.width), Math.round(newSlot.height)] : [],
                 spreadName: spreadKey !== "" ? [Math.round(spreadName.mapToGlobal(0, 0).x), Math.round(spreadName.mapToGlobal(0, 0).y), Math.round(spreadName.width), Math.round(spreadName.height)] : [],
                 renaming: renaming, pendingGroupWith: Shared.pendingGroupWith,
                 hint: hintText.text, otherGroupsHeading: otherGroupsHeading.visible,
                 selection: activeField() ? [String(activeField().selectionColor), String(activeField().selectedTextColor)] : [],
                 nameField: activeField() ? [Math.round(activeField().mapToGlobal(0, 0).x), Math.round(activeField().mapToGlobal(0, 0).y), Math.round(activeField().width), Math.round(activeField().height)] : [],
                 aimed: aimedKey, note: note, undo: Shared.history.length,
                 drop: drop ? { key: drop.key, label: drop.label, out: !!drop.out, back: !!drop.back, move: !!drop.move } : null, welcoming: welcoming,
                 drag: drag ? [Math.round(drag.x), Math.round(drag.y), Math.round(dragged.thumbWidth), Math.round(dragged.thumbHeight)] : [],
                 look: { themed: Look.themed, accent: String(view.amber), label: String(Look.label), surface: String(Look.surface), handBadge: String(Look.handBadge) } };
    }
    Timer {
        id: settle
        // After the longest move and the names' fade.
        interval: Math.max(400, (view.dealMs + view.nameFadeMs) * view.speed + 60)
        onTriggered: view.pieEvent("overview-view", view.snapshot())
    }
    onGroupsChanged: settle.restart()
    Connections {
        target: Shared
        function onPendingGroupWithChanged() { settle.restart(); }
    }
    onSpreadKeyChanged: {
        settle.restart();
        aimedKey = "";
        aimLater.restart(); // after the spread's cells are laid out
    }
    onAimedKeyChanged: settle.restart()

    // Stall probe (docs/status.md, "The window pie inside KWin"): a 10 ms
    // timer on KWin's thread while a window pie is open; the longest gap
    // between its ticks shows whether anything blocked that thread. Reported
    // with every pie closing.
    property real lastTick: 0
    property real longestGap: 0
    property real closedAt: 0
    Timer {
        interval: 10
        repeat: true
        running: pieLayer.pieOpen
        onTriggered: {
            var now = Date.now();
            if (view.lastTick > 0) {
                view.longestGap = Math.max(view.longestGap, now - view.lastTick);
            }
            view.lastTick = now;
        }
    }

    Component.onCompleted: {
        Shared.views = Object.assign({}, Shared.views, { [screen.name]: view });
        refresh();
        if (speed <= 0) {
            still = true;
        }
        if (still) {
            landed = 1;
            opening.restart();
        } else {
            // As the desktop is, until the groups have their places.
            flight.parts = partsTo(null);
            untilLaidOut.start();
        }
    }
    Component.onDestruction: {
        if (Shared.dragWindow) {
            Shared.endDrag();
        }
        if (Shared.views[screen.name] === view) {
            var left = Object.assign({}, Shared.views);
            delete left[screen.name];
            Shared.views = left;
        }
    }
    // After a window changed screen, once more when it has its new size: a
    // client answers a resize in its own time.
    Timer {
        id: resized
        interval: 250
        onTriggered: view.refresh()
    }
    Connections {
        target: KWin.Workspace
        function onWindowAdded() { view.refresh(); }
        function onWindowRemoved(w) {
            if (w === view.dragWindow) {
                view.cancelDrag();
            }
            if (view.flying) {
                flight.parts = flight.parts.filter(p => p.window !== w);
            }
            view.refresh();
        }
    }
    Connections {
        target: Shared
        function onGroupModeChanged() { view.refresh(); }
        function onAppNamesChanged() { view.refresh(); }
        function onCustomGroupsChanged() { view.refresh(); }
        function onNamesChanged() { view.refresh(); }
        function onApartChanged() { view.refresh(); }
        function onScreenChanged() {
            view.refresh();
            resized.restart();
        }

        // Alt+Tab inside the overview (rules 5.15 to 5.17): the TabBox
        // package (src/kwin/deck) holds the keys and the pointer while Alt is
        // held and passes on what matters here.
        function onFlippingChanged() {
            if (Shared.flipping) {
                view.spreadKey = "";
                view.filterText = "";
            }
            view.refresh();
        }
        function onFlipOrderChanged() {
            if (Shared.flipping) {
                view.refresh();
            }
        }
        // Space: the raised card's window pie. The flip then ends on that
        // window, as letting go of Alt would (decision 25), and the pie stays
        // here with the keys and the pointer.
        function onFlipPie(id) { view.flipPieOn(id); }
        // A click that reached the TabBox package's window instead.
        function onFlipClick(position, button) {
            var p = view.mapFromGlobal(position.x, position.y);
            var cells = view.groupCells();
            for (var i = 0; i < cells.length; ++i) {
                var st = cells[i];
                if (!st.windows || st.windows.length === 0) {
                    continue;
                }
                var q = st.mapFromItem(view, p.x, p.y);
                if (q.x < 0 || q.y < 0 || q.x > st.width || q.y > st.height) {
                    continue;
                }
                view.flipClicked(st.windows.map(Actions.idOf), button);
                return;
            }
        }
    }
    // A click on a group while Alt+Tab is up: a left click switches to its
    // raised (or front) window, a right click opens that window's pie.
    function flipClicked(ids, button) {
        var id = ids.indexOf(Shared.flipSelected) >= 0 ? Shared.flipSelected : ids[0];
        if (button === Qt.RightButton) {
            flipPieOn(id);
        } else {
            Shared.flipChoose(id);
        }
    }
    function flipPieOn(id) {
        var w = windowById(id);
        var st = stackOf(id);
        if (!w || !st) {
            return;
        }
        var at = st.mapToItem(view, st.width / 2, st.height / 2);
        Shared.flipPieOpen = true;
        if (!pieLayer.open(w, at)) {
            Shared.flipPieOpen = false; // no pie here: reported instead
            windowPieRequested(w, at);
        }
        Shared.flipChoose(id);
    }
    // The stack (a GroupStack) holding a window, or null.
    function stackOf(id) {
        return groupCells().filter(function (st) {
            return st.windows && st.windows.map(Actions.idOf).indexOf(id) >= 0;
        })[0] || null;
    }

    // Enter picks on its release, and only after a press made here (the input
    // matrix's pie navigation rule): an Enter held while the overview opens
    // does not pick.
    property bool enterPressed: false
    Keys.onPressed: event => {
        if (leaving) {
            hurry();
        } else if (event.key === Qt.Key_Escape) {
            if (dragWindow !== null) {
                cancelDrag();
            } else if (Shared.pendingGroupWith !== "") {
                Shared.pendingGroupWith = "";
            } else if (filterText !== "") {
                filterText = "";
            } else if (spreadKey !== "") {
                setSpread("");
            } else {
                done();
            }
        } else if (event.key === Qt.Key_Right) {
            stepAim(1);
        } else if (event.key === Qt.Key_Left) {
            stepAim(-1);
        } else if (event.key === Qt.Key_Down) {
            stepRow(1);
        } else if (event.key === Qt.Key_Up) {
            stepRow(-1);
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (!event.isAutoRepeat) {
                enterPressed = true;
            }
        } else if (event.key === Qt.Key_Z && (event.modifiers & Qt.ControlModifier)) {
            undo();
        } else if (event.key === Qt.Key_F2) {
            renameAimed();
        } else if (event.key === Qt.Key_Backspace) {
            filterText = filterText.slice(0, -1);
        } else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
            aimedPie();
        } else if (event.text.length === 1 && event.text >= " " && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            filterText += event.text;
        } else {
            return;
        }
        event.accepted = true;
    }
    Keys.onReleased: event => {
        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !event.isAutoRepeat) {
            var pressedHere = enterPressed;
            enterPressed = false;
            event.accepted = true;
            if (pressedHere) {
                pickAimed();
            }
        }
    }

    // The desktop, dimmed behind the overview. PLACEHOLDER dim.
    KWin.DesktopBackground {
        anchors.fill: parent
        activity: KWin.Workspace.currentActivity
        desktop: KWin.Workspace.currentDesktop
        outputName: view.screen ? view.screen.name : ""
    }
    Rectangle {
        anchors.fill: parent
        color: Look.dim
        opacity: 0.55 * view.landed
    }
    MouseArea {
        anchors.fill: parent
        onClicked: view.spreadKey !== "" ? view.setSpread("") : view.done()
    }

    // The group mode switch (plate wov-tray): a pill whose amber thumb slides
    // to the chosen mode (motion studies, ovtray; duration PLACEHOLDER, the
    // 160 ms of the names). Labels from the case study, p. 54.
    Rectangle {
        id: modeSwitch
        opacity: view.openFade
        anchors.top: parent.top
        anchors.topMargin: 24
        anchors.horizontalCenter: parent.horizontalCenter
        width: modeRow.width + 8
        height: modeRow.height + 8
        radius: height / 2
        antialiasing: true
        color: Look.plate
        border.color: Look.plateBorder
        Rectangle {
            id: thumb
            readonly property Item at: modeRepeater.count === 4 ? modeRepeater.itemAt(Math.max(0, ["app", "tile-sets", "custom", "ungrouped"].indexOf(Shared.groupMode))) : null
            x: modeRow.x + (at ? at.x : 0)
            y: modeRow.y
            width: at ? at.width : 0
            height: modeRow.height
            radius: height / 2
            antialiasing: true
            color: view.amber
            // After a drop that made a group: the group closes up first.
            property int wait: 0
            Behavior on x {
                SequentialAnimation {
                    PauseAnimation { duration: thumb.wait * view.speed }
                    NumberAnimation { duration: view.nameFadeMs * view.speed; easing.type: Easing.InOutCubic }
                    ScriptAction { script: thumb.wait = 0 }
                }
            }
            Behavior on width {
                SequentialAnimation {
                    PauseAnimation { duration: thumb.wait * view.speed }
                    NumberAnimation { duration: view.nameFadeMs * view.speed; easing.type: Easing.InOutCubic }
                }
            }
        }
        Row {
            id: modeRow
            x: 4
            y: 4
            Repeater {
                id: modeRepeater
                model: [["app", "By app"], ["tile-sets", "Tile sets"], ["custom", "Custom"], ["ungrouped", "Ungrouped"]]
                delegate: Item {
                    required property var modelData
                    readonly property string mode: modelData[0]
                    width: modeName.implicitWidth + 32
                    height: modeName.implicitHeight + 12
                    Text {
                        id: modeName
                        anchors.centerIn: parent
                        text: modelData[1]
                        color: Shared.groupMode === parent.mode ? Look.onAccent : Look.label
                        font.pixelSize: 14
                        font.bold: true
                    }
                    MouseArea { anchors.fill: parent; onClicked: view.setMode(parent.mode) }
                    // Where letting go now would lead.
                    DashedBox {
                        anchors.fill: parent
                        radius: height / 2
                        stroke: view.amber
                        fill: "transparent"
                        lineWidth: 1.2
                        visible: parent.mode === "custom" && Shared.groupMode !== "custom" && view.dropKey !== "" && !view.drop.back
                    }
                }
            }
        }
    }
    // The search plate under the switch (motion studies, ovtray).
    Rectangle {
        anchors.top: modeSwitch.bottom
        anchors.topMargin: 10
        anchors.horizontalCenter: parent.horizontalCenter
        opacity: view.filterText !== "" ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: (view.filterText !== "" ? 140 : 160) * view.speed } }
        width: Math.max(160, filterLabel.implicitWidth + 32)
        height: filterLabel.implicitHeight + 14
        radius: height / 2
        antialiasing: true
        color: Look.alpha(Look.label, 0.12)
        Text { id: filterLabel; anchors.centerIn: parent; color: Look.label; text: view.filterText }
    }

    // Group with…: which window is waiting for a group (LW-61). PLACEHOLDER
    // wording and place: an amber pill under the mode switch.
    Rectangle {
        id: groupWithPrompt
        readonly property var waiting: Shared.pendingGroupWith !== "" ? view.windowById(Shared.pendingGroupWith) : null
        readonly property string text: waiting ? "Pick a group for " + (Shared.appName(waiting) || waiting.caption) + " \u00B7 Esc cancels" : ""
        visible: text !== ""
        z: 940
        anchors.top: modeSwitch.bottom
        anchors.topMargin: 10
        anchors.horizontalCenter: parent.horizontalCenter
        width: promptText.implicitWidth + 32
        height: promptText.implicitHeight + 12
        radius: height / 2
        antialiasing: true
        color: view.amber
        Text { id: promptText; anchors.centerIn: parent; font.bold: true; color: Look.onAccent; text: groupWithPrompt.text }
        onTextChanged: if (text !== "") view.pieEvent("group-with-prompt", { text: text, window: Shared.pendingGroupWith })
        Component.onCompleted: if (text !== "") view.pieEvent("group-with-prompt", { text: text, window: Shared.pendingGroupWith })
    }

    // The groups, placed by KWin's ExpoLayout.
    ExpoLayout {
        id: groupLayout
        anchors.fill: parent
        anchors.topMargin: 90
        anchors.bottomMargin: view.spreadKey !== "" ? parent.height * 0.75 : view.customMode ? 80 : 50
        anchors.leftMargin: 40
        anchors.rightMargin: 40
        placementMode: ExpoLayout.Rows
        visible: view.spreadKey === ""

        Instantiator {
            model: view.spreadKey === "" ? view.expoGroups : []
            delegate: ExpoCell {
                id: cell
                required property var modelData
                required property int index
                readonly property rect natural: view.naturalRect(modelData)
                layout: groupLayout
                persistentKey: modelData.key
                naturalX: natural.x
                naturalY: natural.y
                naturalWidth: natural.width
                naturalHeight: natural.height * 1.15
                contentItem: GroupCell {
                    parent: cell
                    overview: view
                    group: cell.modelData
                    origin: Qt.point(groupLayout.x + cell.x, groupLayout.y + cell.y)
                }
            }
            onObjectAdded: (index, object) => object.parent = groupLayout
            onObjectRemoved: (index, object) => object.parent = null
        }
    }

    // The Tile sets tab: the workspace's layers, the top one first, reading
    // left to right (the maintainer, 2026-12-15).
    Item {
        id: layerLayout
        anchors.fill: groupLayout
        visible: groupLayout.visible
        // Alt+Tab raises a card out of its layer by up to 15 % of the
        // layer's height (GroupStack): room for it above each layer.
        readonly property real lift: Shared.flipping ? 0.2 : 0
        readonly property var places: Grouping.rows(view.layerGroups.map(function (g) {
            var r = view.naturalRect(g);
            return { width: r.width, height: r.height * (1 + layerLayout.lift) };
        }), width, height, nameRoom, 56, 44, 130)
        readonly property real nameRoom: 32
        Repeater {
            model: view.spreadKey === "" ? view.layerGroups : []
            delegate: Item {
                id: place
                required property var modelData
                required property int index
                readonly property var at: layerLayout.places[index] || { x: 0, y: 0, width: 1, height: 1 }
                readonly property Item contentItem: layerCell
                x: at.x
                readonly property real room: (at.height - layerLayout.nameRoom) * layerLayout.lift / (1 + layerLayout.lift)
                y: at.y + room
                width: at.width
                height: at.height - room
                GroupCell {
                    id: layerCell
                    anchors.fill: parent
                    overview: view
                    group: place.modelData
                    origin: Qt.point(layerLayout.x + place.x, layerLayout.y + place.y)
                }
            }
        }
    }

    Flight {
        id: flight
        anchors.fill: parent
        z: 800
        progress: view.landed
    }
    // While it leaves, a click only hurries it.
    MouseArea {
        anchors.fill: parent
        z: 2000
        enabled: view.leaving
        visible: view.leaving
        acceptedButtons: Qt.AllButtons
        onPressed: view.hurry()
    }

    // The spread's header (plate wov-spread): back, the group's name and count.
    Row {
        visible: view.spreadKey !== ""
        x: 40
        y: 70
        spacing: 14
        Rectangle {
            width: backText.implicitWidth + 32
            height: 28
            radius: 14
            antialiasing: true
            color: Look.plate
            border.color: Look.plateBorder
            Text { id: backText; anchors.centerIn: parent; color: Look.label; font.bold: true; text: "\u2039 All groups" }
            MouseArea { anchors.fill: parent; onClicked: view.setSpread("") }
        }
        GroupName {
            id: spreadName
            anchors.verticalCenter: parent.verticalCenter
            pixelSize: 20
            weight: Font.Bold
            available: view.width * 0.4
            text: view.spreadGroup ? view.spreadGroup.name : ""
            renameable: !!view.spreadGroup && view.spreadGroup.nameKey !== ""
            editing: renameable && view.renaming === view.spreadGroup.nameKey
            draft: view.renameDraft
            onClicked: view.beginRename(view.spreadGroup)
            onTyped: text => view.renameDraft = text
            onKept: text => view.finishRename(text)
            onCanceled: view.cancelRename()
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            color: Look.alpha(Look.label, 0.6)
            text: view.spreadGroup ? view.spreadGroup.windows.length + " windows \u00B7 most recent first" : ""
        }
    }
    Text {
        id: otherGroupsHeading
        visible: view.spreadKey !== "" && shrunkRepeater.count > 0
        x: 40
        anchors.bottom: shrunkRow.top
        anchors.bottomMargin: 16
        color: Look.alpha(Look.label, 0.5)
        font.pixelSize: 11
        font.bold: true
        font.letterSpacing: 2
        text: "OTHER GROUPS"
    }
    // What the pointer can do here (the plates' hint pill).
    Rectangle {
        id: hint
        opacity: view.openFade
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        anchors.horizontalCenter: parent.horizontalCenter
        width: hintText.implicitWidth + 40
        height: hintText.implicitHeight + 10
        radius: height / 2
        antialiasing: true
        color: Look.plate
        border.color: Look.plateBorder
        Text {
            id: hintText
            anchors.centerIn: parent
            onTextChanged: settle.restart()
            color: Look.label
            font.pixelSize: 12
            // PLACEHOLDER wording for the pie's line.
            text: pieLayer.pieOpen ? "Pick an action \u00B7 Esc closes the pie"
                : view.renaming !== "" ? "Type a name \u00B7 Enter keeps it \u00B7 " + (view.renamingIsNew ? "Esc keeps \u201C" + view.renameOld + "\u201D \u00B7 Ctrl+Z undoes" : "Esc keeps the old one \u00B7 empty brings \u201C" + view.renameAuto + "\u201D back")
                : Shared.flipping ? "Release Alt to switch to the raised window"
                : view.welcoming ? "Drop on a stack to join it \u00B7 on empty space to move it here \u00B7 Esc cancels"
                : view.dragWindow !== null ? "Drop on a stack to group \u00B7 on empty space to take it out \u00B7 Esc cancels"
                : view.spreadKey !== "" ? "Click a window to switch \u00B7 right-click or press and hold for its pie"
                : Shared.groupMode === "tile-sets" ? "Click a layer to bring it to the top \u00B7 drag a window to group it \u00B7 click a name to rename"
                : Shared.groupMode === "ungrouped" ? "Click a window to switch \u00B7 drag it onto another to group"
                : "Click to spread \u00B7 drag a window to group it or take it out \u00B7 click a name to rename"
        }
    }

    // A spread group: its windows in a row, most recent first (plate wov-spread).
    ExpoLayout {
        id: spreadLayout
        anchors.fill: parent
        anchors.topMargin: 110
        anchors.bottomMargin: parent.height * 0.3
        anchors.leftMargin: 40
        anchors.rightMargin: 40
        placementMode: ExpoLayout.Rows
        visible: view.spreadKey !== ""

        Instantiator {
            model: view.spreadGroup ? view.groupWindows(view.spreadGroup) : []
            delegate: ExpoCell {
                id: wcell
                required property var modelData
                layout: spreadLayout
                persistentKey: Actions.idOf(modelData)
                naturalX: modelData.x - modelData.output.geometry.x
                naturalY: modelData.y - modelData.output.geometry.y
                naturalWidth: modelData.width
                naturalHeight: modelData.height
                contentItem: GroupStack {
                    parent: wcell
                    windows: [wcell.modelData]
                    name: wcell.modelData.caption
                    plain: true
                    speed: view.speed
                    origin: Qt.point(spreadLayout.x + wcell.x, spreadLayout.y + wcell.y)
                    nameFadeMs: view.nameFadeMs
                    nameOpacity: view.openFade
                    away: view.flying
                    Component.onCompleted: moveFrom(view.fromRectOf([wcell.modelData]), view.moveMs)
                    objectName: "window:" + Actions.idOf(wcell.modelData)
                    dropTarget: view.dropKey === objectName
                    dropText: view.dropLabel
                    quiet: view.dropKey !== "" && !dropTarget
                    heldId: view.heldId
                    draggable: view.canDrag
                    onDragBegan: (window, position) => view.beginDrag(window, view.spreadGroup, position)
                    onDragMoved: position => view.moveDrag(position)
                    onDragEnded: view.endDrag()
                    aimed: view.aimedKey === objectName
                    onClicked: (window, button) => {
                        if (button === Qt.RightButton) {
                            view.openWindowPie(window, mapToItem(view, width / 2, height / 2));
                        } else {
                            view.switchTo(window);
                        }
                    }
                    severalFingers: view.severalFingers
                    onPressAndHold: window => view.openWindowPie(window, mapToItem(view, width / 2, height / 2))
                    HoverHandler {
                        onPointChanged: if (hovered) view.hoverAim(parent.objectName, point.scenePosition)
                    }
                }
            }
            onObjectAdded: (index, object) => object.parent = spreadLayout
            onObjectRemoved: (index, object) => object.parent = null
        }
    }

    // While a window is dragged out of a spread, the row below takes it: on
    // its own, beside the small stacks.
    DashedBox {
        id: otherRow
        x: 20
        width: parent.width - 40
        y: parent.height * 0.7
        height: shrunkRow.y + 120 - y + 12
        visible: view.spreadKey !== "" && view.dragWindow !== null
        radius: Look.dropFrameRadius
        stroke: Look.alpha(view.amber, view.drop && view.drop.out ? 1 : 0.35)
        fill: Look.alpha(view.amber, view.drop && view.drop.out ? 0.05 : 0)
        lineWidth: 1.5
    }
    // The other groups, shrunk to a row of small stacks below (plate wov-spread).
    Row {
        id: shrunkRow
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 44
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 24
        visible: view.spreadKey !== ""
        Repeater {
            id: shrunkRepeater
            model: view.spreadKey !== "" ? view.groups.filter(function (g) { return g.key !== view.spreadKey; }) : []
            delegate: GroupStack {
                required property var modelData
                width: 160
                height: 120
                windows: view.groupWindows(modelData)
                name: modelData.name
                kind: modelData.kind
                renameable: modelData.nameKey !== ""
                editing: view.renaming !== "" && view.renaming === modelData.nameKey
                draft: view.renameDraft
                onRename: view.beginRename(modelData)
                onNameTyped: text => view.renameDraft = text
                onNameKept: text => view.finishRename(text)
                onNameCanceled: view.cancelRename()
                speed: view.speed
                origin: Qt.point(shrunkRow.x + x, shrunkRow.y + y)
                nameFadeMs: view.nameFadeMs
                nameOpacity: view.openFade
                dropTarget: view.dropKey === modelData.key
                dropText: view.dropLabel
                quiet: view.dropKey !== "" && !dropTarget
                Component.onCompleted: moveFrom(view.fromRectOf(windows), view.moveMs)
                severalFingers: view.severalFingers
                onClicked: (window, button) => view.pickGroup(modelData)
            }
        }
    }

    // Custom mode: the empty slot that starts a new group (plate wov-group).
    // PLACEHOLDER place and look: bottom centre, an outlined card.
    Rectangle {
        id: newSlot
        visible: view.customMode
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 40
        width: 220
        height: 34
        radius: 6
        antialiasing: true
        z: view.dragWindow !== null ? 800 : 0
        color: Look.alpha(Look.label, view.dropKey === "new" ? 0.2 : 0.06)
        border.width: view.dropKey === "new" ? 3 : 1
        border.color: view.dropKey === "new" ? view.amber : Look.alpha(Look.label, 0.4)
        Text { anchors.centerIn: parent; color: Look.label; text: "+  Drop here for a new group" }
    }

    // The window being dragged: it lifts, grows 3% and leans, and follows the
    // pointer (motion studies, ovgroup: 120 ms). The lean happens inside an
    // unrotated, multisampled layer with room for it, so its edges are
    // smoothed (a layer on the rotated thumbnail itself is not).
    Item {
        id: dragged
        readonly property real thumbWidth: 220
        readonly property real thumbHeight: view.dragWindow ? 220 * view.dragWindow.height / Math.max(1, view.dragWindow.width) : 0
        readonly property real pad: 8 + Math.ceil(Math.max(thumbWidth, thumbHeight) * 1.03 * Math.sin(2 * Math.PI / 180) / 2 + Math.max(thumbWidth, thumbHeight) * 0.015)
        visible: view.dragWindow !== null
        z: 900
        width: thumbWidth + 2 * pad
        height: thumbHeight + 2 * pad
        x: view.dragPos.x - width / 2
        y: view.dragPos.y - height / 2
        layer.enabled: visible
        layer.smooth: true
        layer.samples: 4
        KWin.WindowThumbnail {
            id: draggedThumb
            client: view.dragWindow
            x: dragged.pad
            y: dragged.pad
            width: dragged.thumbWidth
            height: dragged.thumbHeight
            scale: dragged.visible ? 1.03 : 1
            rotation: dragged.visible ? -2 : 0
            transformOrigin: Item.Center
            smooth: true
            antialiasing: true
            Behavior on scale { NumberAnimation { duration: 120 * view.speed } }
            Behavior on rotation { NumberAnimation { duration: 120 * view.speed } }
            // The amber edge of what is aimed, in its glow.
            Rectangle {
                anchors.fill: parent
                anchors.margins: -5
                color: "transparent"
                radius: Look.glowRadius
                antialiasing: true
                border.width: 5
                border.color: Look.glow
            }
            Rectangle {
                anchors.fill: parent
                anchors.margins: -2
                color: "transparent"
                radius: Look.cardRadius
                antialiasing: true
                border.width: 2
                border.color: view.amber
            }
        }
    }

    // The window in hand is over this screen and from another: the screen
    // lights up, and over empty space says that it moves here.
    Rectangle {
        visible: view.welcoming
        anchors.fill: parent
        z: 898
        color: Look.alpha(view.amber, 0.04)
        border.width: 3
        border.color: view.amber
        Rectangle {
            anchors.fill: parent
            anchors.margins: 3
            color: "transparent"
            border.width: 6
            border.color: Look.glow
        }
    }
    Rectangle {
        visible: view.welcoming && view.drop !== null && !!view.drop.move
        z: 901
        anchors.top: modeSwitch.bottom
        anchors.topMargin: 10
        anchors.horizontalCenter: parent.horizontalCenter
        width: moveText.implicitWidth + 28
        height: moveText.implicitHeight + 10
        radius: height / 2
        antialiasing: true
        color: view.amber
        Text { id: moveText; anchors.centerIn: parent; font.bold: true; color: Look.onAccent; text: view.dropLabel }
    }
    // Over empty space: what letting go there does, under the window in hand.
    Rectangle {
        visible: view.dragWindow !== null && view.drop !== null && !!view.drop.out
        z: 901
        x: Math.max(8, Math.min(view.width - width - 8, view.dragPos.x - width / 2))
        y: Math.min(view.height - height - 8, view.dragPos.y + dragged.thumbHeight / 2 + 14)
        width: outText.implicitWidth + 24
        height: outText.implicitHeight + 8
        radius: height / 2
        antialiasing: true
        color: view.amber
        Text { id: outText; anchors.centerIn: parent; font.bold: true; color: Look.onAccent; text: view.dropLabel }
    }
    // What just changed, and the undo.
    Rectangle {
        id: noteBox
        z: 940
        anchors.bottom: hint.top
        anchors.bottomMargin: view.customMode ? 50 : 10
        anchors.horizontalCenter: parent.horizontalCenter
        width: noteText.implicitWidth + 28
        height: noteText.implicitHeight + 10
        radius: height / 2
        antialiasing: true
        color: Look.plate
        border.color: Look.alpha(view.amber, 0.55)
        opacity: view.note !== "" ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: view.nameFadeMs * view.speed } }
        property string shown: ""
        Text { id: noteText; anchors.centerIn: parent; font.pixelSize: 12; color: Look.label; text: noteBox.shown }
        Connections {
            target: view
            function onNoteChanged() {
                if (view.note !== "") {
                    noteBox.shown = view.note; // stays while it fades
                }
                settle.restart();
            }
        }
    }

    // While a name is being edited, a press anywhere else keeps it, and does
    // nothing more.
    MouseArea {
        anchors.fill: parent
        z: 950
        enabled: view.renaming !== ""
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: mouse => {
            var field = view.activeField();
            if (field && field.contains(field.mapFromItem(view, mouse.x, mouse.y))) {
                mouse.accepted = false; // the field's own
            } else {
                view.finishRename(view.renameDraft);
            }
        }
    }
    // The name field in use: the focused one (GroupName.qml).
    function activeField() {
        var f = view.Window.window ? view.Window.window.activeFocusItem : null;
        return f && f.selectedText !== undefined ? f : null;
    }
    // For the hint: what Esc and an empty field bring back.
    property string renameOld: ""
    property string renameAuto: ""
    property bool renamingIsNew: false
    onRenamingChanged: settle.restart()

    // A second finger ends a press on a card (HoldArea.qml).
    readonly property bool severalFingers: fingers.several
    Fingers { id: fingers }

    // The window pie, over everything else in the overview (rule 5.18).
    WindowPieLayer {
        id: pieLayer
        anchors.fill: parent
        z: 1000
        onOpened: info => {
            view.longestGap = 0;
            view.lastTick = 0;
            view.pieEvent("window-pie-opened", info);
        }
        onRan: (action, result) => view.pieEvent("action", { type: action.type, window: action.window, side: action.side || "", checked: action.checked, result: result, from: "overview" })
        onClosed: {
            view.closedAt = Date.now();
            view.pieEvent("window-pie-closed", { longestGap: Math.round(view.longestGap) });
            if (Shared.flipPieOpen) {
                return; // the overview goes with it, once it is gone
            }
            view.forceActiveFocus();
            view.refresh();
        }
        onGone: {
            view.pieEvent("window-pie-gone", { after: Math.round(Date.now() - view.closedAt) });
            if (Shared.flipPieOpen) {
                // A pie from Alt+Tab: the overview goes with it.
                Shared.flipPieOpen = false;
                view.done();
            }
        }
        onGroupWith: window => {
            view.spreadKey = "";
            Shared.startGroupWith(Actions.idOf(window));
            view.pieEvent("group-with", { window: Shared.pendingGroupWith });
        }
        onUngroup: window => {
            view.pullOut(Actions.idOf(window), window.caption);
            view.pieEvent("ungrouped", { window: Actions.idOf(window) });
        }
        onHostAction: action => view.hostActionRequested(action)
    }
}
