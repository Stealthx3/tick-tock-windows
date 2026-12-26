# e2e speeds steps through Plasma's key (2026-12-26, branch `test/e2e-speeds-plasma-key`)

`e2e.speeds` failed four of its steps on the mains of 2026-12-26: the overview stayed at 4 for off, standard, fast and faster. Cause: the case writes `[Animation] AllEffects=slow`, then opens the overview. The overview loads tick-tock-themes, whose ThemeSettings copies AllEffects once into Plasma's kdeglobals `[KDE] AnimationDurationFactor` (2) since tick-tock-themes#200. Plasma's key wins from then on, so later AllEffects steps had no effect. The host reads it correctly (#73).

- **Change (test only):** the step loop sets the global speed in kdeglobals `[KDE] AnimationDurationFactor` (no key for standard, as Plasma stores 1x) and the per-effect one in `[Windows] CardFlipSpeed`, with the same expected factors. The old-key check before it (an old stored `slow`) and the Plasma-key checks after it are unchanged.
- **Runs:** the whole-shell build (tick-tock-shell main, every component at its main of 2026-12-26, this branch as windows) in the shell CI's Ubuntu 26.04 image (podman). Before the change: step-off, step-standard, step-fast and step-faster failed (overview 4). After: `e2e.speeds` passes.

Open points: none. Interface needs: none.
