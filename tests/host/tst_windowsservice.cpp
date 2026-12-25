// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// org.ticktock.Windows' own rules, without KWin: how many reports it keeps
// (W-07), which callers a force close's process id and the test probes are
// taken from (W-08), the open state when KWin goes (W-18), and a way in that
// waited too long (W-25). Runs on a private session bus (dbus-run-session).

#include "animationspeed.h"
#include "windowsservice.h"

#include <KConfig>
#include <KConfigGroup>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QFile>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>

#include <csignal>
#include <memory>

namespace
{
// A config file holding `text`, in `dir`.
QString write(const QTemporaryDir &dir, const QString &name, const QByteArray &text)
{
    const QString path = dir.filePath(name);
    QFile f(path);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        f.write(text);
    }
    return path;
}

double all(const QByteArray &ticktockrc, const QByteArray &kdeglobals)
{
    QTemporaryDir dir;
    const KConfig tt(write(dir, QStringLiteral("ticktockrc"), ticktockrc), KConfig::SimpleConfig);
    const KConfig kde(write(dir, QStringLiteral("kdeglobals"), kdeglobals), KConfig::SimpleConfig);
    return AnimationSpeed::allEffects(tt, kde);
}
}

class WindowsServiceTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void initTestCase()
    {
        // No test reads or writes the real configuration.
        m_home = std::make_unique<QTemporaryDir>();
        qputenv("XDG_CONFIG_HOME", m_home->path().toUtf8());
    }
    void init()
    {
        qunsetenv("TICKTOCK_WINDOWS_TEST_REPORTS");
    }

    void reportsAreCapped()
    {
        WindowsService service;
        for (int i = 0; i < 10000; ++i) {
            service.Report(QStringLiteral("overview-view"), QStringLiteral("{\"n\":%1}").arg(i));
        }
        QCOMPARE(service.reports().size(), WindowsService::MaxReports);
        QCOMPARE(service.reports().last(), QStringLiteral("overview-view {\"n\":9999}"));
    }

    void testsKeepEveryReport()
    {
        qputenv("TICKTOCK_WINDOWS_TEST_REPORTS", "1");
        WindowsService service;
        for (int i = 0; i < WindowsService::MaxReports + 50; ++i) {
            service.Report(QStringLiteral("overview-view"), QStringLiteral("{}"));
        }
        QCOMPARE(service.reports().size(), WindowsService::MaxReports + 50);
    }

    void probesAreForTestsOnly()
    {
        WindowsService service;
        service.RunAction(QStringLiteral("{\"type\":\"probe.theme\",\"source\":\"plasma\"}"));
        QCOMPARE(service.TakeActions(), QStringLiteral("[]"));
        QVERIFY(service.reports().last().contains(QLatin1String("tests-only")));

        qputenv("TICKTOCK_WINDOWS_TEST_REPORTS", "1");
        WindowsService testing;
        testing.RunAction(QStringLiteral("{\"type\":\"probe.windows\",\"tag\":\"t\"}"));
        QVERIFY(testing.TakeActions().contains(QLatin1String("probe.windows")));
    }

    void forceClosePidOnlyFromKWin()
    {
        if (!QDBusConnection::sessionBus().isConnected()) {
            QSKIP("no session bus (run under dbus-run-session)");
        }
        WindowsService service;
        QVERIFY(QDBusConnection::sessionBus().registerObject(QStringLiteral("/Windows"), &service,
                                                             QDBusConnection::ExportAllSlots | QDBusConnection::ExportAllProperties));
        QProcess sleeper;
        sleeper.start(QStringLiteral("sleep"), {QStringLiteral("30")});
        QVERIFY(sleeper.waitForStarted());
        const QString action = QString::fromUtf8(QJsonDocument(QJsonObject{{QStringLiteral("type"), QStringLiteral("window.force-close")},
                                                                           {QStringLiteral("window"), QStringLiteral("{0}")},
                                                                           {QStringLiteral("pid"), sleeper.processId()}})
                                                     .toJson(QJsonDocument::Compact));
        // Over D-Bus from a caller that is not KWin: the process id is
        // dropped and the action goes to KWin without it.
        QDBusMessage call = QDBusMessage::createMethodCall(QDBusConnection::sessionBus().baseService(), QStringLiteral("/Windows"),
                                                           QStringLiteral("org.ticktock.Windows"), QStringLiteral("RunAction"));
        call << action;
        QDBusConnection::sessionBus().call(call);
        QVERIFY(!sleeper.waitForFinished(500));
        const QJsonArray queued = QJsonDocument::fromJson(service.TakeActions().toUtf8()).array();
        QCOMPARE(queued.size(), 1);
        QVERIFY(!queued.at(0).toObject().contains(QLatin1String("pid")));
        sleeper.kill();
        sleeper.waitForFinished();
        QDBusConnection::sessionBus().unregisterObject(QStringLiteral("/Windows"));
    }

    void kwinGoneClosesTheOverview()
    {
        if (!QDBusConnection::sessionBus().isConnected()) {
            QSKIP("no session bus (run under dbus-run-session)");
        }
        QDBusConnection kwin = QDBusConnection::connectToBus(QDBusConnection::SessionBus, QStringLiteral("fake-kwin"));
        QVERIFY(kwin.registerService(QStringLiteral("org.kde.KWin")));
        WindowsService service;
        service.Report(QStringLiteral("overview-opened"), QStringLiteral("{\"source\":\"timepiece\"}"));
        QVERIFY(service.overviewOpen());
        // KWin leaves the bus (the object above still holds the connection,
        // so the name is given up explicitly).
        QVERIFY(kwin.unregisterService(QStringLiteral("org.kde.KWin")));
        QTRY_VERIFY_WITH_TIMEOUT(!service.overviewOpen(), 3000);
        QDBusConnection::disconnectFromBus(QStringLiteral("fake-kwin"));
    }

    // The all-effects factor (animationspeed.h), pure.
    void plasmaKeyWins()
    {
        QCOMPARE(all("[Animation]\nAllEffects=slower\n", "[KDE]\nAnimationDurationFactor=0.5\n"), 0.5);
        QCOMPARE(all("", "[KDE]\nAnimationDurationFactor=2\n"), 2.0);
        // 0 is instant, a set key; negative reads as 0.
        QCOMPARE(all("[Animation]\nAllEffects=slower\n", "[KDE]\nAnimationDurationFactor=0\n"), 0.0);
        QCOMPARE(all("", "[KDE]\nAnimationDurationFactor=-1\n"), 0.0);
        // Set, even when MovedToPlasma is not.
        QCOMPARE(all("[Animation]\nAllEffects=off\nMovedToPlasma=true\n", "[KDE]\nAnimationDurationFactor=3\n"), 3.0);
    }

    void allEffectsHonouredUntilMoved()
    {
        QCOMPARE(all("[Animation]\nAllEffects=off\n", ""), 0.0);
        QCOMPARE(all("[Animation]\nAllEffects=faster\n", ""), 0.5);
        QCOMPARE(all("[Animation]\nAllEffects=fast\n", ""), 2.0 / 3);
        QCOMPARE(all("[Animation]\nAllEffects=standard\n", ""), 1.0);
        QCOMPARE(all("[Animation]\nAllEffects=slow\n", ""), 2.0);
        QCOMPARE(all("[Animation]\nAllEffects=slower\n", ""), 2.0);
        QCOMPARE(all("[Animation]\nAllEffects=slower\nMovedToPlasma=false\n", "[Other]\nx=1\n"), 2.0);
        // An unknown step, or none, is 1.
        QCOMPARE(all("[Animation]\nAllEffects=bogus\n", ""), 1.0);
        QCOMPARE(all("", ""), 1.0);
    }

    void allEffectsIgnoredAfterMove()
    {
        // Plasma's KCM deletes its key at 1x: the marker says "moved back".
        QCOMPARE(all("[Animation]\nAllEffects=slower\nMovedToPlasma=true\n", ""), 1.0);
        QCOMPARE(all("[Animation]\nAllEffects=off\nMovedToPlasma=true\n", "[KDE]\nOther=1\n"), 1.0);
    }

    void perEffectStepWins()
    {
        QCOMPARE(AnimationSpeed::effect(0, 2.5), 2.5); // "all"
        QCOMPARE(AnimationSpeed::effect(7, 2.5), 2.5); // out of range
        QCOMPARE(AnimationSpeed::effect(1, 2.5), 0.0); // off
        QCOMPARE(AnimationSpeed::effect(4, 2.5), 1.0); // standard
        QCOMPARE(AnimationSpeed::effect(6, 0.0), 2.0); // slower
    }

    // Speeds() end to end on a private XDG_CONFIG_HOME, with a live change.
    void speedsFollowPlasmaLive()
    {
        QTemporaryDir home;
        QVERIFY(home.isValid());
        qputenv("XDG_CONFIG_HOME", home.path().toUtf8());
        QStandardPaths::setTestModeEnabled(false);
        const auto speeds = [] {
            WindowsService service;
            return QJsonDocument::fromJson(service.Speeds().toUtf8()).object();
        };
        const auto put = [&](const QString &file, const QByteArray &text) {
            QFile f(home.filePath(file));
            QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
            f.write(text);
        };
        // Nothing set: Standard, twice the authored timings.
        QCOMPARE(speeds().value(QStringLiteral("overview")).toDouble(), 2.0);
        // The old key, not moved.
        put(QStringLiteral("ticktockrc"), "[Animation]\nAllEffects=slower\n");
        QCOMPARE(speeds().value(QStringLiteral("overview")).toDouble(), 4.0);
        // Plasma's key wins, read live from kdeglobals.
        put(QStringLiteral("kdeglobals"), "[KDE]\nAnimationDurationFactor=0.5\n");
        QCOMPARE(speeds().value(QStringLiteral("overview")).toDouble(), 1.0);
        QCOMPARE(speeds().value(QStringLiteral("cardFlip")).toDouble(), 1.0);
        put(QStringLiteral("kdeglobals"), "[KDE]\nAnimationDurationFactor=3\n");
        QCOMPARE(speeds().value(QStringLiteral("overview")).toDouble(), 6.0);
        // A per-effect key still wins; the other effect follows Plasma.
        put(QStringLiteral("ticktockrc"), "[Animation]\nAllEffects=slower\n\n[Windows]\nCardFlipSpeed=off\nOverviewSpeed=standard\n");
        QCOMPARE(speeds().value(QStringLiteral("cardFlip")).toDouble(), 0.0);
        QCOMPARE(speeds().value(QStringLiteral("overview")).toDouble(), 2.0);
        // MovedToPlasma arriving, with Plasma's key deleted (back to 1x): the
        // old AllEffects no longer counts.
        put(QStringLiteral("ticktockrc"), "[Animation]\nAllEffects=slower\nMovedToPlasma=true\n");
        put(QStringLiteral("kdeglobals"), "[KDE]\nSomething=else\n");
        QCOMPARE(speeds().value(QStringLiteral("overview")).toDouble(), 2.0);
        QCOMPARE(speeds().value(QStringLiteral("cardFlip")).toDouble(), 2.0);
    }

    void staleWayInIsDropped()
    {
        WindowsService service;
        service.ShowOverview(QStringLiteral("timepiece"));
        QCOMPARE(service.TakeOverviewSource(), QStringLiteral("timepiece"));
        service.ShowOverview(QStringLiteral("home"));
        QTest::qWait(WindowsService::PendingSourceMs + 200);
        QCOMPARE(service.TakeOverviewSource(), QString());
    }

private:
    std::unique_ptr<QTemporaryDir> m_home;
};

QTEST_MAIN(WindowsServiceTest)
#include "tst_windowsservice.moc"
