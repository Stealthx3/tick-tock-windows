<!-- SPDX-FileCopyrightText: Tick-Tock contributors -->
<!-- SPDX-License-Identifier: GPL-2.0-or-later -->

# 2027-01-01: the screen-reader list keeps its keys (branch fix/reader-esc-race)

`e2e.reader` failed once at `alt-tab-speaks-the-selection` in the whole-shell CI on Ubuntu 26.04 (Plasma 6.6): the list said "Alpha two, alpha, in alpha" without "Switch windows." before it. Two faults of the program were behind it. The test did not check for the first one.

## Cause

1. **The list could come back deaf.** Renaming a group, changing the group mode and Group with… close the list, and the KWin side opens it again within milliseconds. Now and then it came back without the keyboard: it covered the screen and ignored every key, Esc included.
   - The Wayland trace shows that the compositor is right: it sends the surface `leave`, then `enter`, then the keys.
   - Qt drops them. It handles a lost keyboard a little later than `leave`. When the same window is shown again before that, the loss is handled after the new `enter`, and the window stays inactive.
   - It is not a key sent too early: the list had been open for about 640 ms when Esc was pressed, and a second Esc did nothing either.
2. **An open list did not say what it became.** Alt+Tab over the open list turned it into the window switcher, but it named only the window. When that window was the row the list was on already, it said nothing at all.

In the failed run the first fault kept the list open, and the second left out the heading.

**A user can meet both.** The first: rename a group or change the group mode with a screen reader on. Alt+Tab or Meta+Tab was the way out. The second: press Alt+Tab while the list is open.

## Done

- **`reader.cpp`:** asked to open while Qt still holds the closed list for the active window, the list waits until Qt has seen the loss (a few milliseconds), then opens.
- **`ReaderList.qml`:** an open list that becomes another one announces its heading: another mode, or Alt+Tab over a window's actions. A refresh stays quiet, as before.
- **New report `reader-keys`** (`has`): when the list gets and loses the keyboard (`docs/dbus-api.md`).
- **`e2e.reader`** waits for `reader-keys` and `overview-closed` where it slept. New checks: the list has the keys after a rename and Esc closes it, and Alt+Tab over the open list says "Switch windows.". It no longer waits 5 s in vain for an opening of a list that is still open after the survey (where the accessibility bus has `ScreenReaderEnabled`).
- **`qml.readerlist`:** `test_anOpenListSaysWhatItBecomes`.

## Tests

Local podman, headless `kwin_wayland --virtual`, every other component at its main of 2027-01-01.

- **Rename, then Esc, in a loop:** the code before lost Esc in 10 of 922 rounds on Plasma 6.6, calm and under CPU load. With the change: 0 of 1251; the list waited in 6 of them.
- **The same with the reopening put 1 to 3 ms after the close:** before, 14 of 379 rounds lost on Plasma 6.6 and 5 of 406 on Plasma 6.8. With the change: 0 of 408 and 0 of 415; the list waited in every round.
- **The new heading checks** (`qml.readerlist` and `e2e.reader`) fail with the `ReaderList.qml` from before.
- **`e2e.reader`:** Plasma 6.6, 20 runs calm and 20 under CPU load; Plasma 6.8, 10 and 10. All passed.
- **The whole suite** once on each: 32 of 32 (Plasma 6.6) and 33 of 33 (Plasma 6.8).

## Open points

- The check for the keys after a rename catches the old fault only when it happens, in about 1 of 100 runs.
- Not heard with a real screen reader: the announcements are checked as reports and over AT-SPI.
- Between the list's closing and its opening again, keys go to the window below, as before.
- Other Tick-Tock programs that hide a window and show the same one again at once could meet the same Qt fault. Not looked into.

## Interface needs

None.
