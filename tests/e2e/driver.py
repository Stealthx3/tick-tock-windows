#!/usr/bin/env python3
# SPDX-FileCopyrightText: Tick-Tock contributors
# SPDX-License-Identifier: GPL-2.0-or-later
#
# The nested session of run-e2e.sh (Python standard library only). Reads its
# settings from the environment KWin passes down (TT_*), drives the session
# through org.ticktock.Windows and KWin's fake-input protocol, and writes
# "check <name> ok|FAIL ..." and "info ..." lines to $TT_HOME/result, then "done".
import json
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

KEY = {"esc": 1, "tab": 15, "q": 16, "enter": 28, "alt": 56, "space": 57, "shift": 42}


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


def probe(tag):
    m = mark()
    run_action({"type": "probe.windows", "tag": tag})
    d = report_after("windows", m, lambda d: d.get("tag") == tag)
    return d or {"windows": [], "desktops": []}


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
    subprocess.Popen(cmd, stdout=APP_LOG, stderr=APP_LOG)
    wait(lambda: "true" in dbus("NameHasOwner", "string:org.ticktock.Windows", dest="org.freedesktop.DBus",
                                path="/", iface="org.freedesktop.DBus"), 15)


def start_window(title, app):
    subprocess.Popen([TESTWIN, title, app, WIN_LOG], stdout=APP_LOG, stderr=APP_LOG)
    return wait(lambda: windows_by_title().get(title), 8)


def kwin_shortcut(name):
    dbus("invokeShortcut", "string:" + name, dest="org.kde.kglobalaccel", path="/component/kwin",
         iface="org.kde.kglobalaccel.Component")


ALPHA = "org.ticktock.test.alpha"
BETA = "org.ticktock.test.beta"


def case_check():
    """Check first: the scene effect, libtaskmanager inside KWin, KWin's tiles."""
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
        info("taskmanager-inside-kwin", json.dumps(d.get("taskManager")))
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

    # The Alt+Tab deck: the TabBox package loads, and Space reaches its QML
    # (the window pie opens, or without Tick-Tock's QML modules the request is
    # reported). One fake-input run per chord: KWin lets go of a fake device's
    # held keys when its client disconnects.
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 600,
         "key", KEY["space"], "sleep", 300, "keyup", KEY["alt"], "sleep", 400)
    check("deck-opens", report_after("deck-opened", m) is not None)
    d = report_after("window-pie-opened", m, secs=1) or report_after("window-pie-requested", m, lambda d: d.get("from") == "deck", secs=1)
    check("deck-gets-keys", d is not None, json.dumps(d)[:200])
    # After Alt is let go the pie stays for the pointer; a right-click closes it
    # at the top level (rule 1.12), and the deck with it.
    fake("move", 40, 40, "sleep", 100, "click", "right", "sleep", 400)
    check("deck-closes", report_after("deck-closed", m) is not None)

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
    return opened, view


def close_overview():
    m = mark()
    fake("key", KEY["esc"], "sleep", 200)
    return report_after("overview-closed", m) is not None


def cell_with(view, window_id):
    for c in (view or {}).get("cells", []):
        if window_id in c["windows"]:
            return c
    return None


def centre(rect):
    return rect[0] + rect[2] // 2, rect[1] + rect[3] // 2


def pie_on(view, window_id):
    """Right-click the group holding window_id; returns the window-pie-opened report."""
    c = cell_with(view, window_id)
    if not c:
        return None
    x, y = centre(c["rect"])
    m = mark()
    fake("move", x, y, "sleep", 100, "click", "right", "sleep", 300)
    return report_after("window-pie-opened", m)


def slice_of(pie, sid):
    for sl in pie["slices"]:
        if sl["id"] == sid:
            return sl
    return None


def click_slice(pie, sid):
    sl = slice_of(pie, sid)
    m = mark()
    fake("move", sl["point"][0], sl["point"][1], "sleep", 150, "click", "left", "sleep", 400)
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
    """Alt+Tab flips one card at a time and switches windows (rules 5.16, 5.17)."""
    ids = setup()
    if not ids:
        return
    for t in ("Beta one", "Alpha two", "Alpha one"):  # focus order: Alpha one, Alpha two, Beta one
        run_action({"type": "window.activate", "window": ids[t]})
        time.sleep(0.4)
    check("start", active_title() == "Alpha one", active_title())
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 500, "keyup", KEY["alt"], "sleep", 500)
    check("one-tab-switches-to-the-previous", active_title() == "Alpha two", active_title())
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 300, "key", KEY["tab"], "sleep", 500,
         "keyup", KEY["alt"], "sleep", 500)
    flips = [r for r in reports()[m:] if r["event"] == "deck-flip"]
    info("flips", json.dumps([f["data"] for f in flips]))
    check("two-tabs-cross-groups", active_title() == "Beta one", active_title())
    # Space: the window pie on the raised card; it stays after Alt is let go.
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 500, "key", KEY["space"], "sleep", 500,
         "keyup", KEY["alt"], "sleep", 500)
    pie = report_after("window-pie-opened", m)
    check("space-opens-the-pie", pie is not None, json.dumps(pie)[:300])
    if pie:
        target = pie["window"]
        m2 = choose(pie, "minimize")
        a = report_after("action", m2, lambda d: d.get("type") == "window.minimize" and d.get("from") == "deck")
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
    pie = pie_on(view, ids["Alpha one"]) or pie_on(view, ids["Alpha two"])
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
        fake("move", x, y, "sleep", 100, "click", "left", "sleep", 600)
        ws = {w["id"]: w for w in probe("restored")["windows"]}
        check("tile-set-comes-back-as-one-unit", not ws[tiled_left]["minimized"] and not ws[ids["Beta one"]]["minimized"])
        check("picking-closes-the-overview", not overview_open())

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
    pie = pie_on(view, ids["Beta one"])
    m = click_slice(pie, "close")
    pie = report_after("window-pie-opened", m, lambda d: d.get("level", 1) >= 2, secs=2) or pie
    sl = slice_of(pie, "close")
    check("close-is-a-pull", sl is not None and sl["control"] == "pull", json.dumps(sl))
    cx, cy = pie["center"]
    fake("move", sl["point"][0], sl["point"][1], "sleep", 150, "down", "left", "sleep", 100,
         "move", (sl["point"][0] + sl["rim"][0]) // 2, (sl["point"][1] + sl["rim"][1]) // 2, "sleep", 100,
         "move", sl["rim"][0], sl["rim"][1], "sleep", 200, "up", "left", "sleep", 500)
    closed = wait(lambda: "Beta one closed" in open(WIN_LOG).read(), 3)
    check("close-pulled-past-the-rim", bool(closed), "")
    close_overview()

    # The categories' other items (maintainer decision 2026-11-30), each on
    # the window the pie opened on (a group's front window).
    def by_id(tag):
        return {w["id"]: w for w in probe(tag)["windows"]}

    opened, view = open_overview("timepiece")
    pie = pie_on(view, tiled_left)  # Beta one is closed by now
    target = pie["window"]
    m = choose(pie, "tile-left", "tile-top-left")
    report_after("action", m, lambda d: d.get("type") == "window.tile")
    time.sleep(0.5)
    g = by_id("corner")[target]["geometry"]
    check("tile-top-left-is-the-top-left-quarter", g == [0, 0, 640, 400], json.dumps(g))
    view = report_after("overview-view", m, lambda d: len(d.get("cells", [])) > 0, secs=2) or view
    pie = pie_on(view, target)
    m = choose(pie, "keep-on-top", "keep-below")
    a = report_after("action", m, lambda d: d.get("type") == "window.keep-below")
    check("keep-below-flips", a is not None and by_id("kb")[a["window"]]["keepBelow"], json.dumps(a))
    fake("key", KEY["esc"], "sleep", 300, "key", KEY["esc"], "sleep", 300)
    pie = pie_on(view, target)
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
        # at 6 o'clock), so start the pull at the side of its sector, clear of
        # the parent, and pull outward along that line.
        import math
        cx, cy = pie["center"]
        a = math.radians(sl["angle"] + 18)
        r0 = math.hypot(sl["point"][0] - cx, sl["point"][1] - cy)
        r1 = math.hypot(sl["rim"][0] - cx, sl["rim"][1] - cy)
        p0 = (round(cx + r0 * math.sin(a)), round(cy - r0 * math.cos(a)))
        p1 = (round(cx + r1 * math.sin(a)), round(cy - r1 * math.cos(a)))
        fake("move", p0[0], p0[1], "sleep", 150, "down", "left", "sleep", 100,
             "move", (p0[0] + p1[0]) // 2, (p0[1] + p1[1]) // 2, "sleep", 100,
             "move", p1[0], p1[1], "sleep", 200, "up", "left", "sleep", 500)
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
    check("still-open", overview_open())
    check("esc-closes", close_overview())



def drag(frm, to, steps=6):
    """Press at frm, move to `to` in steps, let go: one fake-input batch."""
    batch = ["move", frm[0], frm[1], "sleep", 100, "down", "left", "sleep", 150]
    for i in range(1, steps + 1):
        batch += ["move", frm[0] + (to[0] - frm[0]) * i // steps, frm[1] + (to[1] - frm[1]) * i // steps, "sleep", 60]
    batch += ["sleep", 200, "up", "left", "sleep", 500]
    fake(*batch)


LETTER = {"w": 17, "o": 24, "r": 19, "k": 37}


def case_custom():
    """Custom mode: drag to regroup, the new-group slot, naming (plate wov-group)."""
    ids = setup()
    if not ids:
        return
    opened, view = open_overview("timepiece")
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
    check("new-group-name-ready-to-edit", view is not None and view["renaming"] == "New group", json.dumps(view)[:200])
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

    # The deck shows the same groups (one QML engine, one Shared state).
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 700, "keyup", KEY["alt"], "sleep", 300)
    d = report_after("deck-groups", m, lambda d: len(d.get("groups", [])) > 0)
    check("the-deck-has-them-too", d is not None and group_sets(d["groups"]) == sets, json.dumps(d)[:300])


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


def main():
    case = os.environ["TT_CASE"]
    open(RESULT, "w").close()
    try:
        globals()["case_" + case.replace("-", "_")]()
    except Exception as e:  # a crash in the driver is a failure, not a hang
        check("driver", False, repr(e))
    info("reports", json.dumps([r for r in reports() if r["event"] != "windows"])[-6000:])
    out("done")


main()
