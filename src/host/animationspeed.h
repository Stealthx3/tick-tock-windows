// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

class KConfigBase;

/// The global animation speed (settings fold, phase 3): Plasma's
/// kdeglobals [KDE] AnimationDurationFactor, with Tick-Tock's old
/// [Animation] AllEffects as the fallback until it has moved to Plasma.
namespace AnimationSpeed
{
/// The all-effects factor, a multiplier on durations (0 instant, 1 standard,
/// 2 twice as long). In this order:
///  1. kdeglobals [KDE] AnimationDurationFactor, when the key is set
///     (negative reads as 0);
///  2. else ticktockrc [Animation] AllEffects (off 0, faster 0.5, fast 2/3,
///     standard 1, slow and slower 2), unless [Animation] MovedToPlasma is
///     true;
///  3. else 1.
/// Read only: the component never writes either file (only tick-tock-themes
/// does, once, and sets MovedToPlasma).
double allEffects(const KConfigBase &ticktockrc, const KConfigBase &kdeglobals);

/// A per-effect step as the settings class stores it: 0 (or absent, or out of
/// range) follows `all`; 1 to 6 are off, faster, fast, standard, slow, slower.
double effect(int own, double all);
}
