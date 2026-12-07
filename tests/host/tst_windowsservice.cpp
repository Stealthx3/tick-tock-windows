// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// org.ticktock.Windows' own rules, without KWin: how many reports it keeps
// (W-07), which callers a force close's process id and the test probes are
// taken from (W-08), the open state when KWin goes (W-18), and a way in that
// waited too long (W-25). Runs on a private session bus (dbus-run-session).

#include "windowsservice.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QSignalSpy>
#include <QTest>

#include <csignal>

class WindowsServiceTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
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

    void staleWayInIsDropped()
    {
        WindowsService service;
        service.ShowOverview(QStringLiteral("timepiece"));
        QCOMPARE(service.TakeOverviewSource(), QStringLiteral("timepiece"));
        service.ShowOverview(QStringLiteral("home"));
        QTest::qWait(WindowsService::PendingSourceMs + 200);
        QCOMPARE(service.TakeOverviewSource(), QString());
    }
};

QTEST_MAIN(WindowsServiceTest)
#include "tst_windowsservice.moc"
