// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "appearancemodule.h"

#include <KConfigGroup>
#include <KLocalizedString>
#include <KPluginFactory>
#include <KSharedConfig>

#include <QDir>
#include <QFileInfo>
#include <QRegularExpression>

#include <limits>

using namespace Qt::StringLiterals;

K_PLUGIN_CLASS_WITH_JSON(AppearanceModule, "kcm_@DISTRO_ID@_appearance.json")

namespace
{
// The smallest image of a wallpaper package variant, or the file itself.
QUrl smallImage(const QString &wallpaper, bool dark)
{
    if (QFileInfo(wallpaper).isFile()) {
        return QUrl::fromLocalFile(wallpaper);
    }
    static const QRegularExpression sizeName(u"^(\\d+)x(\\d+)\\.(png|jpg|jpeg|webp)$"_s);
    for (const QString &variant : dark ? QStringList{u"images_dark"_s, u"images"_s} : QStringList{u"images"_s}) {
        const QString directory = wallpaper + u"/contents/"_s + variant;
        QString best;
        qint64 bestArea = std::numeric_limits<qint64>::max();
        const auto entries = QDir(directory).entryList(QDir::Files, QDir::Name);
        for (const QString &entry : entries) {
            const auto match = sizeName.match(entry);
            const qint64 area = match.hasMatch() ? match.captured(1).toLongLong() * match.captured(2).toLongLong() : 0;
            if (match.hasMatch() && area < bestArea) {
                bestArea = area;
                best = directory + u'/' + entry;
            }
        }
        if (!best.isEmpty()) {
            return QUrl::fromLocalFile(best);
        }
    }
    return {};
}
}

AppearanceModule::AppearanceModule(QObject *parent, const KPluginMetaData &data)
    : KQuickConfigModule(parent, data)
    , m_shared(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
    , m_watcher(KConfigWatcher::create(m_shared))
{
    setButtons(NoAdditionalButton);
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"Graphics"_s) {
            Q_EMIT graphicsChanged();
        } else if (group.name() == u"TopBar"_s) {
            Q_EMIT topBarChanged();
        }
    });
}

QUrl AppearanceModule::previewImage(bool dark) const
{
    return smallImage(m_shared->group(u"Wallpaper"_s).readEntry("Image", QString()), dark);
}

bool AppearanceModule::autoReduced() const
{
    return m_shared->group(u"Graphics"_s).readEntry("AutoReduced", false);
}

QString AppearanceModule::autoReducedReason() const
{
    // The kind is worded here, in the page's language; the stored sentence
    // is the fallback (ADR-0282).
    const KConfigGroup graphics = m_shared->group(u"Graphics"_s);
    const QString kind = graphics.readEntry("ReasonKind", QString());
    if (kind == u"nvidia-free-driver"_s) {
        return i18nc("@info reason for reduced effects", "This computer's NVIDIA graphics card runs on the free driver, which keeps it at low speed.");
    }
    if (kind == u"no-acceleration"_s) {
        return i18nc("@info reason for reduced effects", "Graphics acceleration is not available on this computer.");
    }
    return graphics.readEntry("Reason", QString());
}

void AppearanceModule::keepFullEffects()
{
    KConfigGroup group = m_shared->group(u"Graphics"_s);
    group.writeEntry("AutoReduced", false, KConfig::Notify);
    m_shared->sync();
    Q_EMIT graphicsChanged();
}

bool AppearanceModule::topBarFloating() const
{
    return m_shared->group(u"TopBar"_s).readEntry("Floating", true);
}

void AppearanceModule::setTopBarFloating(bool floating)
{
    if (floating == topBarFloating()) {
        return;
    }
    KConfigGroup group = m_shared->group(u"TopBar"_s);
    group.writeEntry("Floating", floating, KConfig::Notify);
    m_shared->sync();
    Q_EMIT topBarChanged();
}

#include "appearancemodule.moc"
