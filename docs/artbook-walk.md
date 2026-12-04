<!-- SPDX-FileCopyrightText: Tick-Tock contributors -->
<!-- SPDX-License-Identifier: GPL-2.0-or-later -->

# Artbook walk: windows (plan task 7.5, 2026-12-04)

Plates `wov-*` and `tile-desk` (artbook ed. 5.13), against screenshots of the overview in a nested KWin on the Dell (GPU renderer; Qt's software renderer draws no window thumbnails in screenshots), Ember theme.

## Plates

| Plate | State | Notes |
|---|---|---|
| `wov-tray` | Matches, with the differences below | Fixed: the mode switch is a pill with a sliding amber thumb; group names left, with an "N windows" chip; the aimed group has an amber edge with a soft glow and an amber name; a tile set shows side by side in a dashed frame; the hint pill. Differs: the badge shows the name's initial, not an app icon, as the plate does; no "Type to filter windows" plate until typing (the plate draws it always, the motion study opens it on typing: **decision**). |
| `wov-spread` | Matches | Fixed: "‹ All groups", the group's name, "N windows · most recent first", "OTHER GROUPS", the hint pill. The pie is context pies'; its icons are the theme's. The study's "the hub goes home" is left off the hint. |
| `wov-group` | Matches, with differences | Fixed: the dashed amber drop frame and the "Add to <group>" pill, "Drop here for a new group". Differs: that slot sits below the grid, not as a card in it (placeholder); names are renamed by double-click (the plate says click); the dragged card has no deeper shadow. |
| `wov-alttab` | Matches, with differences | Fixed: the raised card's title bar is amber with its title. Not built: the "Tab order" chips under the stacks (**decision**: part of the screen, or plate annotation, like the flip strip and the key list?). |
| `wov-open` | Not a screen of this project | The five ways in. Alt+Tab, The Timepiece, the gesture and the home pie are built or are their owners'; controller and remote are not release 1. |
| `wov-tv`, `wov-xr` | Reference only | Not release 1. |
| `tile-desk` | KWin's own | Edge and corner tiling is KWin's quick tiling (halves, quarters, top maximizes), with KWin's outline as the preview. The plate's amber dashed preview, "Left half" name and edge marks are not drawn: a theme's `outline` look could cover the preview (sent to themes); name and edge marks would need a KWin effect (**decision**). |

## Motion (timings authored; Standard plays them doubled)

| Motion | Study | Built |
|---|---|---|
| Regroup | 260 ms | 260 ms |
| Spread, others shrink to a row | 320 ms | 320 ms |
| Ungrouped deal-out | 380 ms, one row | 380 ms; the cells are laid out in rows, so many windows make more than one |
| Names and switch fade in | 160 ms | 160 ms |
| Switch thumb slides | (no length) | Added, 160 ms placeholder |
| Search plate in, out; unmatched groups dim | 140, 160, 140 ms | Added the plate's fade (140, 160); dim 140 |
| Alt+Tab card flip | 60 up, 60 down, 40 overlap | Same |
| Alt+Tab opens the overview | 240 ms | **Lacking:** only the names fade in |
| Keep-on-top badge pops | 160 ms | Added (placeholder glyph) |
| Drag: lift, 3 %, lean | 120 ms | Same, without the deeper shadow |
| Drop on a group or the empty slot | 260 ms | 260 ms (the regroup move) |
| Window tiling | (study of rule 5.12) | KWin's own; `TilingSpeed` declared only |

## Colours and shapes the plates use (now the theme's `overview` tokens, themes#64)

Dim `#0E1118`; card `#1C2029`, its bar `#232834`, border white 8 %; text `#E9EDF3`, muted 60 % and 50 %; amber `#FFB23F`, glow amber 22 %; chip white 10 %; text on amber = dim; group badge colours `#6FA8FF #57C7A4 #E58A5C #C79BFF #F2C14E #FF8A8A`. Radii: card 10, glow 14, drop frame 16, pills fully round. The overview reads `ActiveTheme.theme.overview`; without that section, and with the Plasma colours, it derives them from `accent`, `windowText` and `window`.
