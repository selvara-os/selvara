// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "whatsnewbackend.h"
#include "welcomebackend.h"

#include <KConfigGroup>
#include <KLocalizedString>
#include <KSharedConfig>

#include <QDate>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QLoggingCategory>

using namespace Qt::StringLiterals;

Q_LOGGING_CATEGORY(lcWhatsNew, "@DISTRO_ID@.whatsnew")

namespace
{
const QByteArray notesDomain = "@DISTRO_ID@-release-notes";

// The text in the system's language; the English text when the catalog has
// no translation. The domain is a separate catalog of the base package.
QString translated(const QString &text)
{
    return ki18nd(notesDomain.constData(), text.toUtf8().constData()).toString();
}
}

QString WhatsNewBackend::defaultNotesFile()
{
    return u"/usr/share/@DISTRO_ID@/release-notes/current.json"_s;
}

QString WhatsNewBackend::installedVersion()
{
    QFile file(u"/etc/os-release"_s);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    const auto lines = QString::fromUtf8(file.readAll()).split(u'\n');
    for (const QString &line : lines) {
        if (line.startsWith(u"VERSION_ID="_s)) {
            QString value = line.mid(11).trimmed();
            if (value.size() >= 2 && value.startsWith(u'"') && value.endsWith(u'"')) {
                value = value.mid(1, value.size() - 2);
            }
            return value;
        }
    }
    return {};
}

WhatsNewBackend::WhatsNewBackend(const QString &notesFile, QObject *parent)
    : QObject(parent)
{
    QFile file(notesFile);
    if (!file.open(QIODevice::ReadOnly)) {
        qCWarning(lcWhatsNew, "No release notes: %s", qPrintable(file.errorString()));
        return;
    }
    QJsonParseError error;
    const QJsonDocument document = QJsonDocument::fromJson(file.readAll(), &error);
    if (!document.isObject()) {
        qCWarning(lcWhatsNew, "The release notes are broken: %s", qPrintable(error.errorString()));
        return;
    }
    const QJsonObject root = document.object();
    const QString title = root.value(u"title"_s).toString();
    const QJsonArray cards = root.value(u"new"_s).toArray();
    if (root.value(u"schema"_s).toInt() != 1 || title.isEmpty() || cards.isEmpty()) {
        qCWarning(lcWhatsNew, "The release notes are broken: missing schema, title or cards");
        return;
    }
    m_title = translated(title);
    m_summary = translated(root.value(u"summary"_s).toString());
    const QDate date = QDate::fromString(root.value(u"date"_s).toString(), Qt::ISODate);
    m_date = date.isValid() ? QLocale().toString(date, QLocale::LongFormat) : QString();
    for (const QJsonValue &value : cards) {
        const QJsonObject card = value.toObject();
        if (card.value(u"title"_s).toString().isEmpty()) {
            continue;
        }
        m_cards.append(QVariantMap{
            {u"icon"_s, card.value(u"icon"_s).toString()},
            {u"title"_s, translated(card.value(u"title"_s).toString())},
            {u"text"_s, translated(card.value(u"text"_s).toString())},
        });
    }
    const QJsonArray groups = root.value(u"fixed"_s).toArray();
    for (const QJsonValue &value : groups) {
        const QJsonObject group = value.toObject();
        QStringList items;
        for (const QJsonValue &item : group.value(u"items"_s).toArray()) {
            items.append(translated(item.toString()));
        }
        if (!items.isEmpty()) {
            m_fixed.append(QVariantMap{
                {u"group"_s, translated(group.value(u"group"_s).toString())},
                {u"items"_s, items},
            });
        }
    }
    m_valid = !m_cards.isEmpty();
    if (!m_valid) {
        qCWarning(lcWhatsNew, "The release notes have no usable card");
    }
}

bool WhatsNewBackend::dueAtLogin(const QString &notesFile)
{
    const QString version = installedVersion();
    if (version.isEmpty()) {
        return false;
    }
    const auto config = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
    KConfigGroup group = config->group(u"WhatsNew"_s);
    const QString last = group.readEntry("LastSeenVersion", QString());
    if (last == version) {
        return false;
    }
    // A fresh installation, or a live session: the Welcome app is still to
    // be finished. A system that was set up before this record existed has
    // finished it, and sees the screen once for its next update.
    if (last.isEmpty() && !WelcomeBackend::finished()) {
        group.writeEntry("LastSeenVersion", version);
        config->sync();
        return false;
    }
    if (!WhatsNewBackend(notesFile).valid()) {
        qCWarning(lcWhatsNew, "Nothing to show for version %s", qPrintable(version));
        return false;
    }
    group.writeEntry("LastSeenVersion", version);
    config->sync();
    return true;
}

QString WhatsNewBackend::title() const
{
    return m_title;
}

QString WhatsNewBackend::date() const
{
    return m_date;
}

QString WhatsNewBackend::summary() const
{
    return m_summary;
}

QVariantList WhatsNewBackend::cards() const
{
    return m_cards;
}

QVariantList WhatsNewBackend::fixed() const
{
    return m_fixed;
}

bool WhatsNewBackend::valid() const
{
    return m_valid;
}
