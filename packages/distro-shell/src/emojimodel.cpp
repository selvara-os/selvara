/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "emojimodel.h"

#include "clipboardowner.h"

#include <KConfigGroup>
#include <KSharedConfig>

#include <QBuffer>
#include <QDataStream>
#include <QFile>
#include <QLocale>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
constexpr int recentCount = 36;

KConfigGroup settings()
{
    return KConfigGroup(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"Emoji"_s);
}
}

EmojiModel::EmojiModel(QObject *parent, const QString &folder)
    : QAbstractListModel(parent)
    , m_folder(folder)
{
    m_recent = settings().readEntry("Recent", QStringList());
    m_tone = std::clamp(settings().readEntry("Tone", 0), 0, 5);
    m_category = m_recent.isEmpty() ? 1 : 0;
}

QList<EmojiModel::Emoji> EmojiModel::readDictionary(const QString &file)
{
    QFile source(file);
    if (!source.open(QIODevice::ReadOnly)) {
        return {};
    }
    QByteArray bytes = qUncompress(source.readAll());
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::ReadOnly);
    QDataStream stream(&buffer);
    stream.setVersion(QDataStream::Qt_5_15);
    stream.setByteOrder(QDataStream::LittleEndian);

    quint32 count = 0;
    stream >> count;
    QList<Emoji> list;
    for (quint32 i = 0; i < count && stream.status() == QDataStream::Ok; ++i) {
        QByteArray text;
        QByteArray name;
        qint32 category = 0;
        quint32 words = 0;
        stream >> text >> name >> category >> words;
        Emoji emoji;
        emoji.text = QString::fromUtf8(text);
        emoji.name = QString::fromUtf8(name);
        emoji.category = category;
        emoji.words = emoji.name;
        for (quint32 k = 0; k < words && stream.status() == QDataStream::Ok; ++k) {
            QByteArray word;
            stream >> word;
            emoji.words += u' ' + QString::fromUtf8(word);
        }
        if (stream.status() == QDataStream::Ok) {
            list.append(emoji);
        }
    }
    return list;
}

QString EmojiModel::plain(const QString &text, int *tone)
{
    QString result;
    *tone = 0;
    const QList<uint> points = text.toUcs4();
    for (const uint point : points) {
        if (point >= 0x1F3FB && point <= 0x1F3FF) {
            const int found = int(point - 0x1F3FB) + 1;
            *tone = *tone == 0 || *tone == found ? found : -1;
        } else if (point != 0xFE0F) {
            result += QString::fromUcs4(reinterpret_cast<const char32_t *>(&point), 1);
        }
    }
    return result;
}

void EmojiModel::load()
{
    if (m_loaded) {
        return;
    }
    m_loaded = true;

    // English gives the order and, for the search, words everybody knows.
    for (const Emoji &emoji : readDictionary(m_folder + u"/en.dict"_s)) {
        int tone = 0;
        const QString key = plain(emoji.text, &tone);
        const int known = m_byPlain.value(key, -1);
        if (tone == 0 && known < 0) {
            m_byPlain.insert(key, int(m_all.size()));
            m_all.append(emoji);
        } else if (tone > 0 && known >= 0) {
            QStringList &tones = m_all[known].tones;
            if (tones.isEmpty()) {
                tones = QStringList(5, m_all.at(known).text);
            }
            tones[tone - 1] = emoji.text;
        }
    }
    const QString language = QLocale().name();
    const QStringList files = {language.section(u'_', 0, 0), language};
    for (const QString &name : files) {
        if (name == u"en"_s || name == u"C"_s) {
            continue;
        }
        for (const Emoji &emoji : readDictionary(m_folder + u'/' + name + u".dict"_s)) {
            int tone = 0;
            const int known = m_byPlain.value(plain(emoji.text, &tone), -1);
            if (tone == 0 && known >= 0 && !emoji.name.isEmpty()) {
                m_all[known].name = emoji.name;
                m_all[known].words += u' ' + emoji.words;
            }
        }
    }
    refilter();
}

QString EmojiModel::shown(const Emoji &emoji) const
{
    return m_tone > 0 && !emoji.tones.isEmpty() ? emoji.tones.at(m_tone - 1) : emoji.text;
}

void EmojiModel::refilter()
{
    beginResetModel();
    m_visible.clear();
    const QStringList words = m_query.simplified().split(u' ', Qt::SkipEmptyParts);
    if (!words.isEmpty()) {
        QList<int> later;
        for (int i = 0; i < m_all.size(); ++i) {
            const Emoji &emoji = m_all.at(i);
            const bool found = std::all_of(words.cbegin(), words.cend(), [&emoji](const QString &word) {
                return emoji.words.contains(word, Qt::CaseInsensitive);
            });
            if (found) {
                // The ones called that come before the ones only related.
                (emoji.name.startsWith(words.first(), Qt::CaseInsensitive) ? m_visible : later).append(i);
            }
        }
        m_visible += later;
    } else if (m_category == 0) {
        for (const QString &text : std::as_const(m_recent)) {
            const int known = m_byPlain.value(text, -1);
            if (known >= 0) {
                m_visible.append(known);
            }
        }
    } else {
        for (int i = 0; i < m_all.size(); ++i) {
            if (m_all.at(i).category == m_category) {
                m_visible.append(i);
            }
        }
    }
    endResetModel();
}

int EmojiModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_visible.size());
}

QVariant EmojiModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_visible.size()) {
        return {};
    }
    const Emoji &emoji = m_all.at(m_visible.at(index.row()));
    switch (role) {
    case TextRole:
        return shown(emoji);
    case NameRole:
        return emoji.name;
    }
    return {};
}

QHash<int, QByteArray> EmojiModel::roleNames() const
{
    return {{TextRole, "emoji"}, {NameRole, "name"}};
}

void EmojiModel::setQuery(const QString &query)
{
    if (query == m_query) {
        return;
    }
    m_query = query;
    refilter();
    Q_EMIT filterChanged();
}

void EmojiModel::setCategory(int category)
{
    if (category == m_category) {
        return;
    }
    m_category = category;
    refilter();
    Q_EMIT filterChanged();
}

void EmojiModel::setTone(int tone)
{
    tone = std::clamp(tone, 0, 5);
    if (tone == m_tone) {
        return;
    }
    m_tone = tone;
    KConfigGroup group = settings();
    group.writeEntry("Tone", tone);
    group.sync();
    if (!m_visible.isEmpty()) {
        Q_EMIT dataChanged(index(0), index(int(m_visible.size()) - 1), {TextRole});
    }
    Q_EMIT toneChanged();
}

void EmojiModel::copy(int row)
{
    if (row < 0 || row >= m_visible.size()) {
        return;
    }
    const Emoji emoji = m_all.at(m_visible.at(row));
    const QByteArray bytes = shown(emoji).toUtf8();
    // Offered as our own, so it does not fill the clipboard history.
    QList<ClipboardOwner::Format> formats{{u"application/x-@DISTRO_ID@-clipboard-owner"_s, "1"}};
    for (const QString &mime : {u"text/plain;charset=utf-8"_s, u"text/plain"_s, u"UTF8_STRING"_s, u"TEXT"_s, u"STRING"_s}) {
        formats.append({mime, bytes});
    }
    ClipboardOwner::offer(formats);

    int tone = 0;
    const QString key = plain(emoji.text, &tone);
    const bool first = m_recent.isEmpty();
    m_recent.removeAll(key);
    m_recent.prepend(key);
    m_recent = m_recent.mid(0, recentCount);
    KConfigGroup group = settings();
    group.writeEntry("Recent", m_recent);
    group.sync();
    if (first) {
        Q_EMIT recentChanged();
    }
}
