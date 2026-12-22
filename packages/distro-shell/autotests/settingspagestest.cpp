/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "settingspages.h"

#include <QTest>

#include <algorithm>

using namespace Qt::StringLiterals;

// How Search finds the pages of Settings (ADR-0437): by name in either
// language, by keyword, the best match first.
class SettingsPagesTest : public QObject
{
    Q_OBJECT

private:
    static SettingsPage page(const QString &id, const QString &name, const QStringList &keywords = {}, const QString &local = {})
    {
        SettingsPage result;
        result.id = id;
        result.englishName = name;
        result.name = local.isEmpty() ? name : local;
        result.keywords = keywords;
        return result;
    }

    // The ids that match, best first.
    static QStringList found(const QList<SettingsPage> &pages, const QString &typed)
    {
        QList<std::pair<qreal, QString>> hits;
        for (const SettingsPage &candidate : pages) {
            if (const qreal score = SettingsPages::score(candidate, typed); score > 0) {
                hits.append({score, candidate.id});
            }
        }
        std::stable_sort(hits.begin(), hits.end(), [](const auto &a, const auto &b) {
            return a.first > b.first;
        });
        QStringList ids;
        for (const auto &hit : std::as_const(hits)) {
            ids << hit.second;
        }
        return ids;
    }

private Q_SLOTS:
    void parsesTheInstalledTable()
    {
        const auto pages = SettingsPages::parse("kcm_a\tAppearance\tpreferences-desktop-appearance-symbolic\t0\n"
                                                "kcm_x11\tCompatibility Mode\tvideo-display-symbolic\t1\n\nbroken\n");
        QCOMPARE(pages.size(), 2);
        QCOMPARE(pages.at(0).id, u"kcm_a"_s);
        QCOMPARE(pages.at(0).symbol, u"preferences-desktop-appearance-symbolic"_s);
        QVERIFY(!pages.at(0).hidden);
        QVERIFY(pages.at(1).hidden);
    }

    void nameBeatsKeyword()
    {
        const QList<SettingsPage> pages = {
            page(u"kcm_regionandlang"_s, u"Language & Region"_s, {u"settings"_s, u"locale"_s}),
            page(u"kcm_wallpaper"_s, u"Wallpaper"_s),
            page(u"kcm_appearance"_s, u"Appearance"_s, {u"theme"_s, u"settings"_s}),
            page(u"kcm_settingsync"_s, u"Settings Sync"_s),
        };
        // "set": a name that starts with it, then pages with it as a keyword.
        QCOMPARE(found(pages, u"set"_s), (QStringList{u"kcm_settingsync"_s, u"kcm_regionandlang"_s, u"kcm_appearance"_s}));
        QCOMPARE(found(pages, u"wall"_s), (QStringList{u"kcm_wallpaper"_s}));
    }

    void orderOfTheTiers()
    {
        const QList<SettingsPage> pages = {
            page(u"keyword"_s, u"Zzz"_s, {u"night"_s}),
            page(u"part"_s, u"Overnight Mode"_s),
            page(u"word"_s, u"Dark Night"_s),
            page(u"prefix"_s, u"Night Light"_s),
            page(u"exact"_s, u"Night"_s),
        };
        QCOMPARE(found(pages, u"night"_s), (QStringList{u"exact"_s, u"prefix"_s, u"word"_s, u"part"_s, u"keyword"_s}));
    }

    void thePageNameInTheUsersLanguageAndInEnglish()
    {
        const QList<SettingsPage> pages = {page(u"kcm_wallpaper"_s, u"Wallpaper"_s, {}, u"Sfondo"_s)};
        QCOMPARE(found(pages, u"sfon"_s), (QStringList{u"kcm_wallpaper"_s}));
        QCOMPARE(found(pages, u"wallp"_s), (QStringList{u"kcm_wallpaper"_s}));
    }

    void punctuationAndCase()
    {
        const QList<SettingsPage> pages = {page(u"kcm_net"_s, u"Wi-Fi & Internet"_s), page(u"kcm_dock"_s, u"Dock & Launcher"_s)};
        QCOMPARE(found(pages, u"WIFI"_s), (QStringList{u"kcm_net"_s}));
        QCOMPARE(found(pages, u"wi-fi"_s), (QStringList{u"kcm_net"_s}));
        QCOMPARE(found(pages, u"launch"_s), (QStringList{u"kcm_dock"_s}));
    }

    void oneLetterFindsNothing()
    {
        const QList<SettingsPage> pages = {page(u"kcm_a"_s, u"Appearance"_s)};
        QVERIFY(found(pages, u"a"_s).isEmpty());
        QVERIFY(found(pages, u"  "_s).isEmpty());
        QVERIFY(found(pages, u"zzzz"_s).isEmpty());
    }
};

QTEST_GUILESS_MAIN(SettingsPagesTest)

#include "settingspagestest.moc"
