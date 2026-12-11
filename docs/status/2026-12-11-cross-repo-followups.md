# Cross-repo follow-ups (2026-12-11)

After the fix pass, integration sent every component three follow-ups. In windows:

1. **No implicit string casts.** The top-level `CMakeLists.txt` defines `QT_NO_CAST_FROM_ASCII`, `QT_NO_CAST_TO_ASCII` and `QT_NO_URL_CAST_FROM_STRING` for every target here, tests included (directory scope, so a superbuild that includes windows keeps its own settings). Nothing needed fixing: ECM 6.29's KDECompilerSettings already adds all three, and the code built clean with them. The explicit line keeps them where an older ECM, or a lower `KDE_COMPILERSETTINGS_LEVEL`, would not (Debian 13 caught timepiece#125 and pie-engine#100 that way).
2. **Settings lost by `kwriteconfig6 --notify`: not applicable.** Nothing in windows watches a config file (no `KConfigWatcher`). The host's `Speeds()` rereads `ticktockrc` (`WindowsSettings::load()`) on every call, and the overview asks for it each time it opens. Edge tiling is KWin's own setting, and the window pie's remembered zoom is the pie engine's. The e2e cases `speeds` and `zoom` write `ticktockrc` directly, never with `--notify`.
3. **Status files.** From now on each pull request adds its own entry here, `docs/status/<YYYY-MM-DD>-<short-branch>.md`. `docs/status.md` keeps its header, a pointer line and the older sections, which are not moved.

Checked on the Dell: a clean build with the defines, then the whole ctest (nested headless KWin, `flock -o`, a private runtime directory and dbus-run-session, `--no-tests=error`): 24 tests, 0 failed. 17 of the 19 e2e cases passed; `fallback` and `reader` skipped as expected on the Dell (context pies are installed in Qt's QML folder there, and no AT-SPI walk script was given).

Open points and interface needs: unchanged (see `docs/status.md`).
