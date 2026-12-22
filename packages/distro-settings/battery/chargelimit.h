// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QProcess>
#include <QString>
#include <QVariantList>

// The limit on how full the battery charges (ADR-0484). What this computer
// allows comes from `battery-care probe` (one place decides, in distro-base,
// and the Welcome asks the same); the choice is made by `battery-care set`
// through pkexec, which also remembers it for the next start.
class ChargeLimit : public QObject
{
    Q_OBJECT
    // False until the first answer.
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    Q_PROPERTY(bool supported READ supported NOTIFY changed)
    // "none", "no-battery" or "no-interface".
    Q_PROPERTY(QString reason READ reason NOTIFY changed)
    // Why the limit cannot be chosen, in words; "" when it can.
    Q_PROPERTY(QString reasonText READ reasonText NOTIFY changed)
    // A line when the computer allows fewer levels than the settings list.
    Q_PROPERTY(QString restrictionText READ restrictionText NOTIFY changed)
    // The levels the computer accepts, as numbers.
    Q_PROPERTY(QVariantList choices READ choices NOTIFY changed)
    // The level in use: 60, 80, 85, 90 or 95, or 100 for "off".
    Q_PROPERTY(int limit READ limit NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    // What the last choice did, in words, and whether it failed.
    Q_PROPERTY(QString message READ message NOTIFY changed)
    Q_PROPERTY(bool failed READ failed NOTIFY changed)

public:
    // What `battery-care probe` printed.
    struct Probe {
        bool supported = false;
        QString reason = QStringLiteral("no-battery");
        QString driver;
        QList<int> choices;
        // 100 for "off".
        int limit = 100;
        // The level the computer reports, -1 when it does not.
        int end = -1;
    };

    // `launcher` is the program that runs the helper with the rights it
    // needs (pkexec); empty runs the helper as it is, for tests.
    ChargeLimit(const QString &helper, const QString &launcher, QObject *parent = nullptr);

    bool ready() const;
    bool supported() const;
    QString reason() const;
    QString reasonText() const;
    QString restrictionText() const;
    QVariantList choices() const;
    int limit() const;
    bool busy() const;
    QString message() const;
    bool failed() const;

    // Asks the helper again what the computer allows.
    void refresh();
    // 60, 80, 85, 90 or 95 to stop charging there, 100 for "off".
    Q_INVOKABLE void choose(int level);
    // True when the computer accepts the level (100 always counts, once the
    // limit is supported).
    Q_INVOKABLE bool allowed(int level) const;

    static Probe parseProbe(const QByteArray &output);
    static QString reasonTextFor(const QString &reason);
    static QString restrictionTextFor(const QList<int> &choices);
    // The words for the end of a choice: what was asked, what the computer
    // reports after it, and the helper's exit code.
    static QString resultText(int requested, int applied, int exitCode, bool *failed);

Q_SIGNALS:
    void changed();
    void busyChanged();

private:
    QString m_helper;
    QString m_launcher;
    Probe m_probe;
    bool m_ready = false;
    QProcess *m_process = nullptr;
    QString m_message;
    bool m_failed = false;
};
