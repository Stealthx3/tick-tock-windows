// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "windowsservice.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QJsonDocument>
#include <QJsonObject>

namespace
{
// The global shortcuts the KWin side registers (kglobalaccel component "kwin").
// The overview effect's own shortcut opens it; the KWin script's "doorbell"
// has no key and only tells the script to fetch queued actions.
const QString OverviewShortcut = QStringLiteral("Tick-Tock Window Overview");
const QString DoorbellShortcut = QStringLiteral("Tick-Tock Windows: run queued actions");
}

WindowsService::WindowsService(QObject *parent)
    : QObject(parent)
{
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
    invokeKWinShortcut(OverviewShortcut);
}

void WindowsService::RunAction(const QString &actionJson)
{
    const QJsonDocument doc = QJsonDocument::fromJson(actionJson.toUtf8());
    if (!doc.isObject()) {
        qWarning("tick-tock-windows: RunAction needs a JSON object");
        return;
    }
    m_actions.append(doc.object());
    invokeKWinShortcut(DoorbellShortcut);
}

QString WindowsService::TakeOverviewSource()
{
    return std::exchange(m_pendingSource, QString());
}

QString WindowsService::TakeActions()
{
    const QString out = QString::fromUtf8(QJsonDocument(m_actions).toJson(QJsonDocument::Compact));
    m_actions = QJsonArray();
    return out;
}

void WindowsService::Report(const QString &event, const QString &json)
{
    const QJsonObject o = QJsonDocument::fromJson(json.toUtf8()).object();
    if (event == QLatin1String("overview-opened")) {
        m_overviewOpen = true;
        m_overviewSource = o.value(QLatin1String("source")).toString();
    } else if (event == QLatin1String("overview-closed")) {
        m_overviewOpen = false;
    }
    m_reports.append(event + QLatin1Char(' ') + json);
    Q_EMIT Reported(event, json);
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
