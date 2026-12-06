// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// tick-tock-windows: owns org.ticktock.Windows on the session bus
// (docs/dbus-api.md).

#include "windowsservice.h"

#include <QDBusConnection>
#include <QGuiApplication>
#include <QThread>
#include <QTimer>

#include <KSycoca>

#ifdef TICKTOCK_WINDOWS_HAS_KCRASH
#include <KCrash>
#endif

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("tick-tock-windows"));
    // A service: neither a finished KJob (New window's launcher releases Qt's
    // quit lock) nor the closing of the screen-reader list ends the program.
    app.setQuitOnLastWindowClosed(false);
    QCoreApplication::setQuitLockEnabled(false);
#ifdef TICKTOCK_WINDOWS_HAS_KCRASH
    // Restarted after a crash, as plasmashell and tick-tock-home are (DrKonqi
    // still reports). Nothing needs saving: tiling and the shortcuts live in
    // KWin, and the KWin script sends the custom groups again when the doorbell
    // at the end of main() rings (docs/crash-recovery.md).
    KCrash::initialize();
    KCrash::setFlags(KCrash::AutoRestart);
#endif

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
    // After a crash KCrash starts this run while the crashed one may still own
    // the name for a moment: wait for it to go, up to 10 s.
    bool named = false;
    for (int i = 0; i < 50 && !(named = bus.registerService(QStringLiteral("org.ticktock.Windows"))); ++i) {
        QThread::msleep(200);
    }
    if (!named) {
        qCritical("tick-tock-windows: org.ticktock.Windows is taken");
        return 1;
    }
    // The KWin side may have custom groups from before this program started.
    QTimer::singleShot(0, &service, &WindowsService::ringDoorbell);
    return app.exec();
}
