# SPDX-FileCopyrightText: Tick-Tock contributors
# SPDX-License-Identifier: GPL-2.0-or-later

# Host layer: Plasma-facing code, versioned with Plasma (KDE foundations p. 10).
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

# tick-tock-windows: org.ticktock.Windows on the session bus (docs/dbus-api.md).
# The service itself is a static library, for its unit test (tests/host).
add_library(tick_tock_windows_service STATIC windowsservice.cpp windowsservice.h animationspeed.cpp animationspeed.h reader.cpp reader.h)
kconfig_add_kcfg_files(tick_tock_windows_service windowssettings.kcfgc)
target_include_directories(tick_tock_windows_service PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}" "${CMAKE_CURRENT_BINARY_DIR}")
target_link_libraries(tick_tock_windows_service PUBLIC Qt6::Gui Qt6::Qml Qt6::Quick Qt6::DBus KF6::KIOGui KF6::Service KF6::ConfigGui LayerShellQt::Interface)
add_executable(tick-tock-windows main.cpp)
# The screen-reader mode's list (reader.h).
qt_add_resources(tick-tock-windows reader PREFIX /ticktock/windows FILES ReaderList.qml)
install(FILES windowssettings.kcfg DESTINATION ${KDE_INSTALL_KCFGDIR}) # for the Tick-Tock modules in System Settings (themes settings-map)
target_link_libraries(tick-tock-windows PRIVATE tick_tock_windows_service)
install(TARGETS tick-tock-windows ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
if(TARGET KF6::Crash)
    target_link_libraries(tick-tock-windows PRIVATE KF6::Crash)
    target_compile_definitions(tick-tock-windows PRIVATE TICKTOCK_WINDOWS_HAS_KCRASH)
endif()
