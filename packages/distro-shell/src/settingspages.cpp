/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "settingspages.h"

#include <QRegularExpression>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace SettingsPages
{
QList<SettingsPage> parse(const QByteArray &table)
{
    QList<SettingsPage> pages;
    for (const QByteArray &line : table.split('\n')) {
        const QStringList fields = QString::fromUtf8(line).trimmed().split(u'\t');
        if (fields.size() < 2 || fields.at(0).isEmpty()) {
            continue;
        }
        SettingsPage page;
        page.id = fields.at(0);
        page.name = page.englishName = fields.at(1);
        page.symbol = fields.value(2);
        page.hidden = fields.value(3) == u"1"_s;
        pages.append(page);
    }
    return pages;
}

namespace
{
// Words, letters and digits only: "Wi-Fi & Internet" is wi, fi, internet.
QStringList words(const QString &text)
{
    static const QRegularExpression separators(u"[^\\p{L}\\p{N}]+"_s);
    return text.toCaseFolded().split(separators, Qt::SkipEmptyParts);
}

// Letters and digits of a text, joined: "Wi-Fi & Internet" is
// "wifiinternet", so "wifi" finds it.
QString compact(const QString &text)
{
    QString out;
    for (const QChar c : text.toCaseFolded()) {
        if (c.isLetterOrNumber()) {
            out += c;
        }
    }
    return out;
}

// A name against what was typed: 1 for all of it, 0.9 it starts with the
// typed text, 0.8 a word does, 0.7 it holds it.
qreal nameScore(const QString &name, const QString &typed)
{
    const QString folded = name.toCaseFolded();
    if (folded == typed) {
        return 1.0;
    }
    const QString typedCompact = compact(typed);
    const QString nameCompact = compact(name);
    if (folded.startsWith(typed) || (!typedCompact.isEmpty() && nameCompact.startsWith(typedCompact))) {
        return 0.9;
    }
    const QStringList nameWords = words(name);
    if (std::any_of(nameWords.cbegin(), nameWords.cend(), [&typed](const QString &word) {
            return word.startsWith(typed);
        })) {
        return 0.8;
    }
    return folded.contains(typed) || (!typedCompact.isEmpty() && nameCompact.contains(typedCompact)) ? 0.7 : 0;
}
}

qreal score(const SettingsPage &page, const QString &typed)
{
    const QString query = typed.trimmed().toCaseFolded();
    // One letter finds nearly everything.
    if (query.size() < 2) {
        return 0;
    }
    qreal best = std::max(nameScore(page.name, query), nameScore(page.englishName, query));
    for (const QString &keyword : page.keywords) {
        const QString folded = keyword.toCaseFolded().trimmed();
        if (folded.isEmpty()) {
            continue;
        }
        const QStringList keywordWords = words(folded);
        if (folded.startsWith(query) || std::any_of(keywordWords.cbegin(), keywordWords.cend(), [&query](const QString &word) {
                return word.startsWith(query);
            })) {
            best = std::max(best, 0.6);
        } else if (folded.contains(query)) {
            best = std::max(best, 0.5);
        }
    }
    return best;
}
}
