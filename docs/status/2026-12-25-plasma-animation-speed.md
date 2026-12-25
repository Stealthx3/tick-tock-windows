<!-- SPDX-FileCopyrightText: Tick-Tock contributors -->
<!-- SPDX-License-Identifier: GPL-2.0-or-later -->

# 2026-12-25: the overview and the deck read Plasma's animation speed (branch feat/plasma-animation-speed)

Phase 3 of the settings fold (section 1 of its spec): the window overview and the Alt+Tab deck follow Plasma's global animation speed. Plumbing only, no visible change.

## Done

- The all-effects factor is a small function, `AnimationSpeed::allEffects` (`src/host/animationspeed.h`, `.cpp`), in this order:
  1. `kdeglobals` `[KDE] AnimationDurationFactor`, when the key is set (negative reads as 0; 0 is instant);
  2. else `ticktockrc` `[Animation] AllEffects` (off 0, faster 0.5, fast 2/3, standard 1, slow 2, slower 2), unless `[Animation] MovedToPlasma` is true;
  3. else 1.
- `AnimationSpeed::effect` keeps the per-effect rule: `[Windows] OverviewSpeed` and `CardFlipSpeed` win when set to a step, otherwise they follow the all-effects factor.
- `WindowsService::Speeds()` uses both. It reads `kdeglobals` through `KSharedConfig::openConfig("kdeglobals")` (the full cascade) and re-parses it, like `ticktockrc`, on every call. The overview and the deck call `Speeds` each time they open, so a change of Plasma's slider is picked up at the next opening. There is no watcher: nothing here holds a speed between openings.
- The component never writes `kdeglobals` or `MovedToPlasma`; tick-tock-themes does, once.
- `docs/dbus-api.md` and the header of `windowssettings.kcfg` say where the speed comes from. No key was removed.

## Is anything scaled twice?

No. Everything this repo animates in KWin is a plain Qt Quick animation (`NumberAnimation`, `PauseAnimation`, `Behavior`) whose duration is multiplied by the `Speeds` factor in QML. KWin's own scaling by `AnimationDurationFactor` applies to `effect.animate`/`animationTime` and the like, and nothing here uses them (searched `src/kwin`). The factor is therefore applied once, by us. The KWin script (`src/kwin`) does not read a speed. Tiling and desktop switching are KWin's own and already follow Plasma; `TilingSpeed` and `DesktopSwitchSpeed` stay declared and unread.

## Tests

- `tests/host/tst_windowsservice.cpp`: `plasmaKeyWins`, `allEffectsHonouredUntilMoved`, `allEffectsIgnoredAfterMove`, `perEffectStepWins`, and `speedsFollowPlasmaLive` (`Speeds()` end to end, live change of `kdeglobals`, per-effect key winning, `MovedToPlasma` arriving). `XDG_CONFIG_HOME` is a private temporary folder.
- `tests/e2e/driver.py` `case_speeds`: two new checks (`plasma-key-wins`, `old-key-ignored-once-moved`). They need a nested KWin with a render node and were not run in the local podman image (they skip there); CI or the Dell runs them.

## Next

- tick-tock-themes' one-time copy (writes the factor to `kdeglobals`, then `MovedToPlasma=true`) must land; until then the old key keeps working.
- The settings page's "Animation speed" for these two effects moves to Plasma's page in a later phase.

## Open points

- The e2e checks above ran nowhere yet.

## Interface needs

None new. Relies on tick-tock-themes' `MovedToPlasma` marker as the spec describes it.
