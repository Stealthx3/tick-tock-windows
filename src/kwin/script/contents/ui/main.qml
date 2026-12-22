// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The tick-tock-windows KWin script (declarative, no compiled code): runs the
// window pie's actions in KWin. org.ticktock.Windows queues them and invokes
// this script's shortcut, which has no key; the script then fetches the queue
// over D-Bus (a KWin script can call out but cannot be called).
import QtQuick
import org.kde.kwin as KWin
import org.ticktock.windows.kwin as TT

Item {
    id: root

    TT.Reporter { id: reporter }

    function describe(w) {
        var set = TT.Actions.tileSetOf(KWin.Workspace, w);
        return {
            id: TT.Actions.idOf(w),
            title: w.caption,
            appId: TT.Shared.appId(w),
            active: w.active,
            minimized: w.minimized,
            maximized: TT.Actions.isMaximized(w),
            keepAbove: w.keepAbove,
            keepBelow: w.keepBelow,
            fullScreen: w.fullScreen,
            noBorder: w.noBorder,
            onAllDesktops: w.onAllDesktops,
            desktops: w.desktops.map(function (d) { return d.id; }),
            screen: w.output ? w.output.name : "",
            geometry: [Math.round(w.x), Math.round(w.y), Math.round(w.width), Math.round(w.height)],
            tiled: !!w.tile,
            tileSet: set.map(function (o) { return TT.Actions.idOf(o); }),
            stackingOrder: w.stackingOrder
        };
    }

    function runAll(list) {
        for (var i = 0; i < list.length; ++i) {
            var a = list[i];
            if (a.type === "probe.windows") {
                // For tests: every shown window and its state.
                reporter.send("windows", {
                    tag: a.tag || "",
                    windows: TT.Shared.shownWindows(null, null).map(describe),
                    desktops: KWin.Workspace.desktops.map(function (d) { return d.id; })
                });
                continue;
            }
            if (a.type === "probe.custom-tile") {
                // For tests: puts a window in one of KWin's custom tiles
                // (the layout Meta+T edits).
                var cw = TT.Actions.findWindow(KWin.Workspace, a.window);
                // rootTile(output, desktop), not tilingForScreen(): that was
                // deprecated in 6.3 and is gone after 6.8 (KWin 16abbd9b5a).
                var tiles = KWin.Workspace.rootTile(cw.output, KWin.Workspace.currentDesktop).tiles;
                cw.tile = tiles[a.index];
                reporter.send("custom-tile", { window: a.window, tiles: tiles.length, tiled: !!cw.tile });
                continue;
            }
            if (a.type === "probe.theme") {
                // For tests: the theme's colors here; "source" switches the
                // "ticktock" source's theme first.
                if (a.source !== undefined) {
                    TT.Look.setSource(a.source);
                }
                reporter.send("theme", { tag: a.tag || "", themed: TT.Look.themed, accent: String(TT.Look.accent) });
                continue;
            }
            if (a.type === "overview.mode") {
                TT.Shared.groupMode = a.mode;
                showOverview.arguments = ["reader-mode"];
                showOverview.call();
                continue;
            }
            if (a.type === "overview.rename") {
                // From the screen-reader list: a group's new name.
                TT.Shared.rename(String(a.key || ""), String(a.name || ""));
                reporter.send("renamed", { key: a.key, to: a.name });
                showOverview.arguments = ["reader-mode"];
                showOverview.call();
                continue;
            }
            if (a.type === "window.join-group") {
                TT.Shared.pendingGroupWith = "";
                TT.Shared.regroup(a.window, a.target, TT.Shared.shownWindows(null, null));
                reporter.send("grouped", { window: a.window, target: a.target });
                continue;
            }
            if (a.type === "window.group-with" || a.type === "window.ungroup") {
                // From the title bar's window pie: grouping lives in the
                // overview's state (Shared). Group with… opens the overview
                // in Custom mode, where the next group picked is joined, as
                // from the overview's own pie.
                var gw = TT.Actions.findWindow(KWin.Workspace, a.window || "");
                if (gw && a.type === "window.ungroup") {
                    if (!TT.Shared.leaveGroup(a.window)) {
                        TT.Shared.pullOut(a.window);
                    }
                } else if (gw) {
                    TT.Shared.startGroupWith(a.window);
                    showOverview.arguments = ["group-with"];
                    showOverview.call();
                }
                reporter.send("action", { type: a.type, window: a.window || "", tag: a.tag || "", result: gw ? "ok" : "no-window" });
                continue;
            }
            var forHost = TT.Actions.forHost(KWin.Workspace, a);
            if (forHost) {
                // Force close came through the host without the process id;
                // send it back with it (one way).
                hostAction.arguments = [JSON.stringify(forHost)];
                hostAction.call();
                continue;
            }
            var result = TT.Actions.run(KWin.Workspace, a);
            if (result === "shortcut") {
                setupShortcut.call();
                result = "ok";
            }
            reporter.send("action", { type: a.type, window: a.window || "", tag: a.tag || "", result: result });
        }
    }

    KWin.DBusCall {
        id: showOverview
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "ShowOverview"
    }
    KWin.DBusCall {
        id: hostAction
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "RunAction"
    }
    KWin.DBusCall {
        id: setupShortcut
        service: "org.kde.kglobalaccel"
        path: "/component/kwin"
        dbusInterface: "org.kde.kglobalaccel.Component"
        method: "invokeShortcut"
        arguments: ["Setup Window Shortcut"]
    }

    KWin.DBusCall {
        id: take
        service: "org.ticktock.Windows"
        path: "/Windows"
        dbusInterface: "org.ticktock.Windows"
        method: "TakeActions"
        onFinished: returnValue => {
            try {
                root.runAll(JSON.parse(returnValue[0] || "[]"));
            } catch (e) {
                reporter.send("error", { message: String(e) });
            }
        }
    }

    KWin.ShortcutHandler {
        name: "Tick-Tock Windows: run queued actions"
        text: "Tick-Tock: run queued window actions (internal)"
        sequence: ""
        onActivated: {
            take.call();
            TT.Shared.pushGroups();
            TT.Shared.pushGroupable();
            TT.Shared.fetchScreenReader();
        }
    }

    Component.onCompleted: {
        // After a KWin restart the host still holds the old session's groups.
        TT.Shared.pushGroups();
        reporter.send("script-loaded", { kwinScript: true });
    }
}
