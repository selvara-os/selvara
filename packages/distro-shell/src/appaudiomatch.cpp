/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "appaudiomatch.h"

#include <QStringList>

#include <algorithm>
#include <cmath>

using namespace Qt::StringLiterals;

namespace AppAudioMatch
{

QString normalizeAppId(const QString &id)
{
    QString out = id.trimmed().toLower();
    if (out.endsWith(u".desktop"_s)) {
        out.chop(8);
    }
    return out;
}

namespace
{
// The last part of a reverse domain id: "org.mozilla.firefox" -> "firefox".
QString lastPart(const QString &id)
{
    const int dot = id.lastIndexOf(u'.');
    return dot >= 0 ? id.mid(dot + 1) : id;
}
}

QString applicationUnit(const QString &cgroupFileContent)
{
    const QStringList lines = cgroupFileContent.split(u'\n', Qt::SkipEmptyParts);
    // The unified hierarchy's line "0::/path" when there is one, else the
    // last line.
    QString path;
    for (const QString &line : lines) {
        if (line.startsWith(u"0::"_s)) {
            path = line.mid(3);
            break;
        }
    }
    if (path.isEmpty() && !lines.isEmpty()) {
        const QString last = lines.last();
        path = last.mid(last.indexOf(u':', last.indexOf(u':') + 1) + 1);
    }
    const QStringList parts = path.split(u'/', Qt::SkipEmptyParts);
    // The innermost application unit: the processes of an application may
    // sit in a group below its unit.
    for (qsizetype i = parts.size() - 1; i >= 0; --i) {
        const QString &part = parts.at(i);
        if (part.startsWith(u"app-"_s) && (part.endsWith(u".scope"_s) || part.endsWith(u".service"_s))) {
            return part;
        }
    }
    return {};
}

bool unitHasAppId(const QString &unit, const QString &appId)
{
    QString rest = unit.toLower();
    if (!rest.startsWith(u"app-"_s)) {
        return false;
    }
    rest = rest.mid(4);
    for (const QString &suffix : {u".scope"_s, u".service"_s}) {
        if (rest.endsWith(suffix)) {
            rest.chop(suffix.size());
            break;
        }
    }
    QString wanted = normalizeAppId(appId);
    if (wanted.isEmpty()) {
        return false;
    }
    wanted.replace(u'-', u"\\x2d"_s);
    qsizetype from = 0;
    while (true) {
        const qsizetype at = rest.indexOf(wanted, from);
        if (at < 0) {
            return false;
        }
        const qsizetype end = at + wanted.size();
        const bool startsOk = at == 0 || rest.at(at - 1) == u'-';
        const bool endsOk = end == rest.size() || rest.at(end) == u'@' || rest.at(end) == u'-';
        if (startsOk && endsOk) {
            return true;
        }
        from = at + 1;
    }
}

qint64 parentFromStat(const QByteArray &stat)
{
    // "pid (name) S ppid ...": the name may hold spaces and brackets, so
    // the fields start after the last closing bracket.
    const qsizetype close = stat.lastIndexOf(')');
    if (close < 0) {
        return 0;
    }
    const QList<QByteArray> fields = stat.mid(close + 1).trimmed().split(' ');
    if (fields.size() < 2) {
        return 0;
    }
    bool ok = false;
    const qint64 parent = fields.at(1).toLongLong(&ok);
    return ok && parent > 0 ? parent : 0;
}

QList<qint64> ancestry(qint64 pid, const std::function<qint64(qint64)> &parentOf, int depth)
{
    QList<qint64> chain;
    while (pid > 1 && chain.size() < depth && !chain.contains(pid)) {
        chain.append(pid);
        pid = parentOf(pid);
    }
    return chain;
}

bool isMediaStream(const StreamIdentity &stream)
{
    const QString role = stream.role.toLower();
    return role != u"event"_s && role != u"notification"_s && role != u"a11y"_s;
}

qint64 playingDelayMs(const QString &role)
{
    const QString said = role.toLower();
    const bool lasting = said == u"music"_s || said == u"video"_s || said == u"movie"_s || said == u"game"_s || said == u"phone"_s
        || said == u"communication"_s;
    return lasting ? 400 : 2000;
}

int score(const TaskIdentity &task, const StreamIdentity &stream)
{
    const QString id = normalizeAppId(task.appId);
    int best = None;
    if (!id.isEmpty()) {
        if (normalizeAppId(stream.appId) == id) {
            return SameAppId;
        }
        if (unitHasAppId(stream.unit, id)) {
            best = SameUnit;
        }
    }
    if (best < SameProcess) {
        for (const qint64 pid : stream.processes) {
            if (task.processes.contains(pid)) {
                best = std::max<int>(best, SameProcess);
                break;
            }
        }
    }
    if (best >= SameProcess) {
        return best;
    }
    if (!id.isEmpty()) {
        const QString icon = stream.iconName.trimmed().toLower();
        if (!icon.isEmpty() && (icon == id || icon == lastPart(id))) {
            best = std::max<int>(best, SameIcon);
        }
        const QString binary = stream.binary.trimmed().toLower();
        if (!binary.isEmpty() && (binary == id || binary == lastPart(id))) {
            best = std::max<int>(best, SameBinary);
        }
    }
    const QString name = stream.name.trimmed();
    if (!name.isEmpty() && name.compare(task.name.trimmed(), Qt::CaseInsensitive) == 0) {
        best = std::max<int>(best, SameName);
    }
    return best;
}

int bestTask(const QList<TaskIdentity> &tasks, const StreamIdentity &stream)
{
    int best = -1;
    int bestScore = None;
    bool tie = false;
    for (int i = 0; i < tasks.size(); ++i) {
        const int s = score(tasks.at(i), stream);
        if (s > bestScore) {
            best = i;
            bestScore = s;
            tie = false;
        } else if (s == bestScore && s > None) {
            tie = true;
        }
    }
    return tie ? -1 : best;
}

int percentFromVolume(qint64 volume)
{
    return std::clamp<int>(int(std::lround(100.0 * double(volume) / 65536.0)), 0, maxVolumePercent);
}

qint64 volumeFromPercent(int percent)
{
    return qint64(std::clamp(percent, 0, maxVolumePercent)) * 65536 / 100;
}

int VolumeStepper::add(Device device, qreal delta)
{
    if (delta == 0) {
        return 0;
    }
    // Another kind of device, or the other way: what was left over is of
    // no use.
    if (device != m_device || (m_rest != 0 && (m_rest > 0) != (delta > 0))) {
        m_rest = 0;
    }
    m_device = device;
    m_rest += device == Wheel ? delta * wheelPercentPerNotch / wheelNotch : delta / touchpadPixelsPerPercent;
    const int steps = int(std::trunc(m_rest));
    m_rest -= steps;
    return std::clamp(steps, -100, 100);
}

void VolumeStepper::reset()
{
    m_rest = 0;
}

int stepped(int percent, int steps)
{
    return std::clamp(percent + steps, 0, std::max(normalVolumePercent, percent));
}

} // namespace AppAudioMatch
