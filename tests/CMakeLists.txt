# SPDX-FileCopyrightText: Tick-Tock contributors
# SPDX-License-Identifier: GPL-2.0-or-later

# Milestone M0 placeholder test: the core reports the project version.
add_executable(windows_core_version_test core_version_test.cpp)
target_link_libraries(windows_core_version_test PRIVATE TickTock::WindowsCore)
target_compile_definitions(windows_core_version_test PRIVATE EXPECTED_VERSION="${PROJECT_VERSION}")
add_test(NAME tick-tock-windows.core.version COMMAND windows_core_version_test)

# The overview's grouping rules, in QML with no KWin (runs in the Plasma-free build).
find_program(QMLTESTRUNNER_EXECUTABLE NAMES qmltestrunner6 qmltestrunner
    HINTS "${QT6_INSTALL_PREFIX}/${QT6_INSTALL_BINS}" /usr/lib/qt6/bin /usr/lib/x86_64-linux-gnu/qt6/bin)
if(QMLTESTRUNNER_EXECUTABLE)
    add_test(NAME tick-tock-windows.qml.grouping
        COMMAND ${QMLTESTRUNNER_EXECUTABLE} -platform offscreen -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_grouping.qml")
    add_test(NAME tick-tock-windows.qml.readerlist
        COMMAND ${QMLTESTRUNNER_EXECUTABLE} -platform offscreen -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_readerlist.qml")
    add_test(NAME tick-tock-windows.qml.holdarea
        COMMAND ${QMLTESTRUNNER_EXECUTABLE} -platform offscreen -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_holdarea.qml")
else()
    message(STATUS "tick-tock-windows: qmltestrunner not found; the grouping test is skipped")
endif()

# org.ticktock.Windows' own rules (the host layer): reports kept, callers
# trusted, the open state when KWin goes. On a private session bus.
if(TICKTOCK_BUILD_HOST)
    find_package(Qt6 QUIET COMPONENTS Test)
endif()
if(TICKTOCK_BUILD_HOST AND TARGET Qt6::Test)
    add_executable(windows_service_test host/tst_windowsservice.cpp)
    target_link_libraries(windows_service_test PRIVATE tick_tock_windows_service Qt6::Test)
    find_program(DBUS_RUN_SESSION_EXECUTABLE dbus-run-session)
    if(DBUS_RUN_SESSION_EXECUTABLE)
        add_test(NAME tick-tock-windows.host.service COMMAND ${DBUS_RUN_SESSION_EXECUTABLE} -- $<TARGET_FILE:windows_service_test> -platform offscreen)
    else()
        add_test(NAME tick-tock-windows.host.service COMMAND windows_service_test -platform offscreen)
    endif()
endif()

# End to end, in a headless nested kwin_wayland (tests/e2e/run-e2e.sh). Needs
# the host layer, kwin_wayland, python3 and plasma-wayland-protocols (for
# KWin's fake-input protocol).
find_program(KWIN_WAYLAND_EXECUTABLE kwin_wayland)
find_program(PYTHON3_EXECUTABLE python3)
find_package(PlasmaWaylandProtocols QUIET)
if(TICKTOCK_BUILD_HOST AND KWIN_WAYLAND_EXECUTABLE AND PYTHON3_EXECUTABLE AND PlasmaWaylandProtocols_FOUND)
    enable_language(C) # the fake-input tool is plain C
    find_package(Wayland REQUIRED COMPONENTS Client)
    find_package(WaylandScanner REQUIRED)
    set(_fake_sources e2e/fakeinput.c)
    ecm_add_wayland_client_protocol(_fake_sources
        PROTOCOL ${PLASMA_WAYLAND_PROTOCOLS_DIR}/fake-input.xml
        BASENAME fake-input)
    add_executable(windows-fake-input ${_fake_sources})
    set_target_properties(windows-fake-input PROPERTIES AUTOMOC OFF LINKER_LANGUAGE C)
    target_link_libraries(windows-fake-input PRIVATE Wayland::Client m)
    add_executable(windows-test-window e2e/testwindow.cpp)
    target_link_libraries(windows-test-window PRIVATE Qt6::Gui)
    # Preloaded into the host the crash case crashes on purpose: no core dump,
    # so no systemd-coredump entry and no DrKonqi in the real session
    # (tick-tock-table#114's no-core.c).
    add_library(windows-no-core MODULE e2e/no-core.c)
    set_target_properties(windows-no-core PROPERTIES AUTOMOC OFF LINKER_LANGUAGE C PREFIX "")

    # Tick-Tock's QML modules for the window pie inside KWin: this build's
    # (org.ticktock.windows) and, standalone, the ones tests/e2e/lab-deps.sh
    # installs (TICKTOCK_DEPS_QML_DIR); in the integration build they all sit
    # in its bin folder.
    set(_qml_path "${CMAKE_BINARY_DIR}/bin")
    if(TICKTOCK_DEPS_QML_DIR)
        set(_qml_path "${_qml_path}:${TICKTOCK_DEPS_QML_DIR}")
    endif()
    # tick-tock-input's matrix for the pie's PieInputArea inside KWin: set
    # TICKTOCK_INPUT_MATRIX, or it is taken from lab-deps.sh's prefix.
    set(TICKTOCK_INPUT_MATRIX "" CACHE FILEPATH "tick-tock-input's desktop-release1.json, for the end-to-end tests")
    set(_matrix "${TICKTOCK_INPUT_MATRIX}")
    # In tick-tock-shell's build, tick-tock-input is fetched beside this
    # project (FetchContent), and its matrix is in that source tree. Without
    # a matrix the pie inside KWin takes no keys or clicks (PieInputArea:
    # "cannot read the input matrix").
    if(NOT _matrix)
        if(NOT ticktockinput_SOURCE_DIR)
            include(FetchContent)
            FetchContent_GetProperties(TickTockInput)
        endif()
        if(ticktockinput_SOURCE_DIR AND EXISTS "${ticktockinput_SOURCE_DIR}/data/desktop-release1.json")
            set(_matrix "${ticktockinput_SOURCE_DIR}/data/desktop-release1.json")
        endif()
    endif()
    if(NOT _matrix AND TICKTOCK_DEPS_QML_DIR)
        # <prefix>/lib/qml or, on Debian and Ubuntu, <prefix>/lib/<arch>/qml.
        foreach(_up ../.. ../../..)
            if(NOT _matrix AND EXISTS "${TICKTOCK_DEPS_QML_DIR}/${_up}/share/tick-tock/input/desktop-release1.json")
                get_filename_component(_matrix "${TICKTOCK_DEPS_QML_DIR}/${_up}/share/tick-tock/input/desktop-release1.json" ABSOLUTE)
            endif()
        endforeach()
    endif()
    # One test per case_<name> in driver.py, so adding a case needs no edit
    # here (parallel pull requests used to collide on one list).
    # input_probe is a diagnostic, run by hand.
    file(STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/e2e/driver.py" _case_defs REGEX "^def case_[a-z0-9_]+\\(")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/e2e/driver.py")
    set(_cases "")
    foreach(_def IN LISTS _case_defs)
        string(REGEX REPLACE "^def case_([a-z0-9_]+)\\(.*" "\\1" _case "${_def}")
        if(NOT _case STREQUAL "input_probe")
            list(APPEND _cases "${_case}")
        endif()
    endforeach()
    foreach(_case IN LISTS _cases)
        add_test(NAME tick-tock-windows.e2e.${_case}
            COMMAND sh "${CMAKE_CURRENT_SOURCE_DIR}/e2e/run-e2e.sh" ${_case}
                $<TARGET_FILE:tick-tock-windows> $<TARGET_FILE:windows-fake-input>
                $<TARGET_FILE:windows-test-window> "${PROJECT_SOURCE_DIR}" "${_qml_path}")
        set_tests_properties(tick-tock-windows.e2e.${_case} PROPERTIES LABELS e2e TIMEOUT 200 SKIP_RETURN_CODE 77)
        set_property(TEST tick-tock-windows.e2e.${_case} PROPERTY ENVIRONMENT "TT_NO_CORE=$<TARGET_FILE:windows-no-core>")
        if(_matrix)
            set_property(TEST tick-tock-windows.e2e.${_case} APPEND PROPERTY ENVIRONMENT "TICKTOCK_INPUT_MATRIX=${_matrix}")
        endif()
    endforeach()
else()
    message(STATUS "tick-tock-windows: the end-to-end tests need the host layer, kwin_wayland, python3 and plasma-wayland-protocols")
endif()
