// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "selection.h"

namespace Migration
{

QString Selection::parentOf(const QString &path)
{
    const qsizetype slash = path.lastIndexOf(u'/');
    return slash > 0 ? path.left(slash) : QString();
}

bool Selection::effective(const QString &path) const
{
    for (QString p = path; !p.isEmpty(); p = parentOf(p)) {
        const auto it = m_rules.find(p);
        if (it != m_rules.end()) {
            return it->second;
        }
    }
    return false;
}

PickState Selection::state(const QString &path, bool isDir) const
{
    const bool own = effective(path);
    if (isDir) {
        const QString prefix = path + u'/';
        for (auto it = m_rules.lower_bound(prefix); it != m_rules.end() && it->first.startsWith(prefix); ++it) {
            if (it->second != own) {
                return PickState::Partial;
            }
        }
    }
    return own ? PickState::Checked : PickState::Unchecked;
}

void Selection::set(const QString &path, bool value)
{
    const QString prefix = path + u'/';
    for (auto it = m_rules.lower_bound(prefix); it != m_rules.end() && it->first.startsWith(prefix);) {
        it = m_rules.erase(it);
    }
    m_rules.erase(path);
    if (effective(parentOf(path)) != value) {
        m_rules[path] = value;
    }
}

void Selection::setWithParents(const QString &path, bool value, const std::function<QStringList(const QString &)> &children, const QString &stopAt)
{
    set(path, value);
    QString current = path;
    while (current != stopAt) {
        const QString parent = parentOf(current);
        if (parent.isEmpty()) {
            break;
        }
        const QStringList names = children(parent);
        if (names.isEmpty()) {
            break;
        }
        bool allOn = true;
        bool allOff = true;
        for (const QString &name : names) {
            const PickState s = state(parent + u'/' + name, true);
            allOn = allOn && s == PickState::Checked;
            allOff = allOff && s == PickState::Unchecked;
        }
        // A file is never Partial, so the test above holds for it as well.
        if (allOn) {
            set(parent, true);
        } else if (allOff) {
            set(parent, false);
        } else {
            break;
        }
        current = parent;
    }
}

QStringList Selection::selectedRoots() const
{
    QStringList result;
    for (const auto &[path, value] : m_rules) {
        if (value && !effective(parentOf(path))) {
            result.append(path);
        }
    }
    return result;
}

QStringList Selection::excludedUnder(const QString &path) const
{
    QStringList result;
    const QString prefix = path + u'/';
    for (auto it = m_rules.lower_bound(prefix); it != m_rules.end() && it->first.startsWith(prefix); ++it) {
        if (!it->second) {
            result.append(it->first);
        }
    }
    return result;
}

qint64 Selection::total(const std::function<qint64(const QString &)> &size) const
{
    qint64 sum = 0;
    for (const auto &[path, value] : m_rules) {
        // A rule differs from the one above, so a true rule opens a chosen
        // part and a false one cuts something out of it.
        const qint64 s = size(path);
        if (s < 0) {
            return -1;
        }
        sum += value ? s : -s;
    }
    return sum;
}

}
