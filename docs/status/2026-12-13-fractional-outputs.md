# Fractional outputs: each surface on its own output at its own scale (2026-12-13)

The maintainer's workstation has an output at scale 1 (1920x1080 at 0,72) and one at 1.25 (3440x1440, logical 2752x1152, at 1920,0); text was jagged and pie slices uneven. KWin gives a client on the 1.25 output a whole-number buffer scale of 2, so a surface without wp_fractional_scale_v1 and a viewport is drawn at 2x and scaled down.

- **Overview and window pie:** not Wayland surfaces. They are a KWin QML scene effect with one view per output (its SceneEffect delegate), and the pie is drawn inside that output's view, so KWin draws each at its output's own scale. The `overview-view` report now carries `dpr` and `screenRect`, and `window-pie-opened` carries `dpr`.
- **Alt+Tab deck:** a transparent TabBox window that draws nothing; what shows is the overview.
- **Screen-reader list:** the one client surface (layer shell). It used to be placed by the compositor. Now the KWin side sends its active output's name, and the host binds the surface to that `QScreen` (`ScreenFromQWindow`) before the surface is made. Qt then follows the output's preferred fractional scale with a viewport. A new `reader-surface` report and a log line give the bound output and devicePixelRatio. Measured: 2 right at `show()`, before the compositor's preferred scale arrives, then 1.25.
- **New e2e `scales`:** two 1920x1080 virtual outputs. kscreen-doctor puts one at scale 1 at 0,72 and the other at 1.25 at 1920,0. It skips without kscreen-doctor. Checks: the overview's view on the 1.25 output is at dpr 1.25 with logical size 1536x864, the other at 1; the window pie on the 1.25 output is at 1.25; the reader list is bound to the 1.25 output and drawn at 1.25.

Dell (dell-slot, `--no-tests=error`): `scales`, `screens`, `pie`, `reader` and `host.service` pass.

Open: the workstation itself (DP-2 at 1.25) is a hand check: overview text and the window pie crisp on both screens.
