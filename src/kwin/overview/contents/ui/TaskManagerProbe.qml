// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// Check first (status.md): does libtaskmanager's TasksModel see any window
// when it runs inside KWin? Loaded by main.qml; reported on every opening.
import QtQuick
import org.kde.taskmanager as TaskManager

Item {
    readonly property int count: tasks.count
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
    }
}
