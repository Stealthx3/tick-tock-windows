# SPDX-FileCopyrightText: Tick-Tock contributors
# SPDX-License-Identifier: GPL-2.0-or-later

cmake_minimum_required(VERSION 3.24)

project(TickTockWindows VERSION 0.1.0 LANGUAGES CXX)

# Minimums: the oldest stack the supported Plasma range can bring (see
# tick-tock-shell/docs/status.md, "Toolchain minimums", an open point).
set(QT_MIN_VERSION "6.8.0")
set(KF_MIN_VERSION "6.13.0")

find_package(ECM ${KF_MIN_VERSION} REQUIRED NO_MODULE)
list(APPEND CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs6)
include(KDECompilerSettings NO_POLICY_SCOPE)
if(PROJECT_IS_TOP_LEVEL)
    # Global settings (uninstall target, output folders) belong to the top level
    # only; tick-tock-shell includes this project with FetchContent.
    include(KDECMakeSettings)
endif()
include(ECMSetupVersion)
include(ECMQmlModule)
include(CMakePackageConfigHelpers)
include(FeatureSummary)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# No implicit conversions between char strings, QString and QUrl, for every
# target here and in tests: Debian 13's stricter build caught what Arch did
# not (timepiece#125, pie-engine#100). Directory scope: a superbuild that
# includes this project keeps its own settings.
add_compile_definitions(QT_NO_CAST_FROM_ASCII QT_NO_CAST_TO_ASCII QT_NO_URL_CAST_FROM_STRING)

option(TICKTOCK_BUILD_RENDERER "Build the renderer layer (QML module on Qt Quick)" ON)
option(TICKTOCK_BUILD_HOST "Build the Plasma host layer where a component has one" ON)

ecm_setup_version(PROJECT
    VARIABLE_PREFIX TICKTOCK_WINDOWS
    VERSION_HEADER "${CMAKE_CURRENT_BINARY_DIR}/src/core/ticktock_windows_version.h"
    PACKAGE_VERSION_FILE "${CMAKE_CURRENT_BINARY_DIR}/TickTockWindowsConfigVersion.cmake"
    COMPATIBILITY SameMinorVersion
)

# Core layer: C++ standard library only, no Qt GUI and no Plasma.
add_subdirectory(src/core)

# Renderer layer: a QML module on Qt 6 (KDE Frameworks join as they are needed).
if(TICKTOCK_BUILD_RENDERER)
    find_package(Qt6 ${QT_MIN_VERSION} REQUIRED COMPONENTS Core Qml Quick)
    add_subdirectory(src/renderer)
endif()

# Host layer: needs Plasma's own libraries (libtaskmanager comes from plasma-workspace).
# Off in the Plasma-free CI job, which proves core and renderer need no Plasma.
if(TICKTOCK_BUILD_HOST)
    find_package(LibTaskManager REQUIRED)
    find_package(LayerShellQt REQUIRED) # the screen-reader list's surface
    find_package(Qt6 ${QT_MIN_VERSION} REQUIRED COMPONENTS Gui Qml Quick DBus)
    find_package(KF6 ${KF_MIN_VERSION} REQUIRED COMPONENTS KIO Service Config)
    find_package(KF6Crash ${KF_MIN_VERSION} QUIET) # auto-restart after a crash (src/host/main.cpp)
    add_subdirectory(src/host)
    add_subdirectory(src/kwin)
endif()

if(BUILD_TESTING)
    add_subdirectory(tests)
endif()

# Exported, versioned CMake package: find_package(TickTockWindows 0.1 REQUIRED)
set(CMAKECONFIG_INSTALL_DIR "${KDE_INSTALL_CMAKEPACKAGEDIR}/TickTockWindows")
configure_package_config_file(
    "${CMAKE_CURRENT_SOURCE_DIR}/cmake/TickTockWindowsConfig.cmake.in"
    "${CMAKE_CURRENT_BINARY_DIR}/TickTockWindowsConfig.cmake"
    INSTALL_DESTINATION "${CMAKECONFIG_INSTALL_DIR}"
)
install(FILES
    "${CMAKE_CURRENT_BINARY_DIR}/TickTockWindowsConfig.cmake"
    "${CMAKE_CURRENT_BINARY_DIR}/TickTockWindowsConfigVersion.cmake"
    DESTINATION "${CMAKECONFIG_INSTALL_DIR}"
)
install(EXPORT TickTockWindowsTargets
    NAMESPACE TickTock::
    FILE TickTockWindowsTargets.cmake
    DESTINATION "${CMAKECONFIG_INSTALL_DIR}"
)

if(PROJECT_IS_TOP_LEVEL)
    feature_summary(WHAT ALL INCLUDE_QUIET_PACKAGES FATAL_ON_MISSING_REQUIRED_PACKAGES)
endif()
