/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "calculatorengine.h"

#include <QtTest>

using Selvara::Calculator::Engine;

class CalculatorEngineTest final : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void scientificPrecedence();
    void scientificPrecision();
    void scientificAngles();
    void scientificFunctions();
    void scientificErrors();
    void programmerBases();
    void programmerOperators();
    void programmerBitView();
    void programmerErrors();
};

void CalculatorEngineTest::scientificPrecedence()
{
    QCOMPARE(Engine::evaluateScientific(QStringLiteral("2 + 3 * 4"), true).value, QStringLiteral("14"));
    QCOMPARE(Engine::evaluateScientific(QStringLiteral("-(2^2)"), true).value, QStringLiteral("-4"));
    QCOMPARE(Engine::evaluateScientific(QStringLiteral("2^3^2"), true).value, QStringLiteral("512"));
    QCOMPARE(Engine::evaluateScientific(QStringLiteral("(7 - 2) * (3 + 1)"), true).value, QStringLiteral("20"));
}

void CalculatorEngineTest::scientificPrecision()
{
    const auto third = Engine::evaluateScientific(QStringLiteral("1 / 3"), true);
    QVERIFY(third.ok);
    QCOMPARE(third.value, QStringLiteral("0.333333333333333333333333"));
    QCOMPARE(Engine::evaluateScientific(QStringLiteral("sqrt(2)^2"), true).value, QStringLiteral("2"));
    QCOMPARE(Engine::evaluateScientific(QStringLiteral("1.25e3 + 0.5"), true).value, QStringLiteral("1250.5"));
}

void CalculatorEngineTest::scientificAngles()
{
    QCOMPARE(Engine::evaluateScientific(QStringLiteral("sin(30)"), true).value, QStringLiteral("0.5"));
    QCOMPARE(Engine::evaluateScientific(QStringLiteral("sin(pi / 2)"), false).value, QStringLiteral("1"));
    QCOMPARE(Engine::evaluateScientific(QStringLiteral("asin(1)"), true).value, QStringLiteral("90"));
}

void CalculatorEngineTest::scientificFunctions()
{
    QCOMPARE(Engine::evaluateScientific(QStringLiteral("log(1000)"), true).value, QStringLiteral("3"));
    QCOMPARE(Engine::evaluateScientific(QStringLiteral("ln(e)"), true).value, QStringLiteral("1"));
    QCOMPARE(Engine::evaluateScientific(QStringLiteral("5!"), true).value, QStringLiteral("120"));
}

void CalculatorEngineTest::scientificErrors()
{
    const auto zero = Engine::evaluateScientific(QStringLiteral("12 / 0"), true);
    QVERIFY(!zero.ok);
    QCOMPARE(zero.error, QStringLiteral("Can't divide by zero."));
    QVERIFY(!Engine::evaluateScientific(QStringLiteral("sqrt(-1)"), true).ok);
    QVERIFY(!Engine::evaluateScientific(QStringLiteral("2 +"), true).ok);
    QVERIFY(!Engine::evaluateScientific(QString(4097, u'1'), true).ok);
}

void CalculatorEngineTest::programmerBases()
{
    QCOMPARE(Engine::evaluateProgrammer(QStringLiteral("FF"), 16).value, QStringLiteral("FF"));
    QCOMPARE(Engine::formatInteger(QStringLiteral("FF"), 16, 10), QStringLiteral("255"));
    QCOMPARE(Engine::formatInteger(QStringLiteral("255"), 10, 2), QStringLiteral("11111111"));
    QCOMPARE(Engine::formatInteger(QStringLiteral("377"), 8, 16), QStringLiteral("FF"));
}

void CalculatorEngineTest::programmerOperators()
{
    QCOMPARE(Engine::evaluateProgrammer(QStringLiteral("7F & 1F"), 16).value, QStringLiteral("1F"));
    QCOMPARE(Engine::evaluateProgrammer(QStringLiteral("10 | 01"), 2).value, QStringLiteral("11"));
    QCOMPARE(Engine::evaluateProgrammer(QStringLiteral("1010 << 10"), 2).value, QStringLiteral("101000"));
    QVERIFY(!Engine::evaluateProgrammer(QStringLiteral("1010 << 2"), 2).ok);
    QCOMPARE(Engine::evaluateProgrammer(QStringLiteral("-7 / 2"), 10).value, QStringLiteral("-3"));
}

void CalculatorEngineTest::programmerBitView()
{
    QVERIFY(!Engine::bitIsSet(QStringLiteral("0"), 10, 4));
    QCOMPARE(Engine::toggleBit(QStringLiteral("0"), 10, 4), QStringLiteral("16"));
    QVERIFY(Engine::bitIsSet(QStringLiteral("16"), 10, 4));
}

void CalculatorEngineTest::programmerErrors()
{
    QCOMPARE(Engine::evaluateProgrammer(QStringLiteral("8 / 0"), 10).error, QStringLiteral("Can't divide by zero."));
    QVERIFY(!Engine::evaluateProgrammer(QStringLiteral("102"), 2).ok);
    QString error;
    QVERIFY(Engine::formatInteger(QStringLiteral("not a number"), 10, 2, &error).isEmpty());
    QVERIFY(!error.isEmpty());
}

QTEST_GUILESS_MAIN(CalculatorEngineTest)
#include "calculatorenginetest.moc"
