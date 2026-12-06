# Crash recovery (phase 7.2)

`tick-tock-windows` restarts itself after a crash: `src/host/main.cpp` calls `KCrash::initialize()` and `KCrash::setFlags(KCrash::AutoRestart)`, as tick-tock-home does (DrKonqi still reports). `KF6::Crash` is optional at build time (`TICKTOCK_WINDOWS_HAS_KCRASH`). The new run waits up to 10 s for the crashed run to give up `org.ticktock.Windows` before it registers.

**What comes back, and from where.** Nothing needs saving by the host:
- Tiling and the shortcuts (Meta+Tab overview, Alt+Tab, edge tiling) live in KWin (the script and the effect), not in the host, and are unaffected.
- The overview's custom groups live in the KWin side; the host rings the script's doorbell at start and the script sends them again (`SetCustomGroups`).
- Lost: window actions queued but not yet taken (milliseconds), and the screen-reader list if it was open.

**Test:** `e2e.crash` sends SIGSEGV to the host in the nested session; it owns its name again (1.7 s on the Dell), the overview opens and a window action (minimise) acts.

**Restart guard.** KCrash restarts without end, so the host records each crash time (one epoch second per line, written from KCrash's emergency-save hook) in `$XDG_RUNTIME_DIR/tick-tock/tick-tock-windows.crashes`. A run that finds 3 crashes within 60 s logs one line ("starting without auto-restart") and starts without `AutoRestart`, so its own crash stays down; DrKonqi still reports. The file lives in the runtime directory, so it does not survive a logout. `e2e.crash` crashes the host three times (each restarts), then a fourth time and expects it to stay down.
