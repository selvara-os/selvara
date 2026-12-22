// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "hardware.h"

#include <KApplicationTrader>
#include <KConfigGroup>
#include <KLocalizedString>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KService>
#include <KSharedConfig>

#include <QCollator>
#include <QFile>
#include <QSet>

#include <algorithm>

using namespace Qt::StringLiterals;

// Settings > Displays & Power > Graphics (docs/beta1-spec.md 19.2,
// ADR-0313, ADR-0366): on a computer with two graphics cards, which one
// each app runs on. "Automatic" lets the shell decide: the integrated card
// for ordinary apps, the dedicated one for games and heavy apps (the app's
// own wish in its desktop file, or our list). The choice is stored where
// the shell's GpuChoice reads it: @DISTRO_ID@rc [Graphics][Apps], the
// desktop file id with ".desktop", auto, powersave or performance.
class GraphicsModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool twoCards READ twoCards CONSTANT)
    Q_PROPERTY(QString integratedName READ integratedName CONSTANT)
    Q_PROPERTY(QString dedicatedName READ dedicatedName CONSTANT)
    // The installed apps: id, name, icon, choice and what Automatic picks.
    Q_PROPERTY(QVariantList apps READ apps NOTIFY appsChanged)

public:
    GraphicsModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_group(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"Graphics"_s)
    {
        setButtons(NoAdditionalButton);
        m_group = m_group.group(u"Apps"_s);
        const auto cards = Hardware::graphicsCards();
        for (const auto &card : cards) {
            // The card the firmware started with drives the screen: on a
            // laptop with two cards, the integrated one.
            QFile bootVga(card.sysPath + u"/boot_vga"_s);
            const bool boot = bootVga.open(QIODevice::ReadOnly) && bootVga.readAll().trimmed() == "1";
            (boot ? m_integrated : m_dedicated) = card.displayName();
        }
        m_twoCards = cards.size() > 1;
        if (m_twoCards && m_integrated.isEmpty()) {
            m_integrated = cards.first().displayName();
        }
        QFile list(u"/usr/share/@DISTRO_ID@/dedicated-gpu-apps"_s);
        if (list.open(QIODevice::ReadOnly | QIODevice::Text)) {
            while (!list.atEnd()) {
                const QString line = QString::fromUtf8(list.readLine()).trimmed();
                if (!line.isEmpty() && !line.startsWith(u'#')) {
                    m_heavy.insert(line.endsWith(u".desktop"_s) ? line : line + u".desktop"_s);
                }
            }
        }
        load();
    }

    bool twoCards() const
    {
        return m_twoCards;
    }
    QString integratedName() const
    {
        return m_integrated;
    }
    QString dedicatedName() const
    {
        return m_dedicated;
    }
    QVariantList apps() const
    {
        return m_apps;
    }

    // auto, powersave or performance.
    Q_INVOKABLE void setChoice(const QString &desktopId, const QString &choice)
    {
        if (choice == u"auto"_s) {
            m_group.deleteEntry(desktopId, KConfig::Notify);
        } else if (choice == u"powersave"_s || choice == u"performance"_s) {
            m_group.writeEntry(desktopId, choice, KConfig::Notify);
        }
        m_group.sync();
        load();
    }

Q_SIGNALS:
    void appsChanged();

private:
    void load()
    {
        const KService::List services = KApplicationTrader::query([](const KService::Ptr &service) {
            return !service->noDisplay() && !service->terminal() && service->showOnCurrentPlatform();
        });
        QList<QVariantMap> rows;
        for (const KService::Ptr &service : services) {
            const QString id = service->storageId();
            const bool heavy = service->runOnDiscreteGpu() || m_heavy.contains(id);
            rows.append({{u"id"_s, id},
                         {u"name"_s, service->name()},
                         {u"icon"_s, service->icon()},
                         {u"choice"_s, m_group.readEntry(id, u"auto"_s)},
                         {u"automaticDedicated"_s, heavy}});
        }
        QCollator collator;
        collator.setCaseSensitivity(Qt::CaseInsensitive);
        std::sort(rows.begin(), rows.end(), [&collator](const QVariantMap &a, const QVariantMap &b) {
            return collator.compare(a.value(u"name"_s).toString(), b.value(u"name"_s).toString()) < 0;
        });
        m_apps.clear();
        for (const QVariantMap &row : std::as_const(rows)) {
            m_apps.append(row);
        }
        Q_EMIT appsChanged();
    }

    KConfigGroup m_group;
    bool m_twoCards = false;
    QString m_integrated;
    QString m_dedicated;
    QSet<QString> m_heavy;
    QVariantList m_apps;
};

K_PLUGIN_CLASS_WITH_JSON(GraphicsModule, "kcm_@DISTRO_ID@_graphics.json")

#include "graphicsmodule.moc"
