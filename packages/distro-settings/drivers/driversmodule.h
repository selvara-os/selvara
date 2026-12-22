// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KQuickConfigModule>

#include <QVariantList>

class QProcess;

// Settings > System Drivers (ADR-0239): the graphics cards and wireless
// adapters, the driver each one uses, where it comes from, whether it is
// open source, whether Secure Boot is on and the driver signed, and for
// NVIDIA cards the driver that suits them in Debian 13. Read-only, with an
// Install button when @DISTRO_ID@-base ships the driver-install helper.
class DriversModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(QVariantList devices READ devices NOTIFY devicesChanged)
    // "on", "off" or "unavailable" (the computer starts in legacy mode).
    Q_PROPERTY(QString secureBoot READ secureBoot CONSTANT)
    // The details read with modinfo and dpkg-query are still coming.
    Q_PROPERTY(bool loading READ loading NOTIFY devicesChanged)
    Q_PROPERTY(bool canInstall READ canInstall CONSTANT)
    Q_PROPERTY(bool installing READ installing NOTIFY installingChanged)
    // The outcome of the last install, in plain words; empty before one.
    Q_PROPERTY(QString installMessage READ installMessage NOTIFY installingChanged)
    Q_PROPERTY(bool installFailed READ installFailed NOTIFY installingChanged)

    // Rings (ADR-0464): whether this system makes them, the newest one taken
    // before a driver change ({name, time, note}, empty when there is none),
    // the ring the system goes back to at the next restart, and the outcome
    // of the last go-back in plain words.
    Q_PROPERTY(bool ringsAvailable READ ringsAvailable NOTIFY ringsChanged)
    Q_PROPERTY(QVariantMap rollback READ rollback NOTIFY ringsChanged)
    Q_PROPERTY(QString pendingRing READ pendingRing NOTIFY ringsChanged)
    // The ring a failed driver change offers as a way back (nothing is
    // scheduled until the person confirms).
    Q_PROPERTY(QString offerRing READ offerRing NOTIFY ringsChanged)
    // The date of the ring the system goes back to at the shutdown.
    Q_PROPERTY(QString pendingTime READ pendingTime NOTIFY ringsChanged)
    Q_PROPERTY(bool rollingBack READ rollingBack NOTIFY ringsChanged)
    Q_PROPERTY(QString rollbackMessage READ rollbackMessage NOTIFY ringsChanged)
    Q_PROPERTY(bool rollbackFailed READ rollbackFailed NOTIFY ringsChanged)
    // Secure Boot key approval (ADR-0208, Nightly 3 Block 2 item 13): a
    // driver built on this computer waits for its key; the one-time code
    // to type on the key-approval screen at the next start once asked for;
    // the reason in plain words when asking failed.
    Q_PROPERTY(bool keyWaiting READ keyWaiting NOTIFY keyChanged)
    Q_PROPERTY(bool approvingKey READ approvingKey NOTIFY keyChanged)
    Q_PROPERTY(QString keyCode READ keyCode NOTIFY keyChanged)
    Q_PROPERTY(QString keyMessage READ keyMessage NOTIFY keyChanged)

public:
    DriversModule(QObject *parent, const KPluginMetaData &data);

    QVariantList devices() const;
    QString secureBoot() const;
    bool loading() const;
    bool canInstall() const;
    bool installing() const;
    QString installMessage() const;
    bool installFailed() const;

    // Runs the helper through pkexec: "nvidia", "nvidia-newer", "nvidia-470"
    // or "wl".
    Q_INVOKABLE void install(const QString &driver);

    bool ringsAvailable() const;
    QVariantMap rollback() const;
    QString pendingRing() const;
    QString pendingTime() const;
    QString offerRing() const;
    bool rollingBack() const;
    QString rollbackMessage() const;
    bool rollbackFailed() const;

    // What going back to the driver ring undoes: the changes after it and
    // after every newer ring, from the helper's data. updates, apps (names),
    // parts (added and removed system parts), settings (files).
    Q_INVOKABLE QVariantMap rollbackSummary() const;
    // Goes back to the ring at the next shutdown (pkexec rings schedule,
    // asked by "drivers"); the page asks the user first, naming the ring
    // and what is lost (ADR-0949). A failure is reported in
    // rollbackMessage, never skipped.
    Q_INVOKABLE void goBack();
    Q_INVOKABLE void cancelGoBack();
    // Asks the session to log out and restart.
    Q_INVOKABLE void restartNow();

    bool keyWaiting() const;
    bool approvingKey() const;
    QString keyCode() const;
    QString keyMessage() const;
    // Asks the firmware to offer this computer's driver key at the next
    // start (pkexec driver-key approve) and keeps the one-time code.
    Q_INVOKABLE void approveKey();

    void load() override;

Q_SIGNALS:
    void devicesChanged();
    void installingChanged();
    void ringsChanged();
    void keyChanged();

private:
    void refresh();
    void readRings();
    void checkKey();
    void runRingsHelper(const QStringList &arguments, const QString &okMessage);

    QVariantList m_devices;
    QString m_secureBoot;
    bool m_loading = false;
    QProcess *m_install = nullptr;
    QString m_installMessage;
    bool m_installFailed = false;
    bool m_ringsAvailable = false;
    QVariantMap m_rollback;
    QString m_pendingRing;
    QString m_pendingTime;
    QString m_offerRing;
    QProcess *m_ringsProcess = nullptr;
    QString m_rollbackMessage;
    bool m_rollbackFailed = false;
    QProcess *m_keyCheck = nullptr;
    QProcess *m_keyApprove = nullptr;
    bool m_keyWaiting = false;
    QString m_keyCode;
    QString m_keyMessage;
};
