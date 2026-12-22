// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <KApplicationTrader>
#include <KConfigGroup>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KService>
#include <KSharedConfig>

#include <QCollator>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QVariantMap>

#include <algorithm>

using namespace Qt::StringLiterals;

// Settings > Clipboard (docs/brief.md 5.6, ADR-0147). Writes @DISTRO_ID@rc
// [Clipboard], which the shell's clipboard history watches; clearing goes to
// the shell over the session bus.
class ClipboardModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool historyEnabled READ historyEnabled WRITE setHistoryEnabled NOTIFY changed)
    Q_PROPERTY(int maxItems READ maxItems WRITE setMaxItems NOTIFY changed)
    Q_PROPERTY(int maxAgeDays READ maxAgeDays WRITE setMaxAgeDays NOTIFY changed)
    // [{id, name, icon}], sorted by name.
    Q_PROPERTY(QVariantList excludedApps READ excludedApps NOTIFY changed)
    Q_PROPERTY(QVariantList availableApps READ availableApps NOTIFY changed)

public:
    ClipboardModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_group(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"Clipboard"_s)
    {
        setButtons(NoAdditionalButton);
        // Every application the launcher shows, by desktop id without
        // ".desktop" (the id the shell compares with the active window).
        const KService::List services = KApplicationTrader::query([](const KService::Ptr &service) {
            return !service->noDisplay() && !service->storageId().isEmpty();
        });
        for (const KService::Ptr &service : services) {
            QString id = service->storageId();
            id.chop(id.endsWith(u".desktop"_s) ? 8 : 0);
            m_names.insert(id, QVariantMap{{u"id"_s, id}, {u"name"_s, service->name()}, {u"icon"_s, service->icon()}});
        }
    }

    bool historyEnabled() const
    {
        return m_group.readEntry("Enabled", true);
    }
    void setHistoryEnabled(bool enabled)
    {
        write("Enabled", enabled);
    }

    int maxItems() const
    {
        return m_group.readEntry("MaxItems", 200);
    }
    void setMaxItems(int items)
    {
        write("MaxItems", std::clamp(items, 10, 1000));
    }

    int maxAgeDays() const
    {
        return m_group.readEntry("MaxAgeDays", 30);
    }
    void setMaxAgeDays(int days)
    {
        write("MaxAgeDays", std::clamp(days, 1, 365));
    }

    QVariantList excludedApps() const
    {
        QVariantList apps;
        for (const QString &id : excludedIds()) {
            // An application that is no longer installed still shows, by id,
            // so it can be removed from the list.
            apps.append(m_names.value(id, QVariantMap{{u"id"_s, id}, {u"name"_s, id}, {u"icon"_s, u"application-x-executable"_s}}));
        }
        return sorted(apps);
    }

    QVariantList availableApps() const
    {
        const QStringList excluded = excludedIds();
        QVariantList apps;
        for (auto it = m_names.cbegin(); it != m_names.cend(); ++it) {
            if (!excluded.contains(it.key())) {
                apps.append(it.value());
            }
        }
        return sorted(apps);
    }

    Q_INVOKABLE void exclude(const QString &id)
    {
        QStringList ids = excludedIds();
        if (!ids.contains(id)) {
            ids.append(id);
            write("ExcludedApps", ids);
        }
    }

    Q_INVOKABLE void include(const QString &id)
    {
        QStringList ids = excludedIds();
        if (ids.removeAll(id) > 0) {
            write("ExcludedApps", ids);
        }
    }

    // Deletes every item, pinned ones too, from disk. The shell owns the
    // database; when it is not running there is nothing in memory to clear
    // and the file is left for the shell's next start to prune.
    Q_INVOKABLE void clearHistory()
    {
        const auto call = QDBusMessage::createMethodCall(u"org.@DISTRO_ID@.Shell"_s, u"/Clipboard"_s, u"org.@DISTRO_ID@.Clipboard"_s, u"clearAll"_s);
        QDBusConnection::sessionBus().call(call, QDBus::NoBlock);
    }

Q_SIGNALS:
    void changed();

private:
    QStringList excludedIds() const
    {
        return m_group.readEntry("ExcludedApps", QStringList());
    }

    template<typename T>
    void write(const char *key, const T &value)
    {
        m_group.writeEntry(key, value, KConfig::Notify);
        m_group.sync();
        Q_EMIT changed();
    }

    static QVariantList sorted(QVariantList apps)
    {
        QCollator collator;
        collator.setCaseSensitivity(Qt::CaseInsensitive);
        std::sort(apps.begin(), apps.end(), [&collator](const QVariant &a, const QVariant &b) {
            return collator.compare(a.toMap().value(u"name"_s).toString(), b.toMap().value(u"name"_s).toString()) < 0;
        });
        return apps;
    }

    KConfigGroup m_group;
    QHash<QString, QVariantMap> m_names;
};

K_PLUGIN_CLASS_WITH_JSON(ClipboardModule, "kcm_@DISTRO_ID@_clipboard.json")

#include "clipboardmodule.moc"
