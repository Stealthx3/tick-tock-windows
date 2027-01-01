// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The interim screen-reader mode (docs/decisions.md, 2026-12-03): whether a
// screen reader runs (org.a11y.Status), and the list window (ReaderList.qml)
// that then stands in for the window overview and Alt+Tab.

#pragma once

#include <QJsonObject>
#include <QObject>
#include <QString>
#include <QVariantMap>

#include <memory>

class QQuickView;

class Reader : public QObject
{
    Q_OBJECT

public:
    explicit Reader(QObject *parent = nullptr);
    ~Reader() override;

    bool screenReader() const;

    /// Shows or refreshes the list; with "toggle" in the payload, an open list
    /// closes instead.
    void show(const QJsonObject &payload);
    /// Alt+Tab moved to this window.
    void aim(const QString &window);
    /// Space during Alt+Tab: the window's actions; the list then stays.
    void actions(const QString &window);
    /// Alt was let go: the list closes unless it shows a window's actions.
    void endFlip();

Q_SIGNALS:
    void screenReaderChanged();
    void report(const QString &event, const QJsonObject &data);
    void runAction(const QJsonObject &action);

private Q_SLOTS:
    void a11yChanged(const QString &interface, const QVariantMap &changed, const QStringList &invalidated);
    void run(const QVariant &action);
    void said(const QString &text);
    void close();

private:
    void fetch();
    void setScreenReader(bool on);
    void bindToScreen(const QString &name);
    void reportSurface();

    std::unique_ptr<QQuickView> m_view;
    QJsonObject m_waiting; // to show once the closed list has lost the keys
    bool m_screenReader = false;
    bool m_flip = false;
};
