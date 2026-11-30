// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// WindowPie (QML singleton of org.ticktock.windows): turns what is known about
// a window into tick-tock-context-pies' window pie document (docs/window-pie.md
// there), for the pie inside the overview and the Alt+Tab deck. Qt and the C++
// standard library only, so KWin's QML engine may load it (maintainer
// decision 2026-11-30, docs/status.md). Pure computation: no I/O, no D-Bus.

#pragma once

#include <QObject>
#include <QString>
#include <QVariantMap>
#include <qqmlregistration.h>

class WindowPie : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    /// False when this build has no tick-tock-context-pies core; document()
    /// then returns an empty string.
    Q_PROPERTY(bool available READ available CONSTANT)

public:
    using QObject::QObject;
    bool available() const;

    /// The menu document for one window. Keys follow context pies' WindowState:
    /// window, title, app, appId, maximized, canMaximize, keepOnTop,
    /// canKeepOnTop, canTile, canClose, canMinimize, canOpenNewWindow, fullscreen,
    /// canFullscreen, noBorder, canNoBorder, keepBelow,
    /// onAllDesktops, canChangeDesktop, desktops ([{id, name}]),
    /// currentDesktop, canCreateDesktop, otherScreens ([names]), grouped,
    /// canGroup. Missing keys keep WindowState's defaults.
    Q_INVOKABLE QString document(const QVariantMap &state) const;
};
