// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "windowpiemodel.h"

#if TICKTOCK_HAVE_CONTEXTPIES
#include <windowpie.h> // tick-tock-context-pies' core (TickTock/ContextPies)
#endif

bool WindowPie::available() const
{
#if TICKTOCK_HAVE_CONTEXTPIES
    return true;
#else
    return false;
#endif
}

QString WindowPie::document(const QVariantMap &state) const
{
#if TICKTOCK_HAVE_CONTEXTPIES
    using namespace ticktock::contextpies;
    WindowState w;
    auto str = [&](const char *key, std::string &out) {
        const auto it = state.constFind(QLatin1String(key));
        if (it != state.constEnd()) {
            out = it->toString().toStdString();
        }
    };
    auto flag = [&](const char *key, bool &out) {
        const auto it = state.constFind(QLatin1String(key));
        if (it != state.constEnd()) {
            out = it->toBool();
        }
    };
    str("window", w.window);
    str("title", w.title);
    str("app", w.app);
    str("appId", w.appId);
    flag("maximized", w.maximized);
    flag("canMaximize", w.canMaximize);
    flag("keepOnTop", w.keepOnTop);
    flag("canKeepOnTop", w.canKeepOnTop);
    flag("canTile", w.canTile);
    flag("canClose", w.canClose);
    flag("canMinimize", w.canMinimize);
    flag("canOpenNewWindow", w.canOpenNewWindow);
    flag("fullscreen", w.fullscreen);
    flag("canFullscreen", w.canFullscreen);
    flag("noBorder", w.noBorder);
    flag("canNoBorder", w.canNoBorder);
    flag("keepBelow", w.keepBelow);
    flag("onAllDesktops", w.onAllDesktops);
    flag("canChangeDesktop", w.canChangeDesktop);
    flag("canCreateDesktop", w.canCreateDesktop);
    flag("grouped", w.grouped);
    flag("canGroup", w.canGroup);
    str("currentDesktop", w.currentDesktop);
    for (const QVariant &d : state.value(QStringLiteral("desktops")).toList()) {
        const QVariantMap m = d.toMap();
        w.desktops.push_back({m.value(QStringLiteral("id")).toString().toStdString(), m.value(QStringLiteral("name")).toString().toStdString()});
    }
    for (const QVariant &s : state.value(QStringLiteral("otherScreens")).toList()) {
        w.otherScreens.push_back(s.toString().toStdString());
    }
    return QString::fromStdString(windowPieDocument(w));
#else
    Q_UNUSED(state)
    return QString();
#endif
}
