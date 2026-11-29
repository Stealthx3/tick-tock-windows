// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "ticktock_windows.h"
#include "ticktock_windows_version.h"

namespace ticktock::windows
{
std::string_view version() noexcept
{
    return TICKTOCK_WINDOWS_VERSION_STRING;
}
}
