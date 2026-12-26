# Group names in Sora Light (2026-12-26, branch `feat/font-plates`)

Ember's font set (tick-tock-themes `docs/fonts.md`). The maintainer chose on 2026-12-26 which "headings" are in Sora, Ember's display face: only the window overview's group names.

## Done

- **`GroupName.qml`:** the name, and its field while it is renamed, are in Sora Light where Sora is installed, else the system font at the given weight as before.
  - It is picked by style name, because Ubuntu's fonts-sora carries wrong weights.
  - The stacks' names and the spread header both use it. Sizes are unchanged.
- **Pictures:** before and after, at scale 1 and 1.25, are in the planning folder (Font-plates-2026-12-25/pictures/window-overview-group-names-*.png).

## Open points

None.

## Interface needs

None.
