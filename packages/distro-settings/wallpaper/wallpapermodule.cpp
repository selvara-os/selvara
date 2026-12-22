// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "wallpapermodule.h"

#include "wallpapermodel.h"

#include <KLocalizedString>
#include <KPluginFactory>

#include <QFileInfo>

#include <algorithm>
#include <QUrl>

using namespace Qt::StringLiterals;

K_PLUGIN_CLASS_WITH_JSON(WallpaperModule, "kcm_@DISTRO_ID@_wallpaper.json")

namespace
{
const QStringList fillModes = {u"Fill"_s, u"Fit"_s, u"Center"_s};
const QStringList iconSizes = {u"small"_s, u"medium"_s, u"large"_s};
const QStringList sortKeys = {u"name"_s, u"modified"_s, u"type"_s, u"size"_s};
const QStringList sides = {u"right"_s, u"left"_s};
}

WallpaperModule::WallpaperModule(QObject *parent, const KPluginMetaData &data)
    : KQuickConfigModule(parent, data)
    , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
    , m_watcher(KConfigWatcher::create(m_config))
    , m_group(m_config, u"Wallpaper"_s)
    , m_model(new WallpaperModel(this))
{
    setButtons(NoAdditionalButton);
    // A choice made in the desktop's menu while the page is open.
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"Desktop"_s) {
            m_config->reparseConfiguration();
            Q_EMIT desktopChanged();
        }
    });
    reload();
}

void WallpaperModule::reload()
{
    m_model->reload(userImages());
    const QVariantList old = m_sections;
    m_sections.clear();
    const auto categories = m_model->categories();
    for (const WallpaperModel::Category &category : categories) {
        m_sections.append(QVariantMap{
            {u"id"_s, category.id},
            {u"name"_s, category.name},
            {u"model"_s, QVariant::fromValue(new WallpaperFolderModel(m_model, category.id, this))},
        });
    }
    Q_EMIT sectionsChanged();
    for (const QVariant &section : old) {
        section.toMap().value(u"model"_s).value<QObject *>()->deleteLater();
    }
}

QVariantList WallpaperModule::sections() const
{
    return m_sections;
}

WallpaperModel *WallpaperModule::wallpapers() const
{
    return m_model;
}

// The default comes from /etc/xdg/@DISTRO_ID@rc (@DISTRO_ID@-design).
QString WallpaperModule::current() const
{
    return m_group.readEntry("Image", QString());
}

QString WallpaperModule::loginBackground() const
{
    const QString value = m_group.readEntry("LoginBackground", QString());
    // A wallpaper that is not there any more is Rings again.
    if (value.isEmpty() || value == u"desktop"_s || m_model->contains(value)) {
        return value;
    }
    return QString();
}

void WallpaperModule::setLoginBackground(const QString &value)
{
    if (value == loginBackground() || (!value.isEmpty() && value != u"desktop"_s && !m_model->contains(value))) {
        return;
    }
    if (value.isEmpty()) {
        m_group.deleteEntry("LoginBackground", KConfig::Notify);
        m_config->sync();
    } else {
        write("LoginBackground", value);
    }
    Q_EMIT loginBackgroundChanged();
}

QVariantList WallpaperModule::loginChoices() const
{
    QVariantList choices{
        QVariantMap{{u"name"_s, i18ndc("kcm_@DISTRO_ID@_wallpaper", "@item:inlistbox login screen picture", "Rings")}, {u"value"_s, QString()}},
        QVariantMap{{u"name"_s, i18ndc("kcm_@DISTRO_ID@_wallpaper", "@item:inlistbox login screen picture", "My desktop wallpaper")}, {u"value"_s, u"desktop"_s}},
    };
    for (int row = 0; row < m_model->rowCount(); ++row) {
        const QModelIndex index = m_model->index(row, 0);
        if (index.data(WallpaperModel::UserRole).toBool()) {
            continue;
        }
        choices.append(QVariantMap{{u"name"_s, index.data(WallpaperModel::NameRole)}, {u"value"_s, index.data(WallpaperModel::PathRole)}});
    }
    return choices;
}

bool WallpaperModule::showIcons() const
{
    return m_config->group(u"Desktop"_s).readEntry("ShowIcons", true);
}

void WallpaperModule::setShowIcons(bool show)
{
    if (show != showIcons()) {
        writeDesktop("ShowIcons", show);
    }
}

bool WallpaperModule::showTrash() const
{
    return m_config->group(u"Desktop"_s).readEntry("ShowTrash", true);
}

void WallpaperModule::setShowTrash(bool show)
{
    if (show != showTrash()) {
        writeDesktop("ShowTrash", show);
    }
}

bool WallpaperModule::showHome() const
{
    return m_config->group(u"Desktop"_s).readEntry("ShowHome", false);
}

void WallpaperModule::setShowHome(bool show)
{
    if (show != showHome()) {
        writeDesktop("ShowHome", show);
    }
}

bool WallpaperModule::showDrives() const
{
    return m_config->group(u"Desktop"_s).readEntry("ShowDrives", false);
}

void WallpaperModule::setShowDrives(bool show)
{
    if (show != showDrives()) {
        writeDesktop("ShowDrives", show);
    }
}

QString WallpaperModule::iconSize() const
{
    const QString size = m_config->group(u"Desktop"_s).readEntry("IconSize", QString());
    return iconSizes.contains(size) ? size : u"medium"_s;
}

void WallpaperModule::setIconSize(const QString &size)
{
    if (iconSizes.contains(size) && size != iconSize()) {
        writeDesktop("IconSize", size);
    }
}

QString WallpaperModule::alignment() const
{
    const QString side = m_config->group(u"Desktop"_s).readEntry("Alignment", QString());
    return sides.contains(side) ? side : u"right"_s;
}

void WallpaperModule::setAlignment(const QString &side)
{
    if (sides.contains(side) && side != alignment()) {
        writeDesktop("Alignment", side);
    }
}

QString WallpaperModule::sortBy() const
{
    const QString key = m_config->group(u"Desktop"_s).readEntry("SortBy", QString());
    return sortKeys.contains(key) ? key : u"name"_s;
}

void WallpaperModule::setSortBy(const QString &key)
{
    if (sortKeys.contains(key) && key != sortBy()) {
        writeDesktop("SortBy", key);
    }
}

bool WallpaperModule::matchTheme() const
{
    return m_group.readEntry("MatchTheme", true);
}

void WallpaperModule::setMatchTheme(bool match)
{
    if (match != matchTheme()) {
        write("MatchTheme", match);
        Q_EMIT matchThemeChanged();
    }
}

bool WallpaperModule::darkVariant() const
{
    return m_group.readEntry("Variant", u"dark"_s) == u"dark"_s;
}

QString WallpaperModule::variant() const
{
    const QString value = m_group.readEntry("Variant", u"dark"_s);
    return (value == u"light"_s || value == u"auto"_s) ? value : u"dark"_s;
}

void WallpaperModule::setVariant(const QString &variant)
{
    if (variant != this->variant() && (variant == u"light"_s || variant == u"dark"_s || variant == u"auto"_s)) {
        write("Variant", variant);
        Q_EMIT darkVariantChanged();
    }
}

void WallpaperModule::setDarkVariant(bool dark)
{
    if (dark != darkVariant()) {
        write("Variant", dark ? u"dark"_s : u"light"_s);
        Q_EMIT darkVariantChanged();
    }
}

QString WallpaperModule::fillMode() const
{
    const QString mode = m_group.readEntry("FillMode", u"Fill"_s);
    return fillModes.contains(mode) ? mode : u"Fill"_s;
}

void WallpaperModule::setFillMode(const QString &mode)
{
    if (fillModes.contains(mode) && mode != fillMode()) {
        write("FillMode", mode);
        Q_EMIT fillModeChanged();
    }
}

void WallpaperModule::select(const QString &path)
{
    if (path != current() && m_model->contains(path)) {
        write("Image", path);
        Q_EMIT currentChanged();
    }
}

void WallpaperModule::addPhoto(const QUrl &url)
{
    const QString path = url.toLocalFile();
    if (!QFileInfo(path).isFile()) {
        return;
    }
    QStringList images = userImages();
    if (!images.contains(path)) {
        images.append(path);
        write("UserImages", images);
        reload();
    }
    select(path);
}

void WallpaperModule::removePhoto(const QString &path)
{
    QStringList images = userImages();
    if (!images.removeAll(path)) {
        return;
    }
    if (path == current()) {
        // Back to the system default.
        m_group.revertToDefault("Image", KConfig::Notify);
        m_config->sync();
        Q_EMIT currentChanged();
    }
    write("UserImages", images);
    reload();
}

QStringList WallpaperModule::userImages() const
{
    return m_group.readEntry("UserImages", QStringList());
}

bool WallpaperModule::canopyEnabled() const
{
    return KConfigGroup(m_config, u"Canopy"_s).readEntry("Enabled", false);
}

void WallpaperModule::setCanopyEnabled(bool enabled)
{
    if (enabled != canopyEnabled()) {
        writeCanopy("Enabled", enabled);
    }
}

int WallpaperModule::canopyIntensity() const
{
    return std::clamp(KConfigGroup(m_config, u"Canopy"_s).readEntry("Intensity", 50), 0, 100);
}

void WallpaperModule::setCanopyIntensity(int intensity)
{
    intensity = std::clamp(intensity, 0, 100);
    if (intensity != canopyIntensity()) {
        writeCanopy("Intensity", intensity);
    }
}

QString WallpaperModule::canopyMode() const
{
    return KConfigGroup(m_config, u"Canopy"_s).readEntry("Mode", u"sun"_s) == u"hours"_s ? u"hours"_s : u"sun"_s;
}

void WallpaperModule::setCanopyMode(const QString &mode)
{
    if ((mode == u"sun"_s || mode == u"hours"_s) && mode != canopyMode()) {
        writeCanopy("Mode", mode);
    }
}

int WallpaperModule::canopyStartHour() const
{
    return std::clamp(KConfigGroup(m_config, u"Canopy"_s).readEntry("StartHour", 7), 0, 23);
}

void WallpaperModule::setCanopyStartHour(int hour)
{
    hour = std::clamp(hour, 0, 23);
    if (hour != canopyStartHour()) {
        writeCanopy("StartHour", hour);
    }
}

int WallpaperModule::canopyEndHour() const
{
    return std::clamp(KConfigGroup(m_config, u"Canopy"_s).readEntry("EndHour", 19), 1, 24);
}

void WallpaperModule::setCanopyEndHour(int hour)
{
    hour = std::clamp(hour, 1, 24);
    if (hour != canopyEndHour()) {
        writeCanopy("EndHour", hour);
    }
}

QString WallpaperModule::rotation() const
{
    const QString mode = m_group.readEntry("Rotation", u"off"_s);
    return mode == u"hourly"_s || mode == u"daily"_s ? mode : u"off"_s;
}

void WallpaperModule::setRotation(const QString &rotation)
{
    if ((rotation == u"off"_s || rotation == u"hourly"_s || rotation == u"daily"_s) && rotation != this->rotation()) {
        // A new period starts from the picture that is up now.
        m_group.deleteEntry("RotationChangedAt", KConfig::Notify);
        write("Rotation", rotation);
        Q_EMIT rotationChanged();
    }
}

QString WallpaperModule::rotationSource() const
{
    return m_group.readEntry("RotationSource", u"collection"_s) == u"folder"_s ? u"folder"_s : u"collection"_s;
}

void WallpaperModule::setRotationSource(const QString &source)
{
    if ((source == u"collection"_s || source == u"folder"_s) && source != rotationSource()) {
        m_group.deleteEntry("RotationChangedAt", KConfig::Notify);
        m_group.writeEntry("RotationIndex", 0, KConfig::Notify);
        write("RotationSource", source);
        Q_EMIT rotationChanged();
    }
}

QString WallpaperModule::rotationFolder() const
{
    return m_group.readEntry("RotationFolder", QString());
}

void WallpaperModule::setRotationFolder(const QString &folder)
{
    if (folder != rotationFolder()) {
        m_group.deleteEntry("RotationChangedAt", KConfig::Notify);
        m_group.writeEntry("RotationIndex", 0, KConfig::Notify);
        write("RotationFolder", folder);
        Q_EMIT rotationChanged();
    }
}

void WallpaperModule::writeCanopy(const char *key, const QVariant &value)
{
    KConfigGroup(m_config, u"Canopy"_s).writeEntry(key, value, KConfig::Notify);
    m_config->sync();
    Q_EMIT canopyChanged();
}

void WallpaperModule::writeDesktop(const char *key, const QVariant &value)
{
    m_config->group(u"Desktop"_s).writeEntry(key, value, KConfig::Notify);
    m_config->sync();
    Q_EMIT desktopChanged();
}

void WallpaperModule::write(const char *key, const QVariant &value)
{
    m_group.writeEntry(key, value, KConfig::Notify);
    m_config->sync();
}

#include "wallpapermodule.moc"
