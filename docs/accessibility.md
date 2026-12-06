# Accessibility (phase 7.1)

| Surface | On the AT-SPI bus | State |
|---|---|---|
| Screen-reader list (`src/host/ReaderList.qml`) | yes (own layer-shell window) | Pane "Pie menu", popup menu, menu items with name, description, selected and focused; announces each aim. Tested by `e2e.reader` (pie engine's `atspi-walk.py`, opt-in: needs python-gobject) and `tests/qml/tst_readerlist.qml`. |
| Overview, Alt+Tab deck, window pie inside them | **no** | Known upstream gap: they run inside KWin's compositor process (a QML scene effect and TabBox package), which is not on the accessibility bus. While a screen reader runs, the list above stands in for both. |
| Tiling preview | no | KWin's own (not ours). |

Everything else of this project is the KWin side or the host's D-Bus service; none has widgets. The gap is an upstream KWin matter (QML scene effects publishing an accessibility tree); it is not filed (the maintainer chose no upstream filing, `docs/decisions.md`).
