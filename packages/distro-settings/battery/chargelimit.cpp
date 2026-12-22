// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "chargelimit.h"

#include <KLocalizedString>

using namespace Qt::StringLiterals;

namespace
{
// The levels the settings list (docs/beta1-signature-features.md, section 16).
const QList<int> allLevels{60, 80, 85, 90, 95};
}

ChargeLimit::ChargeLimit(const QString &helper, const QString &launcher, QObject *parent)
    : QObject(parent)
    , m_helper(helper)
    , m_launcher(launcher)
{
}

bool ChargeLimit::ready() const
{
    return m_ready;
}

bool ChargeLimit::supported() const
{
    return m_probe.supported;
}

QString ChargeLimit::reason() const
{
    return m_probe.reason;
}

QString ChargeLimit::reasonText() const
{
    return m_ready && !m_probe.supported ? reasonTextFor(m_probe.reason) : QString();
}

QString ChargeLimit::restrictionText() const
{
    return m_probe.supported ? restrictionTextFor(m_probe.choices) : QString();
}

QVariantList ChargeLimit::choices() const
{
    QVariantList list;
    for (int level : m_probe.choices) {
        list.append(level);
    }
    return list;
}

int ChargeLimit::limit() const
{
    return m_probe.limit;
}

bool ChargeLimit::busy() const
{
    return m_process != nullptr;
}

QString ChargeLimit::message() const
{
    return m_message;
}

bool ChargeLimit::failed() const
{
    return m_failed;
}

bool ChargeLimit::allowed(int level) const
{
    if (!m_probe.supported) {
        return false;
    }
    return level == 100 || m_probe.choices.contains(level);
}

ChargeLimit::Probe ChargeLimit::parseProbe(const QByteArray &output)
{
    Probe probe;
    const QList<QByteArray> lines = output.split('\n');
    for (const QByteArray &line : lines) {
        const qsizetype equals = line.indexOf('=');
        if (equals < 0) {
            continue;
        }
        const QString key = QString::fromUtf8(line.left(equals));
        const QString value = QString::fromUtf8(line.mid(equals + 1)).trimmed();
        if (key == u"supported"_s) {
            probe.supported = value == u"yes"_s;
        } else if (key == u"reason"_s) {
            probe.reason = value;
        } else if (key == u"driver"_s) {
            probe.driver = value;
        } else if (key == u"choices"_s) {
            const QStringList parts = value.split(u',', Qt::SkipEmptyParts);
            for (const QString &part : parts) {
                bool ok = false;
                const int level = part.toInt(&ok);
                // Only the levels the settings know: nothing else is ever
                // offered, whatever the helper says.
                if (ok && allLevels.contains(level)) {
                    probe.choices.append(level);
                }
            }
        } else if (key == u"limit"_s) {
            bool ok = false;
            const int level = value.toInt(&ok);
            probe.limit = ok && allLevels.contains(level) ? level : 100;
        } else if (key == u"end"_s) {
            bool ok = false;
            const int level = value.toInt(&ok);
            probe.end = ok ? level : -1;
        }
    }
    if (probe.supported && probe.choices.isEmpty()) {
        // A helper that says supported with nothing to choose is not usable.
        probe.supported = false;
        probe.reason = u"no-interface"_s;
    }
    return probe;
}

QString ChargeLimit::reasonTextFor(const QString &reason)
{
    if (reason == u"no-battery"_s) {
        return i18nc("@info", "This computer has no battery, so there is nothing to limit.");
    }
    return i18nc("@info",
                 "This computer does not let the system limit how full the battery charges. Some makers only allow it from the setup screen that opens when the computer starts.");
}

QString ChargeLimit::restrictionTextFor(const QList<int> &choices)
{
    if (choices.size() == 1) {
        return i18nc("@info %1 is a percentage", "This computer can only stop charging at %1%, so no other level can be chosen.", choices.first());
    }
    return {};
}

QString ChargeLimit::resultText(int requested, int applied, int exitCode, bool *failed)
{
    *failed = true;
    if (exitCode == 126 || exitCode == 127) {
        return i18nc("@info", "Nothing was changed: the permission was not given.");
    }
    if (exitCode == 3) {
        return i18nc("@info", "This computer does not accept that level.");
    }
    if (exitCode != 0) {
        return i18nc("@info", "The limit could not be changed. Try again, and if it keeps failing, restart the computer.");
    }
    *failed = false;
    if (requested >= 100) {
        return i18nc("@info", "The battery now charges all the way to full.");
    }
    if (applied > 0 && applied != requested) {
        return i18nc("@info %1 is a percentage", "This computer stops charging at %1%, the nearest level it knows.", applied);
    }
    return i18nc("@info %1 is a percentage", "The battery now stops charging at %1%.", requested);
}

void ChargeLimit::refresh()
{
    if (m_process) {
        return;
    }
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process] {
        m_probe = parseProbe(process->readAllStandardOutput());
        m_ready = true;
        process->deleteLater();
        Q_EMIT changed();
    });
    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            m_probe = {};
            m_probe.reason = u"no-interface"_s;
            m_ready = true;
            process->deleteLater();
            Q_EMIT changed();
        }
    });
    process->start(m_helper, {u"probe"_s});
}

void ChargeLimit::choose(int level)
{
    if (m_process || !allowed(level)) {
        return;
    }
    m_process = new QProcess(this);
    m_message.clear();
    m_failed = false;
    const QString argument = level >= 100 ? u"off"_s : QString::number(level);
    connect(m_process, &QProcess::finished, this, [this, level](int exitCode, QProcess::ExitStatus status) {
        const QString output = QString::fromUtf8(m_process->readAllStandardOutput());
        int applied = -1;
        for (const QString &line : output.split(u'\n')) {
            if (line.startsWith(u"applied."_s)) {
                applied = line.mid(line.indexOf(u'=') + 1).trimmed().toInt();
                break;
            }
        }
        m_process->deleteLater();
        m_process = nullptr;
        m_message = resultText(level, applied, status == QProcess::NormalExit ? exitCode : 1, &m_failed);
        Q_EMIT busyChanged();
        refresh();
        Q_EMIT changed();
    });
    connect(m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart && m_process) {
            m_process->deleteLater();
            m_process = nullptr;
            m_message = i18nc("@info", "The limit could not be changed. Try again, and if it keeps failing, restart the computer.");
            m_failed = true;
            Q_EMIT busyChanged();
            Q_EMIT changed();
        }
    });
    // pkexec asks for a password only where the policy says so (not for the
    // person at the computer; ADR-0484).
    if (m_launcher.isEmpty()) {
        m_process->start(m_helper, {u"set"_s, argument});
    } else {
        m_process->start(m_launcher, {m_helper, u"set"_s, argument});
    }
    Q_EMIT busyChanged();
}
