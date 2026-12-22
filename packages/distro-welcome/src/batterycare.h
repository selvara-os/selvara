// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QProcess>
#include <QString>
#include <QVariantList>

// The charge limit of the Welcome's battery page (ADR-0484): the same helper
// as Settings > Battery (`battery-care probe` says what this computer
// allows, `battery-care set` makes the choice through pkexec and remembers
// it). Only the choice is offered here; the health and the rest are in
// Settings.
class BatteryCare : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    Q_PROPERTY(bool supported READ supported NOTIFY changed)
    // The levels the computer accepts (numbers).
    Q_PROPERTY(QVariantList choices READ choices NOTIFY changed)
    // 60, 80, 85, 90 or 95; 100 when there is no limit.
    Q_PROPERTY(int limit READ limit NOTIFY changed)
    // Why the limit cannot be chosen, in words; "" when it can.
    Q_PROPERTY(QString reasonText READ reasonText NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)

public:
    struct Probe {
        bool supported = false;
        QString reason = QStringLiteral("no-interface");
        QList<int> choices;
        int limit = 100;
    };

    BatteryCare(const QString &helper, const QString &launcher, QObject *parent = nullptr);

    bool ready() const;
    bool supported() const;
    QVariantList choices() const;
    int limit() const;
    QString reasonText() const;
    bool busy() const;

    void refresh();
    // 100 removes the limit.
    Q_INVOKABLE void choose(int level);
    Q_INVOKABLE bool allowed(int level) const;

    static Probe parseProbe(const QByteArray &output);

Q_SIGNALS:
    void changed();

private:
    QString m_helper;
    QString m_launcher;
    Probe m_probe;
    bool m_ready = false;
    QProcess *m_process = nullptr;
};
