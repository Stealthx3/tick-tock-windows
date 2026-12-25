// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "animationspeed.h"

#include <KConfigGroup>

#include <QString>

#include <algorithm>
#include <array>

namespace
{
// off, faster, fast, standard, slow, slower: the order of the kcfg choices
// after "all" for the per-effect keys.
constexpr std::array<double, 6> Steps = {0, 0.5, 2.0 / 3, 1, 2, 2};
}

double AnimationSpeed::allEffects(const KConfigBase &ticktockrc, const KConfigBase &kdeglobals)
{
    const KConfigGroup plasma(&kdeglobals, QStringLiteral("KDE"));
    if (plasma.hasKey(QStringLiteral("AnimationDurationFactor"))) {
        return std::max(0.0, plasma.readEntry(QStringLiteral("AnimationDurationFactor"), 1.0));
    }
    const KConfigGroup old(&ticktockrc, QStringLiteral("Animation"));
    if (!old.readEntry(QStringLiteral("MovedToPlasma"), false)) {
        static const QString Names[] = {QStringLiteral("off"), QStringLiteral("faster"), QStringLiteral("fast"),
                                        QStringLiteral("standard"), QStringLiteral("slow"), QStringLiteral("slower")};
        const QString step = old.readEntry(QStringLiteral("AllEffects"), QString());
        for (std::size_t i = 0; i < Steps.size(); ++i) {
            if (step == Names[i]) {
                return Steps[i];
            }
        }
    }
    return 1;
}

double AnimationSpeed::effect(int own, double all)
{
    return own <= 0 || own > static_cast<int>(Steps.size()) ? all : Steps[own - 1];
}
