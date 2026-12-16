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

## Close-out of the "differs" rows (2026-12-06, against main at #37)

| Row | Result | Why / source |
|---|---|---|
| `wov-tray`: group badge is the name's initial, not an app icon | still differs | KWin's QML scene has no icon provider wired in here; a window's icon would need `Kirigami.Icon` in the effect's engine, not tried (not small). |
| `wov-tray`: no "Type to filter windows" plate until typing | still differs, open | Plate draws it always, the motion study opens it on typing; no rule speaks and the decision logs do not cover it. Awaiting the maintainer. |
| `wov-group`: new-group slot below the grid, not a card in it | still differs | Placeholder; the plate is the source, not rebuilt. |
| `wov-group`: rename by double-click, plate says click | still differs | Single click already selects/opens the group; no rule speaks. |
| `wov-group`: dragged card has no deeper shadow | still differs | Not built; a theme `overview` token for the shadow would come first. |
| `wov-alttab`: no "Tab order" chips | still differs, open | Plate annotation or part of the screen: awaiting the maintainer. |
| `tile-desk`: amber dashed preview | decided | "Extras (maintainer, 2026-12-04): draw KWin's tiling preview as Ember's amber dashed outline", Decisions-answered-2026-12-01.md. Drawing belongs to the theme's `outline` look (themes); not in this repo. The "Left half" name and edge marks still differ: they need a KWin effect. |
| Motion: Alt+Tab opens the overview, 240 ms | still differs | Only the names fade in; the open motion is not built. |
| Motion: ungrouped deal-out, one row | still differs | Cells lay out in rows. |
| Overview colours and shapes | decided | "Overview look (maintainer)": theme `overview` section, built in #34 (themes#64). |

## Second close-out (phase 7.5, 2026-12-12, main at b057bdc): the rows the audit touched

No decision since 12-06 answers an open row (Decisions-answered, Decisions-pending, Morning-decisions checked).

| Row | Result | Why / source |
|---|---|---|
| `wov-tray`: group badge is the name's initial, not an app icon | fixed (#40) | The badge is the app's icon (`Kirigami.Icon`), a two-pane glyph for tile sets; the initial is only the fallback. |
| `wov-tray`: aimed group's amber edge and glow; tile set side by side in a dashed frame | matches, fixed further (#40) | The edge and glow follow each window as drawn (W-01, W-03); a tile set is drawn at its real geometry (W-04, W-15). |
| `wov-tray`: no "Type to filter windows" plate until typing | still differs, open | Unchanged; awaiting the maintainer. |
| `wov-spread`: "OTHER GROUPS" heading | matches, fixed (#43) | Shown only when other groups exist (audit). |
| `wov-group`: dragged card has no deeper shadow | still differs | Needs a themes `overview` shadow token first (follow-up). |
| `wov-group`: new-group slot below the grid; rename by double-click | still differ | Unchanged. |
| `wov-alttab`: no "Tab order" chips | still differs, open | Unchanged; awaiting the maintainer. |
| `tile-desk`: name and edge marks | still differ | Need a KWin effect; the amber preview stays the theme's (decided 2026-12-04). |
| Motion: Alt+Tab opens the overview (240 ms); ungrouped deal-out in one row | still differ | Unchanged. |

## The approved overview design (2026-12-15)

Rows settled by the maintainer's decisions of 2026-12-15 (`docs/decisions.md`). The artbook edits they need are listed in the design note's "Artbook edits needed"; the plates still show the earlier design.

| Row | Result |
|---|---|
| `wov-group`: rename by double-click, plate says click | fixed: one click, in place, in every tab |
| `wov-group`: groups made only in Custom | decided: from any tab, and the overview goes to Custom |
| `wov-tray`: tile sets | decided: the Tile sets tab shows the workspace's layers, numbered |
| `wov-group`: badge of a hand-made group | added: not in the plate; placeholder colour |
| Rule 5.14: title bars peek out above the front window | fixed for stacks of windows of different shapes |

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
