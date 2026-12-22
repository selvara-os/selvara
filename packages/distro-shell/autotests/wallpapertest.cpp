/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "shellsettings.h"

#include <KConfigGroup>
#include <KSharedConfig>

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

// Which picture of a wallpaper package the desktop and the lock screen show:
// the dark one in the dark theme and the light one in the light theme, the
// same one in both for a package with a single picture.
class WallpaperTest : public QObject
{
    Q_OBJECT

private:
    QTemporaryDir m_dir;

    QString makePackage(const QString &name, bool withDark)
    {
        const QString root = m_dir.path() + u'/' + name;
        for (const QString &variant : withDark ? QStringList{u"images"_s, u"images_dark"_s} : QStringList{u"images"_s}) {
            QDir().mkpath(root + u"/contents/"_s + variant);
            QFile file(root + u"/contents/"_s + variant + u"/3840x2160.jpg"_s);
            if (file.open(QIODevice::WriteOnly)) {
                file.write("x");
            }
        }
        return root;
    }

    static void configure(const QString &image, bool matchTheme, const QString &variant = u"dark"_s)
    {
        auto config = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
        KConfigGroup group = config->group(u"Wallpaper"_s);
        group.writeEntry("Image", image);
        group.writeEntry("MatchTheme", matchTheme);
        group.writeEntry("Variant", variant);
        // The lock screen shows the desktop's picture unless Settings chose
        // another one (ADR-0611).
        group.writeEntry("LoginBackground", u"desktop"_s);
        config->sync();
    }

private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        QVERIFY(m_dir.isValid());
    }

    void pairFollowsTheme()
    {
        const QString pair = makePackage(u"pair"_s, true);
        configure(pair, true);
        ShellSettings settings;
        QVERIFY(settings.wallpaperImage(3840, 2160, true).toLocalFile().endsWith(u"/images_dark/3840x2160.jpg"_s));
        QVERIFY(settings.wallpaperImage(3840, 2160, false).toLocalFile().endsWith(u"/images/3840x2160.jpg"_s));
    }

    void singleIsTheSameInBoth()
    {
        const QString single = makePackage(u"single"_s, false);
        configure(single, true);
        ShellSettings settings;
        const QUrl dark = settings.wallpaperImage(3840, 2160, true);
        QVERIFY(dark.toLocalFile().endsWith(u"/images/3840x2160.jpg"_s));
        QCOMPARE(settings.wallpaperImage(3840, 2160, false), dark);
    }

    void fixedVariantIgnoresTheme()
    {
        const QString pair = makePackage(u"fixed"_s, true);
        configure(pair, false, u"light"_s);
        ShellSettings settings;
        QVERIFY(settings.wallpaperImage(3840, 2160, true).toLocalFile().endsWith(u"/images/3840x2160.jpg"_s));
        configure(pair, false, u"dark"_s);
        ShellSettings dark;
        QVERIFY(dark.wallpaperImage(3840, 2160, false).toLocalFile().endsWith(u"/images_dark/3840x2160.jpg"_s));
    }

    void lockScreenFollowsTheme()
    {
        const QString pair = makePackage(u"lock"_s, true);
        configure(pair, true);
        ShellSettings settings;
        const QUrl dark = settings.wallpaperImage(3840, 2160, true);
        const QUrl light = settings.wallpaperImage(3840, 2160, false);
        QVERIFY(dark != light);
        auto locker = KSharedConfig::openConfig(u"kscreenlockerrc"_s);
        const auto backdrop = [&locker] {
            locker->reparseConfiguration();
            return locker->group(u"Greeter"_s).group(u"LnF"_s).group(u"General"_s).readEntry("Background");
        };
        settings.setLockScreenWallpaper(dark, u"Fill"_s);
        QCOMPARE(backdrop(), dark.toString());
        settings.setLockScreenWallpaper(light, u"Fill"_s);
        QCOMPARE(backdrop(), light.toString());
    }

    void rotationShowsThePictureOfTheList()
    {
        // A folder of three pictures, hourly, the second one is up.
        QDir().mkpath(m_dir.path() + u"/rotation"_s);
        for (const QString &name : {u"a.jpg"_s, u"b.png"_s, u"c.jpg"_s}) {
            QFile file(m_dir.path() + u"/rotation/"_s + name);
            QVERIFY(file.open(QIODevice::WriteOnly));
            file.write("x");
        }
        configure(makePackage(u"plain"_s, false), true);
        auto config = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
        KConfigGroup group = config->group(u"Wallpaper"_s);
        group.writeEntry("Rotation", u"hourly"_s);
        group.writeEntry("RotationSource", u"folder"_s);
        group.writeEntry("RotationFolder", QString(m_dir.path() + u"/rotation"_s));
        group.writeEntry("RotationIndex", 1);
        group.writeEntry("RotationChangedAt", QDateTime::currentSecsSinceEpoch());
        config->sync();
        {
            ShellSettings settings;
            QCOMPARE(settings.wallpaper(), m_dir.path() + u"/rotation/b.png"_s);
        }
        // An index past the end wraps; with the rotation off the chosen
        // picture is back.
        group.writeEntry("RotationIndex", 5);
        config->sync();
        {
            ShellSettings settings;
            QCOMPARE(settings.wallpaper(), m_dir.path() + u"/rotation/c.jpg"_s);
        }
        group.writeEntry("Rotation", u"off"_s);
        config->sync();
        ShellSettings settings;
        QVERIFY(settings.wallpaper().endsWith(u"/plain"_s));
    }

    void lockScreenCanShowAnotherWallpaper()
    {
        const QString desktop = makePackage(u"desk"_s, true);
        const QString chosen = makePackage(u"chosen"_s, true);
        QDir().mkpath(chosen + u"/contents/greeter_dark"_s);
        QFile backdropFile(chosen + u"/contents/greeter_dark/1920x1080.jpg"_s);
        QVERIFY(backdropFile.open(QIODevice::WriteOnly));
        backdropFile.write("x");
        backdropFile.close();
        configure(desktop, true);
        auto config = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
        config->group(u"Wallpaper"_s).writeEntry("LoginBackground", chosen);
        config->sync();
        ShellSettings settings;
        auto locker = KSharedConfig::openConfig(u"kscreenlockerrc"_s);
        settings.setLockScreenWallpaper(settings.wallpaperImage(3840, 2160, true), u"Fill"_s);
        locker->reparseConfiguration();
        QCOMPARE(locker->group(u"Greeter"_s).group(u"LnF"_s).group(u"General"_s).readEntry("Background"),
                 QUrl::fromLocalFile(QFileInfo(backdropFile).canonicalFilePath()).toString());
    }
};

QTEST_GUILESS_MAIN(WallpaperTest)
#include "wallpapertest.moc"
