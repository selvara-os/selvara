/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "spotlightmath.h"

#include <QList>
#include <QRegularExpression>

#include <cmath>
#include <numbers>

using namespace Qt::StringLiterals;

namespace
{
constexpr int maximumLength = 200;
constexpr int maximumDepth = 40;

struct Token {
    enum Type { Number, Word, Symbol, End };
    Type type = End;
    double number = 0;
    QString text;
};

bool isDigit(QChar c)
{
    return c >= u'0' && c <= u'9';
}

// Phrases of English and Italian, as the signs they stand for.
QString signsFor(QString text)
{
    static const QList<std::pair<QRegularExpression, QString>> phrases = [] {
        const std::pair<const char *, const char *> list[] = {
            {"square root of|radice quadrata di|radice di", " sqrt "},
            {"cube root of|radice cubica di", " cbrt "},
            {"divided by|diviso per|diviso", " / "},
            {"multiplied by|moltiplicato per|times|per", " * "},
            {"plus|più|piu", " + "},
            {"minus|meno", " - "},
            {"squared|al quadrato", "²"},
            {"cubed|al cubo", "³"},
            {"modulo", " mod "},
        };
        QList<std::pair<QRegularExpression, QString>> result;
        for (const auto &[words, sign] : list) {
            result.append({QRegularExpression(u"(?<![\\p{L}])(?:%1)(?![\\p{L}])"_s.arg(QString::fromUtf8(words)),
                                              QRegularExpression::UseUnicodePropertiesOption),
                           QString::fromUtf8(sign)});
        }
        return result;
    }();
    for (const auto &[expression, sign] : phrases) {
        text.replace(expression, sign);
    }
    return text;
}

std::optional<QList<Token>> tokenize(const QString &text, const QLocale &locale)
{
    QList<Token> tokens;
    const int size = text.size();
    int i = 0;
    while (i < size) {
        const QChar c = text.at(i);
        if (c.isSpace()) {
            ++i;
            continue;
        }
        if (isDigit(c) || ((c == u'.' || c == u',') && i + 1 < size && isDigit(text.at(i + 1)))) {
            int end = i;
            if (c == u'0' && i + 2 < size && u"xbo"_s.contains(text.at(i + 1)) && text.at(i + 2).isLetterOrNumber()) {
                end = i + 2;
                while (end < size && text.at(end).isLetterOrNumber()) {
                    ++end;
                }
            } else {
                while (end < size && (isDigit(text.at(end)) || ((text.at(end) == u'.' || text.at(end) == u',') && end + 1 < size && isDigit(text.at(end + 1))))) {
                    ++end;
                }
                // An exponent: 1e5, 2.5e-3.
                if (end + 1 < size && text.at(end) == u'e') {
                    int digits = end + 1;
                    if (digits + 1 < size && (text.at(digits) == u'+' || text.at(digits) == u'-')) {
                        ++digits;
                    }
                    if (isDigit(text.at(digits))) {
                        end = digits;
                        while (end < size && isDigit(text.at(end))) {
                            ++end;
                        }
                    }
                }
            }
            const auto number = SpotlightMath::parseNumber(text.mid(i, end - i), locale);
            if (!number) {
                return std::nullopt;
            }
            tokens.append({Token::Number, *number, {}});
            i = end;
            continue;
        }
        if (c.isLetter() && c != u'π' && c != u'φ') {
            int end = i;
            while (end < size && text.at(end).isLetter() && text.at(end) != u'π') {
                ++end;
            }
            // log2 and log10 are names.
            if (text.mid(i, end - i) == u"log"_s) {
                if (text.mid(end, 2) == u"10"_s) {
                    end += 2;
                } else if (text.mid(end, 1) == u"2"_s) {
                    ++end;
                }
            }
            const QString word = text.mid(i, end - i);
            if (word == u"x"_s) {
                tokens.append({Token::Symbol, 0, u"*"_s});
            } else {
                tokens.append({Token::Word, 0, word});
            }
            i = end;
            continue;
        }
        if (text.mid(i, 2) == u"**"_s) {
            tokens.append({Token::Symbol, 0, u"^"_s});
            i += 2;
            continue;
        }
        QString symbol(c);
        if (c == u'×' || c == u'·') {
            symbol = u"*"_s;
        } else if (c == u'÷' || c == u':') {
            symbol = u"/"_s;
        } else if (c == u'−' || c == u'–') {
            symbol = u"-"_s;
        } else if (c == u',') {
            symbol = u";"_s;
        }
        if (!u"+-*/^()!%;²³°√πφ"_s.contains(symbol)) {
            return std::nullopt;
        }
        tokens.append({Token::Symbol, 0, symbol});
        ++i;
    }
    return tokens;
}

class Parser
{
public:
    explicit Parser(const QList<Token> &tokens)
        : m_tokens(tokens)
    {
    }

    std::optional<SpotlightMath::Value> run()
    {
        const double number = expression().value;
        if (m_failed || m_position != m_tokens.size() || !std::isfinite(number)) {
            return std::nullopt;
        }
        return SpotlightMath::Value{number, m_computed, m_partial};
    }

private:
    struct Term {
        double value = 0;
        // A bare percentage, which "+" and "-" apply to what is before it.
        bool percent = false;
    };

    const Token &peek(int ahead = 0) const
    {
        static const Token end;
        return m_position + ahead < m_tokens.size() ? m_tokens.at(m_position + ahead) : end;
    }
    bool symbol(QStringView text)
    {
        if (peek().type == Token::Symbol && peek().text == text) {
            ++m_position;
            return true;
        }
        return false;
    }
    bool word(QLatin1StringView text)
    {
        if (peek().type == Token::Word && peek().text == text) {
            ++m_position;
            return true;
        }
        return false;
    }
    Term fail()
    {
        m_failed = true;
        m_position = m_tokens.size();
        return {};
    }

    Term expression()
    {
        if (++m_depth > maximumDepth) {
            return fail();
        }
        Term left = product();
        while (!m_failed) {
            const bool add = symbol(u"+");
            if (!add && !symbol(u"-")) {
                break;
            }
            if (peek().type == Token::End) {
                m_partial = true;
                break;
            }
            const Term right = product();
            if (right.percent) {
                left.value *= 1 + (add ? right.value : -right.value);
            } else {
                left.value += add ? right.value : -right.value;
            }
            left.percent = false;
            m_computed = true;
        }
        --m_depth;
        return left;
    }

    bool startsImplicitFactor() const
    {
        const Token &next = peek();
        if (next.type == Token::Symbol) {
            return next.text == u"("_s || next.text == u"π"_s || next.text == u"√"_s || next.text == u"φ"_s;
        }
        return next.type == Token::Word && (isFunction(next.text) || next.text == u"pi"_s || next.text == u"tau"_s || next.text == u"e"_s);
    }

    Term product()
    {
        Term left = unary();
        while (!m_failed) {
            QChar operation;
            if (symbol(u"*")) {
                operation = u'*';
            } else if (symbol(u"/")) {
                operation = u'/';
            } else if (word("mod"_L1)) {
                operation = u'm';
            } else if (left.percent && (word("of"_L1) || word("di"_L1) || word("del"_L1))) {
                operation = u'*';
            } else if (left.percent && (word("off"_L1))) {
                const Term base = unary();
                left = {base.value * (1 - left.value), false};
                m_computed = true;
                continue;
            } else if (startsImplicitFactor()) {
                operation = u'*';
            } else {
                break;
            }
            if (peek().type == Token::End) {
                m_partial = true;
                break;
            }
            const Term right = unary();
            if (operation == u'*') {
                left.value *= right.value;
            } else if (operation == u'/') {
                left.value /= right.value;
            } else {
                left.value = std::fmod(left.value, right.value);
            }
            left.percent = false;
            m_computed = true;
        }
        return left;
    }

    Term unary()
    {
        if (++m_depth > maximumDepth) {
            return fail();
        }
        Term result;
        if (symbol(u"-")) {
            result = unary();
            result.value = -result.value;
        } else if (symbol(u"+")) {
            result = unary();
        } else {
            result = power();
        }
        --m_depth;
        return result;
    }

    Term power()
    {
        Term base = postfix();
        if (symbol(u"^")) {
            if (peek().type == Token::End) {
                m_partial = true;
                return base;
            }
            base = {std::pow(base.value, unary().value), false};
            m_computed = true;
        }
        return base;
    }

    Term postfix()
    {
        Term result = primary();
        while (!m_failed) {
            if (symbol(u"!")) {
                const double n = result.value;
                if (n < 0 || n > 170 || std::floor(n) != n) {
                    return fail();
                }
                result = {std::round(std::tgamma(n + 1)), false};
            } else if (symbol(u"%")) {
                result = {result.value / 100, true};
                // A percentage alone is a number; what uses it computes.
                continue;
            } else if (symbol(u"²")) {
                result = {result.value * result.value, false};
            } else if (symbol(u"³")) {
                result = {result.value * result.value * result.value, false};
            } else if (symbol(u"°") || word("deg"_L1) || word("gradi"_L1)) {
                result = {result.value * std::numbers::pi / 180, false};
                continue;
            } else {
                break;
            }
            m_computed = true;
        }
        return result;
    }

    static bool isFunction(const QString &name)
    {
        static const QStringList names = u"sqrt sqr cbrt root radq sin cos tan sen tg asin acos atan sinh cosh tanh ln log log2 log10 exp abs round floor ceil min max pow fact"_s.split(u' ');
        return names.contains(name);
    }

    // Closes a group; at the end of the text the closing sign may be missing.
    void close()
    {
        if (!symbol(u")")) {
            if (peek().type == Token::End) {
                m_partial = true;
            } else {
                fail();
            }
        }
    }

    Term primary()
    {
        const Token token = peek();
        if (token.type == Token::Number) {
            ++m_position;
            return {token.number, false};
        }
        if (symbol(u"(")) {
            const Term inner = expression();
            close();
            return {inner.value, false};
        }
        if (symbol(u"√")) {
            m_computed = true;
            return {std::sqrt(unary().value), false};
        }
        if (symbol(u"π") || word("pi"_L1)) {
            return {std::numbers::pi, false};
        }
        if (word("tau"_L1)) {
            return {2 * std::numbers::pi, false};
        }
        if (word("e"_L1)) {
            return {std::numbers::e, false};
        }
        if (symbol(u"φ") || word("phi"_L1)) {
            return {std::numbers::phi, false};
        }
        if (token.type == Token::Word && isFunction(token.text)) {
            ++m_position;
            QList<double> arguments;
            if (symbol(u"(")) {
                arguments.append(expression().value);
                while (symbol(u";")) {
                    arguments.append(expression().value);
                }
                close();
            } else if (peek().type == Token::End) {
                return fail();
            } else {
                arguments.append(unary().value);
            }
            m_computed = true;
            return {apply(token.text, arguments), false};
        }
        return fail();
    }

    double apply(const QString &name, const QList<double> &arguments)
    {
        const double x = arguments.value(0);
        // Rounding noise of the trigonometry: sin(π) is 0.
        const auto clean = [](double value) {
            return std::abs(value) < 1e-12 ? 0.0 : value;
        };
        if (arguments.size() > 1) {
            const double y = arguments.at(1);
            if (name == u"min"_s || name == u"max"_s) {
                double result = x;
                for (double value : arguments) {
                    result = name == u"min"_s ? std::min(result, value) : std::max(result, value);
                }
                return result;
            }
            if (arguments.size() == 2 && name == u"pow"_s) {
                return std::pow(x, y);
            }
            if (arguments.size() == 2 && name == u"root"_s) {
                return std::pow(y, 1 / x);
            }
            if (arguments.size() == 2 && name == u"log"_s) {
                return std::log(x) / std::log(y);
            }
            if (arguments.size() == 2 && name == u"round"_s) {
                const double scale = std::pow(10, std::floor(y));
                return std::round(x * scale) / scale;
            }
            fail();
            return 0;
        }
        if (name == u"sqrt"_s || name == u"sqr"_s || name == u"radq"_s || name == u"root"_s) return std::sqrt(x);
        if (name == u"cbrt"_s) return std::cbrt(x);
        if (name == u"sin"_s || name == u"sen"_s) return clean(std::sin(x));
        if (name == u"cos"_s) return clean(std::cos(x));
        if (name == u"tan"_s || name == u"tg"_s) return std::abs(std::cos(x)) < 1e-12 ? NAN : clean(std::tan(x));
        if (name == u"asin"_s) return std::asin(x);
        if (name == u"acos"_s) return std::acos(x);
        if (name == u"atan"_s) return std::atan(x);
        if (name == u"sinh"_s) return std::sinh(x);
        if (name == u"cosh"_s) return std::cosh(x);
        if (name == u"tanh"_s) return std::tanh(x);
        if (name == u"ln"_s) return std::log(x);
        if (name == u"log"_s || name == u"log10"_s) return std::log10(x);
        if (name == u"log2"_s) return std::log2(x);
        if (name == u"exp"_s) return std::exp(x);
        if (name == u"abs"_s) return std::abs(x);
        if (name == u"round"_s) return std::round(x);
        if (name == u"floor"_s) return std::floor(x);
        if (name == u"ceil"_s) return std::ceil(x);
        if (name == u"fact"_s && x >= 0 && x <= 170 && std::floor(x) == x) return std::round(std::tgamma(x + 1));
        if (name == u"min"_s || name == u"max"_s) return x;
        fail();
        return 0;
    }

    const QList<Token> &m_tokens;
    int m_position = 0;
    int m_depth = 0;
    bool m_failed = false;
    bool m_computed = false;
    bool m_partial = false;
};
}

namespace SpotlightMath
{
std::optional<double> parseNumber(const QString &text, const QLocale &locale)
{
    if (text.size() > 2 && text.at(0) == u'0') {
        const QChar kind = text.at(1).toLower();
        const int base = kind == u'x' ? 16 : kind == u'b' ? 2 : kind == u'o' ? 8 : 0;
        if (base) {
            bool ok = false;
            const qulonglong value = text.mid(2).toULongLong(&ok, base);
            return ok && value <= (1ULL << 53) ? std::optional<double>(double(value)) : std::nullopt;
        }
    }
    QString mantissa = text;
    QString exponent;
    if (const int at = text.indexOf(u'e', 0, Qt::CaseInsensitive); at >= 0) {
        mantissa = text.left(at);
        exponent = text.mid(at);
    }
    const int dots = mantissa.count(u'.');
    const int commas = mantissa.count(u',');
    QChar decimal;
    QChar group;
    if (dots && commas) {
        decimal = mantissa.lastIndexOf(u'.') > mantissa.lastIndexOf(u',') ? u'.' : u',';
        group = decimal == u'.' ? u',' : u'.';
        if (mantissa.count(decimal) != 1) {
            return std::nullopt;
        }
    } else if (dots + commas > 1) {
        group = dots ? u'.' : u',';
    } else if (dots + commas == 1) {
        const QChar separator = dots ? u'.' : u',';
        const int at = mantissa.indexOf(separator);
        const bool threeAfter = mantissa.size() - at - 1 == 3;
        const bool leading = at > 0 && at <= 3 && mantissa.left(at) != u"0"_s;
        if (threeAfter && leading && locale.groupSeparator() == QString(separator)) {
            group = separator;
        } else {
            decimal = separator;
        }
    }
    if (!group.isNull()) {
        static const QRegularExpression grouped(u"^\\d{1,3}(?:[.,]\\d{3})+(?:[.,]\\d*)?$"_s);
        if (!grouped.match(mantissa).hasMatch()) {
            return std::nullopt;
        }
        mantissa.remove(group);
    }
    if (!decimal.isNull()) {
        mantissa.replace(decimal, u'.');
    }
    bool ok = false;
    const double value = QString(mantissa + exponent).toDouble(&ok);
    return ok && std::isfinite(value) ? std::optional<double>(value) : std::nullopt;
}

std::optional<Value> evaluate(const QString &text, const QLocale &locale)
{
    if (text.size() > maximumLength) {
        return std::nullopt;
    }
    QString input = text.trimmed().toLower();
    static const QRegularExpression lead(u"^(?:=|what is |what's |calculate |calc |quanto fa |quanto è |calcola |il (?=\\d))\\s*"_s);
    static const QRegularExpression tail(u"\\s*[=?]+$"_s);
    input.remove(lead);
    input.remove(tail);
    // Dates written with figures are not divisions or subtractions.
    static const QRegularExpression date(u"^\\d{1,4}([/-])\\d{1,2}\\1\\d{1,4}$"_s);
    if (input.isEmpty() || date.match(input).hasMatch()) {
        return std::nullopt;
    }
    const auto tokens = tokenize(signsFor(input), locale);
    if (!tokens || tokens->isEmpty()) {
        return std::nullopt;
    }
    return Parser(*tokens).run();
}

QString plain(double number, const QLocale &locale, int significant)
{
    QLocale ungrouped = locale;
    ungrouped.setNumberOptions(QLocale::OmitGroupSeparator);
    if (number == 0) {
        return u"0"_s;
    }
    const double size = std::abs(number);
    const bool integer = std::floor(number) == number && size < 1e15;
    QString text;
    if (integer) {
        text = ungrouped.toString(number, 'f', 0);
    } else if (size >= 1e15 || size < 1e-9) {
        text = ungrouped.toString(number, 'e', significant - 1);
        static const QRegularExpression zeros(u"([.,]\\d*?)0+(?=e)|[.,](?=e)"_s, QRegularExpression::CaseInsensitiveOption);
        text.replace(zeros, u"\\1"_s);
        text.remove(QRegularExpression(u"[.,](?=[eE])"_s));
    } else {
        const int magnitude = int(std::floor(std::log10(size))) + 1;
        const int decimals = std::clamp(significant - magnitude, 0, 17);
        text = ungrouped.toString(number, 'f', decimals);
        const QString point = ungrouped.decimalPoint();
        if (text.contains(point)) {
            while (text.endsWith(ungrouped.zeroDigit())) {
                text.chop(1);
            }
            if (text.endsWith(point)) {
                text.chop(point.size());
            }
        }
    }
    return text;
}

QString format(double number, const QLocale &locale, int significant)
{
    QString text = plain(number, locale, significant);
    if (text.contains(u'e', Qt::CaseInsensitive)) {
        return text;
    }
    const QString point = locale.decimalPoint();
    const int start = text.startsWith(locale.negativeSign()) ? locale.negativeSign().size() : 0;
    int end = text.indexOf(point);
    if (end < 0) {
        end = text.size();
    }
    // Four digits stay together: years and small counts read better.
    if (end - start > 4) {
        for (int at = end - 3; at > start; at -= 3) {
            text.insert(at, locale.groupSeparator());
        }
    }
    return text;
}
}
