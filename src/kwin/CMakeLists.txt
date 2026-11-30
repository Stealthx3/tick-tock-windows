# SPDX-FileCopyrightText: Tick-Tock contributors
# SPDX-License-Identifier: GPL-2.0-or-later

# The KWin side, all QML and JavaScript (no compiled KWin plugin):
# - org.ticktock.windows.kwin: a QML module with no plugin, shared by the
#   three packages below (KWin loads them into one QML engine);
# - ticktock-overview: the window overview, a QML scene effect;
# - tick-tock-windows: a declarative KWin script that runs window actions;
# - ticktock-deck: the Alt+Tab deck, a window switcher (TabBox) package.
install(DIRECTORY qml/ DESTINATION "${KDE_INSTALL_QMLDIR}/org/ticktock/windows/kwin")
install(DIRECTORY overview/ DESTINATION "${KDE_INSTALL_DATADIR}/kwin/effects/ticktock-overview")
install(DIRECTORY script/ DESTINATION "${KDE_INSTALL_DATADIR}/kwin/scripts/tick-tock-windows")
install(DIRECTORY deck/ DESTINATION "${KDE_INSTALL_DATADIR}/kwin/tabbox/ticktock-deck")
