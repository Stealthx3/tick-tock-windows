// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "windowsservice.h"
#include "animationspeed.h"
#include "windowssettings.h"

#include <algorithm>

#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusReply>
#include <QDBusServiceWatcher>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QStandardPaths>

#include <csignal>
#include <unistd.h>

#include <KIO/ApplicationLauncherJob>
#include <KService>

namespace
{
// The global shortcuts the KWin side registers (kglobalaccel component "kwin").
// The overview effect's own shortcut opens it; the KWin script's "doorbell"
// has no key and only tells the script to fetch queued actions.
const QString OverviewShortcut = QStringLiteral("Tick-Tock Window Overview");
const QString DoorbellShortcut = QStringLiteral("Tick-Tock Windows: run queued actions");
const QString KWinService = QStringLiteral("org.kde.KWin");
}

namespace
{
/// The app's desktop entry by its desktop file id.
KService::Ptr serviceFor(const QString &app)
{
    if (app.isEmpty()) {
        return {};
    }
    KService::Ptr service = KService::serviceByDesktopName(app);
    if (!service) {
        // KService's cache may not have caught up with a new desktop file.
        const QString file = QStandardPaths::locate(QStandardPaths::ApplicationsLocation, app + QStringLiteral(".desktop"));
        if (!file.isEmpty()) {
            service = KService::Ptr(new KService(file));
        }
    }
    return service;
}
}

WindowsService::WindowsService(QObject *parent)
    : QObject(parent)
    , m_keepAllReports(qEnvironmentVariableIsSet("TICKTOCK_WINDOWS_TEST_REPORTS"))
{
    // KWin gone (a crash or a restart) with the overview open: it is not open
    // any more, and The Timepiece's button must not stay lit.
    m_kwinWatcher = new QDBusServiceWatcher(KWinService, QDBusConnection::sessionBus(),
                                            QDBusServiceWatcher::WatchForUnregistration, this);
    connect(m_kwinWatcher, &QDBusServiceWatcher::serviceUnregistered, this, [this] {
        m_pendingSource.clear();
        setOverviewOpen(false);
    });
    // The KWin side asks again when rung.
    connect(&m_reader, &Reader::screenReaderChanged, this, &WindowsService::ringDoorbell);
    connect(&m_reader, &Reader::report, this, [this](const QString &event, const QJsonObject &data) {
        Report(event, QString::fromUtf8(QJsonDocument(data).toJson(QJsonDocument::Compact)));
    });
    connect(&m_reader, &Reader::runAction, this, [this](const QJsonObject &action) {
        RunAction(QString::fromUtf8(QJsonDocument(action).toJson(QJsonDocument::Compact)));
    });
}

bool WindowsService::ScreenReader() const
{
    return m_reader.screenReader();
}

void WindowsService::ShowReader(const QString &payloadJson)
{
    m_reader.show(QJsonDocument::fromJson(payloadJson.toUtf8()).object());
}

void WindowsService::ReaderAim(const QString &window)
{
    m_reader.aim(window);
}

void WindowsService::ReaderActions(const QString &window)
{
    m_reader.actions(window);
}

void WindowsService::ReaderEndFlip()
{
    m_reader.endFlip();
}

bool WindowsService::overviewOpen() const
{
    return m_overviewOpen;
}

QString WindowsService::overviewSource() const
{
    return m_overviewSource;
}

QStringList WindowsService::reports() const
{
    return m_reports;
}

void WindowsService::ShowOverview(const QString &source)
{
    m_pendingSource = source.isEmpty() ? QStringLiteral("dbus") : source;
    m_pendingSince.start();
    invokeKWinShortcut(OverviewShortcut);
}

void WindowsService::RunAction(const QString &actionJson)
{
    const QJsonDocument doc = QJsonDocument::fromJson(actionJson.toUtf8());
    if (!doc.isObject()) {
        qWarning("tick-tock-windows: RunAction needs a JSON object");
        return;
    }
    const QJsonObject action = doc.object();
    // New window starts the app again: outside KWin, here (context pies'
    // docs/window-pie.md: args.app is the desktop file id).
    if (action.value(QLatin1String("type")).toString() == QLatin1String("window.new-window")) {
        const QString app = action.value(QLatin1String("app")).toString();
        KService::Ptr service = serviceFor(app);
        QJsonObject report{{QStringLiteral("type"), QStringLiteral("window.new-window")},
                           {QStringLiteral("window"), action.value(QLatin1String("window"))},
                           {QStringLiteral("app"), app}};
        if (service) {
            // After the D-Bus call has returned.
            QMetaObject::invokeMethod(this, [service] {
                auto *job = new KIO::ApplicationLauncherJob(service);
                job->start();
            }, Qt::QueuedConnection);
            report.insert(QStringLiteral("result"), QStringLiteral("ok"));
        } else {
            report.insert(QStringLiteral("result"), QStringLiteral("no-app"));
        }
        Report(QStringLiteral("action"), QString::fromUtf8(QJsonDocument(report).toJson(QJsonDocument::Compact)));
        return;
    }
    const QString type = action.value(QLatin1String("type")).toString();
    const QString window = action.value(QLatin1String("window")).toString();
    // The KWin side's test probes report every window and can switch the
    // theme: for the tests only.
    if (type.startsWith(QLatin1String("probe.")) && !m_keepAllReports) {
        reportAction(type, window, QStringLiteral("tests-only"));
        return;
    }
    // Force close ends the window's process, as KWin's own Kill does. The
    // KWin side adds the process id; without one the action goes there first.
    // A process id from anyone else is dropped: the action goes to KWin, which
    // finds the window's own.
    if (type == QLatin1String("window.force-close") && action.contains(QLatin1String("pid"))) {
        if (!callerIsKWin()) {
            QJsonObject toKWin = action;
            toKWin.remove(QLatin1String("pid"));
            m_actions.append(toKWin);
            invokeKWinShortcut(DoorbellShortcut);
            return;
        }
        const qint64 pid = action.value(QLatin1String("pid")).toInteger();
        const bool ok = pid > 1 && pid != qint64(::getpid()) && ::kill(pid_t(pid), SIGKILL) == 0;
        reportAction(type, window, ok ? QStringLiteral("ok") : QStringLiteral("failed"));
        return;
    }
    // Window rules: KWin's rules page for this window, started the way KWin's
    // own window menu starts it (RuleBook::edit).
    if (type == QLatin1String("window.rules")) {
        const QString kcmshell = QStandardPaths::findExecutable(QStringLiteral("kcmshell6"));
        const bool ok = !kcmshell.isEmpty()
            && QProcess::startDetached(kcmshell, {QStringLiteral("kcm_kwinrules"), QStringLiteral("--args"), QStringLiteral("uuid=%1").arg(window)});
        Report(QStringLiteral("action"), QString::fromUtf8(QJsonDocument(QJsonObject{{QStringLiteral("type"), type},
                                                                                       {QStringLiteral("window"), window},
                                                                                       {QStringLiteral("result"), ok ? QStringLiteral("ok") : QStringLiteral("no-kcmshell")}})
                                                                 .toJson(QJsonDocument::Compact)));
        return;
    }
    m_actions.append(action);
    invokeKWinShortcut(DoorbellShortcut);
}

void WindowsService::CrashForTests()
{
    if (qEnvironmentVariableIsSet("TICKTOCK_WINDOWS_TEST_CRASH")) {
        volatile int *nothing = nullptr;
        *nothing = 1;
    }
}

void WindowsService::ringDoorbell()
{
    invokeKWinShortcut(DoorbellShortcut);
}

bool WindowsService::Grouped(const QString &window) const
{
    QString id = window.trimmed();
    if (!id.startsWith(QLatin1Char('{'))) {
        id = QLatin1Char('{') + id + QLatin1Char('}');
    }
    return m_customGroups.contains(id) || m_customGroups.contains(window);
}

namespace
{
QString braced(const QString &window)
{
    const QString id = window.trimmed();
    return id.startsWith(QLatin1Char('{')) ? id : QLatin1Char('{') + id + QLatin1Char('}');
}
}

bool WindowsService::CanGroup(const QString &window) const
{
    return m_groupable.contains(braced(window));
}

void WindowsService::SetGroupable(const QString &idsJson)
{
    m_groupable.clear();
    const QJsonArray ids = QJsonDocument::fromJson(idsJson.toUtf8()).array();
    for (const QJsonValue &v : ids) {
        m_groupable.insert(braced(v.toString()));
    }
}

QString WindowsService::Speeds() const
{
    // The all-effects factor is Plasma's global animation speed (kdeglobals
    // [KDE] AnimationDurationFactor), else tick-tock-themes' old
    // [Animation] AllEffects until it has moved (animationspeed.h). The
    // per-effect keys in [Windows] still win. Standard is the half-speed look,
    // twice the motion studies' authored timings (the maintainer, 2026-12-01:
    // "keep today's feel").
    // These are plain Qt Quick animations in KWin's scripted effects: KWin's
    // own AnimationDurationFactor scaling covers only effect.animate and
    // animationTime, which they do not use, so the factor is applied once.
    static constexpr double StandardOnAuthored = 2;
    auto *settings = WindowsSettings::self();
    settings->config()->reparseConfiguration(); // the settings app writes the file
    settings->load();
    const KSharedConfig::Ptr plasma = KSharedConfig::openConfig(QStringLiteral("kdeglobals"));
    plasma->reparseConfiguration();
    const double all = AnimationSpeed::allEffects(*settings->config(), *plasma);
    const auto factor = [all](int own) {
        return AnimationSpeed::effect(own, all) * StandardOnAuthored;
    };
    const QJsonObject out{{QStringLiteral("overview"), factor(settings->overviewSpeed())},
                          {QStringLiteral("cardFlip"), factor(settings->cardFlipSpeed())}};
    return QString::fromUtf8(QJsonDocument(out).toJson(QJsonDocument::Compact));
}

void WindowsService::SetCustomGroups(const QString &groupsJson)
{
    m_customGroups = QJsonDocument::fromJson(groupsJson.toUtf8()).object();
}

QString WindowsService::TakeOverviewSource()
{
    // A ShowOverview whose shortcut never opened the overview (the effect off,
    // KWin busy) must not name a later opening.
    const bool fresh = m_pendingSince.isValid() && m_pendingSince.elapsed() <= PendingSourceMs;
    const QString source = std::exchange(m_pendingSource, QString());
    return fresh ? source : QString();
}

QString WindowsService::TakeActions()
{
    const QString out = QString::fromUtf8(QJsonDocument(m_actions).toJson(QJsonDocument::Compact));
    m_actions = QJsonArray();
    return out;
}

QString WindowsService::AppNames(const QString &idsJson) const
{
    QJsonObject names;
    const QJsonArray ids = QJsonDocument::fromJson(idsJson.toUtf8()).array();
    for (const QJsonValue &v : ids) {
        const QString id = v.toString();
        if (names.contains(id)) {
            continue;
        }
        const KService::Ptr service = serviceFor(id);
        if (service && !service->name().isEmpty()) {
            names.insert(id, service->name());
        }
    }
    return QString::fromUtf8(QJsonDocument(names).toJson(QJsonDocument::Compact));
}

void WindowsService::Report(const QString &event, const QString &json)
{
    const QJsonObject o = QJsonDocument::fromJson(json.toUtf8()).object();
    if (event == QLatin1String("overview-opened")) {
        m_overviewSource = o.value(QLatin1String("source")).toString();
        setOverviewOpen(true);
    } else if (event == QLatin1String("overview-closed")) {
        setOverviewOpen(false);
    }
    m_reports.append(event + QLatin1Char(' ') + json);
    if (!m_keepAllReports && m_reports.size() > MaxReports) {
        m_reports.remove(0, m_reports.size() - MaxReports);
    }
    Q_EMIT Reported(event, json);
}

void WindowsService::setOverviewOpen(bool open)
{
    if (m_overviewOpen == open) {
        return;
    }
    m_overviewOpen = open;
    // For The Timepiece's lit overview button (docs/dbus-api.md).
    QDBusMessage changed = QDBusMessage::createSignal(QStringLiteral("/Windows"),
                                                      QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("PropertiesChanged"));
    changed << QStringLiteral("org.ticktock.Windows")
            << QVariantMap{{QStringLiteral("OverviewOpen"), m_overviewOpen}, {QStringLiteral("OverviewSource"), m_overviewSource}}
            << QStringList();
    QDBusConnection::sessionBus().send(changed);
}

bool WindowsService::callerIsKWin() const
{
    if (!calledFromDBus()) {
        return true; // from inside this process (the reader's list)
    }
    const QDBusReply<QString> owner = connection().interface()->serviceOwner(KWinService);
    return owner.isValid() && owner.value() == message().service();
}

void WindowsService::reportAction(const QString &type, const QString &window, const QString &result)
{
    Report(QStringLiteral("action"), QString::fromUtf8(QJsonDocument(QJsonObject{{QStringLiteral("type"), type},
                                                                                   {QStringLiteral("window"), window},
                                                                                   {QStringLiteral("result"), result}})
                                                             .toJson(QJsonDocument::Compact)));
}

QString WindowsService::ReportsJson() const
{
    QJsonArray out;
    for (const QString &line : m_reports) {
        const int space = line.indexOf(QLatin1Char(' '));
        out.append(QJsonObject{
            {QStringLiteral("event"), line.left(space)},
            {QStringLiteral("data"), QJsonDocument::fromJson(line.mid(space + 1).toUtf8()).object()},
        });
    }
    return QString::fromUtf8(QJsonDocument(out).toJson(QJsonDocument::Compact));
}

void WindowsService::ClearReports()
{
    m_reports.clear();
}

void WindowsService::invokeKWinShortcut(const QString &name)
{
    QDBusMessage call = QDBusMessage::createMethodCall(QStringLiteral("org.kde.kglobalaccel"),
                                                       QStringLiteral("/component/kwin"),
                                                       QStringLiteral("org.kde.kglobalaccel.Component"),
                                                       QStringLiteral("invokeShortcut"));
    call << name;
    QDBusConnection::sessionBus().asyncCall(call);
}
