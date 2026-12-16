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
    // Custom mode: window id -> group name.
    property var customGroups: ({})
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
    Component.onCompleted: fetchScreenReader()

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
            grouped: customGroups[id] !== undefined,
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
        return Grouping.withNames(Grouping.group(windows.map(function (w) { return describe(w, rank); }), mode || groupMode), names);
    }

    function regroup(id, targetKey, windows) {
        var byId = {};
        windows.forEach(function (w) { byId[Actions.idOf(w)] = w; });
        customGroups = Grouping.regroup(customGroups, byId, id, targetKey);
    }

    // Renames a group by its nameKey (grouping.js). A blank name brings the
    // automatic one back.
    function rename(nameKey, newName) {
        if (nameKey.indexOf("custom:") === 0) {
            customGroups = Grouping.rename(customGroups, nameKey.substring(7), newName);
        } else if (nameKey !== "") {
            names = Grouping.named(names, nameKey, newName);
        }
    }

    function ungroup(id) {
        customGroups = Grouping.ungroup(customGroups, id);
    }

    // A closed window leaves its custom group (and the host's mirror).
    property Connections windowsGone: Connections {
        target: KWin.Workspace
        function onWindowRemoved(w) {
            var id = Actions.idOf(w);
            if (shared.customGroups[id] !== undefined) {
                shared.ungroup(id);
            }
        }
    }
}
