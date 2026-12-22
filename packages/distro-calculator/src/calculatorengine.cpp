/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "calculatorengine.h"

#include <mpfr.h>
#include <gmp.h>

#include <algorithm>
#include <cctype>
#include <cstring>
#include <memory>
#include <stdexcept>

namespace Selvara::Calculator {
namespace {

constexpr mpfr_prec_t Precision = 256;
constexpr qsizetype MaximumExpressionLength = 4096;
constexpr size_t MaximumIntegerBits = 4096;
constexpr unsigned long MaximumFactorial = 10000;

class ParseFailure final : public std::runtime_error
{
public:
    explicit ParseFailure(const char *message)
        : std::runtime_error(message)
    {
    }
};

class Number
{
public:
    Number() { mpfr_init2(value, Precision); }
    explicit Number(const mpfr_t source)
    {
        mpfr_init2(value, Precision);
        mpfr_set(value, source, MPFR_RNDN);
    }
    Number(const Number &other)
    {
        mpfr_init2(value, Precision);
        mpfr_set(value, other.value, MPFR_RNDN);
    }
    Number(Number &&other) noexcept
    {
        mpfr_init2(value, Precision);
        mpfr_swap(value, other.value);
    }
    Number &operator=(const Number &other)
    {
        if (this != &other) {
            mpfr_set(value, other.value, MPFR_RNDN);
        }
        return *this;
    }
    Number &operator=(Number &&other) noexcept
    {
        if (this != &other) {
            mpfr_swap(value, other.value);
        }
        return *this;
    }
    ~Number() { mpfr_clear(value); }

    mpfr_t value;
};

QString displayNumber(const Number &number)
{
    char buffer[256]{};
    if (mpfr_snprintf(buffer, sizeof(buffer), "%.24Rg", number.value) < 0) {
        throw ParseFailure("The result is too large.");
    }
    return QString::fromLatin1(buffer);
}

class ScientificParser
{
public:
    ScientificParser(const QString &text, bool degrees)
        : m_text(text)
        , m_degrees(degrees)
    {
    }

    Number parse()
    {
        skipSpace();
        if (m_text.isEmpty() || m_text.size() > MaximumExpressionLength) {
            throw ParseFailure("Check the expression.");
        }
        Number result = parseAdditive();
        skipSpace();
        if (m_position != m_text.size()) {
            throw ParseFailure("Check the expression.");
        }
        ensureFinite(result);
        return result;
    }

private:
    void skipSpace()
    {
        while (m_position < m_text.size() && m_text.at(m_position).isSpace()) {
            ++m_position;
        }
    }

    bool take(QChar character)
    {
        skipSpace();
        if (m_position < m_text.size() && m_text.at(m_position) == character) {
            ++m_position;
            return true;
        }
        return false;
    }

    Number parseAdditive()
    {
        Number left = parseMultiplicative();
        for (;;) {
            if (take(u'+')) {
                Number right = parseMultiplicative();
                mpfr_add(left.value, left.value, right.value, MPFR_RNDN);
            } else if (take(u'-')) {
                Number right = parseMultiplicative();
                mpfr_sub(left.value, left.value, right.value, MPFR_RNDN);
            } else {
                return left;
            }
            ensureFinite(left);
        }
    }

    Number parseMultiplicative()
    {
        Number left = parseUnary();
        for (;;) {
            if (take(u'*')) {
                Number right = parseUnary();
                mpfr_mul(left.value, left.value, right.value, MPFR_RNDN);
            } else if (take(u'/')) {
                Number right = parseUnary();
                if (mpfr_zero_p(right.value)) {
                    throw ParseFailure("Can't divide by zero.");
                }
                mpfr_div(left.value, left.value, right.value, MPFR_RNDN);
            } else if (take(u'%')) {
                Number right = parseUnary();
                if (mpfr_zero_p(right.value)) {
                    throw ParseFailure("Can't divide by zero.");
                }
                mpfr_fmod(left.value, left.value, right.value, MPFR_RNDN);
            } else {
                return left;
            }
            ensureFinite(left);
        }
    }

    Number parseUnary()
    {
        if (take(u'+')) {
            return parseUnary();
        }
        if (take(u'-')) {
            Number result = parseUnary();
            mpfr_neg(result.value, result.value, MPFR_RNDN);
            return result;
        }
        return parsePower();
    }

    Number parsePower()
    {
        Number base = parsePostfix();
        if (take(u'^')) {
            Number exponent = parseUnary();
            mpfr_pow(base.value, base.value, exponent.value, MPFR_RNDN);
            ensureFinite(base);
        }
        return base;
    }

    Number parsePostfix()
    {
        Number result = parsePrimary();
        while (take(u'!')) {
            if (!mpfr_integer_p(result.value) || mpfr_sgn(result.value) < 0
                || !mpfr_fits_ulong_p(result.value, MPFR_RNDZ)) {
                throw ParseFailure("Factorial needs a whole number from 0 to 10,000.");
            }
            const unsigned long integer = mpfr_get_ui(result.value, MPFR_RNDZ);
            if (integer > MaximumFactorial) {
                throw ParseFailure("Factorial needs a whole number from 0 to 10,000.");
            }
            mpz_t factorial;
            mpz_init(factorial);
            mpz_fac_ui(factorial, integer);
            mpfr_set_z(result.value, factorial, MPFR_RNDN);
            mpz_clear(factorial);
            ensureFinite(result);
        }
        return result;
    }

    QString parseIdentifier()
    {
        skipSpace();
        const qsizetype start = m_position;
        while (m_position < m_text.size() && m_text.at(m_position).isLetter()) {
            ++m_position;
        }
        return m_text.mid(start, m_position - start).toLower();
    }

    Number parsePrimary()
    {
        skipSpace();
        if (take(u'(')) {
            Number result = parseAdditive();
            if (!take(u')')) {
                throw ParseFailure("Check the expression.");
            }
            return result;
        }
        if (m_position < m_text.size() && (m_text.at(m_position).isDigit() || m_text.at(m_position) == u'.')) {
            return parseNumber();
        }

        const QString name = parseIdentifier();
        if (name.isEmpty()) {
            throw ParseFailure("Check the expression.");
        }
        if (name == u"pi") {
            Number result;
            mpfr_const_pi(result.value, MPFR_RNDN);
            return result;
        }
        if (name == u"e") {
            Number result;
            mpfr_set_ui(result.value, 1, MPFR_RNDN);
            mpfr_exp(result.value, result.value, MPFR_RNDN);
            return result;
        }
        if (!take(u'(')) {
            throw ParseFailure("Check the expression.");
        }
        Number argument = parseAdditive();
        if (!take(u')')) {
            throw ParseFailure("Check the expression.");
        }
        applyFunction(name, argument);
        ensureFinite(argument);
        return argument;
    }

    Number parseNumber()
    {
        skipSpace();
        const qsizetype start = m_position;
        bool hasDigit = false;
        while (m_position < m_text.size() && m_text.at(m_position).isDigit()) {
            hasDigit = true;
            ++m_position;
        }
        if (m_position < m_text.size() && m_text.at(m_position) == u'.') {
            ++m_position;
            while (m_position < m_text.size() && m_text.at(m_position).isDigit()) {
                hasDigit = true;
                ++m_position;
            }
        }
        if (!hasDigit) {
            throw ParseFailure("Check the expression.");
        }
        if (m_position < m_text.size() && (m_text.at(m_position) == u'e' || m_text.at(m_position) == u'E')) {
            const qsizetype exponent = m_position++;
            if (m_position < m_text.size() && (m_text.at(m_position) == u'+' || m_text.at(m_position) == u'-')) {
                ++m_position;
            }
            const qsizetype digits = m_position;
            while (m_position < m_text.size() && m_text.at(m_position).isDigit()) {
                ++m_position;
            }
            if (digits == m_position) {
                m_position = exponent;
            }
        }
        const QByteArray text = m_text.mid(start, m_position - start).toLatin1();
        Number result;
        if (mpfr_set_str(result.value, text.constData(), 10, MPFR_RNDN) != 0) {
            throw ParseFailure("Check the expression.");
        }
        ensureFinite(result);
        return result;
    }

    void applyFunction(const QString &name, Number &value)
    {
        Number pi;
        mpfr_const_pi(pi.value, MPFR_RNDN);
        Number scale;
        mpfr_div_ui(scale.value, pi.value, 180, MPFR_RNDN);

        if (name == u"sin" || name == u"cos" || name == u"tan") {
            if (m_degrees) {
                mpfr_mul(value.value, value.value, scale.value, MPFR_RNDN);
            }
            if (name == u"sin") mpfr_sin(value.value, value.value, MPFR_RNDN);
            else if (name == u"cos") mpfr_cos(value.value, value.value, MPFR_RNDN);
            else mpfr_tan(value.value, value.value, MPFR_RNDN);
        } else if (name == u"asin" || name == u"acos" || name == u"atan") {
            if (name == u"asin") mpfr_asin(value.value, value.value, MPFR_RNDN);
            else if (name == u"acos") mpfr_acos(value.value, value.value, MPFR_RNDN);
            else mpfr_atan(value.value, value.value, MPFR_RNDN);
            if (m_degrees) {
                mpfr_div(value.value, value.value, scale.value, MPFR_RNDN);
            }
        } else if (name == u"sqrt") {
            mpfr_sqrt(value.value, value.value, MPFR_RNDN);
        } else if (name == u"ln") {
            mpfr_log(value.value, value.value, MPFR_RNDN);
        } else if (name == u"log") {
            mpfr_log10(value.value, value.value, MPFR_RNDN);
        } else if (name == u"exp") {
            mpfr_exp(value.value, value.value, MPFR_RNDN);
        } else if (name == u"abs") {
            mpfr_abs(value.value, value.value, MPFR_RNDN);
        } else if (name == u"floor") {
            mpfr_floor(value.value, value.value);
        } else if (name == u"ceil") {
            mpfr_ceil(value.value, value.value);
        } else {
            throw ParseFailure("That function isn't available.");
        }
    }

    static void ensureFinite(const Number &number)
    {
        if (!mpfr_number_p(number.value)) {
            throw ParseFailure("This result is too large or outside the valid range.");
        }
        if (!mpfr_zero_p(number.value)
            && (mpfr_get_exp(number.value) > 1000000 || mpfr_get_exp(number.value) < -1000000)) {
            throw ParseFailure("This result is too large or outside the valid range.");
        }
    }

    const QString &m_text;
    qsizetype m_position = 0;
    bool m_degrees = true;
};

class Integer
{
public:
    Integer() { mpz_init(value); }
    Integer(const Integer &other) { mpz_init_set(value, other.value); }
    Integer(Integer &&other) noexcept
    {
        mpz_init(value);
        mpz_swap(value, other.value);
    }
    Integer &operator=(const Integer &other)
    {
        if (this != &other) mpz_set(value, other.value);
        return *this;
    }
    Integer &operator=(Integer &&other) noexcept
    {
        if (this != &other) mpz_swap(value, other.value);
        return *this;
    }
    ~Integer() { mpz_clear(value); }
    mpz_t value;
};

bool validBase(int base)
{
    return base == 2 || base == 8 || base == 10 || base == 16;
}

QString integerText(const Integer &integer, int base)
{
    char *raw = mpz_get_str(nullptr, base, integer.value);
    if (!raw) throw ParseFailure("This number is too large.");
    const QString result = QString::fromLatin1(raw);
    void (*freeFunction)(void *, size_t) = nullptr;
    mp_get_memory_functions(nullptr, nullptr, &freeFunction);
    freeFunction(raw, std::strlen(raw) + 1);
    return result.toUpper();
}

class IntegerParser
{
public:
    IntegerParser(const QString &text, int base)
        : m_text(text)
        , m_base(base)
    {
    }

    Integer parse()
    {
        if (!validBase(m_base) || m_text.isEmpty() || m_text.size() > MaximumExpressionLength) {
            throw ParseFailure("Check the expression.");
        }
        Integer result = parseOr();
        skipSpace();
        if (m_position != m_text.size()) throw ParseFailure("Check the expression.");
        ensureSize(result);
        return result;
    }

private:
    void skipSpace()
    {
        while (m_position < m_text.size() && m_text.at(m_position).isSpace()) ++m_position;
    }

    bool take(const char *token)
    {
        skipSpace();
        const QString text = QString::fromLatin1(token);
        if (m_text.mid(m_position, text.size()) == text) {
            m_position += text.size();
            return true;
        }
        return false;
    }

    Integer parseOr()
    {
        Integer left = parseXor();
        while (take("|")) {
            Integer right = parseXor();
            mpz_ior(left.value, left.value, right.value);
            ensureSize(left);
        }
        return left;
    }

    Integer parseXor()
    {
        Integer left = parseAnd();
        while (take("^")) {
            Integer right = parseAnd();
            mpz_xor(left.value, left.value, right.value);
            ensureSize(left);
        }
        return left;
    }

    Integer parseAnd()
    {
        Integer left = parseShift();
        while (take("&")) {
            Integer right = parseShift();
            mpz_and(left.value, left.value, right.value);
            ensureSize(left);
        }
        return left;
    }

    Integer parseShift()
    {
        Integer left = parseAdditive();
        for (;;) {
            if (take("<<")) {
                Integer amount = parseAdditive();
                unsigned long bits = shiftAmount(amount);
                mpz_mul_2exp(left.value, left.value, bits);
            } else if (take(">>")) {
                Integer amount = parseAdditive();
                unsigned long bits = shiftAmount(amount);
                mpz_fdiv_q_2exp(left.value, left.value, bits);
            } else {
                return left;
            }
            ensureSize(left);
        }
    }

    Integer parseAdditive()
    {
        Integer left = parseMultiplicative();
        for (;;) {
            if (take("+")) {
                Integer right = parseMultiplicative();
                mpz_add(left.value, left.value, right.value);
            } else if (take("-")) {
                Integer right = parseMultiplicative();
                mpz_sub(left.value, left.value, right.value);
            } else return left;
            ensureSize(left);
        }
    }

    Integer parseMultiplicative()
    {
        Integer left = parseUnary();
        for (;;) {
            if (take("*")) {
                Integer right = parseUnary();
                mpz_mul(left.value, left.value, right.value);
            } else if (take("/")) {
                Integer right = parseUnary();
                if (mpz_sgn(right.value) == 0) throw ParseFailure("Can't divide by zero.");
                mpz_tdiv_q(left.value, left.value, right.value);
            } else if (take("%")) {
                Integer right = parseUnary();
                if (mpz_sgn(right.value) == 0) throw ParseFailure("Can't divide by zero.");
                mpz_tdiv_r(left.value, left.value, right.value);
            } else return left;
            ensureSize(left);
        }
    }

    Integer parseUnary()
    {
        if (take("+")) return parseUnary();
        if (take("-")) {
            Integer result = parseUnary();
            mpz_neg(result.value, result.value);
            return result;
        }
        if (take("~")) {
            Integer result = parseUnary();
            mpz_com(result.value, result.value);
            return result;
        }
        return parsePrimary();
    }

    Integer parsePrimary()
    {
        if (take("(")) {
            Integer result = parseOr();
            if (!take(")")) throw ParseFailure("Check the expression.");
            return result;
        }
        skipSpace();
        const qsizetype start = m_position;
        while (m_position < m_text.size() && m_text.at(m_position).isLetterOrNumber()) ++m_position;
        if (start == m_position) throw ParseFailure("Check the expression.");
        const QByteArray digits = m_text.mid(start, m_position - start).toLatin1();
        Integer result;
        if (mpz_set_str(result.value, digits.constData(), m_base) != 0) {
            throw ParseFailure("Check the expression.");
        }
        ensureSize(result);
        return result;
    }

    static unsigned long shiftAmount(const Integer &amount)
    {
        if (mpz_sgn(amount.value) < 0 || !mpz_fits_ulong_p(amount.value)) {
            throw ParseFailure("The shift amount must be from 0 to 4,096.");
        }
        const unsigned long bits = mpz_get_ui(amount.value);
        if (bits > MaximumIntegerBits) throw ParseFailure("The shift amount must be from 0 to 4,096.");
        return bits;
    }

    static void ensureSize(const Integer &integer)
    {
        if (mpz_sizeinbase(integer.value, 2) > MaximumIntegerBits) {
            throw ParseFailure("This number is too large.");
        }
    }

    const QString &m_text;
    int m_base;
    qsizetype m_position = 0;
};

QString translatedError(const ParseFailure &failure)
{
    return QString::fromUtf8(failure.what());
}

} // namespace

Evaluation Engine::evaluateScientific(const QString &expression, bool degrees)
{
    try {
        ScientificParser parser(expression, degrees);
        return {true, displayNumber(parser.parse()), {}};
    } catch (const ParseFailure &failure) {
        return {false, {}, translatedError(failure)};
    }
}

Evaluation Engine::evaluateProgrammer(const QString &expression, int base)
{
    try {
        IntegerParser parser(expression, base);
        const Integer result = parser.parse();
        return {true, integerText(result, base), {}};
    } catch (const ParseFailure &failure) {
        return {false, {}, translatedError(failure)};
    }
}

QString Engine::formatInteger(const QString &value, int inputBase, int outputBase, QString *error)
{
    try {
        if (!validBase(inputBase) || !validBase(outputBase)) throw ParseFailure("Check the expression.");
        const Integer integer = IntegerParser(value, inputBase).parse();
        return integerText(integer, outputBase);
    } catch (const ParseFailure &failure) {
        if (error) *error = translatedError(failure);
        return {};
    }
}

bool Engine::bitIsSet(const QString &value, int base, unsigned int bit)
{
    if (bit >= MaximumIntegerBits || !validBase(base)) return false;
    try {
        const Integer integer = IntegerParser(value, base).parse();
        return mpz_tstbit(integer.value, bit) != 0;
    } catch (const ParseFailure &) {
        return false;
    }
}

QString Engine::toggleBit(const QString &value, int base, unsigned int bit, QString *error)
{
    try {
        if (bit >= MaximumIntegerBits || !validBase(base)) throw ParseFailure("This bit can't be changed.");
        Integer integer = IntegerParser(value, base).parse();
        mpz_combit(integer.value, bit);
        if (mpz_sizeinbase(integer.value, 2) > MaximumIntegerBits) throw ParseFailure("This number is too large.");
        return integerText(integer, base);
    } catch (const ParseFailure &failure) {
        if (error) *error = translatedError(failure);
        return {};
    }
}

} // namespace Selvara::Calculator
