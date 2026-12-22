/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "spotlightanswers.h"

#include "spotlightdates.h"
#include "spotlightmath.h"
#include "spotlightunits.h"

#include <KLocalizedString>

#include <QClipboard>
#include <QGuiApplication>
#include <QRegularExpression>

#include <cmath>

using namespace Qt::StringLiterals;

namespace
{
int baseOf(const QString &word)
{
    if (word == u"hex"_s || word == u"hexadecimal"_s || word == u"esadecimale"_s || word == u"esa"_s) return 16;
    if (word == u"bin"_s || word == u"binary"_s || word == u"binario"_s) return 2;
    if (word == u"oct"_s || word == u"octal"_s || word == u"ottale"_s) return 8;
    if (word == u"dec"_s || word == u"decimal"_s || word == u"decimale"_s) return 10;
    return 0;
}

QString inBase(qlonglong value, int base)
{
    const QString prefix = base == 16 ? u"0x"_s : base == 2 ? u"0b"_s : base == 8 ? u"0o"_s : QString();
    QString digits = QString::number(std::abs(value), base);
    if (base == 16) {
        digits = digits.toUpper();
    }
    return (value < 0 ? u"-"_s : QString()) + prefix + digits;
}

SpotlightAnswer baseAnswer(qlonglong value, int base, const QString &read)
{
    SpotlightAnswer answer;
    answer.title = i18nc("@title kind of answer", "Number Base");
    answer.result = inBase(value, base);
    answer.copy = answer.result;
    answer.detail = read;
    for (int other : {10, 16, 2, 8}) {
        if (other != base) {
            const QString text = inBase(value, other);
            answer.alternatives.append({text, text});
        }
    }
    return answer;
}

SpotlightAnswer bases(const QString &query, const QLocale &locale)
{
    const QString text = query.simplified().toLower();
    static const QRegularExpression asked(u"^(.+?)(?: (hex|hexadecimal|esadecimale|bin|binary|binario|oct|octal|ottale))? (?:in|to|a|as) (\\p{L}+)$"_s,
                                          QRegularExpression::UseUnicodePropertiesOption);
    if (const auto m = asked.match(text); m.hasMatch() && baseOf(m.captured(3))) {
        std::optional<double> value;
        if (const int from = baseOf(m.captured(2))) {
            bool ok = false;
            const qlonglong number = m.captured(1).toLongLong(&ok, from);
            if (ok) {
                value = double(number);
            }
        } else if (const auto sum = SpotlightMath::evaluate(m.captured(1), locale); sum && !sum->partial) {
            value = sum->number;
        }
        if (!value || std::floor(*value) != *value || std::abs(*value) > 9007199254740992.0) {
            return {};
        }
        return baseAnswer(qlonglong(*value), baseOf(m.captured(3)), u"%1 → %2"_s.arg(m.captured(1), m.captured(3)));
    }
    static const QRegularExpression literal(u"^0(?:x[0-9a-f]+|b[01]+|o[0-7]+)$"_s);
    if (literal.match(text).hasMatch()) {
        if (const auto value = SpotlightMath::parseNumber(text, locale)) {
            return baseAnswer(qlonglong(*value), 10, text);
        }
    }
    return {};
}

SpotlightAnswer calculation(const QString &query, const QLocale &locale)
{
    const auto value = SpotlightMath::evaluate(query, locale);
    // "=" asks for a result even of a single constant.
    if (!value || (!value->computed && !query.trimmed().startsWith(u'=') && query.trimmed() != u"π"_s)) {
        return {};
    }
    SpotlightAnswer answer;
    answer.title = i18nc("@title kind of answer", "Calculator");
    answer.result = SpotlightMath::format(value->number, locale);
    answer.copy = SpotlightMath::plain(value->number, locale);
    QString read = query.simplified();
    while (read.startsWith(u'=')) {
        read = read.mid(1).trimmed();
    }
    while (read.endsWith(u'=') || read.endsWith(u'?')) {
        read.chop(1);
    }
    answer.detail = read.trimmed() + u" ="_s;
    const double number = value->number;
    if (std::floor(number) == number && std::abs(number) >= 10 && std::abs(number) < 1e12) {
        for (int base : {16, 2}) {
            const QString text = inBase(qlonglong(number), base);
            answer.alternatives.append({text, text});
        }
    } else if (std::floor(number) != number && std::abs(number) < 1e12) {
        const QString two = SpotlightMath::plain(std::round(number * 100) / 100, locale);
        if (two != answer.copy) {
            answer.alternatives.append({u"≈ "_s + two, two});
        }
    }
    return answer;
}
}

SpotlightAnswers::SpotlightAnswers(QObject *parent)
    : QObject(parent)
{
}

SpotlightAnswer SpotlightAnswers::evaluate(const QString &query, const QLocale &locale, const QDateTime &now)
{
    if (query.trimmed().size() < 2 || query.size() > 200) {
        return {};
    }
    SpotlightAnswer answer = SpotlightDates::answer(query, locale, now);
    if (!answer.isValid()) {
        answer = bases(query, locale);
    }
    if (!answer.isValid()) {
        answer = SpotlightUnits::answer(query, locale);
    }
    if (!answer.isValid()) {
        answer = calculation(query, locale);
    }
    return answer;
}

QString SpotlightAnswers::query() const
{
    return m_query;
}

void SpotlightAnswers::setQuery(const QString &query)
{
    if (query == m_query) {
        return;
    }
    m_query = query;
    // The formats of the session: its decimal separator and its dates.
    const SpotlightAnswer answer = evaluate(query, QLocale(), QDateTime::currentDateTime());
    const bool valid = answer.isValid();
    const bool changed = valid != m_valid
        || (valid && (answer.result != m_answer.result || answer.title != m_answer.title || answer.detail != m_answer.detail
                      || answer.alternatives != m_answer.alternatives));
    m_valid = valid;
    if (valid) {
        m_answer = answer;
    }
    if (changed) {
        Q_EMIT answerChanged();
    }
    Q_EMIT queryChanged();
}

bool SpotlightAnswers::valid() const
{
    return m_valid;
}

QString SpotlightAnswers::result() const
{
    return m_answer.result;
}

QString SpotlightAnswers::title() const
{
    return m_answer.title;
}

QString SpotlightAnswers::detail() const
{
    return m_answer.detail;
}

QStringList SpotlightAnswers::alternatives() const
{
    QStringList result;
    for (const auto &alternative : m_answer.alternatives) {
        result.append(alternative.text);
    }
    return result;
}

bool SpotlightAnswers::copy(int alternative)
{
    if (!m_valid || alternative < -1 || alternative >= m_answer.alternatives.size()) {
        return false;
    }
    QGuiApplication::clipboard()->setText(alternative < 0 ? m_answer.copy : m_answer.alternatives.at(alternative).copy);
    return true;
}
