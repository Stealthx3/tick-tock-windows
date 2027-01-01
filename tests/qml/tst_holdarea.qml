// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The shared press and hold of the overview's cards (src/kwin/qml/gestures): one press is a tap, a hold or neither. No KWin.
import QtQuick
import QtTest
import "../../src/kwin/qml/gestures"

Item {
    id: root
    width: 400
    height: 400

    property var got: []

    component Spot: HoldArea {
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        severalFingers: fingers.several
        onTapped: mouse => root.got.push("tap " + mouse.button)
        onHeld: (x, y, button) => root.got.push("hold " + button + " " + x + "," + y)
        onLost: root.got.push("lost")
    }
    Spot {
        id: area
        width: 200
        height: 200
    }
    // Takes touches itself, as a list does.
    Flickable {
        y: 200
        width: 400
        height: 200
        contentHeight: 1000
        Spot {
            width: 400
            height: 1000
        }
    }
    Fingers { id: fingers }

    TestCase {
        name: "HoldArea"
        when: windowShown

        function init() {
            root.got = [];
        }
        function nothingMore() {
            wait(area.holdMs + 200);
            compare(root.got.length, 0, root.got.join("; "));
        }

        // The shared numbers, also without tick-tock-input.
        function test_theSharedValues() {
            compare(area.holdMs, 500);
            compare(area.holdDistance, 12);
        }

        function test_mouse_data() {
            return [{ tag: "left", button: Qt.LeftButton }, { tag: "right", button: Qt.RightButton }];
        }
        function test_mouse(data) {
            mousePress(area, 100, 100, data.button);
            wait(200);
            mouseRelease(area, 100, 100, data.button);
            compare(root.got, ["tap " + data.button]);
            root.got = [];
            mousePress(area, 100, 100, data.button);
            mouseMove(area, 107, 107); // 10 px
            const from = Date.now();
            tryVerify(() => root.got.length > 0, 2000);
            verify(Date.now() - from > 400, "after " + (Date.now() - from) + " ms");
            compare(root.got, ["hold " + data.button + " 100,100"]);
            verify(area.holding);
            mouseRelease(area, 107, 107, data.button);
            verify(!area.holding);
            compare(root.got, ["hold " + data.button + " 100,100"]); // and no tap
        }

        // Past 12 px it is no hold, also back where it began.
        function test_moved() {
            mousePress(area, 100, 100);
            mouseMove(area, 113, 100);
            mouseMove(area, 100, 100);
            nothingMore();
            mouseRelease(area, 100, 100);
            compare(root.got, ["tap " + Qt.LeftButton]);
        }

        function test_finger() {
            const t = touchEvent(area);
            t.press(1, area, 100, 100).commit();
            wait(200);
            t.release(1, area, 100, 100).commit();
            compare(root.got, ["tap " + Qt.LeftButton]);
            root.got = [];
            t.press(1, area, 100, 100).commit();
            tryVerify(() => root.got.length > 0, 2000);
            t.release(1, area, 100, 100).commit();
            compare(root.got, ["hold " + Qt.LeftButton + " 100,100"]);
        }

        // The release comes before the timer does, which a busy computer held up:
        // the events' own times say that it was a hold.
        function test_busy() {
            const t = touchEvent(area);
            t.press(1, area, 100, 100).commit();
            const until = Date.now() + 700;
            while (Date.now() < until) {}
            t.release(1, area, 100, 100).commit();
            compare(root.got, ["hold " + Qt.LeftButton + " 100,100"]);
        }

        function test_secondFinger_data() {
            return [{ tag: "on the same area", x: 150, y: 150 }, { tag: "on nothing", x: 300, y: 100 }, { tag: "on a list", x: 100, y: 300 }];
        }
        function test_secondFinger(data) {
            const t = touchEvent(root);
            t.press(1, root, 100, 100).commit();
            wait(50);
            t.stationary(1).press(2, root, data.x, data.y).commit();
            nothingMore();
            t.stationary(1).release(2, root, data.x, data.y).commit();
            t.release(1, root, 100, 100).commit();
            compare(root.got, []);
            // Quickly, and both at once.
            t.press(1, root, 100, 100).commit();
            t.stationary(1).press(2, root, data.x, data.y).commit();
            t.stationary(1).release(2, root, data.x, data.y).commit();
            t.release(1, root, 100, 100).commit();
            t.press(1, root, 100, 100).press(2, root, data.x, data.y).commit();
            t.release(1, root, 100, 100).release(2, root, data.x, data.y).commit();
            compare(root.got, []);
            // After the hold: it is over.
            t.press(1, root, 100, 100).commit();
            tryVerify(() => root.got.length > 0, 2000);
            t.stationary(1).press(2, root, data.x, data.y).commit();
            compare(root.got, ["hold " + Qt.LeftButton + " 100,100", "lost"]);
            t.release(1, root, 100, 100).release(2, root, data.x, data.y).commit();
            compare(root.got.length, 2);
            // And the next finger is one again.
            root.got = [];
            t.press(1, root, 100, 100).commit();
            t.release(1, root, 100, 100).commit();
            compare(root.got, ["tap " + Qt.LeftButton]);
        }

        // The press is lost: something else took it.
        function test_lost() {
            mousePress(area, 100, 100);
            area.visible = false;
            nothingMore();
            area.visible = true;
            mouseRelease(area, 100, 100);
            compare(root.got, []);
            mousePress(area, 100, 100);
            tryVerify(() => root.got.length > 0, 2000);
            area.visible = false;
            area.visible = true;
            mouseRelease(area, 100, 100);
            compare(root.got, ["hold " + Qt.LeftButton + " 100,100", "lost"]);
        }
    }
}
