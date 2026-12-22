// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The installation of a Quick Fix or a Security Update in the running
// session (Nightly 3 Block 0 item 7): a Ring first, then PackageKit installs
// the packages the plan of Software Update chose. The plan itself (the same
// transaction as apt-get full-upgrade, never a removal of a part of the
// system) is made and checked by the update module before this starts.
#pragma once

#include <PackageKit/Transaction>

#include <QObject>
#include <QString>
#include <QStringList>

class QProcess;

class InstallNow : public QObject
{
    Q_OBJECT

public:
    explicit InstallNow(QObject *parent = nullptr);

    // Makes a Ring labelled `ringNote`, then installs `ids` (PackageKit ids).
    // No Ring, no installation: a failed Ring ends in ringFailed() with
    // nothing changed. A system where Rings are not possible at all (no
    // Btrfs layout) installs without one, as the update at a restart does.
    void start(const QStringList &ids, const QString &ringNote);
    bool running() const;

Q_SIGNALS:
    // "ring" while the Ring is made, "installing" while PackageKit works.
    void stageChanged(const QString &stage);
    // Percent of the installation, -1 when PackageKit does not say.
    void progress(int percent);
    // A Ring could not be made: nothing was changed.
    void ringFailed(const QString &details);
    // PackageKit failed. `changed` is true once it had started to install:
    // the system may then be half way between two versions.
    void failed(PackageKit::Transaction::Error error, const QString &details, bool changed);
    // Done. `restartHint`: PackageKit or the system says a restart is due.
    void finished(bool restartHint);

private:
    void makeRing(const QStringList &ids, const QString &ringNote);
    void install(const QStringList &ids);

    bool m_running = false;
    bool m_ringMade = false;

public:
    // Whether a Ring was made by this run (false when Rings are not possible).
    bool ringMade() const { return m_ringMade; }
};
