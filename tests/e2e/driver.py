#!/usr/bin/env python3
# SPDX-FileCopyrightText: Tick-Tock contributors
# SPDX-License-Identifier: GPL-2.0-or-later
#
# The nested session of run-e2e.sh (Python standard library only). Reads its
# settings from the environment KWin passes down (TT_*), drives the session
# through org.ticktock.Windows and KWin's fake-input protocol, and writes
# "check <name> ok|FAIL ..." and "info ..." lines to $TT_HOME/result, then "done".
import json
import math
import os
import subprocess
import sys
import time

H = os.environ["TT_HOME"]
RESULT = os.path.join(H, "result")
APP_LOG = open(os.path.join(H, "app.log"), "a")
WIN_LOG = os.path.join(H, "windows.log")
FAKE = os.environ["TT_FAKE"]
TESTWIN = os.environ["TT_TESTWIN"]
HOST = os.environ["TT_HOST"]

KEY = {"meta": 125, "esc": 1, "tab": 15, "q": 16, "enter": 28, "alt": 56, "space": 57, "shift": 42}


def out(line):
    with open(RESULT, "a") as f:
        f.write(line + "\n")


def info(*a):
    out("info " + " ".join(str(x) for x in a))


def check(name, ok, detail=""):
    out("check %s %s %s" % (name, "ok" if ok else "FAIL", detail))
    return ok


def dbus(method, *args, dest="org.ticktock.Windows", path="/Windows", iface="org.ticktock.Windows"):
    cmd = ["dbus-send", "--session", "--print-reply=literal", "--dest=" + dest, path, iface + "." + method] + list(args)
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
    return r.stdout.strip()


def wait(pred, secs=5.0, step=0.1):
    end = time.time() + secs
    while time.time() < end:
        v = pred()
        if v:
            return v
        time.sleep(step)
    return pred()


def reports():
    raw = dbus("ReportsJson")
    try:
        return json.loads(raw)
    except ValueError:
        return []


def report_after(event, start, pred=lambda d: True, secs=5.0):
    """The first report `event` after index `start` whose data passes pred."""
    def find():
        rs = reports()
        for r in rs[start:]:
            if r["event"] == event and pred(r["data"]):
                return r["data"]
        return None
    return wait(find, secs)


def mark():
    return len(reports())


def run_action(action):
    dbus("RunAction", "string:" + json.dumps(action))


def grouped(window):
    """org.ticktock.Windows.Grouped, as the title bar pie asks it."""
    return dbus("Grouped", "string:" + window).endswith("true")


def probe(tag):
    m = mark()
    run_action({"type": "probe.windows", "tag": tag})
    d = report_after("windows", m, lambda d: d.get("tag") == tag)
    return d or {"windows": [], "desktops": []}


def by_id(tag="w"):
    return {w["id"]: w for w in probe(tag)["windows"]}


def windows_by_title(tag="w"):
    return {w["title"]: w for w in probe(tag)["windows"]}


_fake = None


def fake(*args):
    """One batch of input from the session's single fake device (fakeinput.c's
    stdin mode): KWin 6.6 drops a later device's pointer inside the effect."""
    global _fake
    if _fake is None or _fake.poll() is not None:
        _fake = subprocess.Popen([FAKE, "-"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=APP_LOG, text=True)
    _fake.stdin.write(" ".join(str(a) for a in args) + "\n")
    _fake.stdin.flush()
    _fake.stdout.readline()


def start_host():
    cmd = [HOST]
    if os.environ.get("TICKTOCK_TEST_GDB") == "1":  # a backtrace in app.log if the host crashes
        cmd = ["gdb", "-batch", "-ex", "run", "-ex", "bt", "--args", HOST]
    env = dict(os.environ)
    if os.environ.get("TT_CASE") == "crash" and os.environ.get("TT_NO_CORE"):
        # The crashes are on purpose: no core dump, so no systemd-coredump
        # entry and no DrKonqi in the real session (tick-tock-table#114). Its
        # restarts inherit this environment.
        env.update(LD_PRELOAD=os.environ["TT_NO_CORE"], TICKTOCK_NO_CORE_LOG="1", KDE_DEBUG="1")
    subprocess.Popen(cmd, stdout=APP_LOG, stderr=APP_LOG, env=env)
    wait(lambda: "true" in dbus("NameHasOwner", "string:org.ticktock.Windows", dest="org.freedesktop.DBus",
                                path="/", iface="org.freedesktop.DBus"), 15)


def start_window(title, app):
    subprocess.Popen([TESTWIN, title, app, WIN_LOG], stdout=APP_LOG, stderr=APP_LOG)
    return wait(lambda: windows_by_title().get(title), 8)


def shot(name):
    """For people: a screenshot of the nested screen, with TICKTOCK_TEST_SHOTS
    set to a folder (spectacle, through KWin's ScreenShot2)."""
    folder = os.environ.get("TICKTOCK_TEST_SHOTS")
    if folder:
        os.makedirs(folder, exist_ok=True)
        path = os.path.join(folder, name + ".png")
        subprocess.run(["spectacle", "-b", "-n", "-f", "-o", path], stdout=APP_LOG, stderr=APP_LOG, timeout=20)
        info("shot", path, os.path.exists(path))


def kwin_shortcut(name):
    dbus("invokeShortcut", "string:" + name, dest="org.kde.kglobalaccel", path="/component/kwin",
         iface="org.kde.kglobalaccel.Component")


META_TAB = str(0x10000000 | 0x01000001)  # Qt::META | Qt::Key_Tab, as kglobalaccel sends it


def overview_key_is_meta_tab():
    """kglobalaccel's own answer for the overview's shortcut: Meta+Tab, and the
    same line in the user's kglobalshortcutsrc once it has saved it."""
    keys = dbus("shortcutKeys", "array:string:kwin,Tick-Tock Window Overview",
                dest="org.kde.kglobalaccel", path="/kglobalaccel", iface="org.kde.KGlobalAccel")
    info("overview-shortcut-keys", " ".join(keys.split())[:200], "want", META_TAB)
    # The stored line decides: kglobalaccel loads it at every start.
    return bool(wait(lambda: overview_key_stored().startswith("Meta+Tab,"), 5))


def overview_key_stored():
    try:
        with open(os.path.join(os.environ["XDG_CONFIG_HOME"], "kglobalshortcutsrc")) as f:
            group = ""
            for line in f:
                line = line.strip()
                if line.startswith("["):
                    group = line
                elif group == "[kwin]" and line.startswith("Tick-Tock Window Overview="):
                    return line.split("=", 1)[1]
    except OSError:
        pass
    return ""


ALPHA = "org.ticktock.test.alpha"
BETA = "org.ticktock.test.beta"


def case_check():
    """Check first: the scene effect and KWin's tiles."""
    start_host()
    a1 = start_window("Alpha one", ALPHA)
    a2 = start_window("Alpha two", ALPHA)
    b1 = start_window("Beta one", BETA)
    check("three-windows", bool(a1 and a2 and b1), "")
    if not (a1 and a2 and b1):
        return
    ids = {t: w["id"] for t, w in windows_by_title().items()}

    # The effect opens on ShowOverview (The Timepiece's and the home pie's way in).
    m = mark()
    dbus("ShowOverview", "string:timepiece")
    d = report_after("overview-opened", m)
    check("effect-opens", d is not None and d.get("source") == "timepiece", json.dumps(d))
    if d:
        info("groups", json.dumps(d.get("groups")))
        kinds = sorted(len(g["windows"]) for g in d.get("groups", []))
        check("grouped-by-app", kinds == [1, 2], json.dumps(kinds))
    check("view-loads", report_after("overview-view", m, lambda d: d.get("groups") == 2) is not None)
    m = mark()
    fake("key", KEY["esc"])
    check("esc-closes", report_after("overview-closed", m) is not None)

    # Tiles: tile Alpha one left and Beta one right; do they form one set?
    run_action({"type": "window.tile", "window": ids["Alpha one"], "side": "left"})
    time.sleep(0.5)
    run_action({"type": "window.tile", "window": ids["Beta one"], "side": "right"})
    time.sleep(0.5)
    ws = windows_by_title("tiled")
    info("tiled", json.dumps({t: [w["tiled"], w["geometry"], w["tileSet"]] for t, w in ws.items()}))
    check("tile-set", sorted(ws["Alpha one"]["tileSet"]) == sorted([ids["Alpha one"], ids["Beta one"]]),
          json.dumps(ws["Alpha one"]["tileSet"]))

    # Does KWin bring a tile set back as one unit? Minimize both, activate one.
    run_action({"type": "window.minimize", "window": ids["Alpha one"]})
    run_action({"type": "window.minimize", "window": ids["Beta one"]})
    time.sleep(0.4)
    run_action({"type": "window.activate", "window": ids["Alpha one"]})
    time.sleep(0.5)
    ws = windows_by_title("after-activate")
    info("kwin-alone", json.dumps({t: w["minimized"] for t, w in ws.items()}))
    check("kwin-does-not-restore-the-set", ws["Beta one"]["minimized"], "Beta one stays minimized")
    run_action({"type": "window.minimize", "window": ids["Alpha one"]})
    time.sleep(0.4)
    run_action({"type": "window.restore-tile-set", "window": ids["Alpha one"]})
    time.sleep(0.5)
    ws = windows_by_title("after-restore")
    check("restore-tile-set", not ws["Alpha one"]["minimized"] and not ws["Beta one"]["minimized"]
          and ws["Alpha one"]["active"], json.dumps({t: [w["minimized"], w["active"]] for t, w in ws.items()}))

    # W-16: a window tiled on another desktop of the same screen is not part
    # of the set, and restoring the set leaves it there.
    run_action({"type": "window.to-new-desktop", "window": ids["Alpha two"]})
    time.sleep(0.5)
    run_action({"type": "window.tile", "window": ids["Alpha two"], "side": "left"})
    time.sleep(0.5)
    run_action({"type": "window.minimize", "window": ids["Alpha two"]})
    run_action({"type": "window.minimize", "window": ids["Alpha one"]})
    time.sleep(0.4)
    # One of the pair minimized: they cannot be seen together, so it is out of
    # the set until it is back (2026-12-15); both minimized are a set again.
    ws = windows_by_title("one-minimized")
    check("a-minimized-window-leaves-its-set", ws["Beta one"]["tileSet"] == [ids["Beta one"]], json.dumps(ws["Beta one"]["tileSet"]))
    run_action({"type": "window.minimize", "window": ids["Beta one"]})
    time.sleep(0.4)
    ws = windows_by_title("other-desktop")
    check("tile-set-stays-on-its-desktop", sorted(ws["Alpha one"]["tileSet"]) == sorted([ids["Alpha one"], ids["Beta one"]]),
          json.dumps({t: [w["tiled"], w["desktops"], w["tileSet"]] for t, w in ws.items()}))
    run_action({"type": "window.restore-tile-set", "window": ids["Alpha one"]})
    time.sleep(0.5)
    ws = windows_by_title("after-restore-2")
    check("restore-leaves-other-desktops", ws["Alpha two"]["minimized"] and not ws["Alpha one"]["minimized"],
          json.dumps({t: [w["minimized"], w["desktops"]] for t, w in ws.items()}))
    # Back on the first desktop, with Beta one before Alpha one, for Alt+Tab.
    for t in ("Beta one", "Alpha one"):
        run_action({"type": "window.activate", "window": ids[t]})
        time.sleep(0.4)

    # Alt+Tab: the TabBox package loads and opens the overview, and Space
    # reaches it (the window pie opens in the overview, or without Tick-Tock's
    # QML modules the request is reported). One fake-input run per chord: KWin lets go of a fake device's
    # held keys when its client disconnects.
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 600,
         "key", KEY["space"], "sleep", 300, "keyup", KEY["alt"], "sleep", 400)
    check("deck-opens", report_after("deck-opened", m) is not None)
    check("alttab-opens-the-overview", report_after("overview-opened", m, lambda d: d.get("source") == "alttab") is not None)
    d = report_after("window-pie-opened", m, secs=1) or report_after("window-pie-requested", m, lambda d: d.get("from") == "overview", secs=1)
    check("deck-gets-keys", d is not None, json.dumps(d)[:200])
    # After Alt is let go the pie stays; a right-click closes it at the top
    # level (rule 1.12), and the overview with it. Right-click on the hub:
    # a pointer moved across the pie would aim (and pull) a slice on the way.
    hub = (d or {}).get("center") or [40, 40]
    fake("move", hub[0], hub[1], "sleep", 100, "click", "right", "sleep", 400)
    check("deck-closes", report_after("deck-closed", m) is not None)
    check("overview-closes-with-the-pie", report_after("overview-closed", m) is not None)

    # W-08: a force close's process id is taken from KWin only, not from any
    # caller on the bus (this driver is one).
    sleeper = subprocess.Popen(["sleep", "30"])
    run_action({"type": "window.force-close", "window": "{00000000-0000-0000-0000-000000000000}", "pid": sleeper.pid})
    time.sleep(1.0)
    check("force-close-pid-only-from-kwin", sleeper.poll() is None, "")
    sleeper.kill()

KEY_MENU = 127  # evdev KEY_COMPOSE: Qt's Key_Menu
SLICES = ["maximize", "keep-on-top", "tile-right", "move-to", "close", "minimize", "tile-left", "new-window"]


def setup(desktop_entries=False):
    """The host and three windows: two of one app, one of another."""
    if desktop_entries:
        apps = os.path.join(os.environ["XDG_DATA_HOME"], "applications")
        os.makedirs(apps, exist_ok=True)
        for app, name in ((ALPHA, "Alpha"), (BETA, "Beta")):
            with open(os.path.join(apps, app + ".desktop"), "w") as f:
                f.write("[Desktop Entry]\nType=Application\nName=%s\nExec=%s \"%s new\" %s %s\n" % (name, TESTWIN, name, app, WIN_LOG))
        subprocess.run(["kbuildsycoca6", "--noincremental"], stdout=APP_LOG, stderr=APP_LOG)
    start_host()
    for title, app in (("Alpha one", ALPHA), ("Alpha two", ALPHA), ("Beta one", BETA)):
        start_window(title, app)
    ws = windows_by_title("setup")
    ok = check("three-windows", all(t in ws for t in ("Alpha one", "Alpha two", "Beta one")), "")
    return {t: w["id"] for t, w in ws.items()} if ok else None


def group_sets(groups):
    return sorted(sorted(g["windows"]) for g in groups)


def open_overview(source):
    m = mark()
    dbus("ShowOverview", "string:" + source)
    opened = report_after("overview-opened", m)
    view = report_after("overview-view", m, lambda d: len(d.get("cells", [])) > 0)
    if os.environ.get("TICKTOCK_TEST_SHOTS"):
        time.sleep(1.5)
        _shots.append(1)
        shot("overview-%s-%d" % (os.environ["TT_CASE"], len(_shots)))
    return opened, view


_shots = []


def close_overview():
    m = mark()
    fake("key", KEY["esc"], "sleep", 200)
    return report_after("overview-closed", m) is not None


def closed_after(m, what):
    """After a pick made at mark m: the overview's close. It is reported once
    the windows have flown back (flightMs x speed: 480 ms at the default
    speed, since #68), so a fixed sleep after the pick races that flight. How
    long the close took goes to the result."""
    t = time.time()
    closed = wait(lambda: any(r["event"] == "overview-closed" for r in reports()[m:]), 5.0, 0.02)
    info(what, "closed" if closed else "not closed", "%d ms after the pick returned" % ((time.time() - t) * 1000))
    return closed


def cell_with(view, window_id):
    for c in (view or {}).get("cells", []):
        if window_id in c["windows"]:
            return c
    return None


def centre(rect):
    return rect[0] + rect[2] // 2, rect[1] + rect[3] // 2


def latest_view(screen=None):
    """The newest overview-view report with cells, of `screen` when given
    (each screen's overview reports its own)."""
    views = [r["data"] for r in reports() if r["event"] == "overview-view" and r["data"].get("cells")
             and (screen is None or r["data"].get("screen") == screen)]
    return views[-1] if views else None


def pie_on(view, window_id, fy=0.5, exact=True):
    """Right-click the group holding window_id; returns the window-pie-opened
    report. The cells move after an action (a maximize, a minimize), so the
    latest layout is used when there is a newer one, and a pie that opened on
    another window is closed and the click tried again (exact=False takes
    whichever window the group's pie opens on: its front one)."""
    for attempt in range(3):
        view = latest_view((view or {}).get("screen")) or view
        c = cell_with(view, window_id)
        if c:
            x, y = centre(c["rect"])
            # In a tile set the cell's centre is the gap between its windows,
            # which stands for the set's front window: click the window's own.
            card = [k for k in c.get("cards", []) if k["window"] == window_id] if c.get("setFrame") else []
            if card:
                r = card[0]["painted"]
                x, y = r[0] + r[2] // 2, r[1] + int(r[3] * fy)
            elif fy != 0.5:
                y = c["rect"][1] + int(c["rect"][3] * fy)
            m = mark()
            fake("move", x, y, "sleep", 100, "click", "right", "sleep", 300)
            pie = report_after("window-pie-opened", m, secs=2)
            if pie and (not exact or pie.get("window", window_id) == window_id):
                return pie
            if pie:
                m = mark()
                fake("key", KEY["esc"], "sleep", 300)
                report_after("window-pie-gone", m, secs=3)
        time.sleep(0.8)
    return None


class Missing(Exception):
    """A step found nothing to act on: reported as one clear failure."""


def need(value, what):
    if not value:
        raise Missing(what)
    return value


def slice_of(pie, sid):
    for sl in (pie or {}).get("slices", []):
        if sl["id"] == sid:
            return sl
    return None


def click_slice(pie, sid):
    sl = need(slice_of(need(pie, "no pie to click %s on" % sid), sid), "no slice %s on the pie" % sid)
    m = mark()
    fake("move", sl["point"][0], sl["point"][1], "sleep", 150, "click", "left", "sleep", 400)
    return m


# tick-tock-controls' notch, PullSettings::notchDistance (src/core/pull.h): how
# far past the rim a pull must go to run its action, at zoom 1. The only copy
# here; nothing in the running shell reports it. The pulls below go to 1.2
# times the notch, since a release anywhere beyond it runs the action.
NOTCH = 150
# tick-tock-pie-engine's Metrics: the rim and the hub at zoom 1.
RIM, HUB = 150, 54
SCREEN = (0, 0, 1280, 800)  # run-e2e.sh's one virtual output


def pull_out(name, cx, cy, r, z, a, press, screen=SCREEN):
    """Presses at `press` on the slice at angle `a` of the pie centred on
    (cx, cy), with its rim at `r` at zoom `z`, pulls it past its notch and lets
    go there.

    The pull is measured radially from the pie's centre, in any direction, and
    the ring turns to follow it (pie-engine#104, controls#68). The pointer goes
    just past the rim along the slice, then curves outward, towards the slice's
    own direction if the screen has room there and otherwise the nearest
    direction that does (the engine keeps room in at least one)."""
    grab = r + 6
    reach = r + 1.2 * NOTCH * z

    def at(deg, dist):
        t = math.radians(deg)
        return [round(cx + dist * math.sin(t)), round(cy - dist * math.cos(t))]

    def on_screen(pt):
        return screen[0] + 1 <= pt[0] <= screen[0] + screen[2] - 2 and screen[1] + 1 <= pt[1] <= screen[1] + screen[3] - 2

    def path(to):
        turn = ((to - a + 180) % 360) - 180
        steps = max(6, int(abs(turn) / 10))
        return [at(a + turn * i / steps, grab + (reach - grab) * i / steps) for i in range(1, steps + 1)]

    # The slice's own direction first, then 5 degrees further off each time.
    route = None
    for d in sorted(range(0, 360, 5), key=lambda d: abs(((d + 180) % 360) - 180)):
        if on_screen(at(a, grab)) and all(on_screen(pt) for pt in path(a + d)):
            route = path(a + d)
            break
    info("pull", json.dumps({"slice": name, "center": [cx, cy], "radius": round(r), "zoom": z, "angle": a,
                             "to": route[-1] if route else None}))
    need(route, "no direction with room for the %s pull's notch (%d px from the centre)" % (name, reach))
    seq = ["move", press[0], press[1], "sleep", 150, "down", "left", "sleep", 100]
    seq += ["move"] + at(a, grab) + ["sleep", 60]
    for pt in route:
        seq += ["move", pt[0], pt[1], "sleep", 40]
    seq += ["sleep", 200, "up", "left", "sleep", 500]
    fake(*seq)


def pull_slice(pie, sid, screen=SCREEN):
    """Pulls a slice of the overview's window pie past its notch. Returns the
    mark before the press."""
    sl = need(slice_of(need(pie, "no pie to pull %s on" % sid), sid), "no slice %s on the pie" % sid)
    cx, cy = pie["center"]
    # The report's rim point lies 1.6 radii out along the slice.
    r = math.hypot(sl["rim"][0] - cx, sl["rim"][1] - cy) / 1.6
    m = mark()
    pull_out(sid, cx, cy, r, pie.get("zoom") or 1, sl["angle"], sl["point"], screen)
    return m


def choose(pie, category, item=None):
    """Clicks a slice; a category (rule 2.40, each slice a category) opens
    its items as a node, and then `item` (default: the category's own action)."""
    m = click_slice(pie, category)
    if category == "minimize":
        return m
    level = report_after("window-pie-opened", m, lambda d: d.get("level", 1) >= 2, secs=2)
    if level is None:
        info("no items opened for", category)
        return m
    return click_slice(level, item or category)


def overview_open():
    return "true" in dbus("Get", "string:org.ticktock.Windows", "string:OverviewOpen",
                          iface="org.freedesktop.DBus.Properties")


def case_ways():
    """Every way in opens the same overview (rule 5.15)."""
    ids = setup()
    if not ids:
        return
    monitor_log = os.path.join(H, "properties.log")
    monitor = subprocess.Popen(["dbus-monitor", "--session",
                                "type='signal',path='/Windows',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged'"],
                               stdout=open(monitor_log, "w"), stderr=APP_LOG)
    time.sleep(0.3)
    first, view = open_overview("timepiece")
    check("timepiece-opens", first is not None and first.get("source") == "timepiece", "")
    check("open-property", overview_open())
    want = group_sets(first["groups"]) if first else None
    info("groups", json.dumps(want))
    close_overview()
    d, _ = open_overview("home")
    check("home-opens-the-same", d is not None and d.get("source") == "home" and group_sets(d["groups"]) == want, "")
    close_overview()
    check("closed-property", not overview_open())
    time.sleep(0.3)
    monitor.terminate()
    seen = open(monitor_log).read()
    # The Timepiece lights its button from this signal (docs/dbus-api.md).
    check("open-state-is-signalled", seen.count("OverviewOpen") >= 4 and "boolean true" in seen and "boolean false" in seen,
          str(seen.count("OverviewOpen")))
    m = mark()
    kwin_shortcut("Tick-Tock Window Overview")
    d = report_after("overview-opened", m)
    check("shortcut-opens-the-same", d is not None and d.get("source") == "shortcut" and group_sets(d["groups"]) == want, "")
    close_overview()
    # Its default key, Meta+Tab (decision 29/30, 2026-12-01), as kglobalaccel
    # stored it (LW-01: a live session kept "none" and Meta+Tab typed a Tab).
    check("meta-tab-is-stored", overview_key_is_meta_tab(), overview_key_stored())
    m = mark()
    fake("keydown", KEY["meta"], "sleep", 100, "key", KEY["tab"], "sleep", 100, "keyup", KEY["meta"], "sleep", 400)
    d = report_after("overview-opened", m)
    check("meta-tab-opens-the-same", d is not None and group_sets(d["groups"]) == want, json.dumps(d)[:200] if d else "")
    close_overview()
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 700, "keyup", KEY["alt"], "sleep", 300)
    d = report_after("deck-groups", m, lambda d: len(d.get("groups", [])) > 0)
    check("alt-tab-shows-the-same-groups", d is not None and group_sets(d["groups"]) == want, json.dumps(d))
    info("four-finger swipe up: not testable here (fake-input has no touchpad gestures); Linux machine checklist")


def active_title():
    for t, w in windows_by_title("active").items():
        if w["active"]:
            return t
    return None


def case_deck():
    """Alt+Tab opens the overview and flips one card at a time inside it, and
    switches windows (rules 5.15 to 5.17)."""
    ids = setup()
    if not ids:
        return
    for t in ("Beta one", "Alpha two", "Alpha one"):  # focus order: Alpha one, Alpha two, Beta one
        run_action({"type": "window.activate", "window": ids[t]})
        time.sleep(0.4)
    check("start", active_title() == "Alpha one", active_title())
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 1500)
    shot("deck")
    view = report_after("overview-view", m, lambda d: d.get("flipping") and len(d.get("cells", [])) > 0)
    fake("keyup", KEY["alt"], "sleep", 500)
    check("one-tab-switches-to-the-previous", active_title() == "Alpha two", active_title())
    opened = report_after("overview-opened", m)
    check("alttab-opens-the-overview", opened is not None and opened.get("source") == "alttab", json.dumps(opened)[:200])
    check("the-card-flips-inside-it", view is not None and view.get("raised") == ids["Alpha two"]
          and len(view["cells"]) == 2 and all(c["rect"][2] >= 100 and c["rect"][3] >= 100 for c in view["cells"]),
          json.dumps(view)[:400] if view else "")
    check("the-overview-closes-on-release", report_after("overview-closed", m) is not None)
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 300, "key", KEY["tab"], "sleep", 500,
         "keyup", KEY["alt"], "sleep", 500)
    flips = [r for r in reports()[m:] if r["event"] == "deck-flip"]
    info("flips", json.dumps([f["data"] for f in flips]))
    check("two-tabs-cross-groups", active_title() == "Beta one", active_title())
    # The raised card is the one KWin switches to, also after a second Tab.
    check("the-raised-card-follows-each-tab", bool(flips) and flips[-1]["data"]["window"] == ids["Beta one"],
          json.dumps(flips[-1]["data"]) if flips else "")
    # Space: the window pie on the raised card; it stays after Alt is let go.
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 500, "key", KEY["space"], "sleep", 500,
         "keyup", KEY["alt"], "sleep", 500)
    pie = report_after("window-pie-opened", m)
    check("space-opens-the-pie", pie is not None, json.dumps(pie)[:300])
    if pie:
        target = pie["window"]
        m2 = choose(pie, "minimize")
        a = report_after("action", m2, lambda d: d.get("type") == "window.minimize" and d.get("from") == "overview")
        check("deck-pie-acts", a is not None and a.get("result") == "ok", json.dumps(a))
        w = [x for x in probe("after-deck-pie")["windows"] if x["id"] == target]
        check("deck-pie-minimized", bool(w) and w[0]["minimized"], "")
    # Q closes the raised window.
    run_action({"type": "window.activate", "window": ids["Alpha one"]})
    time.sleep(0.4)
    run_action({"type": "window.activate", "window": ids["Beta one"]})
    time.sleep(0.4)
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 500, "key", KEY["q"], "sleep", 500,
         "keyup", KEY["alt"], "sleep", 500)
    closed = wait(lambda: "Alpha one closed" in open(WIN_LOG).read(), 3)
    check("q-closes-the-raised-window", bool(closed), "")


def case_closing():
    """The overview's pie stays up for its close motion (the engine's
    closeFinished), and goes."""
    ids = setup()
    if not ids:
        return
    _, view = open_overview("timepiece")
    pie = pie_on(view, ids["Beta one"])
    check("pie-opens", pie is not None, "")
    m = mark()
    fake("key", KEY["esc"], "sleep", 100)
    check("closed", report_after("window-pie-closed", m) is not None, "")
    gone = report_after("window-pie-gone", m)
    # The look's close motion: later than the closing, within the engine's cap.
    check("gone", gone is not None and 50 <= gone.get("after", 0) <= 2200, json.dumps(gone))
    names = [r["event"] for r in reports()[m:]]
    check("gone-after-closed", "window-pie-gone" in names and names.index("window-pie-gone") > names.index("window-pie-closed"), json.dumps(names))


def case_flight():
    """The windows fly from their places on the desktop to their groups and
    back (motion study "The window overview opens and closes"); a key hurries
    the way back; Alt+Tab and effects off do not fly."""
    ids = setup()
    if not ids:
        return
    run_action({"type": "window.minimize", "window": ids["Alpha two"]})
    time.sleep(0.4)
    ws = by_id("flight")

    def near(a, b, by=2):
        return len(a) == 4 and len(b) == 4 and all(abs(x - y) <= by for x, y in zip(a, b))

    def flown(start, way):
        return report_after("overview-flight", start, lambda d: d.get("way") == way, 2)

    m = mark()
    _, view = open_overview("timepiece")
    there = flown(m, "in")
    parts = {w["window"]: w for w in (there or {}).get("windows", [])}
    check("every-window-flies", all(i in parts for i in ids.values()), json.dumps(there)[:400])
    info("geometry", json.dumps({i: ws[i].get("rect") or ws[i].get("geometry") for i in ids.values()}))
    cards = {c["window"]: c["painted"] for cell in (view or {}).get("cells", []) for c in cell["cards"]}
    check("to-its-card", all(near(parts[i]["to"], cards.get(i, [])) for i in parts if i in cards) and len(cards) == 3,
          json.dumps([cards, {i: parts[i]["to"] for i in parts}])[:500])
    check("it-moves", all(not near(parts[i]["from"], parts[i]["to"], 20) for i in ids.values() if i in parts))
    check("at-the-default-speed", there is not None and there.get("ms") == 480, json.dumps(there)[:120])
    # Esc: the same way back, and only then is the overview gone.
    m = mark()
    t = time.time()
    fake("key", KEY["esc"])
    back = flown(m, "out")
    gone = report_after("overview-closed", m)
    took = time.time() - t
    home = {w["window"]: w["from"] for w in (back or {}).get("windows", [])}
    check("the-same-way-back", gone is not None and all(near(home.get(i, []), parts[i]["from"]) for i in parts), json.dumps(back)[:400])
    check("gone-after-the-flight", took >= 0.4, "%.2f s" % took)
    # A key on the way back ends it: nothing waits for a motion.
    open_overview("timepiece")
    m = mark()
    t = time.time()
    fake("key", KEY["esc"], "sleep", 60, "key", KEY["esc"])
    check("a-key-hurries-it", report_after("overview-closed", m) is not None and time.time() - t < 0.45, "%.2f s" % (time.time() - t))
    # Closed on its way in: back from where the windows are.
    m = mark()
    dbus("ShowOverview", "string:timepiece")
    flown(m, "in")
    fake("sleep", 120, "key", KEY["esc"])
    check("turned-round-in-flight", report_after("overview-closed", m, secs=2) is not None and not overview_open())
    # A window picked: it is the active one, and the overview goes.
    _, view = open_overview("timepiece")
    cell = cell_with(view, ids["Beta one"])
    m = mark()
    fake("move", *centre(cell["cards"][0]["painted"]), "sleep", 200, "click", "left", "sleep", 100)
    check("picked", report_after("overview-closed", m) is not None and wait(lambda: active_title() == "Beta one", 3), active_title())
    # Alt+Tab switches at once.
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 500, "keyup", KEY["alt"], "sleep", 400)
    check("alt-tab-does-not-fly", report_after("overview-closed", m) is not None
          and not [r for r in reports()[m:] if r["event"] == "overview-flight"])
    # Effects off: at once, as before.
    with open(os.path.join(H, "config", "ticktockrc"), "w") as f:
        f.write("[Animation]\nAllEffects=off\n")
    open_overview("timepiece")  # this opening asks for the speeds, the next one has them
    close_overview()
    m = mark()
    _, view = open_overview("timepiece")
    check("off-shows-it-all", view is not None and len(view["cells"]) == 2 and close_overview())
    check("off-does-not-fly", not [r for r in reports()[m:] if r["event"] == "overview-flight"])


def case_pie():
    """The window pie inside the overview: its slices act on the window."""
    ids = setup(desktop_entries=True)
    if not ids:
        return
    opened, view = open_overview("timepiece")
    pie = pie_on(view, ids["Beta one"])
    check("pie-opens-in-the-overview", pie is not None and pie["window"] == ids["Beta one"], json.dumps(pie)[:300])
    if not pie:
        return
    order = [sl["id"] for sl in pie["slices"]]
    angles = [sl["angle"] for sl in pie["slices"]]
    check("eight-slices-clockwise", order == SLICES and angles == [0, 45, 90, 135, 180, 225, 270, 315],
          json.dumps(list(zip(order, angles))))
    check("tile-slices-point-like-the-edges", slice_of(pie, "tile-right")["angle"] == 90 and slice_of(pie, "tile-left")["angle"] == 270)
    check("hub-names-the-window", pie["hub"] == "Beta one", pie["hub"])

    # Maximize, without leaving the overview.
    m = choose(pie, "maximize")
    a = report_after("action", m, lambda d: d.get("type") == "window.maximize")
    w = windows_by_title("max")["Beta one"]
    check("maximize", a is not None and a["result"] == "ok" and w["maximized"], json.dumps(a))
    check("still-in-the-overview", overview_open())
    # Keep on top flips, and the pie stays open.
    view = report_after("overview-view", m, lambda d: len(d.get("cells", [])) > 0) or view
    pie = pie_on(view, ids["Beta one"])
    m = choose(pie, "keep-on-top")
    a = report_after("action", m, lambda d: d.get("type") == "window.keep-on-top")
    check("keep-on-top-flips", a is not None and a.get("checked") is True and windows_by_title("kt")["Beta one"]["keepAbove"], json.dumps(a))
    check("flip-keeps-the-pie-open", report_after("window-pie-closed", m, secs=0.5) is None)
    fake("key", KEY["esc"], "sleep", 300, "key", KEY["esc"], "sleep", 300)  # back one level, then close

    # Tile left and right: the slices tile the way the screen edges do.
    pie = pie_on(view, ids["Beta one"])
    m = choose(pie, "tile-right")
    report_after("action", m, lambda d: d.get("type") == "window.tile")
    time.sleep(0.5)
    view = report_after("overview-view", m, lambda d: len(d.get("cells", [])) > 0) or view
    pie = need(pie_on(view, ids["Alpha one"]) or pie_on(view, ids["Alpha two"]), "no pie on Alpha one or two")
    tiled_left = pie["window"]
    m = choose(pie, "tile-left")
    report_after("action", m, lambda d: d.get("type") == "window.tile")
    time.sleep(0.5)
    ws = {w["id"]: w for w in probe("tiles")["windows"]}
    info("tiles", json.dumps({k: [v["title"], v["geometry"], v["tileSet"]] for k, v in ws.items()}))
    check("tile-right-is-the-right-half", ws[ids["Beta one"]]["geometry"][0] == 640 and ws[ids["Beta one"]]["geometry"][2] == 640)
    check("tile-left-is-the-left-half", ws[tiled_left]["geometry"][0] == 0 and ws[tiled_left]["geometry"][2] == 640)
    check("one-tile-set", sorted(ws[tiled_left]["tileSet"]) == sorted([tiled_left, ids["Beta one"]]))
    close_overview()

    # The tile set comes back as one unit from the overview.
    run_action({"type": "window.minimize", "window": tiled_left})
    run_action({"type": "window.minimize", "window": ids["Beta one"]})
    time.sleep(0.5)
    opened, view = open_overview("home")
    tile_cell = [c for c in view["cells"] if c["key"].startswith("group:tile-set:")] if view else []
    check("tile-set-group", len(tile_cell) == 1 and sorted(tile_cell[0]["windows"]) == sorted([tiled_left, ids["Beta one"]]),
          json.dumps(view)[:400])
    if tile_cell:
        x, y = centre(tile_cell[0]["rect"])
        m = mark()
        fake("move", x, y, "sleep", 100, "click", "left")
        closed = closed_after(m, "picking-closes-the-overview")
        ws = {w["id"]: w for w in probe("restored")["windows"]}
        check("tile-set-comes-back-as-one-unit", not ws[tiled_left]["minimized"] and not ws[ids["Beta one"]]["minimized"])
        check("picking-closes-the-overview", closed and not overview_open())

    # Minimize, New window and Close (pulled past the rim).
    opened, view = open_overview("timepiece")
    other = [t for t in ("Alpha one", "Alpha two") if ids[t] != tiled_left][0]
    pie = pie_on(view, ids[other])
    if pie and pie["window"] != ids[other]:
        info("pie opened on", pie["window"])
    m = choose(pie, "minimize")
    a = report_after("action", m, lambda d: d.get("type") == "window.minimize")
    check("minimize", a is not None and windows_by_title("min")[other]["minimized"], json.dumps(a))
    view = report_after("overview-view", m, lambda d: len(d.get("cells", [])) > 0) or view
    pie = pie_on(view, ids["Beta one"])
    info("new-window slice", json.dumps(slice_of(pie, "new-window")) if pie else "no pie")
    m = choose(pie, "new-window")
    a = report_after("action", m, lambda d: d.get("type") == "window.new-window", secs=10)
    check("new-window-starts-the-app", a is not None and a.get("result") == "ok", json.dumps(a))
    check("new-window-appears", bool(wait(lambda: "Beta new" in windows_by_title("nw"), 8)))
    view = report_after("overview-view", m, lambda d: len(d.get("cells", [])) > 0, secs=2) or view
    pie = pie_on(view, ids["Beta one"], fy=0.25)
    m = click_slice(pie, "close")
    pie = report_after("window-pie-opened", m, lambda d: d.get("level", 1) >= 2, secs=2) or pie
    sl = slice_of(pie, "close")
    check("close-is-a-pull", sl is not None and sl["control"] == "pull", json.dumps(sl))
    pull_slice(pie, "close")
    closed = wait(lambda: "Beta one closed" in open(WIN_LOG).read(), 3)
    check("close-pulled-past-the-rim", bool(closed), "")
    close_overview()

    # The categories' other items (maintainer decision 2026-11-30), each on
    # the window the pie opened on (a group's front window).

    opened, view = open_overview("timepiece")
    pie = need(pie_on(view, tiled_left, exact=False), "no pie on the tiled window's group")  # its front window; Beta one is closed by now
    target = pie["window"]
    m = choose(pie, "tile-left", "tile-top-left")
    report_after("action", m, lambda d: d.get("type") == "window.tile")
    time.sleep(0.5)
    g = by_id("corner")[target]["geometry"]
    check("tile-top-left-is-the-top-left-quarter", g == [0, 0, 640, 400], json.dumps(g))
    view = report_after("overview-view", m, lambda d: len(d.get("cells", [])) > 0, secs=2) or view
    pie = pie_on(view, target, exact=False)
    m = choose(pie, "keep-on-top", "keep-below")
    a = report_after("action", m, lambda d: d.get("type") == "window.keep-below")
    check("keep-below-flips", a is not None and by_id("kb")[a["window"]]["keepBelow"], json.dumps(a))
    fake("key", KEY["esc"], "sleep", 300, "key", KEY["esc"], "sleep", 300)
    pie = pie_on(view, target, exact=False)  # kept below, it is no longer its group's front
    m = choose(pie, "maximize", "fullscreen")
    a = report_after("action", m, lambda d: d.get("type") == "window.fullscreen")
    check("fullscreen-flips", a is not None and by_id("fs")[a["window"]]["fullScreen"], json.dumps(a))
    fake("key", KEY["esc"], "sleep", 300, "key", KEY["esc"], "sleep", 300)
    close_overview()
    opened, view = open_overview("timepiece")
    new_id = (windows_by_title("fc").get("Beta new") or {}).get("id")
    pie = pie_on(view, new_id) if new_id else None
    if pie:
        victim = pie["window"]
        mm = click_slice(pie, "close")
        pie = report_after("window-pie-opened", mm, lambda d: d.get("level", 1) >= 2, secs=2) or pie
        sl = slice_of(pie, "force-close")
        # Force close points back at the parent node (the Close category sits
        # at 6 o'clock), offset to start at the back direction
        # (tick-tock-pie-engine#34, decision 32). The pull goes wherever there
        # is room for its notch.
        pull_slice(pie, "force-close")
        info("force-close level", json.dumps({"center": pie.get("center"), "level": pie.get("level"), "slice": sl}))
        a = report_after("action", mm, lambda d: d.get("type") == "window.force-close", secs=3)
        gone = wait(lambda: victim not in by_id("fc2"), 5)
        check("force-close-ends-the-process", a is not None and a.get("result") == "ok" and bool(gone), json.dumps(a))
    else:
        check("force-close-ends-the-process", False, "no pie on Beta new")
    fake("key", KEY["esc"], "sleep", 200, "key", KEY["esc"], "sleep", 200)  # whatever is left of the pie
    close_overview()

    # Leaks and stalls: open and close the pie 30 times, after 5 to warm up.
    measure_pie(ids[other])


def kwin_rss_kb():
    pid = os.getppid()
    try:
        comm = open("/proc/%d/comm" % pid).read().strip()
        for line in open("/proc/%d/status" % pid):
            if line.startswith("VmRSS:"):
                return comm, int(line.split()[1])
    except OSError:
        pass
    return None, 0


def measure_pie(window_id):
    opened, view = open_overview("timepiece")
    gaps = []
    rss = []
    for i in range(35):
        m = mark()
        fake("key", KEY_MENU, "sleep", 250, "key", KEY["esc"], "sleep", 250)
        d = report_after("window-pie-closed", m, secs=2)
        if d:
            gaps.append(d.get("longestGap", 0))
        if i == 4 or i == 34:
            rss.append(kwin_rss_kb())
    close_overview()
    comm = rss[0][0] if rss else None
    growth = (rss[1][1] - rss[0][1]) if len(rss) == 2 else None
    info("pie-cycles", len(gaps), "longest-gap-ms", max(gaps) if gaps else None, "median-gap-ms",
         sorted(gaps)[len(gaps) // 2] if gaps else None, "kwin", comm, "rss-kb", json.dumps(rss), "growth-kb", growth)
    check("pie-cycles", len(gaps) >= 30, str(len(gaps)))
    # Generous bounds for a software-rendered lab; the numbers are in the info line.
    check("no-stall", bool(gaps) and max(gaps) < 500, json.dumps(gaps))
    check("no-leak", growth is not None and growth < 16 * 1024, str(growth))


def case_hold():
    """The shared press and hold on a card (500 ms within 12 px), by a finger
    and by the mouse: its window pie, and no tap with it. Before the hold time
    it is a tap; moved too far or with a second finger it is neither."""
    ids = setup()
    if not ids:
        return
    beta = ids["Beta one"]
    opened, view = open_overview("timepiece")

    def spot():
        time.sleep(0.9)  # the layout settles
        return centre(need(cell_with(latest_view() or view, beta), "no cell for Beta one")["rect"])

    def press(finger, x, y, *rest):
        """Down at x, y; then sleeps (a number) and moves by (dx, dy); then up."""
        seq = ["touch-down", 1, x, y, "touch-frame"] if finger else ["move", x, y, "sleep", 100, "down", "left"]
        for step in rest:
            if isinstance(step, tuple):
                x, y = x + step[0], y + step[1]
                seq += ["touch-move", 1, x, y, "touch-frame"] if finger else ["move", x, y]
            else:
                seq += ["sleep", step]
        m = mark()
        fake(*seq, *(["touch-up", 1, "touch-frame"] if finger else ["up", "left"]), "sleep", 200)
        return m

    def no_pie(m):
        return report_after("window-pie-opened", m, secs=0.8) is None

    for finger in (True, False):
        who = "a-finger" if finger else "the-mouse"
        x, y = spot()
        # A little over the hold time, and under Qt's 800 ms; not quite still.
        m = press(finger, x, y, 100, (6, 4), 550)
        pie = report_after("window-pie-opened", m, secs=2)
        check(who + "-held-650-ms-opens-the-pie", pie is not None and pie.get("window") == beta, json.dumps(pie)[:200])
        check(who + "-held-does-not-also-tap", pie is not None and overview_open()
              and report_after("window-pie-closed", m, secs=0.5) is None)
        fake("key", KEY["esc"], "sleep", 300)
        report_after("window-pie-gone", m, secs=3)
        if not overview_open():  # it was a tap: go on from a new overview
            opened, view = open_overview("timepiece")

        # Past 12 px it is a drag, here back onto its own place.
        x, y = spot()
        m = press(finger, x, y, 100, (14, 0), 900, (-14, 0), 100)
        check(who + "-moved-14-px-is-no-hold", no_pie(m) and overview_open())

        if finger:
            # A second finger, after the first: no pie, no tap.
            for name, ms in (("for-long", 900), ("quickly", 100)):
                x, y = spot()
                m = mark()
                fake("touch-down", 1, x, y, "touch-frame", "sleep", 100, "touch-down", 2, 60, 700, "touch-frame", "sleep", ms,
                     "touch-up", 2, "touch-frame", "sleep", 50, "touch-up", 1, "touch-frame", "sleep", 200)
                check("a-second-finger-chooses-nothing-" + name, no_pie(m) and overview_open())
                if not overview_open():
                    opened, view = open_overview("timepiece")

        # Under the hold time: a tap, which switches to the window.
        x, y = spot()
        m = press(finger, x, y, 300)
        check(who + "-for-300-ms-taps", closed_after(m, who) and no_pie(m))
        check(who + "-tap-switches", bool(wait(lambda: windows_by_title("tap")["Beta one"]["active"], 3)))
        opened, view = open_overview("timepiece")
    close_overview()


def case_zoom():
    """The window pie inside KWin remembers its zoom under the key "window"
    (pie engine docs/zoom.md), shared with the title bar's window pie."""
    with open(os.path.join(os.environ["XDG_CONFIG_HOME"], "ticktockrc"), "w") as f:
        f.write("[Pie][Zoom]\nwindow=1.4\n")
    ids = setup()
    if not ids:
        return
    opened, view = open_overview("timepiece")
    pie = pie_on(view, ids["Beta one"])
    check("overview-pie-key", pie is not None and pie.get("zoomKey") == "window", json.dumps({k: (pie or {}).get(k) for k in ("zoomKey", "zoom")}))
    check("overview-pie-remembered-zoom", pie is not None and abs(pie.get("zoom", 0) - 1.4) < 0.01, str((pie or {}).get("zoom")))
    fake("key", KEY["esc"], "sleep", 300)
    close_overview()
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 500, "key", KEY["space"], "sleep", 500)
    pie = report_after("window-pie-opened", m)
    fake("key", KEY["esc"], "sleep", 200, "keyup", KEY["alt"], "sleep", 400)
    check("deck-pie-key", pie is not None and pie.get("zoomKey") == "window" and abs(pie.get("zoom", 0) - 1.4) < 0.01,
          json.dumps({k: (pie or {}).get(k) for k in ("zoomKey", "zoom")}))

def case_groupwith():
    """Group with… and Ungroup as the title bar's window pie sends them
    (RunAction, through context pies' host): Group with… opens the overview in
    Custom mode, and the next group picked is the one joined."""
    ids = setup()
    if not ids:
        return
    A, B = ids["Alpha one"], ids["Beta one"]
    m = mark()
    run_action({"type": "window.group-with", "window": A})
    a = report_after("action", m, lambda d: d.get("type") == "window.group-with")
    check("group-with-runs", a is not None and a.get("result") == "ok", json.dumps(a))
    opened = report_after("overview-opened", m)
    check("opens-the-overview", opened is not None and opened.get("source") == "group-with", json.dumps(opened)[:200])
    view = report_after("overview-view", m, lambda d: d.get("pendingGroupWith") == A and len(d.get("cells", [])) > 0)
    check("in-custom-mode-waiting", view is not None and view.get("mode") == "custom", json.dumps(view)[:300])
    # LW-61: the overview says which window waits for a group.
    prompt = report_after("group-with-prompt", m, lambda d: d.get("window") == A)
    check("prompt-names-the-window", prompt is not None and prompt.get("text", "").startswith("Pick a group for "), json.dumps(prompt))
    target = cell_with(view, B)
    if not target:
        check("joins-the-picked-group", False, "no cell with Beta one")
        return
    m2 = mark()
    x, y = centre(target["rect"])
    fake("move", x, y, "sleep", 100, "click", "left", "sleep", 400)
    g = report_after("grouped", m2)
    after = report_after("overview-view", m2, lambda d: d.get("pendingGroupWith") == "" and any(
        sorted(c["windows"]) == sorted([A, B]) for c in d.get("cells", [])))
    check("joins-the-picked-group", g is not None and g.get("window") == A and after is not None, json.dumps(g))
    close_overview()
    check("host-knows-it-is-grouped", wait(lambda: grouped(A)) and grouped(A.strip("{}")) and not grouped(ids["Alpha two"]),
          "Grouped(%s) = %s" % (A, dbus("Grouped", "string:" + A)))
    # Ungroup takes the window out of its custom group again.
    m = mark()
    run_action({"type": "window.ungroup", "window": A})
    a = report_after("action", m, lambda d: d.get("type") == "window.ungroup")
    opened, view = open_overview("timepiece")
    alone = view is not None and not any(A in c["windows"] and B in c["windows"] for c in view.get("cells", []))
    check("ungroup", a is not None and a.get("result") == "ok" and alone, json.dumps(view)[:400] if view else "")
    # A group was made, so Custom stays (2026-12-15); it ended with Ungroup,
    # being down to one window and never named.
    check("custom-stays-after-a-group-is-made", view is not None and view.get("mode") == "custom", json.dumps(view and view.get("mode")))
    choose_tab(view, "app")
    check("host-knows-it-is-ungrouped", wait(lambda: not grouped(A)), dbus("Grouped", "string:" + A))
    close_overview()
    # Esc drops a waiting Group with… first; the overview stays open.
    m = mark()
    run_action({"type": "window.group-with", "window": A})
    report_after("overview-view", m, lambda d: d.get("pendingGroupWith") == A)
    m2 = mark()
    fake("key", KEY["esc"], "sleep", 400)
    v = report_after("overview-view", m2, lambda d: d.get("pendingGroupWith") == "")
    check("esc-drops-the-wait", v is not None and overview_open(), "")
    close_overview()
    # LW-62: with no group made, the next opening is back in By app.
    opened, view = open_overview("timepiece")
    check("mode-back-without-a-group", view is not None and view.get("mode") == "app", json.dumps(view and view.get("mode")))
    close_overview()
    m = mark()
    run_action({"type": "window.group-with", "window": "{no-such-window}"})
    a = report_after("action", m, lambda d: d.get("type") == "window.group-with")
    check("unknown-window-refused", a is not None and a.get("result") == "no-window" and not overview_open(), json.dumps(a))

    # F-16: whether a window can be grouped, for the title bar pie (CanGroup)
    # and the overview's own pie: not with no other window to join.
    def can_group(w):
        return dbus("CanGroup", "string:" + w).endswith("true")
    check("can-group-with-others", bool(wait(lambda: can_group(A), 3)), "")
    check("cannot-group-an-unknown-window", not can_group("{no-such-window}"), "")
    for t, i in ids.items():
        if i != A:
            run_action({"type": "window.close", "window": i})
    check("cannot-group-alone", bool(wait(lambda: not can_group(A), 5)), "")
    _, view = open_overview("timepiece")
    pie = pie_on(view, A)
    if pie:
        m = click_slice(pie, "move-to")
        level = report_after("window-pie-opened", m, lambda d: d.get("level", 1) >= 2, secs=2)
        sl = slice_of(level, "group-with") if level else None
        check("group-with-dimmed-alone", sl is not None and sl["enabled"] is False, json.dumps(sl))
    else:
        check("group-with-dimmed-alone", False, "no pie")


def parse(raw):
    try:
        return json.loads(raw)
    except ValueError:
        return None


def case_speeds():
    """The speed settings in ticktockrc reach the overview: the host reads them
    (Speeds, as factors on the authored timings; Standard is twice them) and
    the overview asks again whenever it opens."""
    ids = setup()
    if not ids:
        return
    raw = dbus("Speeds")
    check("standard-by-default", parse(raw) == {"overview": 2, "cardFlip": 2}, raw)
    with open(os.path.join(H, "config", "ticktockrc"), "w") as f:
        f.write("[Animation]\nAllEffects=slow\n\n[Windows]\nCardFlipSpeed=off\n")
    raw = dbus("Speeds")
    check("all-effects-and-per-effect", parse(raw) == {"overview": 4, "cardFlip": 0}, raw)  # an old stored slow: half speed
    opened, view = open_overview("timepiece")
    close_overview()
    opened, view = open_overview("timepiece")  # the first opening asked; this one has the answer
    check("the-overview-runs-at-it", view is not None and view.get("speed") == 4, json.dumps(view)[:200] if view else "")
    close_overview()
    # Each step the settings pages offer, changed while the host runs: the
    # global one in Plasma's kdeglobals [KDE] AnimationDurationFactor (no key
    # is 1x, as Plasma stores it), the per-effect one in [Windows]. Not the old
    # AllEffects: opening the overview above loaded tick-tock-themes, which
    # copied AllEffects into Plasma's key once (tick-tock-themes#200), and that
    # key now wins over it.
    kdeglobals = os.path.join(H, "config", "kdeglobals")
    for step, scale, factor in (("off", 0, 0), ("slower", 2, 4), ("standard", None, 2), ("fast", 2 / 3, 4 / 3), ("faster", 0.5, 1)):
        with open(os.path.join(H, "config", "ticktockrc"), "w") as f:
            f.write("[Windows]\nCardFlipSpeed=%s\n" % step)
        if scale is None:
            if os.path.exists(kdeglobals):
                os.remove(kdeglobals)
        else:
            with open(kdeglobals, "w") as f:
                f.write("[KDE]\nAnimationDurationFactor=%r\n" % scale)
        raw = dbus("Speeds")
        got = parse(raw) or {}
        check("step-" + step, all(abs(got.get(k, -1) - factor) < 1e-6 for k in ("overview", "cardFlip")), raw)
    # Plasma's global animation speed (kdeglobals [KDE] AnimationDurationFactor)
    # wins over the old AllEffects while it is set, read on every call; a
    # per-effect key still wins over it.
    with open(os.path.join(H, "config", "ticktockrc"), "w") as f:
        f.write("[Animation]\nAllEffects=slower\n\n[Windows]\nCardFlipSpeed=off\n")
    with open(os.path.join(H, "config", "kdeglobals"), "w") as f:
        f.write("[KDE]\nAnimationDurationFactor=0.5\n")
    raw = dbus("Speeds")
    check("plasma-key-wins", parse(raw) == {"overview": 1, "cardFlip": 0}, raw)
    with open(os.path.join(H, "config", "ticktockrc"), "w") as f:
        f.write("[Animation]\nAllEffects=slower\nMovedToPlasma=true\n")
    os.remove(os.path.join(H, "config", "kdeglobals"))  # Plasma's slider back at 1x deletes its key
    raw = dbus("Speeds")
    check("old-key-ignored-once-moved", parse(raw) == {"overview": 2, "cardFlip": 2}, raw)


def kscreen_outputs():
    try:
        r = subprocess.run(["kscreen-doctor", "-j"], capture_output=True, text=True, timeout=15)
        return json.loads(r.stdout).get("outputs", [])
    except (OSError, subprocess.TimeoutExpired, ValueError):
        return []


def workstation_outputs():
    """The two outputs as on the workstation: (scale 1 at 0,72; scale 1.25 at
    1920,0), or (None, None)."""
    outs = sorted(kscreen_outputs(), key=lambda o: o.get("name", ""))
    names = [o.get("name") for o in outs]
    info("outputs", json.dumps(names))
    if not check("two-outputs", len(names) == 2, json.dumps(names)):
        return None, None
    plain, scaled = names
    subprocess.run(["kscreen-doctor", "output.%s.position.0,72" % plain, "output.%s.scale.1.25" % scaled,
                    "output.%s.position.1920,0" % scaled], stdout=APP_LOG, stderr=APP_LOG, timeout=20)
    time.sleep(1)
    got = {o.get("name"): o for o in kscreen_outputs()}
    info("set", json.dumps({n: [o.get("scale"), o.get("pos")] for n, o in got.items()}))
    check("scale-is-1.25", abs((got.get(scaled) or {}).get("scale", 0) - 1.25) < 0.01, json.dumps(got.get(scaled, {}).get("scale")))
    return plain, scaled


def case_crossing():
    """Dragging a window to another screen (approved 2026-12-15), on the
    workstation's layout: it moves there, keeps its group, and joins the stack
    it lands on; a tiled window is untiled on the way; Ctrl+Z brings it back."""
    plain, scaled = workstation_outputs()
    if not scaled:
        return
    ids = setup(desktop_entries=True)
    if not ids:
        return
    A1, A2, B = ids["Alpha one"], ids["Alpha two"], ids["Beta one"]
    for w in (A1, A2, B):
        run_action({"type": "window.to-screen", "window": w, "screen": plain})
    time.sleep(0.8)

    def views():
        """Both screens' views, settled."""
        time.sleep(1.6)
        out = {}
        for r in reports():
            if r["event"] == "overview-view" and r["data"].get("screen"):
                out[r["data"]["screen"]] = r["data"]
        return out

    def show(tab="app"):
        if not overview_open():
            dbus("ShowOverview", "string:timepiece")
        v = views()
        if v[plain]["mode"] != tab:
            x, y = centre([t for t in v[plain]["modes"] if t["mode"] == tab][0]["rect"])
            fake("move", x, y, "sleep", 100, "click", "left", "sleep", 300)
            v = views()
        return v

    def card(view, wid):
        """Where to grab a window: its middle or, at the back of a stack, the
        title bar that peeks out."""
        cell = cell_with(view, wid)
        k = [k for k in cell["cards"] if k["window"] == wid][0]["painted"]
        front = cell["windows"][0] == wid or cell.get("setFrame")
        return (k[0] + k[2] // 2, k[1] + (k[3] // 2 if front else 7))

    def has(view, wid):
        return any(wid in c["windows"] for c in view["cells"])

    def labels(m):
        return [r["data"]["label"] for r in reports()[m:] if r["event"] == "drop-target" and r["data"]["label"]]

    def ctrl_z():
        fake("keydown", 29, "sleep", 60, "key", 44, "sleep", 60, "keyup", 29, "sleep", 900)

    # Empty spots: left of the mode switch on each screen, under it.
    there, here = (1980, 800), (60, 1080)

    # Over empty space: it moves there, as large as it was.
    was = by_id("0")[B]
    v = show()
    m = mark()
    drag(card(v[plain], B), there, steps=14, picture="crossing")
    now = wait(lambda: by_id("1")[B]["screen"] == scaled and by_id("1")[B], 3)
    check("it-moves-to-the-other-screen", bool(now) and now["geometry"][2:] == was["geometry"][2:], json.dumps([was["geometry"], now and now["geometry"]]))
    check("the-label-says-so", "Move to this screen" in labels(m), json.dumps(labels(m)))
    v = views()
    check("both-screens-follow", has(v[scaled], B) and not has(v[plain], B) and v[scaled]["note"].startswith("Beta one moved"), json.dumps(v[scaled]["note"]))
    ctrl_z()
    now = by_id("2")[B]
    check("undo-brings-it-back", now["screen"] == plain and now["geometry"] == was["geometry"], json.dumps([was["geometry"], now["geometry"]]))
    close_overview()

    # Tiled: untiled on the way, back to its size; the one beside it stays.
    # A half, a quarter, and one of KWin's custom tiles.
    def tiled_move(name, make, tab="tile-sets"):
        run_action({"type": "window.activate", "window": B})
        time.sleep(0.3)
        make()
        time.sleep(0.7)
        before = by_id("t")
        v = show(tab)
        m = mark()
        drag(card(v[plain], B), there, steps=14, picture="crossing-" + name)
        time.sleep(0.6)
        now = by_id("u")
        check(name + "-is-untiled-on-the-way", before[B]["tiled"] and now[B]["screen"] == scaled and not now[B]["tiled"] and now[B]["geometry"][2:] == was["geometry"][2:]
              and "Move to this screen \u00b7 untile" in labels(m), json.dumps([before[B]["geometry"], now[B]["geometry"], now[B]["tiled"], labels(m)]))
        check(name + "-leaves-its-neighbour", now[A1]["tiled"] == before[A1]["tiled"] and now[A1]["geometry"] == before[A1]["geometry"], json.dumps(now[A1]["geometry"]))
        ctrl_z()
        now = by_id("v")[B]
        check(name + "-undone-is-tiled-again", now["screen"] == plain and now["tiled"] and now["geometry"] == before[B]["geometry"], json.dumps([before[B]["geometry"], now["geometry"], now["tiled"]]))
        close_overview()

    def tile(wid, side):
        run_action({"type": "window.tile", "window": wid, "side": side})
        time.sleep(0.5)
    tiled_move("a-half", lambda: (tile(A1, "left"), tile(B, "right")))
    tiled_move("a-quarter", lambda: tile(B, "top-right"))
    tiled_move("a-custom-tile", lambda: run_action({"type": "probe.custom-tile", "window": B, "index": 1}))

    # Maximized: it goes over as it is.
    run_action({"type": "window.maximize", "window": B})
    time.sleep(0.6)
    v = show()
    drag(card(v[plain], B), there, steps=14)
    now = wait(lambda: by_id("m")[B]["screen"] == scaled and by_id("m")[B], 3)
    time.sleep(0.4)
    now = by_id("m")[B]
    check("maximized-stays-maximized", now["screen"] == scaled and now["maximized"] and now["geometry"] == [1920, 0, 1536, 864], json.dumps(now["geometry"]))
    close_overview()
    run_action({"type": "window.maximize", "window": B})
    time.sleep(0.5)

    # Onto a stack over there: it moves and joins, Custom shows on both
    # screens, and the keyboard is there for the name.
    v = show()
    check("beta-is-over-there", has(v[scaled], B), "")
    m = mark()
    drag(card(v[plain], A2), card(v[scaled], B), steps=14, picture="crossing-onto-a-stack")
    time.sleep(0.6)
    fake(*typed("trip"), "key", KEY["enter"], "sleep", 600)
    v = views()
    both = [c for c in v[scaled]["cells"] if sorted(c["windows"]) == sorted([A2, B])]
    check("joins-the-stack-over-there", by_id("j")[A2]["screen"] == scaled and bool(both) and v[plain]["mode"] == v[scaled]["mode"] == "custom", json.dumps(labels(m)))
    check("and-is-named-over-there", bool(both) and both[0]["name"] == "trip", json.dumps(both and both[0]["name"]))

    # Back to empty space here: a custom group spans screens, with its count.
    m = mark()
    if both:
        drag(card(v[scaled], B), here, steps=14)
    v = views()
    part = [(c["name"], c["note"]) for s in (plain, scaled) for c in v[s]["cells"] if c["name"] == "trip"]
    check("a-custom-group-spans-screens", by_id("s")[B]["screen"] == plain and part == [("trip", "1 of 2"), ("trip", "1 of 2")], json.dumps(part))
    # Onto its own group's other part: together again.
    if len(part) == 2:
        drag(card(v[plain], B), card(v[scaled], A2), steps=14)
        v = views()
    check("its-parts-meet-again", any(sorted(c["windows"]) == sorted([A2, B]) and c["note"] == "" for c in v[scaled]["cells"]), json.dumps([[c["name"], c["note"]] for c in v[scaled]["cells"]]))
    # Esc over there: nothing happens.
    p = card(v[scaled], B)
    fake("move", *p, "sleep", 100, "down", "left", "sleep", 100, "move", p[0] - 60, p[1], "sleep", 60, "move", 1000, 600, "sleep", 150,
         "key", KEY["esc"], "sleep", 200, "up", "left", "sleep", 400)
    check("esc-cancels-over-there", by_id("x")[B]["screen"] == scaled and overview_open(), "")
    # The screen it came from is unplugged: undo leaves it where it is, and
    # KWin is well.
    v = views()
    drag(card(v[scaled], B), here, steps=14)
    time.sleep(0.5)
    moved = by_id("p")[B]["screen"]
    subprocess.run(["kscreen-doctor", "output.%s.disable" % scaled], stdout=APP_LOG, stderr=APP_LOG, timeout=20)
    time.sleep(1.5)
    info("after unplugging", "open" if overview_open() else "closed", json.dumps([o.get("enabled") for o in kscreen_outputs()]))
    ctrl_z()
    now = by_id("q")
    check("undo-after-its-screen-is-gone", moved == plain and B in now and now[B]["screen"] == plain, json.dumps(now.get(B, {}).get("screen")))
    close_overview()


def case_scales():
    """The workstation's layout (2026-12-13): an output at scale 1 at 0,72 and
    one at scale 1.25 at 1920,0. KWin gives a client on the 1.25 output a
    whole-number buffer scale of 2, so a surface without
    wp_fractional_scale_v1 and a viewport is drawn at 2x and scaled down
    (jagged text, uneven slices). The overview and its window pie are drawn
    by KWin itself per output, at that output's scale; the screen-reader list
    is the one client surface, bound to its output before it is made."""
    plain, scaled = workstation_outputs()
    if not scaled:
        return
    ids = setup()
    if not ids:
        return
    B = ids["Beta one"]
    m = mark()
    run_action({"type": "window.to-screen", "window": B, "screen": scaled})
    report_after("action", m, lambda d: d.get("type") == "window.to-screen")
    check("beta-on-the-1.25-output", wait(lambda: by_id("sc")[B]["screen"] == scaled, 3), "")
    run_action({"type": "window.activate", "window": B})
    time.sleep(0.4)

    # The overview: one view per output, each drawn at its output's scale.
    m = mark()
    dbus("ShowOverview", "string:timepiece")
    views = {}
    def both():
        for r in reports()[m:]:
            if r["event"] == "overview-view" and r["data"].get("screen"):
                views[r["data"]["screen"]] = r["data"]
        return len(views) >= 2
    wait(both, 5)
    info("views", json.dumps({k: {f: v.get(f) for f in ("dpr", "screenRect")} for k, v in views.items()}))
    sv, pv = views.get(scaled) or {}, views.get(plain) or {}
    check("overview-1.25-view-at-1.25", abs((sv.get("dpr") or 0) - 1.25) < 0.01, json.dumps(sv.get("dpr")))
    check("overview-1.25-view-logical-size", sv.get("screenRect") == [1920, 0, 1536, 864], json.dumps(sv.get("screenRect")))
    check("overview-plain-view-at-1", abs((pv.get("dpr") or 0) - 1) < 0.01 and pv.get("screenRect") == [0, 72, 1920, 1080],
          json.dumps([pv.get("dpr"), pv.get("screenRect")]))
    # The window pie on the 1.25 output, inside that output's view.
    pie = pie_on(sv, B, exact=False)
    sr = sv.get("screenRect") or [0, 0, 0, 0]
    inside = bool(pie) and sr[0] <= pie["center"][0] < sr[0] + sr[2] and sr[1] <= pie["center"][1] < sr[1] + sr[3]
    check("pie-on-the-1.25-output-at-1.25", inside and abs((pie or {}).get("dpr", 0) - 1.25) < 0.01,
          json.dumps({k: (pie or {}).get(k) for k in ("center", "dpr")}))
    fake("key", KEY["esc"], "sleep", 300)
    close_overview()

    # The screen-reader list: bound to the active output (the 1.25 one)
    # before its surface is made, and drawn at 1.25, not at 2.
    for launcher in ("/usr/lib/at-spi-bus-launcher", "/usr/libexec/at-spi-bus-launcher"):
        if os.path.exists(launcher):
            subprocess.Popen([launcher, "--launch-immediately"], stdout=APP_LOG, stderr=APP_LOG)
            break
    time.sleep(1)
    have = dbus("GetAll", "string:org.a11y.Status", dest="org.a11y.Bus", path="/org/a11y/bus", iface="org.freedesktop.DBus.Properties")
    if not have:
        info("reader list: no accessibility bus here; its check is skipped")
        return
    prop = "ScreenReaderEnabled" if "ScreenReaderEnabled" in have else "IsEnabled"
    dbus("Set", "string:org.a11y.Status", "string:" + prop, "variant:boolean:true",
         dest="org.a11y.Bus", path="/org/a11y/bus", iface="org.freedesktop.DBus.Properties")
    if not check("host-sees-the-screen-reader", wait(lambda: "true" in dbus("ScreenReader"), 5), ""):
        return
    time.sleep(0.5)
    m = mark()
    dbus("ShowOverview", "string:timepiece")
    surf = report_after("reader-surface", m, lambda d: d.get("when") == "settled", secs=4)
    check("reader-list-on-the-1.25-output-at-1.25", surf is not None and surf.get("screen") == scaled and abs(surf.get("dpr", 0) - 1.25) < 0.01,
          json.dumps(surf))
    fake("key", KEY["esc"], "sleep", 400)


def choose_tab(view, mode):
    """Clicks one of the overview's tabs; the view once it shows it."""
    x, y = centre([t for t in view["modes"] if t["mode"] == mode][0]["rect"])
    m = mark()
    fake("move", x, y, "sleep", 100, "click", "left", "sleep", 300)
    return report_after("overview-view", m, lambda d: d.get("mode") == mode and d.get("screen") == view["screen"])


def typed(text):
    return sum([["key", LETTER[c], "sleep", 40] for c in text], [])


def case_rename():
    """One click on a group's name edits it in place, wherever it shows
    (approved 2026-12-15): app stacks, tile sets, layers and a spread's
    heading; Enter or a click elsewhere keeps it, Esc the old one, and an
    empty field brings the automatic name back."""
    ids = setup(desktop_entries=True)
    if not ids:
        return
    A = [ids["Alpha one"], ids["Alpha two"]]

    def name_of(view, wid):
        c = cell_with(view, wid) if view else None
        return c["name"] if c else None

    def click_name(rect):
        m = mark()
        fake("move", rect[0] + 4, rect[1] + rect[3] // 2 + 1, "sleep", 60, "move", rect[0] + 10, rect[1] + rect[3] // 2, "sleep", 150, "click", "left", "sleep", 300)
        return report_after("overview-view", m, lambda d: d.get("renaming") and len(d.get("nameField", [])) == 4, secs=3)

    def settled(m, pred=lambda d: True):
        return report_after("overview-view", m, lambda d: not d.get("renaming") and len(d.get("cells", [])) > 0 and pred(d), secs=4)

    opened, view = open_overview("timepiece")
    view = report_after("overview-view", 0, lambda d: name_of(d, A[0]) == "Alpha", secs=4) or view
    rect = cell_with(view, A[0])["nameRect"]
    ed = click_name(rect)
    check("a-click-edits-the-name", ed is not None and ed["renaming"] == "app:" + ALPHA, json.dumps(ed and [ed["renaming"], ed["nameField"]]))
    if not ed:
        return
    f = ed["nameField"]
    check("the-field-is-in-place", abs(f[0] - rect[0]) < 30 and abs(f[1] - rect[1]) < 12, json.dumps([f, rect]))
    shot("rename")
    check("the-hint-names-the-automatic-name", "\u201cAlpha\u201d back" in ed["hint"], ed["hint"])
    m = mark()
    fake(*typed("work"), "key", 108, "sleep", 60, "key", KEY["enter"], "sleep", 500)  # Down stays in the field
    view = settled(m, lambda d: name_of(d, A[0]) == "work")
    check("enter-keeps-it", view is not None and overview_open() and name_of(view, ids["Beta one"]) == "Beta", json.dumps(name_of(view, A[0])))
    check("typing-a-name-filters-nothing", view is not None and view.get("filter", "") == "", json.dumps(view and view.get("filter")))

    # F2 on the aimed stack; Esc keeps the old name and the overview open.
    fake("key", 106, "sleep", 150, "key", 105, "sleep", 150)
    view = report_after("overview-view", 0) or view
    time.sleep(1)
    m = mark()
    fake("key", 60, "sleep", 300)
    ed = report_after("overview-view", m, lambda d: d.get("renaming"), secs=3)
    m = mark()
    fake(*typed("x"), "key", KEY["esc"], "sleep", 400)
    view = settled(m)
    check("f2-edits-esc-keeps-the-old-name", ed is not None and view is not None and overview_open() and sorted(c["name"] for c in view["cells"]) == ["Beta", "work"],
          json.dumps([ed and ed["renaming"], view and [c["name"] for c in view["cells"]]]))

    # A click elsewhere keeps the name, and does nothing more.
    ed = click_name(cell_with(view, ids["Beta one"])["nameRect"])
    m = mark()
    fake(*typed("docs"), "move", 20, 400, "sleep", 60, "click", "left", "sleep", 500)
    view = settled(m, lambda d: name_of(d, ids["Beta one"]) == "docs")
    check("a-click-elsewhere-keeps-it", view is not None and overview_open(), json.dumps(view and [c["name"] for c in view["cells"]]))
    if not view:
        return

    # A spread's heading, and an empty field: the automatic name is back.
    m = mark()
    x, y = centre(cell_with(view, A[0])["rect"])
    fake("move", x, y, "sleep", 100, "click", "left", "sleep", 400)
    view = report_after("overview-view", m, lambda d: len(d.get("spreadName", [])) == 4)
    ed = click_name(view["spreadName"]) if view else None
    check("a-spreads-heading-too", ed is not None and ed["renaming"] == "app:" + ALPHA, json.dumps(ed and ed["renaming"]))
    m = mark()
    fake("key", 14, "sleep", 60, "key", KEY["enter"], "sleep", 400)
    settled(m)
    m = mark()
    fake("key", KEY["esc"], "sleep", 500)  # out of the spread
    view = settled(m, lambda d: d.get("spread") == "")
    check("empty-brings-the-automatic-name-back", name_of(view, A[0]) == "Alpha", json.dumps(view and [c["name"] for c in view["cells"]]))
    close_overview()

    # A tile set's name belongs to exactly its windows.
    for t, side in (("Alpha one", "left"), ("Beta one", "right")):
        run_action({"type": "window.tile", "window": ids[t], "side": side})
        time.sleep(0.5)
    opened, view = open_overview("timepiece")
    view = choose_tab(view, "tile-sets")
    ed = click_name(cell_with(view, ids["Beta one"])["nameRect"])
    m = mark()
    fake(*typed("trip"), "key", KEY["enter"], "sleep", 500)
    view = settled(m, lambda d: name_of(d, ids["Beta one"]) == "trip")
    check("a-tile-set-too", view is not None and len(cell_with(view, ids["Beta one"])["windows"]) == 2, "")
    close_overview()
    run_action({"type": "window.minimize", "window": ids["Beta one"]})
    time.sleep(0.4)
    opened, view = open_overview("timepiece")
    apart = [c["name"] for c in view["cells"]]
    close_overview()
    run_action({"type": "window.activate", "window": ids["Beta one"]})
    time.sleep(0.4)
    opened, view = open_overview("timepiece")
    check("its-name-is-back-with-its-windows", "trip" not in apart and name_of(view, ids["Beta one"]) == "trip", json.dumps([apart, [c["name"] for c in view["cells"]]]))

    # A lone window's title is the window's: a click on it picks the window.
    view = choose_tab(view, "ungrouped")
    r = cell_with(view, ids["Alpha two"])["nameRect"]
    m = mark()
    fake("move", r[0] + 8, r[1] + r[3] // 2, "sleep", 150, "click", "left")
    closed = closed_after(m, "a-window-title-picks-the-window")
    check("a-window-title-picks-the-window", closed and not overview_open() and active_title() == "Alpha two", active_title())


def case_grouping():
    """Dragging in the overview (approved 2026-12-15): a group can be started
    from any tab and shows in Custom, where the other windows keep the stacks
    of the tab it came from; any card can be pulled out; Ctrl+Z undoes."""
    ids = setup(desktop_entries=True)
    if not ids:
        return
    GAMMA = "org.ticktock.test.gamma"
    start_window("Gamma one", GAMMA)
    ids["Gamma one"] = windows_by_title("g")["Gamma one"]["id"]
    A1, A2, B, G = ids["Alpha one"], ids["Alpha two"], ids["Beta one"], ids["Gamma one"]
    title = {v: k for k, v in ids.items()}

    def sets(view):
        return sorted(sorted(title[w] for w in c["windows"]) for c in view["cells"]) if view else None

    def now(m, pred=lambda d: True, secs=4):
        return report_after("overview-view", m, lambda d: len(d.get("cells", [])) > 0 and not d.get("drop") and pred(d), secs=secs)

    def latest(pred=lambda d: True, secs=4):
        """The layout as it is now, once it is settled and fits."""
        time.sleep(0.9)
        def last():
            vs = [r["data"] for r in reports() if r["event"] == "overview-view"]
            return vs[-1] if vs and len(vs[-1].get("cells", [])) > 0 and pred(vs[-1]) else None
        return wait(last, secs)

    def card(view, wid, title_bar=False):
        k = [k for c in view["cells"] for k in c["cards"] if k["window"] == wid][0]["painted"]
        return (k[0] + k[2] // 2, k[1] + (7 if title_bar else k[3] // 2))

    def empty(view):
        """A spot clear of every cell and of the slot."""
        cells = [c["rect"] for c in view["cells"]] + ([view["newSlot"]] if view.get("newSlot") else []) + [[0, 0, 1280, 70]]
        for y in range(740, 80, -20):
            for x in range(20, 1260, 40):
                if all(not (r[0] - 12 < x < r[0] + r[2] + 12 and r[1] - 12 < y < r[1] + r[3] + 12) for r in cells):
                    return (x, y)
        return (6, 300)

    def targets(m):
        return [r["data"]["label"] for r in reports()[m:] if r["event"] == "drop-target" and r["data"]["label"]]

    # By app: Gamma onto Beta. The label says what will happen; the overview
    # goes to Custom, the name is ready, and Alpha keeps its stack (Q11).
    opened, view = open_overview("timepiece")
    view = latest(lambda d: any(c["name"] == "Gamma" or c["name"] == "gamma" for c in d["cells"])) or view
    check("by-app-first", view["mode"] == "app" and sets(view) == [["Alpha one", "Alpha two"], ["Beta one"], ["Gamma one"]], json.dumps(sets(view)))
    m = mark()
    drag(card(view, G), card(view, B))
    v = now(m, lambda d: d["mode"] == "custom")
    check("a-group-from-by-app-opens-custom", sets(v) == [["Alpha one", "Alpha two"], ["Beta one", "Gamma one"]], json.dumps(sets(v)))
    check("the-label-named-the-drop", any(l.startswith("New group with ") for l in targets(m)), json.dumps(targets(m)))
    check("its-name-is-ready", v is not None and v["renaming"] == "custom:New group", json.dumps(v and v["renaming"]))
    # Ctrl+Z with nothing typed: the group and the tab are back.
    m = mark()
    fake("keydown", 29, "sleep", 60, "key", 44, "sleep", 60, "keyup", 29, "sleep", 500)
    v = now(m, lambda d: d["mode"] == "app")
    check("undo-goes-back-to-by-app", sets(v) == [["Alpha one", "Alpha two"], ["Beta one"], ["Gamma one"]] and v["renaming"] == "", json.dumps(sets(v)))
    if not v:
        return

    # Dropping on a stack takes the whole stack (Q4).
    m = mark()
    drag(card(v, B), card(v, A2 if cell_with(v, A1)["windows"][0] == A2 else A1), picture="drag-onto-a-stack")
    v = now(m, lambda d: d["mode"] == "custom")
    check("the-whole-stack-joins", sets(v) == [["Alpha one", "Alpha two", "Beta one"], ["Gamma one"]] and any(l.endswith("(2)") for l in targets(m)), json.dumps([sets(v), targets(m)]))
    m = mark()
    fake(*typed("trip"), "key", KEY["enter"], "sleep", 500)
    v = now(m, lambda d: any(c["name"] == "trip" for c in d["cells"]))
    shot("grouping")

    # Any card comes out, also one at the back by its title bar.
    trip = [c for c in v["cells"] if c["name"] == "trip"][0]
    back = trip["windows"][-1]
    m = mark()
    drag(card(v, back, title_bar=True), empty(v), steps=10, picture="drag-out")
    d = report_after("pulled-out", m)
    v = now(m, lambda d: any(c["name"] == "trip" and len(c["windows"]) == 2 for c in d["cells"]))
    check("a-back-card-comes-out", d is not None and d["window"] == back and v is not None and "On its own" in targets(m), json.dumps([d, targets(m)]))
    shot("taken-out")
    check("a-note-offers-the-undo", v is not None and v["note"].endswith("taken out \u00b7 Ctrl+Z undoes"), json.dumps(v and v["note"]))
    # Down to one window: a typed name keeps the group (Q7).
    two = [c for c in v["cells"] if c["name"] == "trip"][0]["windows"]
    m = mark()
    drag(card(v, two[0]), empty(v), steps=10)
    v = now(m, lambda d: any(c["name"] == "trip" and len(c["windows"]) == 1 for c in d["cells"]))
    check("a-named-group-waits-with-one", v is not None, json.dumps(sets(v)))
    m = mark()
    for _ in range(2):
        fake("keydown", 29, "sleep", 60, "key", 44, "sleep", 60, "keyup", 29, "sleep", 400)
    v = now(m, lambda d: any(c["name"] == "trip" and len(c["windows"]) == 3 for c in d["cells"]))
    check("undo-step-by-step", v is not None, json.dumps(sets(v)))
    # An unnamed one ends (Q7).
    m = mark()
    drag(card(v, G), empty(v))  # alone already: nothing to leave
    check("a-lone-window-has-nothing-to-leave", report_after("pulled-out", m, secs=0.5) is None, "")
    v = latest() or v
    m = mark()
    drag(card(v, back, title_bar=True), card(v, G), steps=10)
    v = now(m, lambda d: any(sorted(c["windows"]) == sorted([back, G]) for c in d["cells"]))
    fake("key", KEY["esc"], "sleep", 400)
    v = latest(lambda d: not d["renaming"]) or v
    m = mark()
    pair = [c for c in v["cells"] if sorted(c["windows"]) == sorted([back, G])]
    if pair:
        drag(card(v, pair[0]["windows"][0]), empty(v), steps=10)
    v = now(m, lambda d: not any(c["name"] == "New group" for c in d["cells"]))
    check("an-unnamed-group-ends", bool(pair) and v is not None, json.dumps(v and [c["name"] for c in v["cells"]]))
    # Esc during a drag: nothing changes.
    m = mark()
    p, q = card(v, G), empty(v)
    fake("move", *p, "sleep", 100, "down", "left", "sleep", 100, "move", p[0] + 40, p[1], "sleep", 60, "move", *q, "sleep", 150,
         "key", KEY["esc"], "sleep", 200, "up", "left", "sleep", 400)
    check("esc-cancels-a-drag", overview_open() and report_after("pulled-out", m, secs=0.5) is None and report_after("regrouped", m, secs=0.1) is None, "")
    close_overview()

    # A window opens during a drag: the drop still counts. The one in hand
    # closes: nothing is left hanging.
    opened, view = open_overview("timepiece")
    v = latest() or view
    p = card(v, G)
    fake("move", *p, "sleep", 100, "down", "left", "sleep", 100, "move", p[0] + 30, p[1], "sleep", 60, "move", p[0] + 60, p[1] + 20, "sleep", 100)
    start_window("Late one", GAMMA)
    late = windows_by_title("late").get("Late one", {}).get("id")
    title[late] = "Late one"
    q = card(v, A1)
    m = mark()
    fake("move", q[0] - 20, q[1], "sleep", 80, "move", *q, "sleep", 200, "up", "left", "sleep", 700)
    check("a-window-opening-does-not-break-a-drag", report_after("regrouped", m) is not None, "")
    fake("key", KEY["esc"], "sleep", 400)
    v = latest(lambda d: any(late in c["windows"] for c in d["cells"]))
    check("and-shows-up-after-it", v is not None, "")
    if v:
        c = cell_with(v, late)
        p = card(v, late, title_bar=c["windows"][0] != late)
        fake("move", *p, "sleep", 100, "down", "left", "sleep", 100, "move", p[0] + 30, p[1], "sleep", 60, "move", p[0] + 60, p[1] + 20, "sleep", 100)
        run_action({"type": "window.close", "window": late})
        time.sleep(0.8)
        m = mark()
        fake("move", 40, 300, "sleep", 100, "up", "left", "sleep", 500)
        v = latest(lambda d: d["drag"] == [] and not any(late in c["windows"] for c in d["cells"]))
        check("the-window-in-hand-closing-ends-the-drag", v is not None and report_after("pulled-out", m, secs=0.3) is None, "")
    for _ in range(3):
        fake("keydown", 29, "sleep", 60, "key", 44, "sleep", 60, "keyup", 29, "sleep", 300)
    close_overview()

    # By app again: out of the app's stack and back (point 4).
    opened, view = open_overview("timepiece")
    check("custom-stays-chosen", view["mode"] == "custom", view["mode"])
    v = choose_tab(view, "app")
    v = latest(lambda d: d["mode"] == "app" and len(d["cells"]) == 3) or v
    out = cell_with(v, A1)["windows"][1]
    m = mark()
    drag(card(v, out, title_bar=True), empty(v), steps=10)
    v = now(m, lambda d: len(d["cells"]) == 4)
    c = cell_with(v, out) if v else None
    check("out-of-an-app-stack-it-stands-apart", c is not None and c["note"] == "set apart" and len(c["windows"]) == 1, json.dumps(c and c["note"]))
    m = mark()
    drag(card(v, out), card(v, A1 if out == A2 else A2), steps=10)
    v = now(m, lambda d: len(d["cells"]) == 3)
    check("and-goes-back", v is not None and report_after("put-back", m) is not None and "Back to Alpha" in targets(m), json.dumps(targets(m)))

    # A spread: onto the window beside it, just those two.
    start_window("Alpha three", ALPHA)
    ids["Alpha three"] = windows_by_title("3")["Alpha three"]["id"]
    title[ids["Alpha three"]] = "Alpha three"
    time.sleep(1)
    v = latest(lambda d: len(cell_with(d, A1)["windows"]) == 3) or v
    m = mark()
    x, y = card(v, cell_with(v, A1)["windows"][0])
    fake("move", x, y, "sleep", 100, "click", "left", "sleep", 900)
    v = now(m, lambda d: d.get("spread") and len(d["cells"]) == 3)
    m = mark()
    drag(card(v, A1), card(v, A2), steps=8, picture="drag-in-a-spread")
    v = now(m, lambda d: d["mode"] == "custom" and not d["spread"])
    check("from-a-spread-just-those-two", v is not None and ["Alpha one", "Alpha two"] in sets(v) and ["Alpha three"] in sets(v), json.dumps(sets(v)))
    fake("key", KEY["esc"], "sleep", 400)

    # Out of a spread: let go in the row of small stacks, beside them.
    v = choose_tab(v, "app")
    v = latest(lambda d: d["mode"] == "app" and len(d["cells"]) == 3) or v
    m = mark()
    x, y = card(v, cell_with(v, A1)["windows"][0])
    fake("move", x, y, "sleep", 100, "click", "left", "sleep", 900)
    v = now(m, lambda d: d.get("spread") and len(d["cells"]) == 3)
    m = mark()
    drag(card(v, A1), card(v, A1) and (640, 130), steps=6)  # higher up: nothing
    check("higher-up-in-a-spread-it-goes-back", report_after("pulled-out", m, secs=0.6) is None, "")
    m = mark()
    drag(card(v, A1), (80, 690), steps=8)
    d = report_after("pulled-out", m)
    check("out-of-a-spread", d is not None and d["window"] == A1 and d["apart"] == "app", json.dumps(d))
    fake("key", KEY["esc"], "sleep", 500)
    v = latest() or v
    # Touch: press and move drags; press and hold is still the pie.
    v = choose_tab(v, "ungrouped")
    v = latest(lambda d: d["mode"] == "ungrouped" and len(d["cells"]) == 5) or v
    p, q = card(v, G), card(v, B)
    m = mark()
    seq = ["touch-down", 1, *p, "touch-frame", "sleep", 80]
    for i in range(1, 9):
        seq += ["touch-move", 1, p[0] + (q[0] - p[0]) * i // 8, p[1] + (q[1] - p[1]) * i // 8, "touch-frame", "sleep", 40]
    fake(*seq, "sleep", 100, "touch-up", 1, "touch-frame", "sleep", 600)
    v = now(m, lambda d: d["mode"] == "custom")
    check("a-touch-drag-groups-too", v is not None and ["Beta one", "Gamma one"] in sets(v), json.dumps(sets(v)))
    close_overview()


def case_apart():
    """A window pulled out of a tile set stays tiled and stands apart in the
    overview (approved 2026-12-15), until it goes back, is tiled again,
    untiled or maximized, changes screen, or closes."""
    ids = setup()
    if not ids:
        return
    A, B = ids["Alpha one"], ids["Beta one"]

    def tile(t, side):
        run_action({"type": "window.tile", "window": ids[t], "side": side})
        time.sleep(0.5)

    def in_set():
        return sorted(by_id("set")[A]["tileSet"]) == sorted([A, B])

    def view_now(m=0, pred=lambda d: True):
        return report_after("overview-view", m, lambda d: len(d.get("cells", [])) > 0 and not d.get("drop") and pred(d), secs=4)

    def painted(view, wid):
        return centre([k for c in view["cells"] for k in c["cards"] if k["window"] == wid][0]["painted"])

    def pull():
        """B out of its set, by dragging it to empty space."""
        opened, view = open_overview("timepiece")
        if view["mode"] != "tile-sets":
            view = choose_tab(view, "tile-sets")
        m = mark()
        drag(painted(view, B), (30, 400), steps=10, picture="drag-out-of-a-set")
        return m, view_now(m, lambda d: any(c["windows"] == [B] and c["note"] == "set apart" for c in d["cells"]))

    tile("Alpha one", "left")
    tile("Beta one", "right")
    check("a-set-first", in_set(), "")
    was = by_id("g")[B]
    m, v = pull()
    labels = [r["data"]["label"] for r in reports()[m:] if r["event"] == "drop-target"]
    check("the-label-says-it-stays-tiled", "On its own \u00b7 stays tiled" in labels, json.dumps(labels))
    ws = by_id("after")
    check("it-stays-tiled-where-it-is", v is not None and ws[B]["tiled"] and ws[B]["geometry"] == was["geometry"] and ws[A]["tiled"], json.dumps([was["geometry"], ws[B]["geometry"]]))
    check("a-layer-of-its-own", v is not None and any(c["windows"] == [A] and len(c["windows"]) == 1 for c in v["cells"]) and not in_set(), json.dumps(v and [[c["windows"], c["note"]] for c in v["cells"]]))
    shot("apart")
    # Picking its old partner no longer brings it along.
    run_action({"type": "window.activate", "window": ids["Alpha two"]})
    close_overview()
    run_action({"type": "window.minimize", "window": A})
    run_action({"type": "window.minimize", "window": B})
    time.sleep(0.4)
    run_action({"type": "window.restore-tile-set", "window": A})
    time.sleep(0.5)
    ws = by_id("restored")
    check("its-old-set-comes-back-without-it", not ws[A]["minimized"] and ws[B]["minimized"], "")
    # The mark outlasts minimizing, closing the overview and another desktop.
    run_action({"type": "window.activate", "window": B})
    time.sleep(0.4)
    for a in ("Switch to Next Desktop", "Switch to Previous Desktop"):
        kwin_shortcut(a)
        time.sleep(0.4)
    check("the-mark-stays", not in_set(), "")
    # Dropped on its old partner: back in the set.
    m0 = mark()
    opened, view = open_overview("timepiece")
    view = view_now(m0, lambda d: any(c["note"] == "set apart" for c in d["cells"])) or view
    m = mark()
    drag(painted(view, B), painted(view, A), steps=10)
    labels = [r["data"]["label"] for r in reports()[m:] if r["event"] == "drop-target"]
    check("dropped-back-on-its-set", report_after("put-back", m) is not None and wait(in_set, 3) and any(l.startswith("Back to ") for l in labels), json.dumps(labels))
    close_overview()

    # What ends it: tiling again, maximizing.
    def ends(name, act):
        pull()
        close_overview()
        apart = not in_set()
        act()
        time.sleep(0.6)
        tile("Beta one", "left")
        tile("Beta one", "right")
        check(name, apart and bool(wait(in_set, 3)), json.dumps(by_id("e")[B]["geometry"]))
    # A small window behind a tall one still peeks out, to be grabbed there.
    run_action({"type": "window.activate", "window": ids["Alpha two"]})
    run_action({"type": "window.activate", "window": A})
    time.sleep(0.4)
    opened, view = open_overview("timepiece")
    view = choose_tab(view, "app") if view["mode"] != "app" else view
    run_action({"type": "window.minimize", "window": B})
    close_overview()
    opened, view = open_overview("timepiece")
    cell = cell_with(view, A)
    k = [k["painted"] for k in cell["cards"]]
    check("a-back-card-of-another-shape-peeks-out", len(k) == 2 and k[1][1] <= k[0][1] - 8, json.dumps(k))
    close_overview()
    run_action({"type": "window.activate", "window": B})
    time.sleep(0.4)
    opened, view = open_overview("timepiece")
    choose_tab(view, "tile-sets")
    close_overview()
    ends("tiling-again-ends-it", lambda: None)
    ends("maximizing-ends-it", lambda: (run_action({"type": "window.maximize", "window": B}), time.sleep(0.4), run_action({"type": "window.maximize", "window": B})))


def case_layers():
    """The Tile sets tab shows the workspace's layers, top first (approved
    2026-12-15): tiled windows seen together share one, a covered one lies
    below, floating and maximized windows are their own. With half, quarter
    and KWin's custom tiles."""
    start_host()
    names = ("Docs", "Build", "Notes", "Paper", "Calc", "Photos")
    for i, t in enumerate(names):
        start_window(t, ALPHA if i % 2 == 0 else BETA)
    ids = {t: w["id"] for t, w in windows_by_title("layers").items()}
    if not check("six-windows", sorted(ids) == sorted(names), json.dumps(sorted(ids))):
        return
    title = {v: k for k, v in ids.items()}

    def act(type_, name, **args):
        m = mark()
        run_action(dict(type=type_, window=ids[name], **args))
        report_after("action", m, lambda d: d.get("type") == type_)
        time.sleep(0.3)

    def pile(tab="tile-sets"):
        """The tab's cells: (number, titles, note), in the order reported."""
        opened, view = open_overview("timepiece")
        if view and view["mode"] != tab:
            view = choose_tab(view, tab)
        cells = view["cells"] if view else []
        return view, [(c["layer"], sorted(title[w] for w in c["windows"]), c["note"]) for c in cells]

    def expect(name, want, tab="tile-sets"):
        view, got = pile(tab)
        check(name, got == want, json.dumps(got))
        return view

    for t, side in (("Docs", "left"), ("Build", "right"), ("Notes", "left"), ("Paper", "right")):
        act("window.tile", t, side=side)
    act("window.minimize", "Photos")
    act("window.activate", "Calc")
    view = expect("layers-top-first", [(1, ["Calc"], "floating"), (2, ["Notes", "Paper"], "2 windows"),
                                       (3, ["Build", "Docs"], "covered"), (4, ["Photos"], "minimized")])
    if not view:
        return
    cells = view["cells"]
    # Cells are centred in their row.
    order = sorted(cells, key=lambda c: (round((c["rect"][1] + c["rect"][3] / 2) / 50), c["rect"][0]))
    check("numbers-read-left-to-right", [c["layer"] for c in order] == [1, 2, 3, 4], json.dumps([[c["layer"], c["rect"]] for c in cells]))
    frames = [c["frame"] for c in cells]
    check("every-layer-has-a-frame", all(len(f) == 4 and f[2] > 20 for f in frames), json.dumps(frames))
    apart = all(a is b or a[0] + a[2] <= b[0] or b[0] + b[2] <= a[0] or a[1] + a[3] <= b[1] or b[1] + b[3] <= a[1] for a in frames for b in frames)
    check("frames-do-not-overlap", apart, json.dumps(frames))
    shot("layers")

    # Picking a layer raises that layer only, also over the floating window.
    c = [c for c in cells if c["layer"] == 3][0]
    x, y = centre(c["frame"])
    m = mark()
    fake("move", x - 30, y, "sleep", 150, "click", "left")
    closed_after(m, "picked-layer-on-top")
    ws = windows_by_title("picked")
    up = sorted((t for t in names), key=lambda t: -ws[t]["stackingOrder"])
    check("picked-layer-on-top", not overview_open() and sorted(up[:2]) == ["Build", "Docs"] and up[2] == "Calc", json.dumps(up))
    check("picked-layer-alone", ws["Photos"]["minimized"] and sorted(title[i] for i in ws["Docs"]["tileSet"]) == ["Build", "Docs"], "")
    expect("others-keep-their-order", [(1, ["Build", "Docs"], "2 windows"), (2, ["Calc"], "floating"), (3, ["Notes", "Paper"], "covered"), (4, ["Photos"], "minimized")])
    close_overview()

    # A quarter over a half: partly covered is covered (D).
    act("window.tile", "Calc", side="top-left")
    expect("quarter-tile", [(1, ["Build", "Calc"], "2 windows"), (2, ["Docs", "Paper"], "covered"), (3, ["Notes"], "covered"), (4, ["Photos"], "minimized")])
    close_overview()
    act("window.tile", "Photos", side="bottom-left")
    expect("two-quarters-and-a-half", [(1, ["Build", "Calc", "Photos"], "3 windows"), (2, ["Docs", "Paper"], "covered"), (3, ["Notes"], "covered")])
    close_overview()
    # By app keeps only the layers of two or more as groups (Q17).
    _, got = pile("app")
    sets = sorted(g[1] for g in got if len(g[1]) > 1)
    check("by-app-shows-sets-of-two-or-more", ["Build", "Calc", "Photos"] in sets and ["Docs", "Paper"] in sets and all(g[0] == 0 for g in got), json.dumps(got))
    close_overview()

    # Maximized: its own layer, splitting nothing (I), whether it was tiled
    # before or not.
    act("window.maximize", "Docs")
    act("window.activate", "Docs")
    expect("maximized", [(1, ["Docs"], ""), (2, ["Build", "Calc", "Photos"], "3 windows"), (3, ["Notes", "Paper"], "covered")])
    close_overview()
    act("window.maximize", "Docs")

    # KWin's custom tiles (Meta+T): side by side, then one over the other.
    for t in ("Calc", "Photos", "Build", "Docs"):
        act("window.minimize", t)
    # Each probe must have put its window in a tile: when it failed (KWin
    # 6.9 removed the tilingForScreen() it used), the windows stayed where an
    # earlier step left them, side by side, and the first check below passed
    # on its own.
    for t, i in (("Notes", 0), ("Paper", 1)):
        m = mark()
        run_action({"type": "probe.custom-tile", "window": ids[t], "index": i})
        r = report_after("custom-tile", m)
        info("custom tile", json.dumps(r))
        check("custom-tile-" + t.lower(), bool(r) and r.get("tiled") is True, json.dumps(r))
        time.sleep(0.4)
    _, got = pile()
    info("custom", json.dumps(got), json.dumps({t: w["geometry"] for t, w in windows_by_title("custom").items()}))
    check("custom-tiles-share-a-layer", got[:1] == [(1, ["Notes", "Paper"], "2 windows")], json.dumps(got))
    close_overview()
    run_action({"type": "probe.custom-tile", "window": ids["Paper"], "index": 0})
    time.sleep(0.4)
    _, got = pile()
    check("custom-tile-covered", sorted(g[1] for g in got[:2]) == [["Notes"], ["Paper"]] and sorted(g[2] for g in got[:2]) == ["", "covered"], json.dumps(got))
    close_overview()


def case_appnames():
    """Group labels are the apps' names from their desktop entries, looked up
    by org.ticktock.Windows (KWin scripting has none)."""
    ids = setup(desktop_entries=True)
    if not ids:
        return
    raw = dbus("AppNames", "string:" + json.dumps([ALPHA, BETA, "org.ticktock.test.none"]))
    try:
        names = json.loads(raw)
    except ValueError:
        names = None
    check("host-looks-names-up", names == {ALPHA: "Alpha", BETA: "Beta"}, raw)
    m = mark()
    opened, _ = open_overview("timepiece")
    view = report_after("overview-view", m, lambda d: {c["name"] for c in d.get("cells", [])} == {"Alpha", "Beta"})
    check("overview-labels", view is not None, json.dumps(report_after("overview-view", m))[:300])
    close_overview()
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 600, "keyup", KEY["alt"], "sleep", 300)
    d = report_after("deck-groups", m, lambda d: len(d.get("groups", [])) > 0)
    check("deck-labels", d is not None and {g["name"] for g in d["groups"]} == {"Alpha", "Beta"}, json.dumps(d)[:300])

EMBER_ACCENT = "#ffb23f"  # tick-tock-themes' themes/ember
BLUE_ACCENT = "#3fa9ff"  # a version 3 theme: Ember with a blue accent (theme-format.md)


def themes_know(key):
    """Whether the themes module in use reads a theme key: an older one ignores
    it, and the overview keeps its fallback."""
    folders = [p for p in os.environ.get("QML_IMPORT_PATH", "").split(":") if p]
    for tool in ("qtpaths6", "qtpaths", "/usr/lib/qt6/bin/qtpaths"):
        try:
            folders.append(subprocess.run([tool, "--query", "QT_INSTALL_QML"], capture_output=True, text=True, timeout=5).stdout.strip())
            break
        except OSError:
            pass
    for f in folders:
        d = os.path.join(f, "org", "ticktock", "themes")
        if os.path.isdir(d):
            return any(key.encode() in open(os.path.join(d, n), "rb").read() for n in os.listdir(d) if n.endswith(".so"))
    return False


def case_theme():
    """The overview's and the deck's colors come from the active theme and
    follow it (tick-tock-themes' ActiveTheme)."""
    ids = setup()
    if not ids:
        return
    opened, view = open_overview("timepiece")
    look = (view or {}).get("look", {})
    check("themed", look.get("themed") is True, json.dumps(look))
    check("ember-accent", look.get("accent") == EMBER_ACCENT, json.dumps(look))
    close_overview()
    folder = os.path.join(H, "blue-ember")
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "theme.json"), "w") as f:
        json.dump({"format": "org.ticktock.theme", "version": 3, "id": "org.example.blue-ember",
                   "name": "Blue Ember", "colors": {"accent": BLUE_ACCENT}, "overview": {"handBadge": "#40e0d0"}}, f)
    m = mark()
    run_action({"type": "probe.theme", "tag": "blue", "source": folder})
    t = report_after("theme", m, lambda d: d.get("tag") == "blue")
    check("source-switches", t is not None and t.get("accent") == BLUE_ACCENT, json.dumps(t))
    opened, view = open_overview("timepiece")
    look = (view or {}).get("look", {})
    check("overview-follows-the-theme", look.get("accent") == BLUE_ACCENT, json.dumps(look))
    close_overview()
    # A group made by hand has the theme's own badge color (themes#144), or
    # the fallback where the themes module does not know it.
    known = themes_know("handBadge")
    info("themes know handBadge:", known)
    run_action({"type": "window.join-group", "window": ids["Beta one"], "target": "app:" + ALPHA})
    time.sleep(0.5)
    opened, view = open_overview("timepiece")
    c = cell_with(view, ids["Beta one"]) if view else None
    check("the-hand-made-badge-is-the-themes", c is not None and len(c["windows"]) == 3 and c["badge"] == ("#40e0d0" if known else "#c79bff"), json.dumps(c and [c["key"], c["badge"]]))
    close_overview()
    run_action({"type": "probe.theme", "source": ""})
    opened, view = open_overview("timepiece")
    check("back-to-ember", (view or {}).get("look", {}).get("accent") == EMBER_ACCENT, json.dumps((view or {}).get("look")))
    close_overview()


def case_keys():
    """The overview from the keyboard: the arrows aim in reading order, typing
    aims the first match and skips dimmed groups, Enter picks, and in a spread
    the arrows and Enter act on the spread windows."""
    ids = setup()
    if not ids:
        return
    A1, A2, B = ids["Alpha one"], ids["Alpha two"], ids["Beta one"]
    RIGHT, LEFT, BK, EK, TK, XK, ZK = 106, 105, 48, 18, 20, 45, 44  # evdev key codes

    def view_after(m, pred, secs=3):
        return report_after("overview-view", m, lambda d: len(d.get("cells", [])) > 0 and pred(d), secs=secs)

    # IN-17: Enter picks on its release, and only after a press made in the
    # overview; one held down while it opens picks nothing.
    fake("keydown", KEY["enter"], "sleep", 100)
    m = mark()
    dbus("ShowOverview", "string:timepiece")
    view_after(m, lambda d: d.get("aimed", "") != "")
    fake("keyup", KEY["enter"], "sleep", 500)
    check("enter-held-while-opening-does-not-pick", overview_open(), "")
    close_overview()

    m = mark()
    dbus("ShowOverview", "string:timepiece")
    v = view_after(m, lambda d: d.get("aimed", "") != "")
    order = [c["key"] for c in sorted(v["cells"], key=lambda c: (c["rect"][1], c["rect"][0]))] if v else []
    check("first-aim-is-first-in-reading-order", v is not None and order and v["aimed"] == order[0], json.dumps([v and v.get("aimed"), order]))
    m = mark()
    fake("key", RIGHT, "sleep", 300)
    v2 = view_after(m, lambda d: d.get("aimed") != (v or {}).get("aimed"))
    check("right-aims-the-next", v2 is not None and len(order) > 1 and v2["aimed"] == order[1], json.dumps(v2 and v2.get("aimed")))
    m = mark()
    fake("key", RIGHT, "sleep", 300, "key", LEFT, "sleep", 300)
    v3 = view_after(m, lambda d: d.get("aimed") == order[0], secs=2) if order else None
    check("left-aims-back", v3 is not None, "")
    # W-13: Shift+F10, like Menu, opens the aimed cell's pie on that cell, and
    # W-20: the hint says what the pie wants.
    if v3:
        aimed = [c for c in v3["cells"] if c["key"] == v3["aimed"]][0]
        m = mark()
        fake("keydown", KEY["shift"], "sleep", 50, "key", 68, "sleep", 50, "keyup", KEY["shift"], "sleep", 500)
        pie = report_after("window-pie-opened", m)
        cx, cy = (pie or {}).get("center", [-1, -1])
        r = aimed["rect"]
        check("shift-f10-opens-the-pie-on-the-aimed-cell", pie is not None and r[0] <= cx <= r[0] + r[2] and r[1] <= cy <= r[1] + r[3],
              json.dumps([pie and pie.get("center"), r]))
        hint = view_after(m, lambda d: d.get("hint", "").startswith("Pick"), secs=2)
        check("hint-while-the-pie-is-open", hint is not None, "")
        m = mark()
        fake("key", KEY["esc"], "sleep", 400)
        report_after("window-pie-gone", m, secs=3)
    # Typing "bet" aims Beta's group; Enter switches to Beta one.
    m = mark()
    fake("key", BK, "sleep", 80, "key", EK, "sleep", 80, "key", TK, "sleep", 300)
    v4 = view_after(m, lambda d: B in next((c["windows"] for c in d["cells"] if c["key"] == d.get("aimed")), []))
    check("typing-aims-the-match", v4 is not None, "")
    m = mark()
    fake("key", LEFT, "sleep", 200, "key", RIGHT, "sleep", 300)  # Beta is the only match: the aim stays
    moved = report_after("overview-view", m, lambda d: B not in next((c["windows"] for c in d["cells"] if c["key"] == d.get("aimed")), [B]), secs=1)
    check("arrows-skip-dimmed-groups", moved is None, json.dumps(moved and moved.get("aimed")))
    m = mark()
    fake("key", KEY["enter"])
    closed = closed_after(m, "enter-picks-the-match")
    check("enter-picks-the-match", closed and active_title() == "Beta one" and not overview_open(), active_title())
    # No match: Enter does nothing.
    m = mark()
    dbus("ShowOverview", "string:timepiece")
    view_after(m, lambda d: True)
    fake("key", ZK, "sleep", 80, "key", XK, "sleep", 80, "key", ZK, "sleep", 300, "key", KEY["enter"], "sleep", 400)
    check("enter-without-a-match-stays", overview_open() and active_title() == "Beta one", active_title())
    # Esc clears the filter; a click on the Alpha group spreads it, and the
    # arrows then aim its windows.
    m = mark()
    fake("key", KEY["esc"], "sleep", 400)
    v = view_after(m, lambda d: True, secs=2)
    alpha = [c for c in (v or {}).get("cells", []) if A1 in c["windows"]]
    if alpha:
        x, y = centre(alpha[0]["rect"])
        m = mark()
        fake("move", x, y, "sleep", 100, "click", "left", "sleep", 500)
        sp = view_after(m, lambda d: d.get("spread", "") != "" and d.get("aimed", "").startswith("window:"))
        check("spread-aims-a-window", sp is not None, json.dumps(sp and sp.get("aimed")))
        if sp:
            m = mark()
            fake("key", RIGHT, "sleep", 300)
            sp2 = view_after(m, lambda d: d.get("aimed") != sp["aimed"] and d.get("aimed", "").startswith("window:"))
            target = (sp2 or sp)["aimed"][7:]
            m = mark()
            fake("key", KEY["enter"])
            closed = closed_after(m, "enter-in-a-spread-switches")
            ws = by_id("k")
            active = [i for i, w in ws.items() if w.get("active")]
            still_open = overview_open()
            # The detail: the aimed window, the active one(s), and whether the
            # overview is still open (the aim's "window:" key alone said little).
            check("enter-in-a-spread-switches", sp2 is not None and closed and active == [target] and not still_open,
                  json.dumps({"aimed": target, "active": active, "open": still_open}))
            check("other-groups-heading-with-other-groups", sp.get("otherGroupsHeading") is True, "")
    else:
        check("spread-aims-a-window", False, "no Alpha cell")

    # W-13: Up and Down move between rows (Ungrouped, six windows: two rows).
    for i, t in enumerate(("Gamma one", "Gamma two", "Gamma three")):
        start_window(t, "org.ticktock.test.gamma")
    _, v = open_overview("timepiece")
    mode = [x for x in (v or {}).get("modes", []) if x["mode"] == "ungrouped"]
    if mode:
        m = mark()
        x, y = centre(mode[0]["rect"])
        fake("move", x, y, "sleep", 100, "click", "left", "sleep", 600)
        v = view_after(m, lambda d: d.get("mode") == "ungrouped" and len(d["cells"]) == 6 and d.get("aimed", "") != "")
    rows = {}
    for c in sorted((v or {}).get("cells", []), key=lambda c: c["rect"][1] + c["rect"][3] / 2):
        cy = c["rect"][1] + c["rect"][3] / 2
        key = next((k for k in rows if abs(k - cy) < c["rect"][3] / 2), cy)
        rows.setdefault(key, []).append(c)
    info("rows", json.dumps({k: [c["name"] for c in r] for k, r in rows.items()}))
    if v and len(rows) >= 2:
        first_row = rows[min(rows)]
        second_row = rows[sorted(rows)[1]]
        # Up first: the aim is then in the top row, whichever it started in.
        m = mark()
        fake("key", 103, "sleep", 300)
        v = view_after(m, lambda d: d.get("aimed") in [c["key"] for c in first_row], secs=2) or v
        at = [c for c in v["cells"] if c["key"] == v["aimed"]][0]
        at = next((c for c in first_row if c["key"] == at["key"]), at)
        m = mark()
        fake("key", 108, "sleep", 300)  # Down
        d = view_after(m, lambda d: d.get("aimed") != v["aimed"], secs=2)
        below = [c for c in (d or {}).get("cells", []) if c["key"] == (d or {}).get("aimed")]
        ax = at["rect"][0] + at["rect"][2] / 2
        nearest = min(second_row, key=lambda c: abs(c["rect"][0] + c["rect"][2] / 2 - ax))
        check("down-moves-to-the-next-row", at in first_row and bool(below) and below[0]["key"] == nearest["key"],
              json.dumps([at["name"], below and below[0]["name"], nearest["name"]]))
        m = mark()
        fake("key", 103, "sleep", 300)  # Up
        d = view_after(m, lambda d: d.get("aimed") == at["key"], secs=2)
        check("up-moves-back", d is not None, "")
        # W-14: moving the pointer over a cell aims it.
        far = second_row[-1]
        m = mark()
        x, y = centre(far["rect"])
        fake("move", x - 10, y - 10, "sleep", 100, "move", x, y, "sleep", 400)
        d = view_after(m, lambda d: d.get("aimed") == far["key"], secs=2)
        check("hover-aims", d is not None, far["name"])
    else:
        check("two-rows", False, json.dumps(rows and list(rows)))
    close_overview()

    # W-24: a spread with no other group has no "OTHER GROUPS" heading.
    for t in ("Beta one", "Gamma one", "Gamma two", "Gamma three"):
        run_action({"type": "window.close", "window": windows_by_title("t").get(t, {}).get("id", "")})
    time.sleep(0.8)
    _, v = open_overview("timepiece")
    mode = [x for x in (v or {}).get("modes", []) if x["mode"] == "app"]
    if mode:  # the mode stays Ungrouped from above
        m = mark()
        x, y = centre(mode[0]["rect"])
        fake("move", x, y, "sleep", 100, "click", "left", "sleep", 600)
        v = view_after(m, lambda d: d.get("mode") == "app", secs=3) or v
    alpha = [c for c in (v or {}).get("cells", []) if A1 in c["windows"]]
    if alpha and len(v["cells"]) == 1:
        x, y = centre(alpha[0]["rect"])
        m = mark()
        fake("move", x, y, "sleep", 100, "click", "left", "sleep", 600)
        sp = view_after(m, lambda d: d.get("spread", "") != "")
        check("no-other-groups-no-heading", sp is not None and sp.get("otherGroupsHeading") is False, "")
    else:
        check("no-other-groups-no-heading", False, json.dumps(v and [c["name"] for c in v["cells"]]))


def case_fallback():
    """Without Tick-Tock's QML modules the overview still works and reports the pie request."""
    ids = setup()
    if not ids:
        return
    opened, view = open_overview("timepiece")
    check("overview-opens", opened is not None and view is not None)
    m = mark()
    fake("key", KEY_MENU, "sleep", 500)
    d = report_after("window-pie-requested", m)
    check("pie-request-reported", d is not None and d.get("from") == "overview", json.dumps(d))
    check("no-pie", report_after("window-pie-opened", m, secs=0.5) is None)
    # Nor is tick-tock-input there: the press and hold is the same without it.
    cell = cell_with(latest_view() or view, ids["Beta one"])
    x, y = centre(need(cell, "no cell for Beta one")["rect"])
    m = mark()
    fake("touch-down", 1, x, y, "touch-frame", "sleep", 650, "touch-up", 1, "touch-frame", "sleep", 200)
    d = report_after("window-pie-requested", m)
    check("press-and-hold-without-the-input-module", d is not None and overview_open(), json.dumps(d))
    look = (view or {}).get("look", {})
    check("ember-colors-without-the-themes-module", look.get("themed") is False and look.get("accent") == EMBER_ACCENT, json.dumps(look))
    check("still-open", overview_open())
    check("esc-closes", close_overview())



def drag(frm, to, steps=6, picture=""):
    """Press at frm, move to `to` in steps, let go: one fake-input batch.
    `picture` names a screenshot taken before letting go (shot())."""
    batch = ["move", frm[0], frm[1], "sleep", 100, "down", "left", "sleep", 150]
    for i in range(1, steps + 1):
        batch += ["move", frm[0] + (to[0] - frm[0]) * i // steps, frm[1] + (to[1] - frm[1]) * i // steps, "sleep", 60]
    if picture and os.environ.get("TICKTOCK_TEST_SHOTS"):
        fake(*batch, "sleep", 500)
        shot(picture)
        batch = []
    batch += ["sleep", 200, "up", "left", "sleep", 500]
    fake(*batch)


LETTER = {"w": 17, "o": 24, "r": 19, "k": 37, "d": 32, "c": 46, "s": 31, "t": 20, "i": 23, "p": 25, "x": 45}


def case_live():
    """Windows that open and close while the overview is up: the view follows,
    a spread group follows, and a pie whose window goes away closes."""
    ids = setup(desktop_entries=True)
    if not ids:
        return
    A1, A2, B = ids["Alpha one"], ids["Alpha two"], ids["Beta one"]
    opened, view = open_overview("timepiece")
    # A new window appears in the open overview.
    m = mark()
    start_window("Beta two", BETA)
    v = report_after("overview-view", m, lambda d: sum(len(c["windows"]) for c in d.get("cells", [])) == 4)
    check("new-window-appears", v is not None, "")
    # Spread the Alpha group, then close one of its windows: the spread follows.
    cell = cell_with(v or view, A1)
    m = mark()
    x, y = centre(cell["rect"])
    fake("move", x, y, "sleep", 100, "click", "left", "sleep", 400)
    spread = report_after("overview-view", m, lambda d: d.get("spread", "") != "")
    check("spread", spread is not None, "")
    m = mark()
    run_action({"type": "window.close", "window": A2})
    v = report_after("overview-view", m, lambda d: d.get("spread", "") != "" and not any(A2 in c["windows"] for c in d.get("cells", [])))
    check("spread-follows-a-close", v is not None, json.dumps(report_after("overview-view", m))[:300])
    # The last window of the spread group closes: back to the groups.
    m = mark()
    run_action({"type": "window.close", "window": A1})
    v = report_after("overview-view", m, lambda d: d.get("spread", "x") == "" and len(d.get("cells", [])) > 0)
    check("empty-spread-returns-to-groups", v is not None and overview_open(), json.dumps(report_after("overview-view", m))[:300])
    # A pie whose window goes away closes.
    v = v or {}
    pie = pie_on(v, B, exact=False)  # whichever window of its group the pie opens on
    if pie:
        m = mark()
        run_action({"type": "window.close", "window": pie["window"]})
        closed = report_after("window-pie-closed", m, secs=3)
        check("pie-closes-with-its-window", closed is not None and overview_open(), "")
    else:
        check("pie-closes-with-its-window", False, "no pie")
    close_overview()
    errors = [l for l in open(os.path.join(H, "kwin.log")).read().splitlines()
              if ("TypeError" in l or "ReferenceError" in l) and "ticktock" in l.lower()]
    check("no-qml-errors", not errors, " | ".join(errors[:3]))


def case_custom():
    """Custom mode: drag to regroup, the new-group slot, naming (plate wov-group)."""
    ids = setup()
    if not ids:
        return
    opened, view = open_overview("timepiece")
    # From Ungrouped: Custom keeps the stacks of the tab it was reached from.
    view = choose_tab(view, "ungrouped") or view
    mode = [x for x in view["modes"] if x["mode"] == "custom"][0]
    m = mark()
    x, y = centre(mode["rect"])
    fake("move", x, y, "sleep", 100, "click", "left", "sleep", 300)
    view = report_after("overview-view", m, lambda d: d.get("mode") == "custom" and len(d.get("newSlot", [])) == 4)
    check("custom-mode", view is not None and len(view["cells"]) == 3, json.dumps(view)[:300])
    if not view:
        return

    # A window dropped on another window starts a group with it, its name
    # ready to edit.
    m = mark()
    drag(centre(cell_with(view, ids["Alpha one"])["rect"]), centre(cell_with(view, ids["Beta one"])["rect"]))
    d = report_after("regrouped", m)
    check("drop-on-a-window-starts-a-group", d is not None and d["target"] == "window:" + ids["Beta one"], json.dumps(d))
    view = report_after("overview-view", m, lambda d: d.get("renaming") != "", secs=2)
    check("new-group-name-ready-to-edit", view is not None and view["renaming"] == "custom:New group", json.dumps(view)[:200])
    # LW-25: the name's selection in the theme's colours.
    check("name-selection-in-the-theme", view is not None and view.get("selection", [""])[0] == view["look"]["accent"],
          json.dumps(view and [view.get("selection"), view["look"]]))
    m = mark()
    fake("key", 14, "sleep", 50, *sum([["key", LETTER[c], "sleep", 50] for c in "work"], []), "key", KEY["enter"], "sleep", 400)
    d = report_after("renamed", m)
    view = report_after("overview-view", m, lambda d: any(c["name"] == "work" for c in d.get("cells", [])), secs=2)
    check("renamed", d is not None and d["to"] == "work" and view is not None, json.dumps(d))

    # A window dropped on a group joins it.
    m = mark()
    group = [c for c in view["cells"] if c["name"] == "work"][0]
    drag(centre(cell_with(view, ids["Alpha two"])["rect"]), centre(group["rect"]))
    d = report_after("regrouped", m)
    view = report_after("overview-view", m, lambda d: any(len(c["windows"]) == 3 for c in d.get("cells", [])), secs=2)
    check("drop-on-a-group-joins-it", d is not None and d["group"] == "work" and view is not None, json.dumps(d))

    # The empty slot starts a new group.
    m = mark()
    drag(centre(cell_with(view, ids["Alpha two"])["rect"]), centre(view["newSlot"]))
    d = report_after("regrouped", m)
    check("the-slot-starts-a-group", d is not None and d["target"] == "new", json.dumps(d))
    fake("key", KEY["esc"], "sleep", 300)  # keep the offered name
    view = report_after("overview-view", m, lambda d: len(d.get("cells", [])) == 2 and d.get("renaming") == "", secs=2)
    sets = group_sets([{"windows": c["windows"]} for c in view["cells"]]) if view else None
    moved = d["window"] if d else ""  # the group's front window is the one dragged
    rest = sorted(i for i in ids.values() if i != moved)
    check("two-custom-groups", sets == sorted([rest, [moved]]), json.dumps(sets))
    check("overview-closes", close_overview())

    # W-11: a closed window leaves its custom group, here and in the host.
    other = rest[0]
    was = grouped(other)
    run_action({"type": "window.close", "window": other})
    check("closed-window-leaves-its-group", was and bool(wait(lambda: not grouped(other), 5)), str(was))
    sets = [s for s in sets if other not in s] + [[i for i in s if i != other] for s in sets if other in s and len(s) > 1]
    sets = sorted(sorted(s) for s in sets)

    # The deck shows the same groups (one QML engine, one Shared state).
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 700, "keyup", KEY["alt"], "sleep", 300)
    d = report_after("deck-groups", m, lambda d: len(d.get("groups", [])) > 0)
    check("the-deck-has-them-too", d is not None and group_sets(d["groups"]) == sets, json.dumps(d)[:300])


LETTERS = {"a": 30, "b": 48, "e": 18, "t": 20}


def png_read(path):
    """A PNG as (width, height, bytes per pixel, rows): standard library only."""
    import struct
    import zlib
    data = open(path, "rb").read()
    pos, idat, w, h, ct = 8, b"", 0, 0, 6
    while pos < len(data):
        n, typ = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + n]
        pos += 12 + n
        if typ == b"IHDR":
            w, h, _, ct = struct.unpack(">IIBB", body[:10])
        elif typ == b"IDAT":
            idat += body
        elif typ == b"IEND":
            break
    bpp = {6: 4, 2: 3}[ct]
    raw = zlib.decompress(idat)
    stride = w * bpp
    rows, prev, i = [], bytearray(stride), 0
    for _ in range(h):
        f = raw[i]
        line = bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        if f == 1:
            for x in range(bpp, stride):
                line[x] = (line[x] + line[x - bpp]) & 255
        elif f == 2:
            for x in range(stride):
                line[x] = (line[x] + prev[x]) & 255
        elif f == 3:
            for x in range(stride):
                line[x] = (line[x] + (((line[x - bpp] if x >= bpp else 0) + prev[x]) >> 1)) & 255
        elif f == 4:
            for x in range(stride):
                a = line[x - bpp] if x >= bpp else 0
                b = prev[x]
                c = prev[x - bpp] if x >= bpp else 0
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(line)
        prev = line
    return w, h, bpp, rows


def px(img, x, y):
    w, h, bpp, rows = img
    x, y = max(0, min(w - 1, int(x))), max(0, min(h - 1, int(y)))
    o = x * bpp
    return tuple(rows[y][o:o + 3])


def dist(a, b):
    return sum(abs(p - q) for p, q in zip(a, b))


def colour(text):
    t = text.lstrip("#")
    t = t[-6:]
    return tuple(int(t[i:i + 2], 16) for i in (0, 2, 4))


def grab(name):
    """A screenshot for pixel checks (spectacle, through KWin's ScreenShot2),
    or None where there is no spectacle."""
    path = os.path.join(H, name + ".png")
    try:
        subprocess.run(["spectacle", "-b", "-n", "-f", "-o", path], stdout=APP_LOG, stderr=APP_LOG, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if not os.path.exists(path):
        return None
    folder = os.environ.get("TICKTOCK_TEST_SHOTS")
    if folder:
        os.makedirs(folder, exist_ok=True)
        with open(path, "rb") as f, open(os.path.join(folder, "cards-" + name + ".png"), "wb") as g:
            g.write(f.read())
    return png_read(path)


def soft_edge_fraction(img, x0, x1, y_top, span=14):
    """Along a nearly horizontal edge near y_top, between x0 and x1: the share
    of columns whose first pixel off the background is a blend (anti-aliased),
    not a hard step. Low-contrast columns are left out."""
    soft = total = 0
    for x in range(int(x0), int(x1)):
        col = [px(img, x, y) for y in range(int(y_top) - span, int(y_top) + span)]
        bg = col[0]
        for i in range(1, len(col) - 3):
            if dist(col[i], bg) > 6:
                inner = col[i + 3]
                full = dist(inner, bg)
                if full >= 30:
                    total += 1
                    t = dist(col[i], bg) / full
                    if 0.12 < t < 0.88:
                        soft += 1
                break
    return (soft / total if total else 0.0), total


def gpu():
    """Qt Quick on the GPU inside KWin (TICKTOCK_TEST_QUICK_BACKEND=): layers
    are multisampled there, not with the software renderer."""
    return os.environ.get("QT_QUICK_BACKEND", "") != "software"


def aspect_ok(card, geometry):
    pw, ph = card["painted"][2], card["painted"][3]
    gw, gh = geometry[2], geometry[3]
    if min(pw, ph, gw, gh) <= 0:
        return False
    return abs(pw / ph - gw / gh) <= 0.03 * gw / gh + 2.0 / ph


def inside(r, outer, slack=2):
    return (r[0] >= outer[0] - slack and r[1] >= outer[1] - slack
            and r[0] + r[2] <= outer[0] + outer[2] + slack and r[1] + r[3] <= outer[1] + outer[3] + slack)


def overlaps(a, b):
    return a[0] < b[0] + b[2] and b[0] < a[0] + a[2] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3]


def case_cards():
    """Each card's chrome follows its window as drawn (W-03); a tile set is
    drawn as tiled and aimed as one (W-03, W-15); the raised card keeps its
    amber edge and glow (W-01) and leans with smooth edges (W-02), as does a
    dragged window; a dimmed stack is one picture (W-04)."""
    ids = setup()
    if not ids:
        return
    # W-04: a filter dims the Alpha stack (two windows); its back card must
    # not show through the front one.
    _, view = open_overview("timepiece")
    if not view:
        check("overview-view", False)
        return
    alpha = cell_with(view, ids["Alpha two"])
    fake(*sum([["key", LETTERS[c], "sleep", 60] for c in "beta"], []), "sleep", 600)
    img = grab("dimmed")
    if img and alpha and len(alpha["cards"]) == 2:
        front, back = alpha["cards"][0]["painted"], alpha["cards"][1]["painted"]
        line_y = back[1] + back[3]  # the back card's lower edge, inside the front card
        xs = range(front[0] + front[2] // 4, front[0] + 3 * front[2] // 4, 7)
        if front[1] + 4 < line_y < front[1] + front[3] - 4:
            diffs = [dist(px(img, x, line_y - 3), px(img, x, line_y + 3)) for x in xs]
            check("W-04-dimmed-stack-is-one-picture", max(diffs) <= 9, json.dumps(diffs[:12]))
        else:
            check("W-04-dimmed-stack-is-one-picture", False, "back edge outside the front card " + json.dumps([front, back]))
    else:
        info("W-04 pixel check skipped", "screenshot" if img else "no screenshot", json.dumps(alpha)[:200])
    fake("key", KEY["esc"], "sleep", 300)  # clears the filter
    close_overview()

    # A tile set (Alpha one left, Beta one right); Alpha two stays floating.
    run_action({"type": "window.tile", "window": ids["Alpha one"], "side": "left"})
    time.sleep(0.5)
    run_action({"type": "window.tile", "window": ids["Beta one"], "side": "right"})
    time.sleep(0.5)
    geo = {w["id"]: w["geometry"] for w in probe("geo")["windows"]}
    _, view = open_overview("timepiece")
    if not view:
        check("overview-view", False)
        return
    cards = [k for c in view["cells"] for k in c.get("cards", [])]
    bad = [k for k in cards if not aspect_ok(k, geo[k["window"]])]
    check("W-03-cards-drawn-as-their-windows", len(cards) == 3 and not bad, json.dumps(bad or cards)[:300])
    accent = colour(view["look"]["accent"])

    # W-03, W-15: Tile sets mode; the set is drawn as tiled, framed tightly,
    # and aimed as one.
    mode = [x for x in view["modes"] if x["mode"] == "tile-sets"][0]
    m = mark()
    x, y = centre(mode["rect"])
    fake("move", x, y, "sleep", 100, "click", "left", "sleep", 400)
    view = report_after("overview-view", m, lambda d: d.get("mode") == "tile-sets" and any(c.get("setFrame") for c in d.get("cells", [])))
    tset = [c for c in (view or {}).get("cells", []) if c.get("setFrame")]
    if not tset:
        check("W-03-tile-set-cell", False, json.dumps(view)[:300])
        return
    tset = tset[0]
    frame = tset["setFrame"]
    painted = [k["painted"] for k in tset["cards"]]
    top = min(r[1] for r in painted)
    bottom = max(r[1] + r[3] for r in painted)
    check("W-03-tile-set-frame-is-tight", all(inside(r, frame) for r in painted) and abs(frame[1] - top) <= 3
          and abs(frame[1] + frame[3] - bottom) <= 3, json.dumps([frame, painted]))
    check("W-03-tile-set-drawn-as-tiled", len(painted) == 2 and abs(painted[0][1] - painted[1][1]) <= 2
          and all(aspect_ok(k, geo[k["window"]]) for k in tset["cards"]), json.dumps(painted))
    for _ in range(4):
        if view and view.get("aimed") == tset["key"]:
            break
        m = mark()
        fake("key", 106, "sleep", 200)  # Right
        view = report_after("overview-view", m, lambda d: True, secs=2)
    tset = [c for c in (view or {}).get("cells", []) if c["key"] == tset["key"]]
    check("W-15-tile-set-aimed-as-one", bool(tset) and tset[0].get("setAimed") is True
          and not any(k["edge"] for k in tset[0]["cards"]), json.dumps(tset)[:300])
    close_overview()

    # W-01, W-02, W-03: Alt+Tab raises Beta one, the back card of the tile set.
    for t in ("Beta one", "Alpha one"):
        run_action({"type": "window.activate", "window": ids[t]})
        time.sleep(0.4)
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 1200)
    view = report_after("overview-view", m, lambda d: d.get("flipping") and d.get("raised") == ids["Beta one"], secs=3)
    img = grab("raised")
    fake("keyup", KEY["alt"], "sleep", 400)
    raised = [k for c in (view or {}).get("cells", []) for k in c.get("cards", []) if k["window"] == ids["Beta one"]]
    if not raised:
        check("W-03-raised-card", False, json.dumps(view)[:300])
        return
    r = raised[0]
    p = r["painted"]
    check("W-03-raised-bar-on-the-window", bool(r["bar"]) and r["bar"][1] == p[1] and r["bar"][3] < p[3]
          and r["lean"] != 0, json.dumps(r))
    check("W-03-raised-bar-clear-of-the-mode-switch", not any(overlaps(r["bar"], md["rect"]) for md in view["modes"]),
          json.dumps([r["bar"], [md["rect"] for md in view["modes"]]]))
    if img:
        xc = p[0] + p[2] // 2
        ring = [px(img, xc, p[1] - d) for d in (1, 2)]
        bg = px(img, xc, p[1] - 14)
        check("W-01-raised-card-keeps-its-edge", min(dist(c, accent) for c in ring) <= 90,
              json.dumps([ring, accent]))
        check("W-01-raised-card-keeps-its-glow", dist(px(img, xc, p[1] - 4), bg) >= 8,
              json.dumps([px(img, xc, p[1] - 4), bg]))
        if gpu():
            frac, n = soft_edge_fraction(img, p[0] + p[2] // 4, p[0] + 3 * p[2] // 4, p[1] - 5)
            check("W-02-leaning-card-edge-is-smooth", n >= 20 and frac >= 0.25, "%.2f of %d columns" % (frac, n))
        else:
            info("W-02 pixel check skipped (software Qt Quick)")
    else:
        info("W-01, W-02 pixel checks skipped (no screenshot)")

    # W-02: a window dragged in Custom mode leans with smooth edges.
    _, view = open_overview("timepiece")
    mode = [x for x in view["modes"] if x["mode"] == "custom"][0]
    m = mark()
    x, y = centre(mode["rect"])
    fake("move", x, y, "sleep", 100, "click", "left", "sleep", 400)
    view = report_after("overview-view", m, lambda d: d.get("mode") == "custom")
    c = cell_with(view, ids["Alpha two"])
    if c and gpu():
        fx, fy = centre(c["rect"])
        tx, ty = 200, 120  # the empty band left of the mode switch, above the cells
        fake("move", fx, fy, "sleep", 100, "down", "left", "sleep", 150,
             *sum([["move", fx + (tx - fx) * i // 5, fy + (ty - fy) * i // 5, "sleep", 60] for i in range(1, 6)], []),
             "sleep", 400)
        img = grab("dragged")
        fake("up", "left", "sleep", 400)
        if img:
            g = geo[ids["Alpha two"]]
            h = 220 * g[3] / g[2] * 1.03
            frac, n = soft_edge_fraction(img, tx - 60, tx + 60, ty - h / 2)
            check("W-02-dragged-window-edge-is-smooth", n >= 20 and frac >= 0.25, "%.2f of %d columns" % (frac, n))
    else:
        info("W-02 drag pixel check skipped")
    close_overview()


def case_input_probe():
    """Diagnostic (KWin 6.6.7): the pie's pointer input from one fake device
    versus a second one. Not registered with CTest; run run-e2e.sh by hand."""
    ids = setup()
    if not ids:
        return
    opened, view = open_overview("timepiece")
    c = cell_with(view, ids["Beta one"])
    x, y = centre(c["rect"])
    # One fake-input run: open the pie and choose Maximize, then its own item.
    m = mark()
    fake("move", x, y, "sleep", 100, "click", "right", "sleep", 700,
         "move", x, y - 99, "sleep", 200, "click", "left", "sleep", 700, "click", "left", "sleep", 700)
    a = report_after("window-pie-opened", m, lambda d: d.get("level", 1) >= 2, secs=2)
    check("same-device", a is not None, "the Maximize category opened" if a else "")
    close_overview()
    opened, view = open_overview("timepiece")
    c = cell_with(view, ids["Alpha one"]) or cell_with(view, ids["Alpha two"])
    if not c:
        check("second-device", False, "no Alpha group")
        return
    x, y = centre(c["rect"])
    m = mark()
    for batch in (("move", x, y, "sleep", 100, "click", "right", "sleep", 700),
                  ("move", x, y - 99, "sleep", 200, "click", "left", "sleep", 700)):
        subprocess.run([FAKE] + [str(a) for a in batch], stdout=APP_LOG, stderr=APP_LOG, timeout=30)  # a new device each
    a = report_after("window-pie-opened", m, lambda d: d.get("level", 1) >= 2, secs=2)
    check("second-device", a is not None, "the Maximize category opened" if a else "")


# ---- The title bar's window pie: tick-tock-context-pies' host ---------------

CTX = os.environ.get("TT_CONTEXTPIES", "")


def ctx(method, *args):
    return dbus(method, *args, dest="org.ticktock.ContextPies", path="/ContextPies", iface="org.ticktock.ContextPies")


def ctx_prop(name):
    raw = dbus("Get", "string:org.ticktock.ContextPies", "string:" + name, dest="org.ticktock.ContextPies",
               path="/ContextPies", iface="org.freedesktop.DBus.Properties")
    return raw.split(None, 1)[1] if raw.startswith("variant") and len(raw.split(None, 1)) > 1 else ""


def ctx_open():
    return ctx_prop("PieOpen").endswith("true")  # "boolean true"


def context_trigger(w, x, y):
    """What the title bar's hook (context pies' ticktock-titlebar) sends when
    KWin's window menu is asked for: the window's id and state (WindowState)."""
    state = {"title": ("s", w["title"]), "app": ("s", w["title"].split()[0]), "appId": ("s", w["appId"]),
             "maximized": ("b", w["maximized"]), "canMaximize": ("b", True), "keepOnTop": ("b", w["keepAbove"]),
             "keepBelow": ("b", w["keepBelow"]), "canTile": ("b", True), "canClose": ("b", True),
             "canMinimize": ("b", True), "onAllDesktops": ("b", w["onAllDesktops"]), "fullscreen": ("b", w["fullScreen"]),
             "canFullscreen": ("b", True), "noBorder": ("b", w.get("noBorder", False)), "canNoBorder": ("b", True)}
    cmd = ["busctl", "--user", "call", "org.ticktock.WindowPie", "/WindowPie", "org.ticktock.WindowPie",
           "ContextTrigger", "ssdda{sv}", w["id"], "mouse", str(x), str(y), str(len(state))]
    for k, (t, v) in state.items():
        cmd += [k, t, ("true" if v else "false") if t == "b" else v]
    env = dict(os.environ)
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=10, env=env)
    if r.returncode != 0:
        info("busctl", r.stderr.strip())
    return wait(ctx_open, 8)


def ctx_point(label):
    p = ctx("SlicePoint", "string:" + label)
    try:
        x, y = p.split(",")
        return int(x), int(y)
    except ValueError:
        return None


def ctx_click(label):
    p = ctx_point(label)
    if not p:
        info("no slice", label, ctx_prop("Slices"))
        return False
    fake("move", p[0], p[1], "sleep", 150, "click", "left", "sleep", 500)
    return True


def ctx_pull(label):
    """A destructive slice is pulled past the rim (rules 2.14, 2.29)."""
    p = ctx_point(label)
    angles = dict(a.split("@") for a in ctx_prop("SliceAngles").split("|") if "@" in a)
    labels = ctx_prop("Slices").split("|")
    ids = ctx_prop("SliceIds").split("|")
    sid = ids[labels.index(label)] if label in labels else ""
    if not p or sid not in angles:
        info("no pull slice", label, ctx_prop("SliceAngles"))
        return False
    a = float(angles[sid].split()[0])
    # The host reports no centre for a submenu's pie: its SlicePoint lies 6 px
    # out of the hub along the slice.
    t = math.radians(a)
    cx, cy = round(p[0] - (HUB + 6) * math.sin(t)), round(p[1] + (HUB + 6) * math.cos(t))
    pull_out(label, cx, cy, RIM, 1, a, p)
    return True


def ctx_choose(category, item=None):
    """Clicks a category, then `item` in the level it opens (Minimize is a
    plain slice)."""
    m = mark()
    if not ctx_click(category):
        return m
    if item is not None:
        time.sleep(0.3)
        ctx_click(item)
    return m


def ctx_dismiss():
    if ctx_open():
        ctx("Dismiss")
        wait(lambda: not ctx_open(), 2)


def case_screens():
    """Two screens: each screen's overview shows its own windows, and a window
    moves to the other screen by RunAction and by the pie's Other screen."""
    ids = setup()
    if not ids:
        return
    A, B = ids["Alpha one"], ids["Beta one"]
    ws = by_id("s0")
    screens = sorted({w["screen"] for w in ws.values()})
    info("screens", json.dumps(screens), json.dumps({w["title"]: w["geometry"] for w in ws.values()}))
    here = ws[B]["screen"]
    m = mark()
    run_action({"type": "window.to-screen", "window": B, "screen": "__other__"})
    a = report_after("action", m, lambda d: d.get("type") == "window.to-screen")
    check("unknown-screen-refused", a is not None and a.get("result") == "no-screen", json.dumps(a))
    # The other output's name, from the overview's views: one per screen.
    m = mark()
    dbus("ShowOverview", "string:timepiece")
    views = {}
    def both():
        for r in reports()[m:]:
            if r["event"] == "overview-view":
                views[r["data"]["screen"]] = r["data"]
        return len(views) >= 2
    wait(both, 5)
    check("a-view-per-screen", len(views) == 2, json.dumps(sorted(views)))
    others = [s for s in views if s != here]
    check("windows-on-their-screen", len(others) == 1 and len(views[here]["cells"]) >= 2 and len(views[others[0]]["cells"]) == 0,
          json.dumps({k: [c["windows"] for c in v["cells"]] for k, v in views.items()}))
    close_overview()
    if not others:
        return
    there = others[0]
    m = mark()
    run_action({"type": "window.to-screen", "window": B, "screen": there})
    a = report_after("action", m, lambda d: d.get("type") == "window.to-screen")
    check("to-screen", a is not None and a.get("result") == "ok" and wait(lambda: by_id("s1")[B]["screen"] == there, 2), json.dumps(a))
    m = mark()
    dbus("ShowOverview", "string:timepiece")
    views = {}
    wait(both, 5)
    moved = views.get(there, {}).get("cells", [])
    check("other-screen-shows-it", any(B in c["windows"] for c in moved) and not any(
        B in c["windows"] for c in views.get(here, {}).get("cells", [])), json.dumps({k: [c["windows"] for c in v["cells"]] for k, v in views.items()}))
    # The pie's Move to… > Other screen (one other screen: the slice moves it).
    pie = pie_on(views.get(here), A, exact=False)  # the group's front window
    if pie:
        mm = choose(pie, "move-to", "other-screen")
        a = report_after("action", mm, lambda d: d.get("type") == "window.to-screen")
        target = pie["window"]  # the group's front window
        check("pie-other-screen", a is not None and a.get("result") == "ok" and wait(lambda: by_id("s2")[target]["screen"] == there, 2), json.dumps(a))
    else:
        check("pie-other-screen", False, "no pie on Alpha one")
    fake("key", KEY["esc"], "sleep", 200)
    close_overview()
    # The deck opens on two screens too, and still switches.
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 500, "keyup", KEY["alt"], "sleep", 400)
    d = report_after("deck-groups", m, lambda d: len(d.get("groups", [])) > 0)
    check("deck-on-two-screens", d is not None and len(d["groups"]) >= 2, json.dumps(d)[:200])


def case_titlebar():
    """The title bar's window pie (context pies' host, opened by the title bar
    hook over org.ticktock.WindowPie): every slice reaches KWin through
    org.ticktock.Windows."""
    ids = setup(desktop_entries=True)
    if not ids:
        return
    env = dict(os.environ)
    subprocess.Popen([CTX], stdout=APP_LOG, stderr=APP_LOG, env=env)
    ok = wait(lambda: "true" in dbus("NameHasOwner", "string:org.ticktock.WindowPie", dest="org.freedesktop.DBus",
                                     path="/", iface="org.freedesktop.DBus"), 15)
    if not check("context-pies-owns-the-window-pie", bool(ok), ""):
        return
    B = ids["Beta one"]

    def win(tag, wid=B):
        return by_id(tag).get(wid) or {}

    def opened(tag, wid=B):
        w = win(tag, wid)
        return context_trigger(w, 640, 300) if w else False

    def action(m, type_, secs=5):
        return report_after("action", m, lambda d: d.get("type") == type_, secs=secs)

    def undo(act, field, want, secs=3):
        # The next pie is sent the window's state as KWin reports it: wait,
        # bounded, until KWin shows the undone state, or that pie opens with
        # the old one (CI: "Restore" in place of "Maximize").
        run_action(act)
        if not wait(lambda: bool(win("undo").get(field)) == want, secs):
            info("still", field, not want, "after", act["type"])

    check("pie-opens", opened("open"), ctx_prop("Hub"))
    info("slices", ctx_prop("SliceIds"))
    # Maximize, then its items Fullscreen and No border (flips: the pie stays).
    m = ctx_choose("Maximize", "Maximize")
    a = action(m, "window.maximize")
    check("maximize", a is not None and a["result"] == "ok" and wait(lambda: win("mx")["maximized"], 2), json.dumps(a))
    ctx_dismiss()
    undo({"type": "window.maximize", "window": B}, "maximized", False)  # back to normal
    opened("fs")
    m = ctx_choose("Maximize", "Fullscreen")
    a = action(m, "window.fullscreen")
    check("fullscreen", a is not None and wait(lambda: win("fs2")["fullScreen"], 2), json.dumps(a))
    ctx_dismiss()
    undo({"type": "window.fullscreen", "window": B, "checked": False}, "fullScreen", False)
    opened("nb")
    m = ctx_choose("Maximize", "No border")
    a = action(m, "window.no-border")
    check("no-border", a is not None and wait(lambda: win("nb2").get("noBorder"), 2), json.dumps(a))
    ctx_dismiss()
    undo({"type": "window.no-border", "window": B, "checked": False}, "noBorder", False)
    # Keep on top and Keep below.
    opened("ko")
    m = ctx_choose("Keep on top", "Keep on top")
    a = action(m, "window.keep-on-top")
    check("keep-on-top", a is not None and wait(lambda: win("ko2")["keepAbove"], 2), json.dumps(a))
    ctx_dismiss()
    opened("kb")
    m = ctx_choose("Keep on top", "Keep below")
    a = action(m, "window.keep-below")
    check("keep-below", a is not None and wait(lambda: win("kb2")["keepBelow"], 2), json.dumps(a))
    ctx_dismiss()
    undo({"type": "window.keep-below", "window": B, "checked": False}, "keepBelow", False)
    # The tiles: halves and quarters.
    for cat, item, want in (("Tile right", "Tile right", lambda g: g[0] == 640 and g[2] == 640),
                            ("Tile left", "Tile left", lambda g: g[0] == 0 and g[2] == 640),
                            ("Tile left", "Top left quarter", lambda g: g == [0, 0, 640, 400]),
                            ("Tile right", "Bottom right quarter", lambda g: g == [640, 400, 640, 400])):
        opened("t")
        m = ctx_choose(cat, item)
        a = action(m, "window.tile")
        g = wait(lambda: want(win("t2")["geometry"]) and win("t2")["geometry"], 2)
        check("tile:" + item.lower().replace(" ", "-"), a is not None and bool(g), json.dumps([a, win("t3")["geometry"]]))
        ctx_dismiss()
    # Minimize: a plain slice.
    opened("mn")
    m = ctx_choose("Minimize")
    a = action(m, "window.minimize")
    check("minimize", a is not None and wait(lambda: win("mn2")["minimized"], 2), json.dumps(a))
    undo({"type": "window.activate", "window": B}, "minimized", False)
    # New window and its items Shortcut… and Window rules….
    opened("sc")
    m = ctx_choose("New window", "Shortcut…")
    a = action(m, "window.shortcut")
    check("shortcut", a is not None and a["result"] == "ok", json.dumps(a))
    ctx_dismiss()
    before = set(by_id("ru0"))
    opened("ru")
    m = ctx_choose("New window", "Window rules…")
    a = action(m, "window.rules")
    # kcmshell6 shows the rules page a second or two after the action, and
    # KWin activates it then. A pie open at that moment loses its window's
    # activation, and Qt Quick drops a click in progress with it: the press
    # comes, its release never does. So the page must be up, and is closed
    # again, before the next pie opens (CI's "new-window FAIL null": the click
    # on New window's category was lost when the page appeared).
    page = None
    if a is not None and a.get("result") == "ok":
        page = wait(lambda: next((w for w in probe("ru1")["windows"] if w["id"] not in before), None), 10)
    check("window-rules", a is not None and (a.get("result") == "no-kcmshell" or page is not None),
          json.dumps([a, page and page["title"]]))
    ctx_dismiss()
    if page:
        run_action({"type": "window.close", "window": page["id"]})
        if not wait(lambda: page["id"] not in by_id("ru2"), 5):
            info("rules page still open", page["title"])
    opened("nw")
    m = ctx_choose("New window", "New window")
    a = action(m, "window.new-window", secs=10)
    # Without the action, say what the pie last ran and which level it shows.
    check("new-window", a is not None and bool(wait(lambda: "Beta new" in windows_by_title("nw2"), 8)),
          json.dumps(a) if a else "no action; the pie ran %r and shows %r" % (ctx_prop("LastAction"), ctx_prop("Slices")))
    ctx_dismiss()
    # Close and Force close are pulled past the rim.
    opened("cl")
    m = mark()
    ctx_click("Close")
    time.sleep(0.3)
    ctx_pull("Close")
    a = action(m, "window.close")
    check("close", a is not None and bool(wait(lambda: "Beta one closed" in open(WIN_LOG).read(), 3)), json.dumps(a))
    ctx_dismiss()
    new_id = (windows_by_title("fc").get("Beta new") or {}).get("id")
    if new_id and opened("fc1", new_id):
        m = mark()
        ctx_click("Close")
        time.sleep(0.3)
        ctx_pull("Force close")
        a = action(m, "window.force-close")
        check("force-close", a is not None and bool(wait(lambda: new_id not in by_id("fc2"), 5)), json.dumps(a))
    else:
        check("force-close", False, "no pie on Beta new")
    ctx_dismiss()
    # Move to… (on Alpha one: Beta one is closed by now): on every desktop
    # (a flip), then to a new desktop.
    A = ids["Alpha one"]
    opened("ad", A)
    m = ctx_choose("Move to…", "All desktops")
    a = action(m, "window.all-desktops")
    check("all-desktops", a is not None and wait(lambda: win("ad2", A)["onAllDesktops"], 2), json.dumps(a))
    ctx_dismiss()
    run_action({"type": "window.all-desktops", "window": A, "checked": False})
    before = len(probe("nd0")["desktops"])
    opened("nd", A)
    m = ctx_choose("Move to…", "New desktop")
    a = action(m, "window.to-new-desktop")
    check("new-desktop", a is not None and wait(lambda: len(probe("nd2")["desktops"]) == before + 1, 2), json.dumps(a))
    ctx_dismiss()
    # Group with… opens the overview in Custom mode, waiting for the group.
    A2 = ids["Alpha two"]
    opened("gw", A2)
    m = ctx_choose("Move to\u2026", "Group with\u2026")
    a = action(m, "window.group-with")
    v = report_after("overview-view", m, lambda d: d.get("pendingGroupWith") == A2)
    check("group-with", a is not None and v is not None and v.get("mode") == "custom", json.dumps(a))
    ctx_dismiss()
    fake("key", KEY["esc"], "sleep", 300)
    close_overview()


def case_reader():
    """The interim screen-reader mode: while a screen reader runs, the host's
    list stands in for the overview and Alt+Tab, speaks, and acts."""
    for launcher in ("/usr/lib/at-spi-bus-launcher", "/usr/libexec/at-spi-bus-launcher"):
        if os.path.exists(launcher):
            subprocess.Popen([launcher, "--launch-immediately"], stdout=APP_LOG, stderr=APP_LOG)
            break
    time.sleep(1)
    ids = setup()
    if not ids:
        return
    opened, view = open_overview("timepiece")
    check("no-screen-reader-the-overview", opened is not None and not opened.get("reader") and view is not None, "")
    close_overview()
    # Arch's at-spi2-core has no ScreenReaderEnabled (src/host/reader.cpp).
    have = dbus("GetAll", "string:org.a11y.Status", dest="org.a11y.Bus", path="/org/a11y/bus", iface="org.freedesktop.DBus.Properties")
    prop = "ScreenReaderEnabled" if "ScreenReaderEnabled" in have else "IsEnabled"
    info("a11y property", prop)
    dbus("Set", "string:org.a11y.Status", "string:" + prop, "variant:boolean:true",
         dest="org.a11y.Bus", path="/org/a11y/bus", iface="org.freedesktop.DBus.Properties")
    check("host-sees-the-screen-reader", wait(lambda: "true" in dbus("ScreenReader"), 5), "")
    time.sleep(0.5)  # the doorbell tells the KWin side

    def said(start, part):
        return report_after("reader-said", start, lambda d: part in d.get("text", ""))

    def has_keys(start):
        # The list speaks before the keyboard is its own: a key sent in
        # between goes to the window below.
        return report_after("reader-keys", start, lambda d: d.get("has")) is not None

    m = mark()
    dbus("ShowOverview", "string:timepiece")
    d = report_after("overview-opened", m)
    check("the-list-instead", d is not None and d.get("reader") is True, json.dumps(d))
    check("it-says-what-it-is", said(m, "Window overview") is not None, "")
    check("it-has-the-keys", has_keys(m), "")
    walker = subprocess.Popen([sys.executable, os.environ["TT_WALK"], "--app", "tick-tock-windows", "--listen", "6", "--announce",
                               "--expect", "menu item:Group mode"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    time.sleep(2)
    m = mark()
    for _ in range(4):
        fake("key", 108, "sleep", 500)  # Down
    walked = walker.communicate(timeout=30)[0]
    info("atspi", json.dumps([l for l in walked.splitlines() if l.split(" ")[0] in ("ok", "FAIL", "RESULT", "announcements:", "aimed:")]))
    check("the-keys-reach-the-list", said(m, "") is not None, "")
    check("atspi-survey", walker.returncode == 0, "")
    # With the survey tool gone, IsEnabled falls back to false (the registry
    # clears it with its last client), which closes the list: switch on again,
    # open it again and close it with Esc. ScreenReaderEnabled stays, and the
    # list with it.
    def screen_reader_on():
        dbus("Set", "string:org.a11y.Status", "string:" + prop, "variant:boolean:true",
             dest="org.a11y.Bus", path="/org/a11y/bus", iface="org.freedesktop.DBus.Properties")
        ok = wait(lambda: "true" in dbus("ScreenReader"), 5)
        time.sleep(0.5)
        return ok

    def open_list():
        m = mark()
        dbus("ShowOverview", "string:home")
        return said(m, "Window overview") is not None and has_keys(m)

    time.sleep(0.5)
    screen_reader_on()
    if not overview_open():
        open_list()
    m = mark()
    fake("key", KEY["esc"], "sleep", 400)
    check("esc-closes", report_after("overview-closed", m) is not None, "")

    # F2 renames the aimed window's group; the list comes back with the name.
    check("opens-again-with-the-keys", open_list(), "")
    m = mark()
    fake("key", 60, "sleep", 300)
    check("f2-asks-for-a-name", said(m, "Type a new name for") is not None, "")
    fake(*typed("work"), "key", KEY["enter"], "sleep", 600)
    d = report_after("renamed", m)
    check("the-list-renames-a-group", d is not None and d["to"] == "work" and said(m, "Renamed to work") is not None, json.dumps(d))
    again = report_after("reader-said", m, lambda d: "Window overview" in d.get("text", ""))
    texts = [r["data"]["text"] for r in reports()[m:] if r["event"] == "reader-said"]
    check("and-comes-back", again is not None, json.dumps(texts))
    # It closed and opened within milliseconds: Qt must not take the closed
    # list's loss of the keyboard for the new one's (src/host/reader.cpp).
    check("it-has-the-keys-again", has_keys(m), "")
    m = mark()
    fake("key", KEY["esc"], "sleep", 400)
    check("and-esc-closes-it", report_after("overview-closed", m) is not None, "")

    # Alt+Tab: spoken, switches on release; Space opens the actions, which act.
    for t in ("Beta one", "Alpha two", "Alpha one"):
        run_action({"type": "window.activate", "window": ids[t]})
        wait(lambda: active_title() == t)
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 1500)
    check("alt-tab-speaks-the-selection", said(m, "Switch windows. Alpha two") is not None, "")
    m2 = mark()
    fake("key", KEY["tab"], "sleep", 700)
    check("each-tab-is-spoken", said(m2, "Beta one") is not None,
          json.dumps([r["data"].get("text") for r in reports()[m:] if r["event"] == "reader-said"]))
    fake("keyup", KEY["alt"], "sleep", 600)
    check("release-switches", wait(lambda: active_title() == "Beta one"), active_title())
    check("release-closes-the-list", report_after("overview-closed", m) is not None, "")

    # Alt+Tab while the overview's list is open: the list becomes the
    # switcher, and says so.
    check("opens-for-alt-tab", open_list(), "")
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 700)
    check("alt-tab-over-the-open-list-says-so", said(m, "Switch windows. ") is not None,
          json.dumps([r["data"].get("text") for r in reports()[m:] if r["event"] == "reader-said"]))
    fake("keyup", KEY["alt"], "sleep", 400)
    check("release-closes-the-open-list", report_after("overview-closed", m) is not None, "")

    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 300)
    said(m, "Switch windows. ")
    fake("key", KEY["space"], "sleep", 300)
    heard = said(m, "Actions for ")
    fake("keyup", KEY["alt"], "sleep", 300)
    check("space-says-the-actions", heard is not None, "")
    if not heard:
        return
    check("the-actions-have-the-keys", has_keys(m), "")
    target = heard["text"][len("Actions for "):].split(". ")[0]
    m = mark()
    for _ in range(5):  # Maximize, Keep on top, Tile right, Move to, Close, Minimize
        fake("key", 108, "sleep", 200)
    fake("key", KEY["enter"], "sleep", 800)
    a = report_after("action", m, lambda d: d.get("type") == "window.minimize")
    check("an-action-acts", a is not None and a.get("result") == "ok" and wait(lambda: windows_by_title("after")[target]["minimized"]),
          json.dumps(a))


def host_pid():
    r = dbus("GetConnectionUnixProcessID", "string:org.ticktock.Windows", dest="org.freedesktop.DBus", path="/", iface="org.freedesktop.DBus")
    return int(r.split()[-1]) if r.strip() else 0


def crash_host():
    """A real fault (CrashForTests, gated by TICKTOCK_WINDOWS_TEST_CRASH): a
    signal sent with kill is returned from by KCrash without DrKonqi. Each run
    gets 11 s first: without DrKonqi KCrash does not restart a run that
    crashes within seconds of starting (the guard under test is ours)."""
    time.sleep(11)
    pid = host_pid()
    try:
        dbus("CrashForTests")
    except subprocess.TimeoutExpired:
        pass
    return pid


def case_crash():
    """Phase 7.2: the host crashes; KCrash restarts it, it owns its name
    again within 5 s and does a real action, tiling and the overview's
    shortcut still work; the guard stops it after 3 crashes in 60 s
    (docs/crash-recovery.md). The crashes leave no core dump."""
    ids = setup()
    if not ids:
        return
    # A tile set before the crash: it lives in KWin, so it must outlast it.
    run_action({"type": "window.tile", "window": ids["Alpha one"], "side": "left"})
    time.sleep(0.5)
    run_action({"type": "window.tile", "window": ids["Beta one"], "side": "right"})
    time.sleep(0.5)
    pair = sorted([ids["Alpha one"], ids["Beta one"]])
    check("tile-set-before", sorted(windows_by_title("before")["Alpha one"]["tileSet"]) == pair, "")
    first = crash_host()
    t0 = time.time()
    back = wait(lambda: host_pid() not in (0, first), 8)
    took = time.time() - t0
    check("restarted-within-5s", back and took <= 5, "pid %d, %.1f s" % (host_pid(), took))
    if not back:
        return
    log = open(os.path.join(H, "app.log"), errors="replace").read()
    loaded = "tick-tock-no-core: pid %d core limit 0, undumpable" % first in log
    check("crash-left-no-core", loaded, "" if loaded else
          "the crashed host did not load windows-no-core" if os.environ.get("TT_NO_CORE") else "TT_NO_CORE not set")
    entries = core_entries(first, t0 - 30)
    if entries is not None:
        check("no-coredump-entry", entries == 0, "%d coredumpctl entries for pid %d" % (entries, first))
    opened, view = open_overview("timepiece")
    check("overview-opens-after-restart", opened is not None and view is not None, "")
    close_overview()
    ws = windows_by_title("after-crash")
    check("tile-set-after-restart", sorted(ws["Alpha one"]["tileSet"]) == pair and ws["Alpha one"]["geometry"][2] == 640,
          json.dumps({t: [w["geometry"], w["tileSet"]] for t, w in ws.items()}))
    m = mark()
    fake("keydown", KEY["meta"], "sleep", 100, "key", KEY["tab"], "sleep", 100, "keyup", KEY["meta"], "sleep", 400)
    d = report_after("overview-opened", m)
    check("meta-tab-after-restart", d is not None, json.dumps(d)[:200] if d else "")
    close_overview()
    m = mark()
    run_action({"type": "window.minimize", "window": ids["Beta one"]})
    a = report_after("action", m, lambda d: d.get("type") == "window.minimize")
    check("an-action-acts-after-restart", a is not None and a.get("result") == "ok" and windows_by_title("after")["Beta one"]["minimized"], json.dumps(a))
    # The restart guard: after 3 crashes within 60 s the run stays down.
    for n in (2, 3):
        pid = crash_host()
        check("restarted-after-crash-%d" % n, wait(lambda: host_pid() not in (0, pid), 8), "")
    crash_host()
    time.sleep(8)
    check("fourth-crash-stays-down", host_pid() == 0, "pid %d" % host_pid())
    check("guard-logged", "without auto-restart" in open(os.path.join(H, "app.log")).read(), "")


def core_entries(pid, since):
    """coredumpctl's entries for `pid` since `since`, or None where
    systemd-coredump is not the core_pattern (nothing to ask)."""
    try:
        pattern = open("/proc/sys/kernel/core_pattern").read()
    except OSError:
        return None
    if "systemd-coredump" not in pattern or not os.path.isdir("/run/systemd/system"):
        return None
    try:
        r = subprocess.run(["coredumpctl", "--no-pager", "list", "--no-legend", "--since=@%d" % int(since), str(pid)],
                           capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return len([l for l in r.stdout.splitlines() if l.strip()])


def main():
    case = os.environ["TT_CASE"]
    open(RESULT, "w").close()
    try:
        globals()["case_" + case.replace("-", "_")]()
    except Missing as e:  # a step found nothing to act on: say which
        check("driver", False, "stopped: %s" % e)
    except Exception as e:  # a crash in the driver is a failure, not a hang
        import traceback
        where = [f for f in traceback.extract_tb(e.__traceback__) if f.filename == __file__]
        check("driver", False, "%r at line %s" % (e, where[-1].lineno if where else "?"))
    info("reports", json.dumps([r for r in reports() if r["event"] != "windows"])[-6000:])
    # Without tick-tock-input's matrix the pie inside KWin takes no keys or
    # clicks, and the cases fail far from the cause: say so.
    try:
        missing = "cannot read the input matrix" in open(os.path.join(H, "kwin.log"), errors="replace").read()
    except OSError:
        missing = False
    if missing:
        check("input-matrix-readable", False, "KWin's PieInputArea found no matrix: set TICKTOCK_INPUT_MATRIX")
    out("done")


main()
