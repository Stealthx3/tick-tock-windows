# Accessibility (phase 7.1)

| Surface | On the AT-SPI bus | State |
|---|---|---|
| Screen-reader list (`src/host/ReaderList.qml`) | yes (own layer-shell window) | Pane "Pie menu", popup menu, menu items with name, description, selected and focused; announces each aim. Tested by `e2e.reader` (pie engine's `atspi-walk.py`, opt-in: needs python-gobject) and `tests/qml/tst_readerlist.qml`. |
| Overview, Alt+Tab deck, window pie inside them | **no** | Known upstream gap: they run inside KWin's compositor process (a QML scene effect and TabBox package), which is not on the accessibility bus. While a screen reader runs, the list above stands in for both. |
| Tiling preview | no | KWin's own (not ours). |
| Close and Force close (round 20's rotating pull) | in the list: yes; in the overview: no (the gap above) | The list never runs a pull on one press: the first Enter says "Press Enter again to Close", the second closes (`tests/qml/tst_readerlist.qml`). The pull's gesture itself is inside KWin, so it has no AT-SPI node. |
| Title bar window pie, list form included | context pies' (own window, on the bus) | Opened by the title bar hook through org.ticktock.WindowPie; its roles and names are context pies' and the pie engine's (their AT-SPI e2e). `e2e.titlebar` checks every slice reaches KWin through org.ticktock.Windows. |

Everything else of this project is the KWin side or the host's D-Bus service; none has widgets. The gap is an upstream KWin matter (QML scene effects publishing an accessibility tree); it is not filed (the maintainer chose no upstream filing, `docs/decisions.md`).

**Second pass (phase 7.1, 2026-12-12):** `e2e.reader` passes on the Dell, with the pie engine's `atspi-walk.py` surveying the list (Pane "Pie menu", popup menu, menu items with names) and the announcements. Nothing new since 12-06 puts a surface of this project on the bus; the overview gap stays as recorded.
