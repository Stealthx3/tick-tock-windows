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


def fake(*args):
    subprocess.run([FAKE] + [str(a) for a in args], stdout=APP_LOG, stderr=APP_LOG, timeout=30)


def start_host():
    subprocess.Popen([HOST], stdout=APP_LOG, stderr=APP_LOG)
    wait(lambda: "true" in dbus("NameHasOwner", "string:org.ticktock.Windows", dest="org.freedesktop.DBus",
                                path="/", iface="org.freedesktop.DBus"), 5)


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

    # The Alt+Tab deck: the TabBox package loads, and Space reaches its QML.
    # One fake-input run per chord: KWin lets go of a fake device's held keys
    # when its client disconnects.
    m = mark()
    fake("keydown", KEY["alt"], "sleep", 100, "key", KEY["tab"], "sleep", 600,
         "key", KEY["space"], "sleep", 300, "keyup", KEY["alt"], "sleep", 400)
    check("deck-opens", report_after("deck-opened", m) is not None)
    d = report_after("window-pie-requested", m, lambda d: d.get("from") == "deck")
    check("deck-gets-keys", d is not None, json.dumps(d))
    check("deck-closes", report_after("deck-closed", m) is not None)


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
