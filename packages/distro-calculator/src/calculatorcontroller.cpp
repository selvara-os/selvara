/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "calculatorcontroller.h"

#include "calculatorengine.h"

#include <QClipboard>
#include <QGuiApplication>

CalculatorController::CalculatorController(QObject *parent)
    : QObject(parent)
{
}

QString CalculatorController::mode() const { return m_mode; }
QString CalculatorController::expression() const { return m_expression; }
QString CalculatorController::answer() const { return m_answer; }
QString CalculatorController::previewValue() const { return m_previewValue; }
QString CalculatorController::error() const { return m_error; }
QString CalculatorController::angleUnit() const { return m_angleUnit; }
int CalculatorController::base() const { return m_base; }
QString CalculatorController::memory() const { return m_memory; }
QVariantList CalculatorController::history() const { return m_history; }

bool CalculatorController::degrees() const
{
    return m_angleUnit == u"Degrees";
}

void CalculatorController::setExpression(const QString &expression)
{
    if (m_expression == expression) return;
    m_expression = expression.left(4096);
    m_justCalculated = false;
    updatePreview();
    Q_EMIT changed();
}

void CalculatorController::append(const QString &text)
{
    if (text.isEmpty()) return;
    if (m_justCalculated) {
        const QChar first = text.trimmed().front();
        const bool continues = first == u'+' || first == u'-' || first == u'*' || first == u'/' || first == u'%' || first == u'^' || first == u'&' || first == u'|' || first == u'<' || first == u'>';
        if (continues) m_expression = m_answer;
        else m_expression.clear();
        m_justCalculated = false;
    }
    setExpression(m_expression + text);
}

void CalculatorController::clear()
{
    m_expression.clear();
    m_previewValue.clear();
    m_error.clear();
    m_justCalculated = false;
    Q_EMIT changed();
}

void CalculatorController::backspace()
{
    if (m_justCalculated) {
        clear();
        return;
    }
    if (!m_expression.isEmpty()) setExpression(m_expression.left(m_expression.size() - 1));
}

void CalculatorController::calculate()
{
    if (m_expression.trimmed().isEmpty()) return;
    updatePreview();
    if (!m_error.isEmpty() || m_previewValue.isEmpty()) {
        if (m_error.isEmpty()) m_error = QStringLiteral("Check the expression.");
        Q_EMIT changed();
        return;
    }
    const QString expressionText = m_expression;
    m_answer = m_previewValue;
    pushHistory(expressionText, m_answer);
    m_justCalculated = true;
    Q_EMIT changed();
}

void CalculatorController::setMode(const QString &mode)
{
    if (mode != u"Basic" && mode != u"Scientific" && mode != u"Programmer") return;
    if (m_mode == mode) return;
    m_mode = mode;
    clear();
    Q_EMIT changed();
}

void CalculatorController::setAngleUnit(const QString &unit)
{
    if (unit != u"Degrees" && unit != u"Radians") return;
    if (m_angleUnit == unit) return;
    m_angleUnit = unit;
    updatePreview();
    Q_EMIT changed();
}

void CalculatorController::setBase(int base)
{
    if (base != 2 && base != 8 && base != 10 && base != 16) return;
    if (m_base == base) return;
    if (!m_expression.isEmpty()) {
        const auto evaluated = Selvara::Calculator::Engine::evaluateProgrammer(m_expression, m_base);
        if (evaluated.ok) {
            QString error;
            m_expression = Selvara::Calculator::Engine::formatInteger(evaluated.value, m_base, base, &error);
        } else {
            m_expression.clear();
        }
    }
    if (!m_answer.isEmpty()) {
        QString error;
        const QString converted = Selvara::Calculator::Engine::formatInteger(m_answer, m_base, base, &error);
        if (!converted.isEmpty()) m_answer = converted;
    }
    if (!m_memory.isEmpty()) {
        QString error;
        const QString converted = Selvara::Calculator::Engine::formatInteger(m_memory, m_base, base, &error);
        if (!converted.isEmpty()) m_memory = converted;
    }
    m_base = base;
    m_justCalculated = false;
    updatePreview();
    Q_EMIT changed();
}

void CalculatorController::copyResult() const
{
    copyText(m_previewValue.isEmpty() ? m_answer : m_previewValue);
}

void CalculatorController::copyText(const QString &text) const
{
    QGuiApplication::clipboard()->setText(text);
}

void CalculatorController::selectHistory(int index)
{
    if (index < 0 || index >= m_history.size()) return;
    const QVariantMap entry = m_history.at(index).toMap();
    setExpression(entry.value(QStringLiteral("expression")).toString());
}

void CalculatorController::clearHistory()
{
    if (m_history.isEmpty()) return;
    m_history.clear();
    Q_EMIT changed();
}

bool CalculatorController::bitIsSet(int bit) const
{
    return bit >= 0 && Selvara::Calculator::Engine::bitIsSet(m_previewValue.isEmpty() ? m_answer : m_previewValue, m_base, static_cast<unsigned int>(bit));
}

void CalculatorController::toggleBit(int bit)
{
    if (bit < 0 || bit >= 64) return;
    QString error;
    const QString updated = Selvara::Calculator::Engine::toggleBit(m_previewValue.isEmpty() ? m_answer : m_previewValue, m_base, static_cast<unsigned int>(bit), &error);
    if (updated.isEmpty()) {
        m_error = error;
    } else {
        m_error.clear();
        setExpression(updated);
    }
    Q_EMIT changed();
}

void CalculatorController::memoryClear()
{
    m_memory.clear();
    Q_EMIT changed();
}

void CalculatorController::memoryRecall()
{
    if (!m_memory.isEmpty()) setExpression(m_memory);
}

void CalculatorController::memoryStore()
{
    m_memory = m_previewValue.isEmpty() ? m_answer : m_previewValue;
    Q_EMIT changed();
}

void CalculatorController::memoryAdd()
{
    const QString current = m_previewValue.isEmpty() ? m_answer : m_previewValue;
    if (m_mode == u"Programmer") {
        const QString left = m_memory.isEmpty() ? QStringLiteral("0") : m_memory;
        const auto result = Selvara::Calculator::Engine::evaluateProgrammer(left + QStringLiteral(" + ") + current, m_base);
        if (result.ok) m_memory = result.value;
        else m_error = result.error;
    } else {
        const QString left = m_memory.isEmpty() ? QStringLiteral("0") : m_memory;
        const auto result = Selvara::Calculator::Engine::evaluateScientific(left + QStringLiteral(" + ") + current, degrees());
        if (result.ok) m_memory = result.value;
        else m_error = result.error;
    }
    Q_EMIT changed();
}

void CalculatorController::setupTestView(const QString &view)
{
    if (view == u"scientific") {
        m_mode = QStringLiteral("Scientific");
        m_angleUnit = QStringLiteral("Degrees");
        m_expression = QStringLiteral("sin(30) + sqrt(81)");
    } else if (view == u"programmer") {
        m_mode = QStringLiteral("Programmer");
        m_base = 16;
        m_expression = QStringLiteral("7F & 1F");
    } else if (view == u"history") {
        m_mode = QStringLiteral("Basic");
        m_expression.clear();
        m_history = {
            QVariantMap{{QStringLiteral("expression"), QStringLiteral("84 × 16")}, {QStringLiteral("answer"), QStringLiteral("1344")}},
            QVariantMap{{QStringLiteral("expression"), QStringLiteral("sin(30°) + 9")}, {QStringLiteral("answer"), QStringLiteral("9.5")}},
            QVariantMap{{QStringLiteral("expression"), QStringLiteral("(240 − 36) ÷ 4")}, {QStringLiteral("answer"), QStringLiteral("51")}},
        };
    } else if (view == u"error") {
        m_mode = QStringLiteral("Basic");
        m_expression = QStringLiteral("12 / 0");
    } else {
        m_mode = QStringLiteral("Basic");
        m_expression = QStringLiteral("258.75 + 41.25");
    }
    updatePreview();
    Q_EMIT changed();
}

void CalculatorController::updatePreview()
{
    m_previewValue.clear();
    m_error.clear();
    if (m_expression.trimmed().isEmpty()) return;
    const auto result = m_mode == u"Programmer"
        ? Selvara::Calculator::Engine::evaluateProgrammer(m_expression, m_base)
        : Selvara::Calculator::Engine::evaluateScientific(m_expression, degrees());
    if (result.ok) {
        m_previewValue = result.value;
    } else if (result.error != u"Check the expression.") {
        m_error = result.error;
    }
}

void CalculatorController::pushHistory(const QString &expression, const QString &answer)
{
    m_history.prepend(QVariantMap{{QStringLiteral("expression"), expression}, {QStringLiteral("answer"), answer}});
    while (m_history.size() > 200) m_history.removeLast();
}
