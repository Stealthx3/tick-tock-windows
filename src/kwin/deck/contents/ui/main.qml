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
    Window {
        id: deckWindow
        visible: tabBox.visible
        flags: Qt.BypassWindowManagerHint | Qt.FramelessWindowHint
        color: "transparent"
        x: tabBox.screenGeometry.x
        y: tabBox.screenGeometry.y
        width: tabBox.screenGeometry.width
        height: tabBox.screenGeometry.height
        // Qt Quick delivers keys only to the active window's focus item.
        onVisibleChanged: if (visible) requestActivate()

        Loader {
            anchors.fill: parent
            active: tabBox.visible
            focus: true
            sourceComponent: TT.DeckView {
                focus: true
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
