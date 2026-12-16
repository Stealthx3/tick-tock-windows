# The overview's badges draw apps with the theme's own icons (2026-12-16)

A group's badge asks the theme for the app's icon by its desktop file id, and keeps the window's own icon where the theme has none or the themes module is missing.

Ember has icons of its own for apps (tick-tock-themes#152). An app without one looks as before, and "Ember's app icons" in Look and Sound turns them off here too.

Tested with tick-tock-themes#152: this repository's tests that touch these icons. Interface needs: none.
