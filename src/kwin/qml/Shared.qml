// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// State shared by the overview effect, the Alt+Tab deck and the KWin script.
// KWin loads effects, scripts and window switchers into one QML engine, so this
// singleton is one object for all of them: the group mode and the hand-made
// groups of Custom mode survive between openings and are the same in the deck.
pragma Singleton

import QtQuick
import org.kde.kwin as KWin
import "grouping.js" as Grouping
import "actions.js" as Actions

QtObject {
    id: shared

    // "app", "tile-sets", "custom" or "ungrouped" (grouping.js).
    property string groupMode: Grouping.defaultMode
    // The tab Custom was reached from: there, windows in no group keep its
    // stacks (the maintainer, 2026-12-15).
    property string arrangement: Grouping.defaultMode
    onGroupModeChanged: if (groupMode !== "custom") arrangement = groupMode
    // Custom mode: window id -> group name; and the names that were typed,
    // which keep a group that is down to one window.
    property var customGroups: ({})
    property var typedNames: ({})
    // Windows pulled out of their app's stack or tile set: id -> "app" or
    // "set", where it came from. They stand alone in By app and Tile sets.
    property var apart: ({})
    // Names given to app stacks, tile sets and layers (grouping.js,
    // withNames()); a custom group is its name. Until logout, as the groups.
    property var names: ({})
    // Group with…: the window (id) waiting for the group it joins; the next
    // group picked in the overview is the target. Set from the overview's own
    // window pie or, through the KWin script, from the title bar's.
    property string pendingGroupWith: ""
    // The mode Group with… switched away from: Custom lasts for that opening
    // only, and the overview's closing puts this one back (LW-62).
    property string modeBeforeGroupWith: ""
    // Once a group is made, Custom stays (2026-12-15); without one, closing
    // the overview goes back.
    function startGroupWith(id) {
        if (groupMode !== "custom" && modeBeforeGroupWith === "") {
            modeBeforeGroupWith = groupMode;
        }
        groupMode = "custom";
        pendingGroupWith = id;
    }
    function endGroupWithMode() {
        pendingGroupWith = "";
        if (modeBeforeGroupWith !== "") {
            groupMode = modeBeforeGroupWith;
            modeBeforeGroupWith = "";
        }
    }

    // Windows the overview and the deck show: application windows only
    // (dialogs, panels, notifications and the like are left out), the way
    // KWin's own switchers choose them.
    function isShown(w) {
        return w && w.normalWindow && !w.skipSwitcher && !w.deleted && !isKWinsOwn(w);
    }
    // KWin's own (internal) windows: the Alt+Tab bridge's input window, OSDs.
    // KWin 6.8 marks them skipSwitcher; 6.6 LTS does not, so they would show
    // as nameless groups. They have no client process and no window class.
    function isKWinsOwn(w) {
        return w.pid < 0 && w.resourceClass === "";
    }

    // The interim screen-reader mode (docs/decisions.md, 2026-12-03): while a
    // screen reader runs, the host's list stands in for the overview. Asked at
    // start, when the host rings the doorbell and on every opening.
    property bool screenReader: false
    function fetchScreenReader() {
        screenReaderCall.call();
    }
    property KWin.DBusCall screenReaderCall: KWin.DBusCall {
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "ScreenReader"
        onFinished: returnValue => shared.screenReader = returnValue[0] === true
        onFailed: shared.screenReader = false
    }
    Component.onCompleted: {
        fetchScreenReader();
        Actions.allWindows(KWin.Workspace).forEach(followScreen);
    }

    // What the list shows: the overview's groups with each window's name and
    // its window pie's document (`menus`: ReaderMenus.qml, or null).
    function readerPayload(menus) {
        var ws = shownWindows(null, KWin.Workspace.currentDesktop);
        var byId = {};
        ws.forEach(function (w) { byId[Actions.idOf(w)] = w; });
        return {
            groupMode: groupMode,
            pending: pendingGroupWith,
            mode: flipping ? "flip" : "overview",
            selected: flipping ? flipSelected : (KWin.Workspace.activeWindow ? Actions.idOf(KWin.Workspace.activeWindow) : ""),
            groups: groups(ws, groupMode, flipping ? flipRank : undefined).map(function (g) {
                return { key: g.key, kind: g.kind, name: g.name, nameKey: g.nameKey, windows: g.windows.map(function (id) {
                    var w = byId[id];
                    return { id: id, title: w.caption, app: appName(w), menu: menus ? menus.document(pieState(w)) : "" };
                }) };
            })
        };
    }

    function shownWindows(screen, desktop) {
        var out = [];
        var list = Actions.allWindows(KWin.Workspace);
        for (var i = 0; i < list.length; ++i) {
            var w = list[i];
            if (!isShown(w)) {
                continue;
            }
            if (screen && w.output !== screen) {
                continue;
            }
            if (desktop && !w.onAllDesktops && w.desktops.indexOf(desktop) < 0) {
                continue;
            }
            out.push(w);
        }
        return out;
    }

    function appId(w) {
        return w.desktopFileName || w.resourceClass || w.resourceName || "";
    }

    // The app's name, for group labels: the desktop entry's Name, which
    // org.ticktock.Windows looks up (KWin scripting has none). Until it
    // answers, or without it, the desktop file id's last part stands in.
    property var appNames: ({})
    property var askedNames: ({})
    property var nameQueue: []
    function appName(w) {
        var id = appId(w);
        if (appNames[id]) {
            return appNames[id];
        }
        askName(id);
        var parts = id.split(".");
        return parts[parts.length - 1] || w.caption;
    }
    function askName(id) {
        if (!id || askedNames[id]) {
            return;
        }
        askedNames[id] = true;
        nameQueue.push(id);
        Qt.callLater(flushNames);
    }
    function flushNames() {
        if (nameQueue.length === 0) {
            return;
        }
        namesCall.arguments = [JSON.stringify(nameQueue)];
        nameQueue = [];
        namesCall.call(); // asynchronous: nothing waits on KWin's thread
    }
    property KWin.DBusCall namesCall: KWin.DBusCall {
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "AppNames"
        onFinished: returnValue => {
            var got = {};
            try {
                got = JSON.parse(returnValue[0] || "{}");
            } catch (e) {
            }
            var merged = Object.assign({}, shared.appNames);
            var added = false;
            for (var k in got) {
                if (merged[k] !== got[k]) {
                    merged[k] = got[k];
                    added = true;
                }
            }
            if (added) {
                shared.appNames = merged; // the overview and the deck regroup
            }
        }
        // The host is not there (yet): ask again next time.
        onFailed: shared.askedNames = ({})
    }

    // The custom groups, mirrored to the host for the title bar pie's Ungroup
    // (org.ticktock.Windows.Grouped): on every change, and again on every
    // doorbell, since the host may have started after them.
    onCustomGroupsChanged: pushGroups()
    function pushGroups() {
        groupsCall.arguments = [JSON.stringify(customGroups)];
        groupsCall.call(); // asynchronous; a missing host only fails the call
    }
    property KWin.DBusCall groupsCall: KWin.DBusCall {
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "SetCustomGroups"
    }

    // The speed settings (ticktockrc, through the host's Speeds) as factors on
    // the motion studies' authored timings. Until the host answers, or without
    // it: Standard, which is twice the authored timings (shell settings list,
    // "Animation speed"). Asked again whenever the overview or the deck opens,
    // so a change applies from the next opening.
    property var speeds: ({ overview: 2, cardFlip: 2 })
    function fetchSpeeds() {
        speedsCall.call();
    }
    property KWin.DBusCall speedsCall: KWin.DBusCall {
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "Speeds"
        onFinished: returnValue => {
            try {
                var got = JSON.parse(returnValue[0] || "{}");
                if (typeof got.overview === "number" && typeof got.cardFlip === "number"
                        && (got.overview !== shared.speeds.overview || got.cardFlip !== shared.speeds.cardFlip)) {
                    shared.speeds = got;
                }
            } catch (e) {
            }
        }
    }

    // Alt+Tab inside the overview (rules 5.15 to 5.17): the TabBox package
    // (src/kwin/deck) sets these while KWin's TabBox is up; the overview
    // effect opens on them and raises the selected window's card.
    property bool flipping: false
    property var flipOrder: []       // window ids, KWin's Alt+Tab order
    property string flipSelected: ""
    readonly property var flipRank: {
        var r = {};
        for (var i = 0; i < flipOrder.length; ++i) {
            r[flipOrder[i]] = flipOrder.length - i;
        }
        return r;
    }
    // A window pie opened from the flip keeps the overview open after it.
    property bool flipPieOpen: false
    signal flipPie(string id)                    // Space
    signal flipClick(point position, int button) // global position
    signal flipChoose(string id)                 // the overview ends the flip on it

    function describe(w, rank) {
        return Object.assign(Actions.layerInfo(w), {
            appId: appId(w),
            appName: appName(w),
            title: w.caption,
            // KWin's stacking order: the most recently raised window is on
            // top. The deck takes the true focus order from KWin's TabBox.
            recency: rank && rank[Actions.idOf(w)] !== undefined ? rank[Actions.idOf(w)] : w.stackingOrder,
            customGroup: customGroups[Actions.idOf(w)] || ""
        });
    }

    // `rank` (optional): window id -> recency, when the caller knows the true
    // focus order (the deck has it from KWin's TabBox).
    // What the window pie needs to know about a KWin window (tick-tock-
    // context-pies' WindowState; WindowPie.document() in org.ticktock.windows).
    function pieState(w) {
        var id = Actions.idOf(w);
        var desktops = [];
        var ds = KWin.Workspace.desktops;
        for (var i = 0; i < ds.length; ++i) {
            desktops.push({ id: ds[i].id, name: ds[i].name });
        }
        var others = [];
        var ss = KWin.Workspace.screens;
        for (var j = 0; j < ss.length; ++j) {
            if (ss[j] !== w.output) {
                others.push(ss[j].name);
            }
        }
        return {
            window: id,
            title: w.caption,
            app: appName(w),
            appId: appId(w),
            maximized: Actions.isMaximized(w),
            canMaximize: w.maximizable,
            keepOnTop: w.keepAbove,
            // Desktop shells, docks, notifications and the like stay where
            // they are.
            canKeepOnTop: !w.specialWindow,
            canTile: w.resizeable && w.moveable,
            canClose: w.closeable,
            canMinimize: w.minimizable,
            // The host starts the app again (org.ticktock.Windows).
            canOpenNewWindow: appId(w) !== "",
            fullscreen: w.fullScreen,
            canFullscreen: w.fullScreenable,
            noBorder: w.noBorder,
            // PLACEHOLDER: scripting cannot ask whether KWin may change the
            // border; KWin ignores the request when it may not.
            canNoBorder: true,
            keepBelow: w.keepBelow,
            onAllDesktops: w.onAllDesktops,
            canChangeDesktop: !w.specialWindow && w.moveableAcrossScreens,
            desktops: desktops,
            currentDesktop: w.desktops.length > 0 ? w.desktops[0].id : "",
            canCreateDesktop: ds.length < maxDesktops,
            otherScreens: others,
            // Ungroup: out of a custom group, its app's stack or its tile set.
            grouped: customGroups[id] !== undefined || groupOf(id).length > 1,
            canGroup: canGroup(w)
        };
    }
    // KWin's limit on virtual desktops (VirtualDesktopManager::maximum()).
    readonly property int maxDesktops: 20

    // Group with…: a window the overview shows, with another to join.
    function canGroup(w) {
        return isShown(w) && shownWindows(null, null).length > 1;
    }
    // The windows that can be grouped, mirrored to the host for the title bar
    // pie (org.ticktock.Windows.CanGroup): on every window change and every
    // doorbell.
    function pushGroupable() {
        var ws = shownWindows(null, null);
        groupableCall.arguments = [JSON.stringify(ws.length > 1 ? ws.map(Actions.idOf) : [])];
        groupableCall.call();
    }
    property KWin.DBusCall groupableCall: KWin.DBusCall {
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "SetGroupable"
    }
    property Connections groupableWatch: Connections {
        target: KWin.Workspace
        function onWindowAdded() { Qt.callLater(shared.pushGroupable); }
        function onWindowRemoved() { Qt.callLater(shared.pushGroupable); }
    }

    function groups(windows, mode, rank) {
        var out = Grouping.withNames(Grouping.group(windows.map(function (w) { return describe(w, rank); }), mode || groupMode, arrangement), names);
        // A custom group can span screens: each says how much of it it has.
        var all = null;
        out.forEach(function (g) {
            if (g.kind === "custom") {
                all = all || shownWindows(null, KWin.Workspace.currentDesktop);
                var total = all.filter(function (w) { return customGroups[Actions.idOf(w)] === g.autoName; }).length;
                if (total > g.windows.length) {
                    g.note = g.windows.length + " of " + total;
                }
            }
        });
        return out;
    }
    // The group a window is in on its screen, as the overview shows it: its
    // windows' ids.
    function groupOf(id) {
        var w = Actions.findWindow(KWin.Workspace, id);
        if (!w || !isShown(w)) {
            return [];
        }
        var gs = groups(shownWindows(w.output, KWin.Workspace.currentDesktop));
        var i = Grouping.groupOf(gs, id);
        return i >= 0 ? gs[i].windows : [];
    }

    // The overview's views, one per screen, by the screen's name; and the
    // window being dragged, which any of them can take (the approved design
    // of 2026-12-15, point 1). KWin keeps sending a mouse drag to the view it
    // began in, also past its screen's edge; a touch stays on its screen, and
    // the window pie's Other screen does it there.
    property var views: ({})
    property var dragWindow: null
    property var dragFrom: null           // the group it is dragged out of
    property point dragAt: Qt.point(0, 0) // global
    property var dropView: null           // the view under the pointer
    property var drop: null               // what letting go does there
    function viewAt(p) {
        for (var name in views) {
            var g = views[name].screen.geometry;
            if (p.x >= g.x && p.x < g.x + g.width && p.y >= g.y && p.y < g.y + g.height) {
                return views[name];
            }
        }
        return null;
    }
    function endDrag() {
        dragWindow = null;
        dragFrom = null;
        dropView = null;
        drop = null;
    }

    // A window on another screen than before, however it got there.
    signal screenChanged()
    function followScreen(w) {
        w.outputChanged.connect(shared.screenChanged);
    }
    property Connections windowsCome: Connections {
        target: KWin.Workspace
        function onWindowAdded(w) { shared.followScreen(w); }
    }

    // Undo (Ctrl+Z in the overview, while it is open): what the groups, names
    // and marks were before each change, and where a window was that moved to
    // another screen. Inside step() several changes are one.
    property var history: []
    property bool stepping: false
    function remember(moved) {
        if (stepping) {
            return;
        }
        history = history.concat([{ customGroups: customGroups, typedNames: typedNames, names: names, apart: apart, groupMode: groupMode, arrangement: arrangement, moved: moved || null }]).slice(-50);
    }
    function step(moved, change) {
        remember(moved);
        stepping = true;
        try {
            change();
        } finally {
            stepping = false;
        }
    }

    // To another screen: there a tiled window is untiled, back to its size
    // from before (the maintainer, 2026-12-15); KWin alone would tile it again.
    function moveToScreen(id, screen, then) {
        var w = Actions.findWindow(KWin.Workspace, id);
        if (!w || w.output === screen) {
            return false;
        }
        var g = w.frameGeometry;
        step({ id: id, output: w.output, tile: w.tile, geometry: Qt.rect(g.x, g.y, g.width, g.height), maximized: Actions.isMaximized(w) }, function () {
            if (Actions.isTiled(w)) {
                w.tile = null;
            }
            KWin.Workspace.sendClientToScreen(w, screen);
            if (then) {
                then();
            }
        });
        return true;
    }
    function moveBack(moved) {
        var w = Actions.findWindow(KWin.Workspace, moved.id);
        // Its screen may be gone since: then it stays where it is.
        if (!w || !KWin.Workspace.screens.some(function (s) { return s === moved.output; })) {
            return;
        }
        KWin.Workspace.sendClientToScreen(w, moved.output);
        if (moved.tile) {
            w.tile = moved.tile;
        } else if (!moved.maximized) {
            w.frameGeometry = moved.geometry;
        }
    }
    function forget() {
        history = [];
    }
    function undo() {
        if (history.length === 0) {
            return false;
        }
        var was = history[history.length - 1];
        history = history.slice(0, -1);
        if (was.moved) {
            moveBack(was.moved); // first: a changed tile would end a mark
        }
        typedNames = was.typedNames;
        names = was.names;
        apart = was.apart;
        customGroups = was.customGroups;
        groupMode = was.groupMode;
        arrangement = was.arrangement;
        return true;
    }

    // `id` onto the group `targetKey` (grouping.js, regroup()): onto
    // `members`, or the windows that group has among `windows`. Making a group
    // shows it: the overview goes to Custom, from any tab.
    function regroup(id, targetKey, windows, members) {
        var there = members || [];
        if (!members) {
            groups(windows).forEach(function (g) {
                if (g.key === targetKey) {
                    there = g.windows;
                }
            });
        }
        if (targetKey !== "new" && there.length === 0) {
            return; // the group is gone
        }
        remember();
        customGroups = Grouping.regroup(customGroups, id, targetKey, there.filter(function (o) { return o !== id; }), typedNames);
        modeBeforeGroupWith = "";
        groupMode = "custom";
    }

    // Out of its group (a drop on empty space, the pie's Ungroup): a custom
    // group loses it; out of an app's stack or a tile set it is set apart, and
    // stays tiled. Returns whether there was anything to leave.
    function pullOut(id) {
        var gs = groups(shownWindows((Actions.findWindow(KWin.Workspace, id) || {}).output, KWin.Workspace.currentDesktop));
        var i = Grouping.groupOf(gs, id);
        var g = i >= 0 ? gs[i] : null;
        if (g && g.kind !== "custom" && g.windows.length > 1) {
            remember();
            apart = Object.assign({}, apart, { [id]: g.kind === "tile-set" ? "set" : "app" });
            return true;
        }
        return leaveGroup(id);
    }
    // Out of its custom group only, whatever tab shows (the title bar's pie).
    function leaveGroup(id) {
        if (customGroups[id] === undefined) {
            return false;
        }
        remember();
        customGroups = Grouping.leave(customGroups, id, typedNames);
        return true;
    }

    // The group a set-apart window would go back to if it were dropped on
    // `group`: the stack or tile set it was taken out of. null otherwise.
    function backInto(id, group, windows) {
        if (apart[id] === undefined || !group) {
            return null;
        }
        var gs = Grouping.withNames(Grouping.group(windows.map(function (w) {
            var d = describe(w);
            return d.id === id ? Object.assign(d, { apart: false }) : d;
        }), groupMode, arrangement), names);
        var i = Grouping.groupOf(gs, id);
        return i >= 0 && gs[i].windows.length > 1 && gs[i].windows.some(function (o) { return group.windows.indexOf(o) >= 0; }) ? gs[i] : null;
    }
    function putBack(id) {
        remember();
        endApart(id);
    }
    function endApart(id) {
        if (apart[id] !== undefined) {
            var left = Object.assign({}, apart);
            delete left[id];
            apart = left;
        }
    }

    // "Set apart" ends when the window goes back (putBack), closes, moves to
    // another screen or, taken out of a tile set, is tiled again, untiled or
    // maximized (2026-12-15).
    property var watched: ({})
    onApartChanged: {
        Actions.apart = apart;
        watchApart();
    }
    function watchApart() {
        for (var id in watched) {
            if (apart[id] === undefined) {
                watched[id].stop();
                delete watched[id];
            }
        }
        for (var other in apart) {
            if (!watched[other]) {
                watch(other);
            }
        }
    }
    function watch(id) {
        var w = Actions.findWindow(KWin.Workspace, id);
        if (!w) {
            return;
        }
        var output = w.output;
        var tile = w.tile;
        var maximized = Actions.isMaximized(w);
        function check() {
            var mark = shared.apart[id];
            if (mark !== undefined && (w.output !== output
                    || (mark === "set" && (w.tile !== tile || Actions.isMaximized(w) !== maximized)))) {
                shared.endApart(id);
            }
        }
        w.outputChanged.connect(check);
        w.tileChanged.connect(check);
        w.maximizedChanged.connect(check);
        watched[id] = { stop: function () {
            w.outputChanged.disconnect(check);
            w.tileChanged.disconnect(check);
            w.maximizedChanged.disconnect(check);
        } };
    }

    // Renames a group by its nameKey (grouping.js). A blank name brings the
    // automatic one back.
    function rename(nameKey, newName) {
        if (nameKey === "") {
            return;
        }
        remember();
        if (nameKey.indexOf("custom:") !== 0) {
            names = Grouping.named(names, nameKey, newName);
            return;
        }
        var was = nameKey.substring(7);
        var ids = Object.keys(customGroups).filter(function (id) { return customGroups[id] === was; });
        if (ids.length === 0) {
            return;
        }
        var renamed = Grouping.rename(customGroups, was, newName);
        // The names that were typed, of the groups there still are.
        var typed = {};
        for (var id in renamed) {
            if (typedNames[renamed[id]] && renamed[id] !== was) {
                typed[renamed[id]] = true;
            }
        }
        if (newName.trim() !== "") {
            typed[renamed[ids[0]]] = true;
        }
        typedNames = typed;
        customGroups = renamed;
    }

    // A closed window leaves its custom group (and the host's mirror).
    property Connections windowsGone: Connections {
        target: KWin.Workspace
        function onWindowRemoved(w) {
            var id = Actions.idOf(w);
            if (shared.customGroups[id] !== undefined) {
                shared.customGroups = Grouping.leave(shared.customGroups, id, shared.typedNames);
            }
            if (shared.watched[id]) {
                delete shared.watched[id]; // its signals go with it
            }
            shared.endApart(id);
        }
    }
}
