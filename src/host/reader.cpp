// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "reader.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QGuiApplication>
#include <QJSValue>
#include <QQuickItem>
#include <QQuickView>
#include <QScreen>
#include <QTimer>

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
    const bool flip = payload.value(QLatin1String("mode")).toString() == QLatin1String("flip");
    // An action of the list's own (a new group mode or name) closes it and
    // opens it again within milliseconds, before Qt has seen the closed window
    // lose the keyboard. Shown then, Qt takes the loss for the new showing's
    // and drops every key, though the compositor sends them. So the list waits
    // for the loss (activeChanged below); asked a second time, it does not.
    if (!open && !flip && m_view && m_view->isActive() && m_waiting.isEmpty()) {
        m_waiting = payload;
        return;
    }
    m_waiting = {};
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
        connect(m_view.get(), &QWindow::activeChanged, this, [this] {
            const bool has = m_view && m_view->isActive();
            Q_EMIT report(QStringLiteral("reader-keys"), {{QStringLiteral("has"), has}});
            if (!has && !m_waiting.isEmpty()) {
                const QJsonObject next = m_waiting;
                show(next);
            }
        }, Qt::QueuedConnection);
        // Closed by the window manager.
        connect(m_view.get(), &QQuickView::closing, this, &Reader::close, Qt::QueuedConnection);
    }
    m_flip = flip;
    takeKeys(m_view.get(), !m_flip);
    if (!open) {
        bindToScreen(payload.value(QLatin1String("screen")).toString());
        m_view->show();
        reportSurface();
        Q_EMIT report(QStringLiteral("overview-opened"),
                      {{QStringLiteral("source"), payload.value(QLatin1String("source"))}, {QStringLiteral("reader"), true}});
    }
    QMetaObject::invokeMethod(m_view->rootObject(), "load", Q_ARG(QVariant, payload.toVariantMap()), Q_ARG(QVariant, !open));
}

// The list's layer-shell surface goes on the output the KWin side named (its
// active output), chosen before the surface is made: a surface the
// compositor places itself learns its output only after it is drawn, and on
// a fractional output (1.25) it would first get the rounded-up buffer scale
// (2) and be drawn at 2x and scaled down. Qt then follows the output's
// wp_fractional_scale_v1 preferred scale with a viewport.
void Reader::bindToScreen(const QString &name)
{
    QScreen *target = nullptr;
    const auto screens = QGuiApplication::screens();
    for (QScreen *s : screens) {
        if (s->name() == name) {
            target = s;
            break;
        }
    }
    auto *layer = LayerShellQt::Window::get(m_view.get());
    if (target) {
        m_view->setScreen(target);
        layer->setScreenConfiguration(LayerShellQt::Window::ScreenFromQWindow);
    } else {
        layer->setScreenConfiguration(LayerShellQt::Window::ScreenFromCompositor);
    }
}

// The output the list is bound to and the scale it is drawn at, in the log
// and the reports, now and once the compositor's preferred scale arrived.
void Reader::reportSurface()
{
    const auto send = [this](const char *when) {
        if (!m_view || !m_view->isVisible()) {
            return;
        }
        const QString screen = m_view->screen() ? m_view->screen()->name() : QString();
        const qreal dpr = m_view->devicePixelRatio();
        qInfo("tick-tock-windows: the screen-reader list is on %s at devicePixelRatio %g (%s)", qPrintable(screen), dpr, when);
        Q_EMIT report(QStringLiteral("reader-surface"),
                      {{QStringLiteral("screen"), screen}, {QStringLiteral("dpr"), dpr}, {QStringLiteral("when"), QLatin1String(when)}});
    };
    send("shown");
    QTimer::singleShot(500, this, [send] {
        send("settled");
    });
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
    m_waiting = {};
    if (!m_view || !m_view->isVisible()) {
        return;
    }
    m_view->hide();
    m_flip = false;
    Q_EMIT report(QStringLiteral("overview-closed"), {{QStringLiteral("reader"), true}});
}
