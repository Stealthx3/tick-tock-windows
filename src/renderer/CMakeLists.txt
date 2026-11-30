# SPDX-FileCopyrightText: Tick-Tock contributors
# SPDX-License-Identifier: GPL-2.0-or-later

# Renderer layer: QML module org.ticktock.windows. Depends on Qt and the core, never on Plasma.
# It may be loaded into KWin's QML engine (maintainer decision 2026-11-30), so it
# stays Qt-only: no Plasma, no KWin API, no blocking calls.
ecm_add_qml_module(TickTockWindowsQml URI "org.ticktock.windows" VERSION 0.1 GENERATE_PLUGIN_SOURCE)
target_sources(TickTockWindowsQml PRIVATE moduleinfo.cpp moduleinfo.h windowpiemodel.cpp windowpiemodel.h)
target_link_libraries(TickTockWindowsQml PRIVATE Qt6::Qml Qt6::Quick TickTock::WindowsCore)

# The window pie's model lives in tick-tock-context-pies' core (C++ standard
# library only). Without it, WindowPie.available is false and the overview
# falls back to reporting pie requests.
if(NOT TARGET TickTock::ContextPiesCore)
    find_package(TickTockContextPies 0.1 QUIET)
endif()
if(TARGET TickTock::ContextPiesCore)
    target_link_libraries(TickTockWindowsQml PRIVATE TickTock::ContextPiesCore)
    target_compile_definitions(TickTockWindowsQml PRIVATE TICKTOCK_HAVE_CONTEXTPIES=1)
else()
    target_compile_definitions(TickTockWindowsQml PRIVATE TICKTOCK_HAVE_CONTEXTPIES=0)
    message(STATUS "tick-tock-windows: TickTockContextPies not found; the window pie model is left out")
endif()

ecm_finalize_qml_module(TickTockWindowsQml DESTINATION ${KDE_INSTALL_QMLDIR})
