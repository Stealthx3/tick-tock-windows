// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "reader.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QJSValue>
#include <QQuickItem>
#include <QQuickView>

#include <LayerShellQt/Window>

namespace
{
const QString A11yService = QStringLiteral("org.a11y.Bus");
const QString A11yPath = QStringLiteral("/org/a11y/bus");
const QString A11yStatus = QStringLiteral("org.a11y.Status");
const QString Properties = QStringLiteral("org.freedesktop.DBus.Properties");
// ScreenReaderEnabled where the accessibility bus has it. Some builds of
// at-spi2-core (Arch Linux's 2.62.2) have only IsEnabled; only there is
// IsEnabled read instead, as it can be on with no screen reader.
const QString Property = QStringLiteral("ScreenReaderEnabled");
const QString Fallback = QStringLiteral("IsEnabled");

/// During Alt+Tab KWin's TabBox keeps the keys; otherwise the list needs them.
void takeKeys(QQuickView *view, bool take)
{
    LayerShellQt::Window::get(view)->setKeyboardInteractivity(take ? LayerShellQt::Window::KeyboardInteractivityExclusive
                                                                  : LayerShellQt::Window::KeyboardInteractivityNone);
    view->update(); // commits the surface
}
}

Reader::Reader(QObject *parent)
    : QObject(parent)
{
    QDBusConnection::sessionBus().connect(A11yService, A11yPath, Properties, QStringLiteral("PropertiesChanged"), this,
                                          SLOT(a11yChanged(QString,QVariantMap,QStringList)));
    fetch();
}

Reader::~Reader() = default;

bool Reader::screenReader() const
{
    return m_screenReader;
}

void Reader::fetch()
{
    QDBusMessage call = QDBusMessage::createMethodCall(A11yService, A11yPath, Properties, QStringLiteral("GetAll"));
    call << A11yStatus;
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *done) {
        const QDBusPendingReply<QVariantMap> reply = *done;
        const QVariantMap all = reply.isError() ? QVariantMap() : reply.value();
        setScreenReader(all.value(all.contains(Property) ? Property : Fallback).toBool());
        done->deleteLater();
    });
}

void Reader::a11yChanged(const QString &interface, const QVariantMap &, const QStringList &)
{
    if (interface == A11yStatus) {
        fetch(); // which property counts depends on which there are
    }
}

void Reader::setScreenReader(bool on)
{
    if (on == m_screenReader) {
        return;
    }
    m_screenReader = on;
    if (!on) {
        close();
    }
    Q_EMIT screenReaderChanged();
}

void Reader::show(const QJsonObject &payload)
{
    const bool open = m_view && m_view->isVisible();
    if (open && payload.value(QLatin1String("toggle")).toBool()) {
        close();
        return;
    }
    if (!m_view) {
        m_view = std::make_unique<QQuickView>();
        m_view->setTitle(tr("Window overview"));
        m_view->setResizeMode(QQuickView::SizeRootObjectToView);
        // A layer-shell surface over the desktop: it never enters KWin's
        // window switcher, which a window would while Alt+Tab is up.
        auto *layer = LayerShellQt::Window::get(m_view.get());
        layer->setScope(QStringLiteral("tick-tock-windows-reader"));
        layer->setLayer(LayerShellQt::Window::LayerOverlay);
        layer->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop | LayerShellQt::Window::AnchorBottom
                                                        | LayerShellQt::Window::AnchorLeft | LayerShellQt::Window::AnchorRight));
        layer->setExclusiveZone(-1);
        m_view->setSource(QUrl(QStringLiteral("qrc:/ticktock/windows/ReaderList.qml")));
        QQuickItem *root = m_view->rootObject();
        if (!root) {
            qWarning("tick-tock-windows: the screen-reader list failed to load");
            m_view.reset();
            return;
        }
        connect(root, SIGNAL(run(QVariant)), this, SLOT(run(QVariant)));
        connect(root, SIGNAL(said(QString)), this, SLOT(said(QString)));
        connect(root, SIGNAL(dismissed()), this, SLOT(close()), Qt::QueuedConnection);
        // Closed by the window manager.
        connect(m_view.get(), &QQuickView::closing, this, &Reader::close, Qt::QueuedConnection);
    }
    m_flip = payload.value(QLatin1String("mode")).toString() == QLatin1String("flip");
    takeKeys(m_view.get(), !m_flip);
    if (!open) {
        m_view->show();
        Q_EMIT report(QStringLiteral("overview-opened"),
                      {{QStringLiteral("source"), payload.value(QLatin1String("source"))}, {QStringLiteral("reader"), true}});
    }
    QMetaObject::invokeMethod(m_view->rootObject(), "load", Q_ARG(QVariant, payload.toVariantMap()), Q_ARG(QVariant, !open));
}

void Reader::aim(const QString &window)
{
    if (m_view && m_view->isVisible()) {
        QMetaObject::invokeMethod(m_view->rootObject(), "aimWindow", Q_ARG(QVariant, window));
    }
}

void Reader::actions(const QString &window)
{
    if (!m_view || !m_view->isVisible()) {
        return;
    }
    QVariant opened;
    QMetaObject::invokeMethod(m_view->rootObject(), "openActions", Q_RETURN_ARG(QVariant, opened), Q_ARG(QVariant, window));
    if (opened.toBool()) {
        m_flip = false;
        takeKeys(m_view.get(), true);
    }
}

void Reader::endFlip()
{
    if (m_flip) {
        close();
    }
}

void Reader::run(const QVariant &action)
{
    const QVariant value = action.userType() == qMetaTypeId<QJSValue>() ? action.value<QJSValue>().toVariant() : action;
    const QJsonObject object = QJsonObject::fromVariantMap(value.toMap());
    // Closed first, so the list does not take the focus back.
    close();
    Q_EMIT runAction(object);
}

void Reader::said(const QString &text)
{
    Q_EMIT report(QStringLiteral("reader-said"), {{QStringLiteral("text"), text}});
}

void Reader::close()
{
    if (!m_view || !m_view->isVisible()) {
        return;
    }
    m_view->hide();
    m_flip = false;
    Q_EMIT report(QStringLiteral("overview-closed"), {{QStringLiteral("reader"), true}});
}
