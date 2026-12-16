# The window overview opens and closes with its windows in flight (2026-12-16, branch `overview-flight`)

The approved motion study "The window overview opens and closes". Before, every window was in its group in the next picture, and back in one step.

- **Opening:** every window's live picture goes from its place on the desktop to its card, 480 ms at the default speed, in-out, while the desktop dims. Names and the mode switch fade in over 320 ms, from 320 ms on. Panels and The Timepiece's band or bead fade where they are.
- **Closing,** by choosing a window, Esc, the shortcut or a click on the desktop: the same way back, the chosen window on top, and only then the effect ends. A key or a click on the way ends it at once, so nobody waits for it. Closed while it opens, it turns round where it is.
- **At once, as before:** Alt+Tab in every form, and with effects off. The overview's own speed setting counts.
- **How** (`src/kwin/qml/Flight.qml`): a layer of its own with one progress value, transforms only. The groups' cards are in place all the while and take the pointer, but are not seen until the windows have landed.
- **Measured** on the Dell (old Intel graphics, 3440x1440 at 1.25, 15 windows of five apps, KWin's own frame log, medians of four, twice by turns): a frame of the flight takes 13 to 15 ms, the same as a frame of the overview before (13 to 14), so the moving windows cost nothing more. That is 60 pictures a second there, not 120. The first one comes after 90 ms instead of 121 to 165.
- **Tests:** `e2e.flight` (new): every window flies, from its real place to where its card rests, also a minimized one, and back; a key hurries it; it turns round in flight; a chosen window becomes active; Alt+Tab and effects off do not fly. On the Dell's GPU all other cases pass as well, `titlebar` and the two-screen ones among them. Not run: `reader` (needs a tool that is not there) and `fallback` (needs a machine without Tick-Tock installed).

## Open points

- While the windows fly back, KWin still holds the keyboard (as in its own overview): the first key then ends the flight and is not typed into the window.
- `org.ticktock.Windows`' `OverviewOpen` goes false at the end of the flight, up to half a second later than before.

## Interface

- New report `overview-flight` (`docs/dbus-api.md`), for tests.
