/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "settingsrunner.h"

#include "hardwarepresence.h"

#include <KIO/CommandLauncherJob>
#include <KLocalizedString>
#include <KPluginFactory>
#include <KPluginMetaData>
#include <KRunner/QueryMatch>
#include <KRunner/RunnerContext>

#include <QDir>
#include <QFile>
#include <QJsonObject>
#include <QLocale>
#include <QStandardPaths>
#include <QUrl>

using namespace Qt::StringLiterals;

namespace
{
const QStringList quickNamespaces = {u"plasma/kcms/systemsettings/"_s, u"plasma/kcms/"_s};
const QString widgetNamespace = u"plasma/kcms/systemsettings_qwidgets/"_s;

// The Graphics page is for computers with two graphics cards (as in
// Settings): the display controllers on the PCI bus, class 0x03.
bool twoGraphicsCards()
{
    int count = 0;
    const QDir devices(u"/sys/bus/pci/devices"_s);
    for (const QString &device : devices.entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::System)) {
        QFile classFile(devices.filePath(device) + u"/class"_s);
        if (classFile.open(QIODevice::ReadOnly) && classFile.readAll().startsWith("0x03")) {
            ++count;
        }
    }
    return count > 1;
}

// The module's keywords in English and in the user's language, its own
// name and its description: what the sidebar's search matches too.
QStringList keywordsOf(const KPluginMetaData &data)
{
    const QJsonObject raw = data.rawData();
    const QString language = QLocale().name().section(u'_', 0, 0);
    QStringList words = raw.value(u"X-KDE-Keywords"_s).toString().split(u',', Qt::SkipEmptyParts);
    words += raw.value(u"X-KDE-Keywords[%1]"_s.arg(language)).toString().split(u',', Qt::SkipEmptyParts);
    words << data.name() << data.description();
    return words;
}
}

SettingsRunner::SettingsRunner(QObject *parent, const KPluginMetaData &metaData)
    : KRunner::AbstractRunner(parent, metaData)
{
}

void SettingsRunner::init()
{
    QFile file(QStandardPaths::locate(QStandardPaths::GenericDataLocation, u"@DISTRO_ID@-settings/pages.tsv"_s));
    if (!file.open(QIODevice::ReadOnly)) {
        return;
    }
    // Made here, in the runner's own thread, where the devices' signals
    // then arrive.
    m_hardware = new HardwarePresence(this);
    const bool graphics = twoGraphicsCards();
    for (SettingsPage page : SettingsPages::parse(file.readAll())) {
        if (page.hidden || (page.id == u"kcm_@DISTRO_ID@_graphics"_s && !graphics)) {
            continue;
        }
        KPluginMetaData data;
        for (const QString &ns : quickNamespaces + QStringList{widgetNamespace}) {
            data = KPluginMetaData(ns + page.id);
            if (data.isValid()) {
                break;
            }
        }
        // A page that is not installed is not offered.
        if (!data.isValid()) {
            continue;
        }
        page.name = ki18ndc("@DISTRO_ID@-settings", "@title settings page", page.englishName.toUtf8().constData()).toString();
        page.keywords = keywordsOf(data);
        m_pages.append(page);
    }
}

void SettingsRunner::match(KRunner::RunnerContext &context)
{
    QList<KRunner::QueryMatch> matches;
    for (const SettingsPage &page : std::as_const(m_pages)) {
        // Not a page for hardware this computer does not have.
        if (m_hardware && !m_hardware->pageAvailable(page.id)) {
            continue;
        }
        const qreal score = SettingsPages::score(page, context.query());
        if (score <= 0) {
            continue;
        }
        KRunner::QueryMatch match(this);
        match.setId(page.id);
        match.setText(page.name);
        match.setMatchCategory(i18nc("@title:group search results", "Settings"));
        match.setIconName(page.symbol);
        match.setUrls({QUrl(u"applications://"_s + page.id)});
        match.setCategoryRelevance(score >= 0.8 ? KRunner::QueryMatch::CategoryRelevance::High : KRunner::QueryMatch::CategoryRelevance::Low);
        match.setRelevance(score);
        match.setData(page.id);
        matches.append(match);
    }
    context.addMatches(matches);
}

void SettingsRunner::run(const KRunner::RunnerContext &, const KRunner::QueryMatch &match)
{
    // Through the launcher, not a bare process: it asks the compositor for
    // an activation token, which lets Settings come to the front when it
    // was already open behind another window.
    auto job = new KIO::CommandLauncherJob(u"@DISTRO_ID@-settings"_s, {match.data().toString()});
    job->setDesktopName(u"@DISTRO_ID@-settings"_s);
    job->start();
}

K_PLUGIN_CLASS_WITH_JSON(SettingsRunner, "settingsrunner.json")

#include "settingsrunner.moc"
