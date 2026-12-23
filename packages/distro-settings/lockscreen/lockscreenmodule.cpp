// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "lockclockconfig.h"
#include "wallpapermodel.h"

#include <KConfigGroup>
#include <KConfigWatcher>
#include <KDirWatch>
#include <KLocalizedString>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KService>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusReply>
#include <QKeySequence>
#include <QProcess>
#include <QStandardPaths>

#include <algorithm>

using namespace Qt::StringLiterals;

// Settings > Lock Screen: everything about the lock screen in one place.
// The picture is @DISTRO_ID@rc [Wallpaper] LoginBackground, which the shell
// gives to both screens; the clock is LockClockConfig; the applications that
// stay off the lock screen are @DISTRO_ID@rc [Notifications]
// HiddenOnLockScreen; when the screen locks is kscreenlockerrc [Daemon], read
// again by the running session after configure().
class LockScreenModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(QObject *lockClock READ lockClock CONSTANT)
    // [{name, value}]; "" is Rings, "desktop" the desktop's wallpaper.
    Q_PROPERTY(QVariantList pictures READ pictures CONSTANT)
    Q_PROPERTY(QString picture READ picture WRITE setPicture NOTIFY changed)
    // The file behind the lock screen now, for the preview.
    Q_PROPERTY(QString background READ background NOTIFY backgroundChanged)
    // Minutes without use after which the screen locks, 0 for never.
    Q_PROPERTY(int lockAfter READ lockAfter WRITE setLockAfter NOTIFY changed)
    Q_PROPERTY(bool lockOnResume READ lockOnResume WRITE setLockOnResume NOTIFY changed)
    // Seconds after an automatic lock in which no password is asked for.
    Q_PROPERTY(int grace READ grace WRITE setGrace NOTIFY changed)
    // False with "Use this computer without a password" (Users).
    Q_PROPERTY(bool asksPassword READ asksPassword NOTIFY changed)
    Q_PROPERTY(QKeySequence shortcut READ shortcut WRITE setShortcut NOTIFY shortcutChanged)
    Q_PROPERTY(bool defaultShortcut READ defaultShortcut NOTIFY shortcutChanged)
    Q_PROPERTY(QStringList hiddenApplications READ hiddenApplications NOTIFY changed)

public:
    LockScreenModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
        , m_locker(KSharedConfig::openConfig(u"kscreenlockerrc"_s))
        , m_watcher(KConfigWatcher::create(m_config))
        , m_clock(new LockClockConfig(this))
        , m_wallpapers(new WallpaperModel(this))
    {
        setButtons(NoAdditionalButton);
        qDBusRegisterMetaType<QList<int>>();
        m_wallpapers->reload(QStringList());
        connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
            if (group.name() == u"Notifications"_s || group.name() == u"Wallpaper"_s) {
                Q_EMIT changed();
            }
        });
        // The shell writes the picture it made for the lock screen, and
        // Users the password's setting, into this file.
        const QString file = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/kscreenlockerrc"_s;
        m_files.addFile(file);
        const auto read = [this] {
            m_locker->reparseConfiguration();
            Q_EMIT changed();
            Q_EMIT backgroundChanged();
        };
        connect(&m_files, &KDirWatch::dirty, this, read);
        connect(&m_files, &KDirWatch::created, this, read);
    }

    QObject *lockClock() const
    {
        return m_clock;
    }

    QVariantList pictures() const
    {
        QVariantList choices{
            QVariantMap{{u"name"_s, i18nc("@item:inlistbox login screen picture", "Rings")}, {u"value"_s, QString()}},
            QVariantMap{{u"name"_s, i18nc("@item:inlistbox login screen picture", "My desktop wallpaper")}, {u"value"_s, u"desktop"_s}},
        };
        for (int row = 0; row < m_wallpapers->rowCount(); ++row) {
            const QModelIndex index = m_wallpapers->index(row, 0);
            choices.append(QVariantMap{{u"name"_s, index.data(WallpaperModel::NameRole)}, {u"value"_s, index.data(WallpaperModel::PathRole)}});
        }
        return choices;
    }
    QString picture() const
    {
        const QString value = m_config->group(u"Wallpaper"_s).readEntry("LoginBackground", QString());
        // A wallpaper that is not there any more is Rings again.
        return value == u"desktop"_s || m_wallpapers->contains(value) ? value : QString();
    }
    void setPicture(const QString &value)
    {
        if (value == picture() || (!value.isEmpty() && value != u"desktop"_s && !m_wallpapers->contains(value))) {
            return;
        }
        KConfigGroup group = m_config->group(u"Wallpaper"_s);
        if (value.isEmpty()) {
            group.deleteEntry("LoginBackground", KConfig::Notify);
        } else {
            group.writeEntry("LoginBackground", value, KConfig::Notify);
        }
        m_config->sync();
        Q_EMIT changed();
    }
    QString background() const
    {
        return m_locker->group(u"Greeter"_s).group(u"LnF"_s).group(u"General"_s).readEntry("Background", QString());
    }

    int lockAfter() const
    {
        return daemon().readEntry("Autolock", true) ? std::max(1, daemon().readEntry("Timeout", 5)) : 0;
    }
    void setLockAfter(int minutes)
    {
        KConfigGroup group = daemon();
        group.writeEntry("Autolock", minutes > 0);
        if (minutes > 0) {
            group.writeEntry("Timeout", minutes);
        }
        apply();
    }
    bool lockOnResume() const
    {
        return daemon().readEntry("LockOnResume", true);
    }
    void setLockOnResume(bool lock)
    {
        daemon().writeEntry("LockOnResume", lock);
        apply();
    }
    int grace() const
    {
        return std::max(0, daemon().readEntry("LockGrace", 5));
    }
    void setGrace(int seconds)
    {
        daemon().writeEntry("LockGrace", std::max(0, seconds));
        apply();
    }
    bool asksPassword() const
    {
        return daemon().readEntry("RequirePassword", true);
    }

    QKeySequence shortcut() const
    {
        QDBusMessage call = accelCall(u"shortcut"_s);
        call << lockAction();
        const QDBusReply<QList<int>> reply = QDBusConnection::sessionBus().call(call, QDBus::Block, 2000);
        if (!reply.isValid()) {
            return defaultKeys();
        }
        const QList<int> keys = reply.value();
        return keys.isEmpty() || keys.first() == 0 ? QKeySequence() : QKeySequence(QKeyCombination::fromCombined(keys.first()));
    }
    void setShortcut(const QKeySequence &sequence)
    {
        QList<int> keys;
        if (!sequence.isEmpty()) {
            keys.append(sequence[0].toCombined());
        }
        QDBusMessage call = accelCall(u"setForeignShortcut"_s);
        call << lockAction() << QVariant::fromValue(keys);
        QDBusConnection::sessionBus().call(call, QDBus::Block, 2000);
        Q_EMIT shortcutChanged();
    }
    bool defaultShortcut() const
    {
        return shortcut() == defaultKeys();
    }
    Q_INVOKABLE void resetShortcut()
    {
        setShortcut(defaultKeys());
    }

    QStringList hiddenApplications() const
    {
        return m_config->group(u"Notifications"_s).readEntry("HiddenOnLockScreen", QStringList());
    }
    Q_INVOKABLE void setApplicationShown(const QString &desktopEntry, bool shown)
    {
        QStringList hidden = hiddenApplications();
        if (hidden.contains(desktopEntry) == !shown) {
            return;
        }
        if (shown) {
            hidden.removeAll(desktopEntry);
        } else {
            hidden.append(desktopEntry);
        }
        m_config->group(u"Notifications"_s).writeEntry("HiddenOnLockScreen", hidden, KConfig::Notify);
        m_config->sync();
        Q_EMIT changed();
    }
    // The name and the icon of an installed application; empty for what the
    // notification library lists besides them.
    Q_INVOKABLE QVariantMap appInfo(const QString &desktopEntry) const
    {
        // The crash window, by what it is; and the clipboard service of the
        // Plasma session, which never notifies here.
        if (desktopEntry == u"org.kde.drkonqi"_s) {
            return {{u"name"_s, i18ndc("kcm_@DISTRO_ID@_lockscreen", "@label the window that opens when an application crashes", "Crash Reports")},
                    {u"icon"_s, u"tools-report-bug"_s},
                    {u"installed"_s, true}};
        }
        if (desktopEntry == u"org.kde.klipper"_s) {
            return {};
        }
        KService::Ptr service = KService::serviceByDesktopName(desktopEntry);
        if (!service) {
            service = KService::serviceByStorageId(desktopEntry);
        }
        if (!service) {
            return {};
        }
        return {{u"name"_s, service->name()}, {u"icon"_s, service->icon().isEmpty() ? u"application-x-executable"_s : service->icon()}};
    }

    // Another page of Settings.
    Q_INVOKABLE void openPage(const QString &id) const
    {
        QProcess::startDetached(u"@DISTRO_ID@-settings"_s, {id});
    }

Q_SIGNALS:
    void changed();
    void backgroundChanged();
    void shortcutChanged();

private:
    KConfigGroup daemon() const
    {
        return m_locker->group(u"Daemon"_s);
    }
    // Saves, and has the running session read its settings again: what KDE's
    // own page does.
    void apply()
    {
        m_locker->sync();
        QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(u"org.kde.screensaver"_s, u"/ScreenSaver"_s, u"org.kde.screensaver"_s, u"configure"_s));
        Q_EMIT changed();
    }
    static QDBusMessage accelCall(const QString &method)
    {
        return QDBusMessage::createMethodCall(u"org.kde.kglobalaccel"_s, u"/kglobalaccel"_s, u"org.kde.KGlobalAccel"_s, method);
    }
    static QStringList lockAction()
    {
        return {u"ksmserver"_s, u"Lock Session"_s, QString(), QString()};
    }
    static QKeySequence defaultKeys()
    {
        return QKeySequence(Qt::META | Qt::Key_L);
    }

    KSharedConfig::Ptr m_config;
    KSharedConfig::Ptr m_locker;
    KConfigWatcher::Ptr m_watcher;
    KDirWatch m_files;
    LockClockConfig *m_clock;
    WallpaperModel *m_wallpapers;
};

K_PLUGIN_CLASS_WITH_JSON(LockScreenModule, "kcm_@DISTRO_ID@_lockscreen.json")

#include "lockscreenmodule.moc"
