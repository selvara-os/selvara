/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "desktopprefs.h"

#include <KConfigGroup>
#include <QStringList>
#include <QVariant>

using namespace Qt::StringLiterals;

namespace
{
const QStringList iconSizes = {u"small"_s, u"medium"_s, u"large"_s};
const QStringList sortKeys = {u"name"_s, u"modified"_s, u"type"_s, u"size"_s};
const QStringList sides = {u"right"_s, u"left"_s};

QString oneOf(const QString &value, const QStringList &allowed, const QString &fallback)
{
    return allowed.contains(value) ? value : fallback;
}
}

DesktopPrefs::DesktopPrefs(QObject *parent, const QString &configName)
    : QObject(parent)
    , m_config(KSharedConfig::openConfig(configName.isEmpty() ? u"@DISTRO_ID@rc"_s : configName))
    , m_watcher(KConfigWatcher::create(m_config))
{
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group, const QByteArrayList &names) {
        if (group.name() != u"Desktop"_s) {
            return;
        }
        m_config->reparseConfiguration();
        if (names.contains("ShowIcons")) {
            Q_EMIT showIconsChanged();
        }
        if (names.contains("ShowTrash")) {
            Q_EMIT showTrashChanged();
        }
        if (names.contains("ShowHome")) {
            Q_EMIT showHomeChanged();
        }
        if (names.contains("ShowDrives")) {
            Q_EMIT showDrivesChanged();
        }
        if (names.contains("IconSize")) {
            Q_EMIT iconSizeChanged();
        }
        if (names.contains("Alignment")) {
            Q_EMIT alignmentChanged();
        }
        if (names.contains("SortBy")) {
            Q_EMIT sortByChanged();
            Q_EMIT arrangeRequested();
        }
    });
}

bool DesktopPrefs::showIcons() const
{
    return m_config->group(u"Desktop"_s).readEntry("ShowIcons", true);
}

bool DesktopPrefs::showTrash() const
{
    return m_config->group(u"Desktop"_s).readEntry("ShowTrash", true);
}

bool DesktopPrefs::showHome() const
{
    return m_config->group(u"Desktop"_s).readEntry("ShowHome", false);
}

bool DesktopPrefs::showDrives() const
{
    return m_config->group(u"Desktop"_s).readEntry("ShowDrives", false);
}

QString DesktopPrefs::iconSize() const
{
    return oneOf(m_config->group(u"Desktop"_s).readEntry("IconSize", QString()), iconSizes, u"medium"_s);
}

QString DesktopPrefs::sortBy() const
{
    return oneOf(m_config->group(u"Desktop"_s).readEntry("SortBy", QString()), sortKeys, u"name"_s);
}

QString DesktopPrefs::alignment() const
{
    return oneOf(m_config->group(u"Desktop"_s).readEntry("Alignment", QString()), sides, u"right"_s);
}

// The shell's own writes do not come back through its watcher, so each
// setter says what changed itself.
void DesktopPrefs::write(const char *key, const QVariant &value)
{
    KConfigGroup desktop = m_config->group(u"Desktop"_s);
    desktop.writeEntry(key, value, KConfig::Notify);
    desktop.sync();
}

void DesktopPrefs::setShowIcons(bool show)
{
    if (show != showIcons()) {
        write("ShowIcons", show);
        Q_EMIT showIconsChanged();
    }
}

void DesktopPrefs::setShowTrash(bool show)
{
    if (show != showTrash()) {
        write("ShowTrash", show);
        Q_EMIT showTrashChanged();
    }
}

void DesktopPrefs::setShowHome(bool show)
{
    if (show != showHome()) {
        write("ShowHome", show);
        Q_EMIT showHomeChanged();
    }
}

void DesktopPrefs::setShowDrives(bool show)
{
    if (show != showDrives()) {
        write("ShowDrives", show);
        Q_EMIT showDrivesChanged();
    }
}

void DesktopPrefs::setIconSize(const QString &size)
{
    if (iconSizes.contains(size) && size != iconSize()) {
        write("IconSize", size);
        Q_EMIT iconSizeChanged();
    }
}

void DesktopPrefs::setAlignment(const QString &side)
{
    if (sides.contains(side) && side != alignment()) {
        write("Alignment", side);
        Q_EMIT alignmentChanged();
    }
}

void DesktopPrefs::setSortBy(const QString &key)
{
    if (sortKeys.contains(key) && key != sortBy()) {
        write("SortBy", key);
        Q_EMIT sortByChanged();
        Q_EMIT arrangeRequested();
    }
}

void DesktopPrefs::arrange(const QString &key)
{
    if (!sortKeys.contains(key)) {
        return;
    }
    if (key == sortBy()) {
        Q_EMIT arrangeRequested();
    } else {
        setSortBy(key);
    }
}
