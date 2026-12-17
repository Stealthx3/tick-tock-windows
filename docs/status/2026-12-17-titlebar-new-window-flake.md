# The titlebar case no longer loses New window's click (2026-12-17)

`tick-tock-windows.e2e.titlebar` failed now and then on the shell's Arch Linux leg (2 of 5 runs): `check new-window FAIL null`, then `force-close FAIL no pie on Beta new`, which needs the window New window opens.

**Cause: the test.** The step before, Window rules…, starts `kcmshell6 kcm_kwinrules`, whose page appears one to two seconds later, while the next step's pie is open. KWin activates the new page, the pie's window is deactivated for a moment, and Qt Quick drops the pointer grab when its window is deactivated. If that happens between the press and the release of the click on New window's category, the release never reaches the pie, the category does not open, and New window is never chosen. The app log shows it: the press, `deactivated "Beta one – context pie"`, `strokes cancelled`, and no release. New window itself always started the app when it was chosen.

The `xdg-desktop-portal` and `fuse init failed` lines in the failing logs are in passing runs too; they are not the cause.

**Fix:** the Window rules step now waits until the rules page is up (it fails when the page never comes), and closes it before the next pie opens. When New window reports no action, the check now says what the pie last ran and which level it shows.

Measured in the `arch-plasma` image (Plasma 6.8.4, Qt 6.12.1), whole shell built against this branch: before the fix, 6 failures in 74 runs, all with the same lost release (and none in 32 more with the Wayland protocol log on, which shifts the timing); after it, 60 passes in 60 runs, and 10 in 10 in the `ubuntu-plasma` image (Plasma 6.6 LTS). Runs went four at a time to load the machine as a CI runner is loaded.

Open points:

- An app window that opens while a pie is up takes the pie's activation away, though the pie's layer-shell surface asks for the keyboard exclusively. Any click in progress is lost, and in one failing run the keyboard stayed with the new window (`KeyboardReady` false, so Esc would not reach the pie). That is product behaviour for the input layer or context pies to look at, not this repository's.

Interface needs: none.
