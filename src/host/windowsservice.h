// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// org.ticktock.Windows on the session bus: the one D-Bus way into the window
// overview for other components (The Timepiece's overview button, the home
// pie's Windows slice), and the bridge between the shell and the KWin side of
// this project (the overview effect and the tick-tock-windows KWin script),
// which can call out over D-Bus but cannot be called. See docs/dbus-api.md.

#pragma once

#include <QDBusContext>
#include <QElapsedTimer>
#include <QJsonArray>
#include <QJsonObject>
#include <QObject>
#include <QSet>
#include <QString>
#include <QStringList>

#include "reader.h"

class QDBusServiceWatcher;

class WindowsService : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.ticktock.Windows")

    // State the KWin side reports, for The Timepiece (the lit overview button)
    // and for the tests.
    Q_PROPERTY(bool OverviewOpen READ overviewOpen)
    Q_PROPERTY(QString OverviewSource READ overviewSource)
    // For tests: the reports, one "event json" line each, oldest first. Every
    // one with TICKTOCK_WINDOWS_TEST_REPORTS set, else the last MaxReports.
    Q_PROPERTY(QStringList Reports READ reports)

public:
    /// Reports kept outside tests: enough to read what just happened.
    static constexpr int MaxReports = 256;
    /// How long a ShowOverview's way in waits for the overview to ask.
    static constexpr int PendingSourceMs = 2000;

    explicit WindowsService(QObject *parent = nullptr);

    bool overviewOpen() const;
    QString overviewSource() const;
    QStringList reports() const;

    /// Rings the KWin script's doorbell, so it fetches the queue and sends the
    /// custom groups again (once at start: the host may start after KWin).
    void ringDoorbell();

public Q_SLOTS:
    /// For tests only (TICKTOCK_WINDOWS_TEST_CRASH set): a real fault, as a
    /// crash is; a signal sent with kill is not, and KCrash's handler returns
    /// from that when DrKonqi is absent.
    void CrashForTests();

    // For other components.
    /// Opens the window overview. `source` names the way in, for example
    /// "timepiece" or "home"; it only reaches the reports.
    void ShowOverview(const QString &source);

    /// Queues one window action for the KWin script (docs/dbus-api.md, "Window
    /// actions"), for example {"type":"window.tile","window":"{uuid}","side":"left"}.
    /// A force close's "pid" is used only from KWin itself; the test probes
    /// ("probe.*") only with TICKTOCK_WINDOWS_TEST_REPORTS set.
    void RunAction(const QString &actionJson);

    /// Whether the window (its internalId, with or without braces) is in one
    /// of the overview's custom groups, for the title bar pie's Ungroup.
    bool Grouped(const QString &window) const;
    /// Whether the window (its internalId) can join a group: one the overview
    /// shows, with another to join (the window pie's Group with…).
    bool CanGroup(const QString &window) const;

    // For the KWin side.
    /// The way in the last ShowOverview named, once; empty when the overview
    /// was opened by its own shortcut or gesture.
    QString TakeOverviewSource();
    /// The queued window actions as a JSON array, once.
    QString TakeActions();
    /// Something happened on the KWin side, as an event name and a JSON object.
    void Report(const QString &event, const QString &json);
    /// The apps' names for the overview's group labels: `idsJson` is a JSON
    /// array of desktop file ids; the answer a JSON object id -> the desktop
    /// entry's Name, for the ids that have one.
    QString AppNames(const QString &idsJson) const;
    /// The motion speed as factors on the motion studies' authored timings,
    /// a JSON object {"overview": f, "cardFlip": f} (docs/dbus-api.md); one
    /// key per effect, ready for per-effect speeds.
    QString Speeds() const;
    /// The overview's custom groups, as a JSON object window id -> group name.
    /// The KWin side sends them on every change and on every doorbell.
    void SetCustomGroups(const QString &groupsJson);
    /// The windows that can be grouped, as a JSON array of ids; the KWin side
    /// sends it on every window change and every doorbell.
    void SetGroupable(const QString &idsJson);

    // The screen-reader mode (reader.h).
    /// Whether a screen reader runs (org.a11y.Status ScreenReaderEnabled).
    bool ScreenReader() const;
    /// Opens the list that stands in for the overview, or for Alt+Tab.
    void ShowReader(const QString &payloadJson);
    void ReaderAim(const QString &window);
    void ReaderActions(const QString &window);
    void ReaderEndFlip();

    // For tests only.
    /// Every report as a JSON array of {"event": ..., "data": {...}}.
    QString ReportsJson() const;
    void ClearReports();

Q_SIGNALS:
    void Reported(const QString &event, const QString &json);

private:
    void invokeKWinShortcut(const QString &name);
    void setOverviewOpen(bool open);
    /// Whether the D-Bus call being handled comes from KWin (org.kde.KWin's
    /// owner); a call from inside this process counts as trusted too.
    bool callerIsKWin() const;
    void reportAction(const QString &type, const QString &window, const QString &result);

    Reader m_reader;
    QString m_pendingSource;
    QElapsedTimer m_pendingSince;
    QJsonArray m_actions;
    bool m_overviewOpen = false;
    QString m_overviewSource;
    QStringList m_reports;
    const bool m_keepAllReports;
    QDBusServiceWatcher *m_kwinWatcher = nullptr;
    QJsonObject m_customGroups;
    QSet<QString> m_groupable;
};
