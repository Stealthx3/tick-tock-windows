// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The Alt+Tab deck as a KWin window switcher (TabBox) package: the overview's
// groups drawn full screen, one card flipping per Tab (artbook rules 5.15 to
// 5.17). Select it with [TabBox] LayoutName=ticktock-deck in kwinrc.
import QtQuick
import QtQuick.Window
import org.kde.kwin as KWin
import org.ticktock.windows.kwin as TT

KWin.TabBoxSwitcher {
    id: tabBox

    TT.Reporter { id: reporter }

    onVisibleChanged: reporter.send(visible ? "deck-opened" : "deck-closed", { count: tabBox.model ? tabBox.model.rowCount() : 0 })
    onCurrentIndexChanged: if (visible) reporter.send("deck-flip", { index: currentIndex })

    // The switcher's item, declared directly so that it is a QObject child of
    // the switcher: KWin finds the window with findChild() to hand it the keys
    // (Q and Space) while Alt is held.
    // While the window pie is open the deck stays up after Alt is let go,
    // until the pie closes (KWin then no longer hides it by itself).
    property bool pieOpen: false
    property bool kwinDone: false
    automaticallyHide: !pieOpen
    onAboutToShow: kwinDone = false
    // Letting go of Alt activates the chosen window. An open pie stays for the
    // pointer; the keyboard has gone to that window (the deck's window bypasses
    // the window manager and cannot take it back). Open point in status.md.
    onAboutToHide: kwinDone = true
    onPieOpenChanged: if (!pieOpen && kwinDone) visible = false

    TT.Reporter { id: hostAction; method: "RunAction" }

    Window {
        id: deckWindow
        visible: tabBox.visible || tabBox.pieOpen
        flags: Qt.BypassWindowManagerHint | Qt.FramelessWindowHint
        color: "transparent"
        x: tabBox.screenGeometry.x
        y: tabBox.screenGeometry.y
        width: tabBox.screenGeometry.width
        height: tabBox.screenGeometry.height
        // Qt Quick delivers keys only to the active window's focus item.
        onVisibleChanged: {
            if (visible) {
                requestActivate();
                reporter.send("deck-window", {
                    window: [x, y, width, height],
                    screen: [tabBox.screenGeometry.x, tabBox.screenGeometry.y, tabBox.screenGeometry.width, tabBox.screenGeometry.height]
                });
            }
        }

        Loader {
            anchors.fill: parent
            active: tabBox.visible || tabBox.pieOpen
            focus: true
            sourceComponent: TT.DeckView {
                focus: true
                speed: TT.Shared.speeds.cardFlip // the Alt+Tab card flip speed setting
                Component.onCompleted: TT.Shared.fetchSpeeds()
                onPieOpenChanged: tabBox.pieOpen = pieOpen // the DeckView's
                onGroupsChanged: reporter.send("deck-groups", { groups: groups.map(function (g) { return { kind: g.kind, name: g.name, windows: g.windows }; }) })
                onPieEvent: (event, data) => reporter.send(event, data)
                onHostActionRequested: action => {
                    hostAction.arguments = [JSON.stringify(action)];
                    hostAction.call();
                }
                model: tabBox.model
                currentIndex: tabBox.currentIndex
                onKeyPressed: (key, selected, found) => reporter.send("deck-key", { key: key, selected: selected, found: found })
                onWindowPieRequested: window => reporter.send("window-pie-requested", {
                    window: String(window.internalId), from: "deck",
                    x: Math.round(window.x + window.width / 2), y: Math.round(window.y + window.height / 2)
                })
            }
        }
    }
}
