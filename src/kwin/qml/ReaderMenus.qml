// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The window pie's document for the screen-reader list. Behind a Loader
// (ReaderBridge.qml): without Tick-Tock's module the list has no actions.
import QtQuick
import org.ticktock.windows as TTW

QtObject {
    function document(state) {
        return TTW.WindowPie.document(state);
    }
}
