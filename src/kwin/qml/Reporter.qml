// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// Sends reports to org.ticktock.Windows (docs/dbus-api.md). The KWin side can
// call out over D-Bus but cannot be called, so this is its only voice.
import QtQuick
import org.kde.kwin as KWin

KWin.DBusCall {
    id: reporter
    service: "org.ticktock.Windows"
    path: "/Windows"
    dbusInterface: "org.ticktock.Windows"
    method: "Report"

    function send(event, object) {
        // Not plain `arguments`: inside a function that is the function's own.
        reporter.arguments = [event, JSON.stringify(object || {})];
        reporter.call();
    }
}
