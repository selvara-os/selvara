// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KConfigGroup>
#include <KConfigWatcher>
#include <KQuickConfigModule>
#include <KSharedConfig>

class WallpaperModel;

// Settings > Appearance > Wallpaper. Every change applies at once: it is
// written to @DISTRO_ID@rc [Wallpaper] with change notification, and the
// shell redraws the wallpaper (ADR-0130). The Welcome app embeds the same
// module in its theme step.
class WallpaperModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(WallpaperModel *wallpapers READ wallpapers CONSTANT)
    // The folders, each {id, name, model}: the wallpapers of one folder.
    Q_PROPERTY(QVariantList sections READ sections NOTIFY sectionsChanged)
    Q_PROPERTY(QString current READ current NOTIFY currentChanged)
    Q_PROPERTY(bool matchTheme READ matchTheme WRITE setMatchTheme NOTIFY matchThemeChanged)
    Q_PROPERTY(bool darkVariant READ darkVariant WRITE setDarkVariant NOTIFY darkVariantChanged)
    // "light", "dark", or "auto": by the time of day, dark from sunset to
    // sunrise, worked out by the shell on the computer.
    Q_PROPERTY(QString variant READ variant WRITE setVariant NOTIFY darkVariantChanged)
    Q_PROPERTY(QString fillMode READ fillMode WRITE setFillMode NOTIFY fillModeChanged)
    // Canopy light (@DISTRO_ID@rc [Canopy]): the wallpaper and the glass shift
    // slowly through the day. Mode is "sun" or "hours".
    Q_PROPERTY(bool canopyEnabled READ canopyEnabled WRITE setCanopyEnabled NOTIFY canopyChanged)
    Q_PROPERTY(int canopyIntensity READ canopyIntensity WRITE setCanopyIntensity NOTIFY canopyChanged)
    Q_PROPERTY(QString canopyMode READ canopyMode WRITE setCanopyMode NOTIFY canopyChanged)
    Q_PROPERTY(int canopyStartHour READ canopyStartHour WRITE setCanopyStartHour NOTIFY canopyChanged)
    Q_PROPERTY(int canopyEndHour READ canopyEndHour WRITE setCanopyEndHour NOTIFY canopyChanged)
    // The picture of the login and lock screens (@DISTRO_ID@rc [Wallpaper]
    // LoginBackground): "" for Rings, "desktop" for the desktop's own
    // picture, or the path of a shipped wallpaper. loginChoices lists
    // {name, value} for the choice; the shell applies the pick (ADR-0611).
    Q_PROPERTY(QString loginBackground READ loginBackground WRITE setLoginBackground NOTIFY loginBackgroundChanged)
    Q_PROPERTY(QVariantList loginChoices READ loginChoices NOTIFY sectionsChanged)
    // A wallpaper that changes by itself ([Wallpaper] Rotation: "off",
    // "hourly" or "daily"), from the wallpapers @DISTRO_NAME@ ships
    // ("collection") or the pictures of a folder ("folder"): the shell goes
    // through them and cross-fades from one to the next.
    Q_PROPERTY(QString rotation READ rotation WRITE setRotation NOTIFY rotationChanged)
    Q_PROPERTY(QString rotationSource READ rotationSource WRITE setRotationSource NOTIFY rotationChanged)
    Q_PROPERTY(QString rotationFolder READ rotationFolder WRITE setRotationFolder NOTIFY rotationChanged)
    // The desktop's icons (@DISTRO_ID@rc [Desktop]), with the keys and
    // defaults of the shell, which the desktop's own menu writes too:
    // ShowIcons (on), the system places among them, ShowTrash (on),
    // ShowHome (off) and ShowDrives (off), IconSize ("small", "medium",
    // the default, or "large") and SortBy ("name", the default,
    // "modified", "type" or "size").
    Q_PROPERTY(bool showIcons READ showIcons WRITE setShowIcons NOTIFY desktopChanged)
    Q_PROPERTY(bool showTrash READ showTrash WRITE setShowTrash NOTIFY desktopChanged)
    Q_PROPERTY(bool showHome READ showHome WRITE setShowHome NOTIFY desktopChanged)
    Q_PROPERTY(bool showDrives READ showDrives WRITE setShowDrives NOTIFY desktopChanged)
    Q_PROPERTY(QString iconSize READ iconSize WRITE setIconSize NOTIFY desktopChanged)
    Q_PROPERTY(QString sortBy READ sortBy WRITE setSortBy NOTIFY desktopChanged)
    // Alignment: "right" (default) or "left".
    Q_PROPERTY(QString alignment READ alignment WRITE setAlignment NOTIFY desktopChanged)

public:
    WallpaperModule(QObject *parent, const KPluginMetaData &data);

    WallpaperModel *wallpapers() const;
    QVariantList sections() const;
    QString current() const;
    bool matchTheme() const;
    void setMatchTheme(bool match);
    bool darkVariant() const;
    void setDarkVariant(bool dark);
    QString variant() const;
    void setVariant(const QString &variant);
    QString fillMode() const;
    void setFillMode(const QString &mode);
    bool canopyEnabled() const;
    void setCanopyEnabled(bool enabled);
    int canopyIntensity() const;
    void setCanopyIntensity(int intensity);
    QString canopyMode() const;
    void setCanopyMode(const QString &mode);
    int canopyStartHour() const;
    void setCanopyStartHour(int hour);
    int canopyEndHour() const;
    void setCanopyEndHour(int hour);
    QString rotation() const;
    void setRotation(const QString &rotation);
    QString rotationSource() const;
    void setRotationSource(const QString &source);
    QString rotationFolder() const;
    void setRotationFolder(const QString &folder);
    QString loginBackground() const;
    void setLoginBackground(const QString &value);
    QVariantList loginChoices() const;
    bool showIcons() const;
    void setShowIcons(bool show);
    bool showTrash() const;
    void setShowTrash(bool show);
    bool showHome() const;
    void setShowHome(bool show);
    bool showDrives() const;
    void setShowDrives(bool show);
    QString iconSize() const;
    void setIconSize(const QString &size);
    QString sortBy() const;
    void setSortBy(const QString &key);
    QString alignment() const;
    void setAlignment(const QString &side);

    Q_INVOKABLE void select(const QString &path);
    Q_INVOKABLE void addPhoto(const QUrl &url);
    Q_INVOKABLE void removePhoto(const QString &path);

Q_SIGNALS:
    void sectionsChanged();
    void desktopChanged();
    void canopyChanged();
    void rotationChanged();
    void currentChanged();
    void matchThemeChanged();
    void darkVariantChanged();
    void fillModeChanged();
    void loginBackgroundChanged();

private:
    QStringList userImages() const;
    void reload();
    void write(const char *key, const QVariant &value);
    void writeCanopy(const char *key, const QVariant &value);
    void writeDesktop(const char *key, const QVariant &value);

    KSharedConfig::Ptr m_config;
    KConfigWatcher::Ptr m_watcher;
    KConfigGroup m_group;
    WallpaperModel *m_model;
    QVariantList m_sections;
};
