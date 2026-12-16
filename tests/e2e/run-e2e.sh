#!/bin/sh
# SPDX-FileCopyrightText: Tick-Tock contributors
# SPDX-License-Identifier: GPL-2.0-or-later
#
# End-to-end tests of tick-tock-windows in a headless nested KWin
# (kwin_wayland --virtual, 1280x800), one case per run (driver.py, case_*).
# The KWin side (the overview effect, the KWin script, the Alt+Tab deck and
# their QML module) is used straight from the source tree; the session's
# kwinrc switches them on as the shell package would.
#
# Usage: run-e2e.sh <case> <tick-tock-windows> <fake-input> <test-window> <source dir> <QML path>
# The QML path holds Tick-Tock's modules for the window pie inside KWin; the
# case "fallback" leaves it out.
# TICKTOCK_TEST_KEEP=<dir> keeps the logs there. Skipped (exit 77) without a
# render node: KWin 6.8's virtual backend then cannot composite, and the
# overview is an effect.
set -u
CASE="$1"; HOST="$2"; FAKE="$3"; TESTWIN="$4"; SRC="$5"; QMLPATH="${6:-}"
[ "$CASE" = fallback ] && QMLPATH=""
# "fallback" needs the pie's modules missing, which an installed shell (the
# Dell lab) puts in Qt's own QML folder.
if [ "$CASE" = fallback ]; then
    qtqml=$(qtpaths6 --query QT_INSTALL_QML 2>/dev/null || qtpaths --query QT_INSTALL_QML 2>/dev/null)
    if [ -n "$qtqml" ] && [ -e "$qtqml/org/ticktock/contextpies" ]; then
        echo "skipped: Tick-Tock's context pies are installed in $qtqml"
        exit 77
    fi
fi
# The case "titlebar" drives tick-tock-context-pies' host, the title bar's
# window pie: TICKTOCK_TEST_CONTEXTPIES=<its tick-tock-context-pies program>.
if [ "$CASE" = titlebar ] && [ ! -x "${TICKTOCK_TEST_CONTEXTPIES:-}" ]; then
    echo "skipped: no tick-tock-context-pies (TICKTOCK_TEST_CONTEXTPIES)"
    exit 77
fi
# The case "reader" checks the screen-reader list over AT-SPI with the pie
# engine's survey tool (its tests/e2e/atspi-walk.py; lab-deps.sh clones it, or
# TICKTOCK_ATSPI_WALK). Needs at-spi2-core and python-gobject.
if [ "$CASE" = reader ]; then
    walk="${TICKTOCK_ATSPI_WALK:-$SRC/build-lab/deps/src/tick-tock-pie-engine/tests/e2e/atspi-walk.py}"
    if [ ! -f "$walk" ] || ! python3 -c 'import gi; gi.require_version("Atspi", "2.0")' 2>/dev/null; then
        echo "skipped: no atspi-walk.py (TICKTOCK_ATSPI_WALK) or no python-gobject"
        exit 77
    fi
    export TT_WALK="$walk" QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1
fi
if [ ! -e /dev/dri/renderD128 ]; then
    echo "skipped: no render node (/dev/dri/renderD128)"
    exit 77
fi

if [ -n "${TICKTOCK_TEST_KEEP:-}" ]; then
    home="$TICKTOCK_TEST_KEEP/$CASE"; rm -rf "$home"; mkdir -p "$home"
else
    home=$(mktemp -d)
fi
export TICKTOCK_WINDOWS_TEST_CRASH=1 # the host's CrashForTests, for the case crash
export TICKTOCK_WINDOWS_TEST_REPORTS=1 # every report kept, and the KWin side's probes
# A crash leaves drkonqi and its coredump launcher behind; end this build's.
cleanup_drkonqi() { pkill -f "drkonqi.*--apppath $(dirname "$HOST")" 2>/dev/null; pkill -f "drkonqi-coredump-launcher.*$(dirname "$HOST")" 2>/dev/null; true; }
if [ -z "${TICKTOCK_TEST_KEEP:-}" ]; then trap 'cleanup_drkonqi; rm -rf "$home"' EXIT; else trap cleanup_drkonqi EXIT; fi
mkdir -p "$home/config" "$home/runtime" "$home/data/kwin/effects" "$home/data/kwin/scripts" "$home/data/kwin/tabbox" \
    "$home/state" "$home/qml/org/ticktock/windows"
chmod 700 "$home/runtime"
ln -s "$SRC/src/kwin/overview" "$home/data/kwin/effects/ticktock-overview"
ln -s "$SRC/src/kwin/script" "$home/data/kwin/scripts/tick-tock-windows"
ln -s "$SRC/src/kwin/deck" "$home/data/kwin/tabbox/ticktock-deck"
ln -s "$SRC/src/kwin/qml" "$home/qml/org/ticktock/windows/kwin"
# The config stack of a real Tick-Tock session: Plasma's startplasma puts
# ~/.config/kdedefaults (the global theme's defaults) first in XDG_CONFIG_DIRS,
# ahead of the session's own folder (tick-tock-shell's session/xdg). The
# Breeze theme sets [TabBox] LayoutName there, so the session marks its
# switcher immutable ([$i]) and wins (found on the Dell lab, 2026-11-30).
# TICKTOCK_TEST_TABBOX_IMMUTABLE=0 drops the marker, to show the shadowing.
mkdir -p "$home/kdedefaults" "$home/session-xdg"
printf '[TabBox]\nLayoutName=org.kde.breeze.desktop\n\n[org.kde.kdecoration2]\nlibrary=org.kde.breeze\ntheme=Breeze\n' >"$home/kdedefaults/kwinrc"
marker='[$i]'
[ "${TICKTOCK_TEST_TABBOX_IMMUTABLE:-1}" = 0 ] && marker=''
# Meta+Tab is the overview's key (decision 29/30, 2026-12-01): KWin's own
# "Walk Through Windows" defaults to Meta+Tab too and registers first, so it
# keeps only Alt+Tab here, and Plasma's "Walk through activities" lets go of
# Meta+Tab. kglobalaccel reads only the user's kglobalshortcutsrc (no XDG
# cascade), so the session has to write these there (tick-tock-shell;
# docs/status.md, Interface needs).
printf '[kwin]\nWalk Through Windows=Alt+Tab,Meta+Tab\tAlt+Tab,Walk Through Windows\nWalk Through Windows (Reverse)=Alt+Shift+Tab,Meta+Shift+Tab\tAlt+Shift+Tab,Walk Through Windows (Reverse)\n\n[plasmashell]\nnext activity=none,Meta+Tab,Walk through activities\n' >"$home/config/kglobalshortcutsrc"
# What the shell package sets (tick-tock-shell's session/xdg/kwinrc).
cat >"$home/session-xdg/kwinrc" <<RC
[Plugins]
ticktock-overviewEnabled=true
tick-tock-windowsEnabled=true
overviewEnabled=false

[TabBox]
LayoutName${marker}=ticktock-deck

[ElectricBorders]
ElectricBorderTiling=true
ElectricBorderMaximize=true
ElectricBorderCornerRatio=0.25
RC

# Qt Quick's software renderer inside KWin by default: in the lab, KWin's own
# windows (the Alt+Tab deck) get no GPU buffers and KWin aborts without it.
# TICKTOCK_TEST_QUICK_BACKEND= (empty) runs KWin with Qt's default instead.
QUICK_BACKEND="${TICKTOCK_TEST_QUICK_BACKEND-software}"
# The case "screens" runs on two virtual outputs side by side; "scales" and
# "crossing" on two 1920x1080 outputs that they set to scale 1 and 1.25
# (kscreen-doctor).
OUTPUTS=""; SIZE="--width 1280 --height 800"
[ "$CASE" = screens ] && OUTPUTS="--output-count 2"
TWO=""; case "$CASE" in scales|crossing) TWO=1; OUTPUTS="--output-count 2"; SIZE="--width 1920 --height 1080" ;; esac
if [ -n "$TWO" ] && ! command -v kscreen-doctor >/dev/null 2>&1; then
    echo "skipped: no kscreen-doctor (sets the outputs' scales)"
    exit 77
fi
if [ -n "$QUICK_BACKEND" ]; then export QT_QUICK_BACKEND="$QUICK_BACKEND"; fi
# Mesa's software GL by default; TICKTOCK_TEST_SOFTWARE_GL=0 renders on the
# machine's GPU (the Dell lab), as a real session does.
[ "${TICKTOCK_TEST_SOFTWARE_GL:-1}" = 0 ] || export LIBGL_ALWAYS_SOFTWARE=1
# TICKTOCK_TEST_SHOTS=<dir>: screenshots for people (driver.py, shot()).
[ -n "${TICKTOCK_TEST_SHOTS:-}" ] && export KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1
TT_HOME="$home" TT_CASE="$CASE" TT_HOST="$HOST" TT_CONTEXTPIES="${TICKTOCK_TEST_CONTEXTPIES:-}" TT_FAKE="$FAKE" TT_TESTWIN="$TESTWIN" PYTHONUNBUFFERED=1 \
QML_IMPORT_PATH="$home/qml${QMLPATH:+:$QMLPATH}" QT_QPA_PLATFORM=wayland  \
XDG_CONFIG_HOME="$home/config" XDG_CONFIG_DIRS="$home/kdedefaults:$home/session-xdg:/etc/xdg" XDG_DATA_HOME="$home/data" XDG_STATE_HOME="$home/state" XDG_RUNTIME_DIR="$home/runtime" \
KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 QT_FORCE_STDERR_LOGGING=1 \
QT_LOGGING_RULES="qml.debug=true;js.debug=true;kwin_scripting.debug=true;kwin_tabbox.debug=true;org.ticktock.input.debug=true" \
    timeout 170 dbus-run-session -- kwin_wayland --virtual $SIZE $OUTPUTS --no-lockscreen \
    --exit-with-session "$SRC/tests/e2e/driver.py" >"$home/kwin.log" 2>&1

echo "--- result ($CASE)"; cat "$home/result" 2>/dev/null
if [ -s "$home/result" ] && ! grep -q '^check .* FAIL' "$home/result" && grep -q '^done' "$home/result"; then
    echo "ok: $CASE"
    exit 0
fi
echo "--- app"; tail -n 30 "$home/app.log" 2>/dev/null
echo "--- kwin"; grep -v '^dbus-daemon' "$home/kwin.log" | grep -i -E "qml|ticktock|tick-tock|error|warn" | tail -n 40
exit 1
