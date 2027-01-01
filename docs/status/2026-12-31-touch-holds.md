# A card's press and hold is the shared one (2026-12-31, branch `feat/touch-holds`)

The window pie of an overview card opens by a right-click or a press and hold. The hold was Qt's own: 800 ms, with no limit on how far the press moves. It is now the gesture vocabulary's (tick-tock-shell `docs/design/gesture-vocabulary.md`): 500 ms within 12 px, for a finger, a pen and the mouse's button alike.

## Done

- **`gestures/HoldArea.qml`:** a MouseArea that gives one result for a press, `tapped` or `held`, or neither. The events' own times decide, so a busy KWin neither turns a quick tap into a hold nor loses a hold whose lift came before the timer. A second finger (`gestures/Fingers.qml`) or a lost touch gives neither. The same two files are in tick-tock-home-search, tick-tock-notifications and tick-tock-shell.
- **`Gestures.qml`:** the numbers, from tick-tock-input's `GestureValues`. It is loaded at run time, as the theme is: without the input module, or with one from before its matrix format 16, the overview has the same numbers of its own.
- **The cards** in the grid, in a spread group and in the shrunk row use them.
- **With the mouse:** the pie comes after 500 ms instead of 800 ms, and no longer once the press has moved more than 12 px. A card's drag starts at 12 px instead of Qt's 10, so that a press is a hold or a drag and never between them. Clicks, the right-click and the keys are as they were.
- **Tests:** `qml.holdarea` (the area itself, by mouse and finger), `e2e.hold` (the overview in a nested KWin, by mouse and finger) and a check in `e2e.fallback` that the hold works without the input module.

## Open points

- A press that moved more than 12 px and is let go on the same card still opens the window, as in any MouseArea. The vocabulary calls such a press a stroke and does not say what a stroke on a card does.
- The two files could live in tick-tock-input instead of in four repositories.

## Interface needs

tick-tock-input with `GestureValues` (matrix format 16) for the values to follow it. Not needed to build or to pass the tests.
