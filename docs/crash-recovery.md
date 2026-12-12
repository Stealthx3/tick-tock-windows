# Crash recovery (phase 7.2)

`tick-tock-windows` restarts itself after a crash: `src/host/main.cpp` calls `KCrash::initialize()` and `KCrash::setFlags(KCrash::AutoRestart)`, as tick-tock-home does (DrKonqi still reports). `KF6::Crash` is optional at build time (`TICKTOCK_WINDOWS_HAS_KCRASH`). The new run waits up to 10 s for the crashed run to give up `org.ticktock.Windows` before it registers.

**What comes back, and from where.** Nothing needs saving by the host:
- Tiling and the shortcuts (Meta+Tab overview, Alt+Tab, edge tiling) live in KWin (the script and the effect), not in the host, and are unaffected.
- The overview's custom groups live in the KWin side; the host rings the script's doorbell at start and the script sends them again (`SetCustomGroups`).
- Lost: window actions queued but not yet taken (milliseconds), and the screen-reader list if it was open.

**Test:** `e2e.crash` makes the host fault (`CrashForTests`) in the nested session. It owns its name again within 5 s (0.6 s on the Dell, 2026-12-12), the overview opens, a tile set made before the crash is still one, Meta+Tab still opens the overview, and a window action (minimise) acts.

**No core dump.** The crashes are on purpose, so the crashed host runs with `windows-no-core` preloaded (`tests/e2e/no-core.c`, tick-tock-table#114's: RLIMIT_CORE 0 and undumpable) and `KDE_DEBUG=1`, and its restarts inherit both. No systemd-coredump entry is written, so no DrKonqi "crashed" notice reaches the real session. The case checks that the crashed pid loaded the preload and, where systemd-coredump is the core_pattern, that coredumpctl has no entry for it (Dell, 2026-12-12: none, and no DrKonqi left).

**Restart guard.** KCrash restarts without end, so the host records each crash time (one epoch second per line, written from KCrash's emergency-save hook) in `$XDG_RUNTIME_DIR/tick-tock/tick-tock-windows.crashes`. A run that finds 3 crashes within 60 s logs one line ("starting without auto-restart") and starts without `AutoRestart`, so its own crash stays down; DrKonqi still reports. The file lives in the runtime directory, so it does not survive a logout. `e2e.crash` crashes the host three times (each restarts), then a fourth time and expects it to stay down.
