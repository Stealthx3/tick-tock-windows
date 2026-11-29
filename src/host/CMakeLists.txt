# SPDX-FileCopyrightText: Tick-Tock contributors
# SPDX-License-Identifier: GPL-2.0-or-later

# Host layer: Plasma-facing code, versioned with Plasma (KDE foundations p. 10).
# Milestone M0 placeholder that only proves the Plasma dependency resolves.
add_library(tick_tock_windows_host STATIC hostinfo.cpp)
add_library(TickTock::WindowsHost ALIAS tick_tock_windows_host)
set_target_properties(tick_tock_windows_host PROPERTIES EXPORT_NAME WindowsHost POSITION_INDEPENDENT_CODE ON)
target_include_directories(tick_tock_windows_host PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}>"
    "$<INSTALL_INTERFACE:${KDE_INSTALL_INCLUDEDIR}/TickTock/Windows>"
)
target_link_libraries(tick_tock_windows_host PUBLIC TickTock::WindowsCore PRIVATE PW::LibTaskManager)
install(TARGETS tick_tock_windows_host EXPORT TickTockWindowsTargets ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES ticktock_windows_host.h DESTINATION "${KDE_INSTALL_INCLUDEDIR}/TickTock/Windows")
