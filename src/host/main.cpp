// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// tick-tock-windows: owns org.ticktock.Windows on the session bus
// (docs/dbus-api.md).

#include "windowsservice.h"

#include <QDBusConnection>
#include <QGuiApplication>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("tick-tock-windows"));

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
    return app.exec();
}
