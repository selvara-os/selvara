// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "snapshot.h"

#include <QHash>

namespace Monitor
{
// What the installed desktop entries say about one application.
struct AppEntry {
    QString name;
    QString icon;
    bool hidden = false;
};
using AppCatalog = QHash<QString, AppEntry>; // by desktop file name without ".desktop"

struct UnitApp {
    QString id;
    bool autostart = false;
};
// The application of a control group path: the app-* unit the desktop (or
// Flatpak) started it in. Empty id for anything else.
UnitApp appOfCgroup(const QString &cgroup);

// What ending a process would take away.
enum class Risk {
    None,
    System,  // a part of the system: something stops working
    Desktop, // the top bar, the taskbar and the desktop disappear
    Session, // the whole session closes
};
Risk riskOf(const Process &process, uint currentUser);

struct Group {
    QString key;
    QString name;
    QString icon;
    bool isApp = false;
    QString cgroup; // of an app, for its usage history
    QList<int> members; // indexes into Snapshot::processes
    double cpu = 0;
    quint64 memory = 0;
    double disk = -1; // bytes per second, -1 when no member can be read
    Risk risk = Risk::None;
};
// Applications (processes in the unit of a visible desktop entry) and
// background processes (one group per program). Core threads without a
// command line are left to the Details page.
QList<Group> groupProcesses(const Snapshot &snapshot, const AppCatalog &catalog, uint currentUser);
}
