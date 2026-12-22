// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QString>
#include <QStringList>

#include <functional>
#include <map>

namespace Migration
{

enum class PickState {
    Unchecked,
    Partial,
    Checked,
};

// What was chosen in the tree of files, kept as a few rules and not as a
// mark on every file: a path takes the value of the nearest rule on it or
// above it, and nothing is chosen where there is no rule. A rule is only
// kept where it differs from what the folder above says, so a whole folder
// is one rule however big it is, and a folder that is not open yet is
// covered too.
class Selection
{
public:
    bool effective(const QString &path) const;
    // Checked or Unchecked for a file; also Partial for a folder where a
    // part of what is inside has another value than the folder itself.
    PickState state(const QString &path, bool isDir) const;

    // Chooses or clears PATH and everything under it.
    void set(const QString &path, bool value);
    // The same, and then the folders above follow when everything in them
    // (CHILDREN gives the names of what a folder holds, or nothing when it
    // was not read) has the same value.
    void setWithParents(const QString &path, bool value, const std::function<QStringList(const QString &)> &children, const QString &stopAt);

    void clear() { m_rules.clear(); }
    bool isEmpty() const { return selectedRoots().isEmpty(); }

    // Where the chosen parts start: paths chosen whose parent is not.
    QStringList selectedRoots() const;
    // Paths below a chosen path that are left out again.
    QStringList excludedUnder(const QString &path) const;

    // Total of what is chosen. SIZE gives the size of a path, or a negative
    // number while it is not known yet, which makes the total unknown (-1).
    qint64 total(const std::function<qint64(const QString &)> &size) const;

    static QString parentOf(const QString &path);

private:
    std::map<QString, bool> m_rules;
};

}
