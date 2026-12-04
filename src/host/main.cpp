// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// tick-tock-windows: owns org.ticktock.Windows on the session bus
// (docs/dbus-api.md).

#include "windowsservice.h"

#include <QDBusConnection>
#include <QGuiApplication>
#include <QTimer>

#include <KSycoca>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("tick-tock-windows"));
    // A service: neither a finished KJob (New window's launcher releases Qt's
    // quit lock) nor the closing of the screen-reader list ends the program.
    app.setQuitOnLastWindowClosed(false);
    QCoreApplication::setQuitLockEnabled(false);

    // New window looks apps up in KService; bring its cache up to date now,
    // not in the middle of a D-Bus call (a rebuild takes seconds).
    KSycoca::self()->ensureCacheValid();

    WindowsService service;
    auto bus = QDBusConnection::sessionBus();
    if (!bus.registerObject(QStringLiteral("/Windows"), &service,
                            QDBusConnection::ExportAllSlots | QDBusConnection::ExportAllProperties | QDBusConnection::ExportAllSignals)) {
        qCritical("tick-tock-windows: cannot register /Windows");
        return 1;
    }
    if (!bus.registerService(QStringLiteral("org.ticktock.Windows"))) {
        qCritical("tick-tock-windows: org.ticktock.Windows is taken");
        return 1;
    }
    // The KWin side may have custom groups from before this program started.
    QTimer::singleShot(0, &service, &WindowsService::ringDoorbell);
    return app.exec();
}
