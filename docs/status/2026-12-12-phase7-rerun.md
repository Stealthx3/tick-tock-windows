# Phase 7, second pass (2026-12-12)

Re-run on main (b057bdc) against the Dell's live build (round 24, rebuilt from every main on 2026-12-11), nested, `--no-tests=error`, in Dell slots.

- **7.6 exit check** (`docs/exit-check.md`): 24 tests, 0 failed; 18 of 19 e2e pass, now including `titlebar` and `reader`; `fallback` skips on the Dell (context pies are installed in Qt's QML folder). `cards` passes on the GPU (W-02). New rows for what the audit changed: cards, Meta+Tab stored, the rotating Close pull, Group with…. Hand checks are unchanged: the four-finger swipe, edge tiling and corners, and Orca.
- **7.1 accessibility** (`docs/accessibility.md`): `e2e.reader` passes with the AT-SPI walk. The list's Close needs Enter twice ("Press Enter again to Close"). The title bar pie is context pies'. The overview gap stays recorded.
- **7.2 crash recovery** (`docs/crash-recovery.md`): `e2e.crash` now leaves no core dump (table#114's preload), restarts within 5 s (0.6 s), and keeps the tile set and Meta+Tab working; the guard holds.
- **7.5 artbook** (`docs/artbook-walk.md`): the rows the audit touched are re-checked. The badge is fixed (#40); the others are unchanged, two of them awaiting the maintainer.

Open (decisions): the "Type to filter" plate, the Tab order chips, W-05's drag hint, W-16's unrelated tiles, W-26's speeds. Follow-up: the dragged card's shadow needs a themes token.
