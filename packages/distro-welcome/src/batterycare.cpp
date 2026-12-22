// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "batterycare.h"

#include <KLocalizedString>

using namespace Qt::StringLiterals;

namespace
{
// The levels the settings list (signature features, section 16).
const QList<int> allLevels{60, 80, 85, 90, 95};
}

BatteryCare::BatteryCare(const QString &helper, const QString &launcher, QObject *parent)
    : QObject(parent)
    , m_helper(helper)
    , m_launcher(launcher)
{
}

bool BatteryCare::ready() const
{
    return m_ready;
}

bool BatteryCare::supported() const
{
    return m_probe.supported;
}

QVariantList BatteryCare::choices() const
{
    QVariantList list;
    for (int level : m_probe.choices) {
        list.append(level);
    }
    return list;
}

int BatteryCare::limit() const
{
    return m_probe.limit;
}

bool BatteryCare::busy() const
{
    return m_process != nullptr;
}

QString BatteryCare::reasonText() const
{
    if (!m_ready || m_probe.supported) {
        return {};
    }
    if (m_probe.reason == u"no-battery"_s) {
        return i18nc("@info", "This computer has no battery, so there is nothing to limit.");
    }
    return i18nc("@info",
                 "This computer does not let the system limit how full the battery charges. Some makers only allow it from the setup screen that opens when the computer starts.");
}

bool BatteryCare::allowed(int level) const
{
    return m_probe.supported && (level == 100 || m_probe.choices.contains(level));
}

BatteryCare::Probe BatteryCare::parseProbe(const QByteArray &output)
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
        } else if (key == u"choices"_s) {
            const QStringList parts = value.split(u',', Qt::SkipEmptyParts);
            for (const QString &part : parts) {
                bool ok = false;
                const int level = part.toInt(&ok);
                if (ok && allLevels.contains(level)) {
                    probe.choices.append(level);
                }
            }
        } else if (key == u"limit"_s) {
            bool ok = false;
            const int level = value.toInt(&ok);
            probe.limit = ok && allLevels.contains(level) ? level : 100;
        }
    }
    if (probe.supported && probe.choices.isEmpty()) {
        probe.supported = false;
    }
    return probe;
}

void BatteryCare::refresh()
{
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
            m_ready = true;
            process->deleteLater();
            Q_EMIT changed();
        }
    });
    process->start(m_helper, {u"probe"_s});
}

void BatteryCare::choose(int level)
{
    if (m_process || !allowed(level)) {
        return;
    }
    m_process = new QProcess(this);
    const QString argument = level >= 100 ? u"off"_s : QString::number(level);
    connect(m_process, &QProcess::finished, this, [this] {
        m_process->deleteLater();
        m_process = nullptr;
        // What the computer now says is what the page shows, whether or not
        // the choice was made (the person may have dismissed a password
        // request).
        refresh();
        Q_EMIT changed();
    });
    connect(m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart && m_process) {
            m_process->deleteLater();
            m_process = nullptr;
            Q_EMIT changed();
        }
    });
    if (m_launcher.isEmpty()) {
        m_process->start(m_helper, {u"set"_s, argument});
    } else {
        m_process->start(m_launcher, {m_helper, u"set"_s, argument});
    }
    Q_EMIT changed();
}

