# Decisions

The maintainer's decisions for tick-tock-windows, as relayed by the integration session (tick-tock-shell). The full lists are in the shell's planning notes ("Decisions-answered-2026-12-01"); `docs/status.md` says where each one is built.

## 2026-12-03: screen readers and the overview (interim mode)

A screen reader cannot reach anything inside KWin's overview effect (its tree for KWin is empty). The maintainer chose to build an interim screen-reader mode here, and not to file the gap upstream: while a screen reader runs, the overview steps aside and a window list from a Tick-Tock process opens over the desktop, speaks groups and windows as the aim moves, and covers Alt+Tab too. With no screen reader, nothing changes.

Built as a list, not a pie (the decision allowed either), with the window pie's own categories as each window's actions.

## 2026-12-01: M5 signed off

The maintainer signed off milestone M5 for this project and accepted the four defaults this project proposed:

| Question | Decision |
|---|---|
| The window pie outside the overview: does this project take `org.ticktock.WindowPie` over from context pies? | No. It stays in tick-tock-context-pies. Its host forwards `window.*` actions to `org.ticktock.Windows.RunAction` and reads `Grouped`. |
| Group with…: how is the group to join picked? | The overview opens in Custom mode, and the next group picked is the one joined. |
| A tile set's name | Its apps' names, most recent first, each once, joined with " + " ("App + App"). |
| The overview's colours | The active theme's `accent` (the attention amber), `label` (text) and `surface` (the dim), until the artbook names the overview's tokens. |

## 2026-12-01: earlier the same day

| Number | Decision | PR |
|---|---|---|
| 18 | Settings: KConfigXT classes, one `~/.config/ticktockrc`, one group per component. Speeds: `[Animation] AllEffects` (shared, owned by tick-tock-themes) and `[Windows] OverviewSpeed` and `CardFlipSpeed`; Standard is twice the motion studies' timings ("keep today's feel"). | #21 |
| 25 | Letting go of Alt with the Alt+Tab pie open: kept as built; the pie stays. | #22, #23 |
| 26 | The quick Alt+Tab tap and Shift+Tab: kept as KWin's TabBox does them. | #22 |
| 27, 28 | Card-flip overlap (40 ms) and the overview motion (260 ms regroup, 320 ms spread, 380 ms deal-out, 160 ms name fade), built as written, to be tuned on the Dell. | #20, #21 |
| 29, 30 | Meta+Tab opens the window overview. Tile sets stay named by their apps. | #22, #19 |
| — | Alt+Tab's flips happen inside the overview's space; no separate deck, no long-press glide. | #23 |
| 31 | Custom mode's placeholders stay until the artbook draws them. | #22 |
| 32 | A child slice pointing back at its parent is offset (the pie engine); Force close inside Close tested. | #24 |
| — | Ungroup in the title bar's pie: `org.ticktock.Windows.Grouped(s window) → b`. | #18 |
