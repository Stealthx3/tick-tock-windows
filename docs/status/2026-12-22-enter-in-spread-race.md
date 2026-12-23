<!-- SPDX-FileCopyrightText: Tick-Tock contributors -->
<!-- SPDX-License-Identifier: GPL-2.0-or-later -->

# 2026-12-22: picks wait for the overview's close (branch fix/enter-in-spread-race)

`tick-tock-windows.e2e.keys` failed at `enter-in-a-spread-switches` once, on the Plasma 6.7 leg (Ubuntu 26.10) of tick-tock-shell#142's CI on 2026-12-22. Its detail was `["{ae2a11cd-…}", "window:{ae2a11cd-…}"]`.

## Cause

A timing race in the test. The product is right.

- The detail names one window twice by design: the aimed uuid, then the aim's `window:` key. A passing run prints the same pair. The detail said nothing about which part of the check failed.
- The check pressed Enter, slept a fixed 500 ms, then read the window list and `OverviewOpen` once. The sleep dates from 2026-11-30. Since #68 (2026-12-16) the overview reports `overview-closed` only after its windows have flown back: `flightMs` × speed, 480 ms at the default speed. That left a few tens of milliseconds of margin.
- Measured in a headless KWin (the Ubuntu Plasma 6.6 image, 3 or 4 CPUs, several sessions at once): the close lands 491 to 545 ms after Enter is sent. The old check read `OverviewOpen` 538 to 648 ms after Enter. The two ranges overlap.
- The 6.7 leg is the slowest of the three whole-shell legs. Its keys case takes 32.7 to 35.4 s, against 32.4 to 34.2 s on 26.04 and 32.2 to 33.0 s on Arch. Of the nine CI runs since the round 41 pins, it failed in one, at the same pins as runs that passed. The 26.04 and Arch legs of the same run passed.
- The round 40 to 41 changes do not touch this path. #71 changes only the test probe `probe.custom-tile`, and the Timepiece's #193 only its player matching. KWin 6.7's changes to QuickSceneEffect (AnimationClock 99779d6d6a, rendering in prePaintScreen 3b48d6ca11, views as SurfaceItems b5e548f452) are also in Arch's KWin 6.8.4, which never failed.

## Done

- `closed_after(m, what)` in `driver.py` waits for the `overview-closed` report that follows a pick, and writes how long the close took to the result (`info … closed N ms after the pick returned`).
- `enter-in-a-spread-switches` and `enter-picks-the-match` (keys) wait for it instead of sleeping 500 ms. So do the three click picks that slept 600 or 700 ms before reading `OverviewOpen`: `picking-closes-the-overview` (pie), `a-window-title-picks-the-window` (rename) and `picked-layer-on-top` (layers).
- `enter-in-a-spread-switches` also requires the aimed window to be the only active one. Its detail is now `{"aimed", "active", "open"}`, so a future failure shows which part failed.
- No timeout was raised. The wait ends when the close is reported. Its bound is `report_after`'s usual 5 s, for a close that never comes.

## Tests

- Local podman, `localhost/ticktock-dev:ubuntu-plasma` (Plasma 6.6, headless `kwin_wayland --virtual`; deps from `lab-deps.sh`): `e2e.keys`, `e2e.pie`, `e2e.rename` and `e2e.layers` pass with the change.
- `e2e.keys` with the change, run beside the old driver: 2 of each at a time on 4 CPUs for 3 rounds, then 3 of each beside two busy loops on 3 CPUs for 2 rounds. All runs passed, the old driver included. These runs gave the timings above.
- The old check with its sleep cut to 400 ms, which stands for a close about 100 ms later: it fails with the CI's exact line (`check enter-in-a-spread-switches FAIL ["{…}", "window:{…}"]`). At the moment it reads, the aimed window is already active and `OverviewOpen` is still true. The new check passes in the same session.
- There is no 26.10 image. The KWin 6.7 differences were checked by reading.
