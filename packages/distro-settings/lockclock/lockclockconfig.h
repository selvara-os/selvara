// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KConfigGroup>
#include <KSharedConfig>

#include <QMap>
#include <QObject>
#include <QString>
#include <QStringList>

class QProcess;

// The clock of the login and lock screens (Nightly 2.2): style, colour,
// position and format. The choice is kept in @DISTRO_ID@rc [LockClock]; every
// change is also written to kscreenlockerrc (the lock screen's own
// configuration, which the lock screen QML reads) and, through the
// greeter-background helper (ADR-0611), to the login screen theme's
// theme.conf.user, so the two always match. Hosted by a settings page, with
// LockClockSettings.qml as its interface:
//
//   Q_PROPERTY(QObject *lockClock READ lockClock CONSTANT)
//   LockClockSettings { config: kcm.lockClock; domain: root.domain }
class LockClockConfig : public QObject
{
    Q_OBJECT
    // tall (the default), thin, bold, mono or outline.
    Q_PROPERTY(QString style READ style WRITE setStyle NOTIFY changed)
    // white, accent or wallpaper.
    Q_PROPERTY(QString color READ color WRITE setColor NOTIFY changed)
    // centre or left.
    Q_PROPERTY(QString position READ position WRITE setPosition NOTIFY changed)
    // auto (the language decides), 12 or 24.
    Q_PROPERTY(QString hour12 READ hour12 WRITE setHour12 NOTIFY changed)
    Q_PROPERTY(bool seconds READ seconds WRITE setSeconds NOTIFY changed)
    Q_PROPERTY(bool dateBelow READ dateBelow WRITE setDateBelow NOTIFY changed)

public:
    explicit LockClockConfig(QObject *parent = nullptr);

    QString style() const;
    void setStyle(const QString &value);
    QString color() const;
    void setColor(const QString &value);
    QString position() const;
    void setPosition(const QString &value);
    QString hour12() const;
    void setHour12(const QString &value);
    bool seconds() const;
    void setSeconds(bool value);
    bool dateBelow() const;
    void setDateBelow(bool value);

    // The allowed values of a choice, for the interface and the tests.
    static QStringList values(const QString &key);

Q_SIGNALS:
    void changed();

private:
    QString read(const QString &key) const;
    void write(const QString &key, const QString &value);
    void runHelper();

    KSharedConfig::Ptr m_config;
    KSharedConfig::Ptr m_locker;
    // Choices waiting for the helper (ClockStyle -> thin ...).
    QMap<QString, QString> m_pending;
    QProcess *m_process = nullptr;
};
