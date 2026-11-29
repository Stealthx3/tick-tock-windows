# SPDX-FileCopyrightText: Tick-Tock contributors
# SPDX-License-Identifier: GPL-2.0-or-later

# Renderer layer: QML module org.ticktock.windows. Depends on Qt and the core, never on Plasma.
ecm_add_qml_module(TickTockWindowsQml URI "org.ticktock.windows" VERSION 0.1 GENERATE_PLUGIN_SOURCE)
target_sources(TickTockWindowsQml PRIVATE moduleinfo.cpp moduleinfo.h)
target_link_libraries(TickTockWindowsQml PRIVATE Qt6::Qml Qt6::Quick TickTock::WindowsCore)
ecm_finalize_qml_module(TickTockWindowsQml DESTINATION ${KDE_INSTALL_QMLDIR})
