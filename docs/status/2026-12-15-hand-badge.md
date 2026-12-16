# The hand-made badge's colour comes from the theme (2026-12-15)

- The badge of a group made by hand takes `overview.handBadge` (tick-tock-themes#144), through `Look.handBadge`. Without it (a theme that lacks the key, an older themes module) it keeps #c79bff. Its glyph stays in `Look.dim`, as the contrast was checked against that.
- Automatic badges no longer use that colour while the theme defines it: Ember's fourth is the same, so an app's stack could look made by hand. A name that lands on it takes the next colour; every other name keeps its own.
- Unchanged: with the Plasma colours the overview draws no group badges at all, the hand-made one included, because there are no badge colours to draw them with.

Tested: `qml.grouping` (the colours), `e2e.theme` (a theme with its own `handBadge`, or the fallback with an older themes module), and on the Dell the whole suite.

This ends the interface need noted in `2026-12-15-overview-grouping.md`. Interface needs: none.
