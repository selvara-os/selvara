/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>

#include <functional>

class QDBusServiceWatcher;

// "Restart into Windows" (docs/features/restart-into-other-system.md,
// ADR-0481 to ADR-0483): the other systems this computer can start once,
// from /usr/libexec/@DISTRO_ID@/other-system, and the restart into one of
// them. The system menu, Search and the Actions menu ask for the
// confirmation through askRestart; the confirmation calls restartInto,
// which has the helper choose the next start (through pkexec) and then
// restarts the usual way, through ksmserver. If an application cancels the
// restart, the choice is taken back, so that a later restart starts this
// system as usual.
//
// On the session bus as org.@DISTRO_ID@.Shell /OtherSystems, interface
// org.@DISTRO_ID@.OtherSystems, and as the handler of the action
// "restart-other-system" (org.@DISTRO_ID@.ActionHandler).
class OtherSystems : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.@DISTRO_ID@.OtherSystems")
    // [{ id, kind, name }], in the order the helper gives (the firmware's
    // order); empty when there is no other system.
    Q_PROPERTY(QVariantList systems READ systems NOTIFY systemsChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    // How the helper is run (tests replace it): program, arguments, and
    // what to do with its exit code and output.
    using Runner = std::function<void(const QString &program, const QStringList &arguments, std::function<void(int, const QString &)> done)>;

    explicit OtherSystems(QObject *parent = nullptr);

    void exportOnBus();
    void setRunner(const Runner &runner);
    // Parses the helper's list: one "ID<tab>KIND<tab>NAME" per line.
    static QVariantList parse(const QString &output);

    QVariantList systems() const;
    bool busy() const;
    // The name of a system by its id, empty when unknown.
    Q_INVOKABLE QString nameOf(const QString &id) const;

    // Reads the list again.
    Q_INVOKABLE void refresh();
    // Chooses id for the next start and restarts. restartFailed when the
    // helper refuses.
    Q_INVOKABLE void restartInto(const QString &id);

    // D-Bus: shows the confirmation for id (the first system when empty).
    Q_SCRIPTABLE void askRestart(const QString &id);
    // D-Bus: the ids, for tests and Settings.
    Q_SCRIPTABLE QStringList ids() const;

Q_SIGNALS:
    void systemsChanged();
    void busyChanged();
    void restartRequested(const QString &id, const QString &name);
    void restartFailed(const QString &id, const QString &name);

private:
    void setBusy(bool busy);
    void watchForCancel();
    void cancelIfStillRunning();

    QVariantList m_systems;
    bool m_busy = false;
    Runner m_run;
    QDBusServiceWatcher *m_shutdownWatcher = nullptr;
};
