## The end-to-end pulls go past the 110 px notch: in review (branch `pull-past-notch`)

Pins round 31's trial failed in `e2e.pie` on all three systems: the driver pulled Close about 85 px past the rim, and tick-tock-controls#85 moved the notch from 72 to 110 px. Tests only; the host itself does not change.

- `tests/e2e/driver.py`: `NOTCH` is the one copy of the controls' `PullSettings::notchDistance`, and the pulls go to 1.2 times it. `GIVE` is gone: a release anywhere beyond the notch runs the action.
- `e2e.titlebar` pulled straight out by a fixed 240 px, wherever that ended. It now shares the route that stays on the screen with the overview's pie (`pull_out`).
- Open point: nothing in the running shell reports the notch, so a later change of it in tick-tock-controls has to be copied to `NOTCH`. Interface needs: none.
