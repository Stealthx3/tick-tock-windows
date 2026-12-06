// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// tick-tock-windows: owns org.ticktock.Windows on the session bus
// (docs/dbus-api.md).

#include "windowsservice.h"

#include <QDBusConnection>
#include <QGuiApplication>
#include <QDir>
#include <QFile>
#include <QStandardPaths>
#include <QThread>
#include <QDateTime>
#include <fcntl.h>
#include <unistd.h>
#include <ctime>
#include <QTimer>

#include <KSycoca>

#ifdef TICKTOCK_WINDOWS_HAS_KCRASH
#include <KCrash>
#endif

#ifdef TICKTOCK_WINDOWS_HAS_KCRASH
// The restart guard (docs/crash-recovery.md): crash times, one epoch second
// per line, in $XDG_RUNTIME_DIR/tick-tock/tick-tock-windows.crashes. After 3
// crashes within 60 s the next run starts without AutoRestart, so its crash
// stays down (DrKonqi still reports).
static char s_crashFile[512];

static void noteCrash(int)
{
    // Runs in the crash handler: plain system calls only.
    const int fd = ::open(s_crashFile, O_WRONLY | O_APPEND | O_CREAT, 0600);
    if (fd < 0) {
        return;
    }
    char line[32];
    long long t = static_cast<long long>(::time(nullptr));
    int n = 0;
    char digits[24];
    int d = 0;
    do {
        digits[d++] = char('0' + t % 10);
        t /= 10;
    } while (t > 0);
    while (d > 0) {
        line[n++] = digits[--d];
    }
    line[n++] = '\n';
    if (::write(fd, line, n) < 0) {
        // nothing to do
    }
    ::close(fd);
}

static bool restartAllowed()
{
    const QString dir = qEnvironmentVariable("XDG_RUNTIME_DIR") + QStringLiteral("/tick-tock");
    QDir().mkpath(dir);
    const QString path = dir + QStringLiteral("/tick-tock-windows.crashes");
    qstrncpy(s_crashFile, QFile::encodeName(path).constData(), sizeof(s_crashFile));
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    QList<qint64> recent;
    QFile f(path);
    if (f.open(QIODevice::ReadOnly)) {
        for (const QByteArray &line : f.readAll().split('\n')) {
            bool ok = false;
            const qint64 t = line.trimmed().toLongLong(&ok);
            if (ok && now - t <= 60) {
                recent.append(t);
            }
        }
        f.close();
    }
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) { // only the recent ones stay
        for (qint64 t : std::as_const(recent)) {
            f.write(QByteArray::number(t) + '\n');
        }
    }
    if (recent.size() >= 3) {
        qWarning("tick-tock-windows: %d crashes within 60 s: starting without auto-restart", int(recent.size()));
        return false;
    }
    return true;
}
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
    const bool restart = restartAllowed();
    KCrash::setFlags(restart ? KCrash::AutoRestart : KCrash::CrashFlags());
    KCrash::setEmergencySaveFunction(noteCrash);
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
