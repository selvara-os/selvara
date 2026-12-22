/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include <QFile>
#include <QJSEngine>
#include <QTest>

using namespace Qt::StringLiterals;

// Where the popups of the taskbar stand, for the bar on each edge (ADR-0898).
class TaskbarGeometryTest : public QObject
{
    Q_OBJECT

    QJSEngine m_engine;

    double number(const QString &expression)
    {
        const QJSValue value = m_engine.evaluate(expression);
        return value.isError() ? -1e9 : value.toNumber();
    }

private Q_SLOTS:
    void initTestCase()
    {
        QFile file(QStringLiteral(GEOMETRY_JS));
        QVERIFY(file.open(QIODevice::ReadOnly));
        QString source = QString::fromUtf8(file.readAll());
        source.remove(u".pragma library"_s);
        QVERIFY(!m_engine.evaluate(source).isError());
        // A floating bar on a 1600x900 screen, 66 deep, a gap of 12.
        m_engine.evaluate(u"function bar(edge, start, end) { return {edge: edge, depth: 66, gap: 12, start: start, end: end}; }"
                          u"var screen = {width: 1600, height: 900, margin: 8};"
                          u"var bottom = bar('bottom', 128, 1472), top = bar('top', 128, 1472),"
                          u"    left = bar('left', 45, 855), right = bar('right', 45, 855);"_s);
    }

    void standsOnTheInnerSideOfEveryEdge()
    {
        QCOMPARE(number(u"panelY(bottom, screen, 870, 40, 300)"_s), 900 - 66 - 12 - 300);
        QCOMPARE(number(u"panelY(top, screen, 30, 40, 300)"_s), 66 + 12);
        QCOMPARE(number(u"panelX(left, screen, 30, 320)"_s), 66 + 12);
        QCOMPARE(number(u"panelX(right, screen, 1570, 320)"_s), 1600 - 66 - 12 - 320);
    }

    void staysBetweenTheBarsEnds()
    {
        QCOMPARE(number(u"panelX(bottom, screen, 800, 320)"_s), 640);
        QCOMPARE(number(u"panelX(bottom, screen, 1460, 320)"_s), 1472 - 320);
        QCOMPARE(number(u"panelX(top, screen, 130, 320)"_s), 128);
        // From the keyboard: the end where the status items are.
        QCOMPARE(number(u"panelX(bottom, screen, NaN, 320)"_s), 1472 - 320);
        QCOMPARE(number(u"panelY(left, screen, NaN, 0, 300)"_s), 855 - 300);
    }

    void linesUpWithItsButtonUpright()
    {
        // Upper half: tops together; lower half: bottoms together.
        QCOMPARE(number(u"panelY(left, screen, 200, 40, 300)"_s), 180);
        QCOMPARE(number(u"panelY(right, screen, 700, 40, 300)"_s), 420);
        QVERIFY(m_engine.evaluate(u"hangsFromBottom(right, screen, 700)"_s).toBool());
        QVERIFY(!m_engine.evaluate(u"hangsFromBottom(right, screen, 200)"_s).toBool());
        QVERIFY(m_engine.evaluate(u"hangsFromBottom(bottom, screen, 200)"_s).toBool());
        QVERIFY(!m_engine.evaluate(u"hangsFromBottom(top, screen, 700)"_s).toBool());
        // A panel longer than the bar stays on the screen.
        QCOMPARE(number(u"panelY(left, screen, 700, 40, 880)"_s), 8);
    }

    void startsBesideTheLogo()
    {
        QCOMPARE(number(u"startX(bottom, screen, 540)"_s), 128);
        QCOMPARE(number(u"startY(top, screen, 400)"_s), 78);
        QCOMPARE(number(u"startX(left, screen, 540)"_s), 78);
        QCOMPARE(number(u"startY(right, screen, 400)"_s), 45);
    }
};

QTEST_GUILESS_MAIN(TaskbarGeometryTest)

#include "taskbargeometrytest.moc"
