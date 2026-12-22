/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "spotlightanswers.h"
#include "spotlightmath.h"

#include <KLocalizedString>

#include <QClipboard>
#include <QGuiApplication>
#include <QSignalSpy>
#include <QTest>
#include <QTimeZone>

using namespace Qt::StringLiterals;

class SpotlightAnswersTest : public QObject
{
    Q_OBJECT

    const QLocale english{QLocale::English, QLocale::UnitedStates};
    const QLocale italian{QLocale::Italian, QLocale::Italy};
    // A Thursday.
    const QDateTime now{QDate(2026, 12, 3), QTime(12, 0), QTimeZone("Europe/Rome")};

    SpotlightAnswer ask(const QString &query, const QLocale &locale) const
    {
        return SpotlightAnswers::evaluate(query, locale, now);
    }

private Q_SLOTS:
    void initTestCase()
    {
        KLocalizedString::setApplicationDomain("spotlightanswerstest");
        KLocalizedString::setLanguages({u"en_US"_s});
    }

    void numbers_data()
    {
        QTest::addColumn<QString>("text");
        QTest::addColumn<bool>("it");
        QTest::addColumn<double>("value");
        QTest::newRow("point") << u"1.5"_s << false << 1.5;
        QTest::newRow("comma in English") << u"1,5"_s << false << 1.5;
        QTest::newRow("comma in Italian") << u"1,5"_s << true << 1.5;
        QTest::newRow("point in Italian") << u"1.5"_s << true << 1.5;
        QTest::newRow("English thousands") << u"1,500"_s << false << 1500.0;
        QTest::newRow("Italian thousands") << u"1.500"_s << true << 1500.0;
        QTest::newRow("Italian three decimals") << u"1,500"_s << true << 1.5;
        QTest::newRow("English three decimals") << u"1.500"_s << false << 1.5;
        QTest::newRow("zero is never grouped") << u"0.125"_s << true << 0.125;
        QTest::newRow("both, Italian") << u"1.234,5"_s << false << 1234.5;
        QTest::newRow("both, English") << u"1,234.5"_s << true << 1234.5;
        QTest::newRow("millions") << u"1.000.000"_s << false << 1e6;
        QTest::newRow("hex") << u"0xff"_s << false << 255.0;
    }
    void numbers()
    {
        QFETCH(QString, text);
        QFETCH(bool, it);
        QFETCH(double, value);
        const auto parsed = SpotlightMath::parseNumber(text, it ? italian : english);
        QVERIFY(parsed.has_value());
        QCOMPARE(*parsed, value);
    }

    void calculations_data()
    {
        QTest::addColumn<QString>("query");
        QTest::addColumn<QString>("result");
        const std::pair<const char *, const char *> rows[] = {
            {"2+2", "4"}, {"2 + 3 * 4", "14"}, {"(2+3)*4", "20"}, {"2^3^2", "512"}, {"-2^2", "-4"}, {"2**10", "1024"},
            {"10/4", "2.5"}, {"0.1+0.2", "0.3"}, {"3 x 4", "12"}, {"6 ÷ 2", "3"}, {"10 mod 3", "1"}, {"5!", "120"},
            {"sqrt(16)", "4"}, {"sqrt 16", "4"}, {"√9", "3"}, {"cbrt(27)", "3"}, {"root(4; 81)", "3"}, {"sin(pi)", "0"},
            {"cos(0)", "1"}, {"sin(30°)", "0.5"}, {"sin(90 deg)", "1"}, {"log(1000)", "3"}, {"log10(100)", "2"},
            {"log2(8)", "3"}, {"ln(e)", "1"}, {"log(8, 2)", "3"}, {"max(2, 7)", "7"}, {"2pi", "6.28318530718"},
            {"2(3+4)", "14"}, {"15% of 80", "12"}, {"200 + 10%", "220"}, {"200 - 25%", "150"}, {"20% off 50", "40"},
            {"50 * 10%", "5"}, {"il 15% di 80", "12"}, {"5 per 3", "15"}, {"10 diviso 4", "2.5"}, {"3 più 4", "7"},
            {"square root of 81", "9"}, {"radice quadrata di 49", "7"}, {"7 al quadrato", "49"}, {"what is 6*7?", "42"},
            {"1000000*5", "5,000,000"}, {"2+3*", "5"}, {"(4+1", "5"}, {"0x10 + 1", "17"}, {"1e3+1", "1001"},
            {"=pi", "3.14159265359"}, {"20!", "2.43290200818E+18"},
        };
        for (const auto &[query, result] : rows) {
            QTest::newRow(query) << QString::fromUtf8(query) << QString::fromUtf8(result);
        }
    }
    void calculations()
    {
        QFETCH(QString, query);
        QFETCH(QString, result);
        QCOMPARE(ask(query, english).result.toUpper(), result.toUpper());
    }

    void italianNotation()
    {
        QCOMPARE(ask(u"1,5 + 1,25"_s, italian).result, u"2,75"_s);
        QCOMPARE(ask(u"1.000 * 25"_s, italian).result, u"25.000"_s);
        QCOMPARE(ask(u"1.000 * 25"_s, italian).copy, u"25000"_s);
        QCOMPARE(ask(u"10 km in miglia"_s, italian).result, u"6,2137119 mi"_s);
    }

    void conversions_data()
    {
        QTest::addColumn<QString>("query");
        QTest::addColumn<QString>("result");
        const std::pair<const char *, const char *> rows[] = {
            {"10 km in miles", "6.2137119 mi"}, {"5 kg to lb", "11.023113 lb"}, {"100 f in c", "37.777778 °C"},
            {"100f in c", "37.777778 °C"}, {"0 c to f", "32 °F"}, {"-40 °C in °F", "-40 °F"}, {"300 k in c", "26.85 °C"},
            {"100 gradi in fahrenheit", "212 °F"}, {"180 gradi in radianti", "3.1415927 rad"}, {"2 ore in minuti", "120 min"},
            {"1.5 gb in mb", "1500 MB"}, {"1 GiB in MiB", "1024 MiB"}, {"8 Mb in MB", "1 MB"}, {"100 mbps in MB/s", "12.5 MB/s"},
            {"10 in in cm", "25.4 cm"}, {"10 in to cm", "25.4 cm"}, {"10 in cm", "25.4 cm"}, {"25.4 cm in in", "10 in"},
            {"5 ft 3 in in cm", "160.02 cm"}, {"1 h 30 min in min", "90 min"}, {"2*3 km in m", "6000 m"},
            {"1 acro in m2", "4046.8564 m²"}, {"3 square meters to square feet", "32.291731 ft²"}, {"2 cups in ml", "473.17647 mL"},
            {"3 cucchiai in ml", "44.360294 mL"}, {"8 oz in ml", "236.58824 mL"}, {"8 oz in grams", "226.79619 g"},
            {"100 km/h in mph", "62.137119 mph"}, {"1 bar in psi", "14.503774 psi"}, {"1 kwh in mj", "3.6 MJ"},
            {"100 kw in cv", "135.96216 CV"}, {"5 l/100km in km/l", "20 km/L"}, {"30 mpg in l/100km", "7.8404861 L/100 km"},
            {"3000 rpm in hz", "50 Hz"}, {"how many feet in a mile", "5280 ft"}, {"quanti minuti in 2 ore", "120 min"},
            {"convert 3 miles to km", "4.828032 km"}, {"3 giorni in ore", "72 h"}, {"1 year in days", "365.2425 days"},
        };
        for (const auto &[query, result] : rows) {
            QTest::newRow(query) << QString::fromUtf8(query) << QString::fromUtf8(result);
        }
    }
    void conversions()
    {
        QFETCH(QString, query);
        QFETCH(QString, result);
        QLocale locale = english;
        locale.setNumberOptions(QLocale::OmitGroupSeparator);
        QString got = ask(query, locale).result;
        got.remove(u',');
        QCOMPARE(got, result);
    }

    void bareQuantities()
    {
        const SpotlightAnswer answer = ask(u"10 km"_s, english);
        QCOMPARE(answer.result, u"6.2137119 mi"_s);
        QVERIFY(answer.alternatives.size() >= 2);
        QCOMPARE(answer.alternatives.first().text, u"10,000 m"_s);
        QCOMPARE(answer.alternatives.first().copy, u"10000"_s);
        QVERIFY(ask(u"10 in"_s, english).result.endsWith(u"cm"_s));
    }

    // While a conversion is typed the card never goes away and comes back.
    void typingKeepsTheAnswer()
    {
        const QString whole = u"10 km in miles"_s;
        for (int length = 5; length <= whole.size(); ++length) {
            QVERIFY2(ask(whole.left(length), english).isValid(), qPrintable(whole.left(length)));
        }
    }

    void bases()
    {
        QCOMPARE(ask(u"255 in hex"_s, english).result, u"0xFF"_s);
        QCOMPARE(ask(u"10 in binary"_s, english).result, u"0b1010"_s);
        QCOMPARE(ask(u"64 in ottale"_s, italian).result, u"0o100"_s);
        QCOMPARE(ask(u"0xff"_s, english).result, u"255"_s);
        QCOMPARE(ask(u"ff hex to dec"_s, english).result, u"255"_s);
        QCOMPARE(ask(u"0b101 a esadecimale"_s, italian).result, u"0x5"_s);
        QVERIFY(!ask(u"1.5 in hex"_s, english).isValid());
    }

    void dates()
    {
        QCOMPARE(ask(u"days until 25 dec"_s, english).copy, u"22"_s);
        QCOMPARE(ask(u"giorni al 25 dicembre"_s, italian).copy, u"22"_s);
        QCOMPARE(ask(u"quanti giorni mancano a Natale?"_s, italian).copy, u"22"_s);
        QCOMPARE(ask(u"days since 1 dec"_s, english).copy, u"2"_s);
        QCOMPARE(ask(u"days between 1 jan and 3 mar"_s, english).copy, u"61"_s);
        QCOMPARE(ask(u"weeks until 31/12"_s, italian).copy, u"4"_s);
        const auto iso = [this](const QString &query) {
            const SpotlightAnswer answer = ask(query, english);
            for (const auto &alternative : answer.alternatives) {
                if (alternative.copy.size() == 10 && alternative.copy.at(4) == u'-') {
                    return alternative.copy;
                }
            }
            return QString();
        };
        QCOMPARE(iso(u"today + 45 days"_s), u"2027-01-17"_s);
        QCOMPARE(iso(u"oggi + 2 settimane"_s), u"2026-12-17"_s);
        QCOMPARE(iso(u"25 dec - 1 month"_s), u"2026-11-25"_s);
        QCOMPARE(iso(u"tra 10 giorni"_s), u"2026-12-13"_s);
        QCOMPARE(iso(u"3 days ago"_s), u"2026-11-30"_s);
        QVERIFY(!ask(u"days until 31 feb"_s, english).isValid());
    }

    void clocks()
    {
        const auto time = [this](const QString &query) {
            return ask(query, italian).result;
        };
        QCOMPARE(time(u"time in tokyo"_s), u"20:00"_s);
        QCOMPARE(time(u"ora a New York"_s), u"06:00"_s);
        QCOMPARE(time(u"che ore sono a Londra?"_s), u"11:00"_s);
        QCOMPARE(time(u"tokyo time"_s), u"20:00"_s);
        QCOMPARE(time(u"15:00 london in tokyo"_s), u"00:00"_s);
        QCOMPARE(time(u"3pm in new york"_s), u"09:00"_s);
        QVERIFY(!ask(u"time in atlantis"_s, english).isValid());
    }

    // Searches for applications and files are never answered.
    void noFalseAnswers_data()
    {
        QTest::addColumn<QString>("query");
        const char *queries[] = {"firefox", "firefox 2", "7zip", "7-zip", "1password", "2048", "3d", "4k", "5g", "mp3", "vlc 3.0",
            "office 365", "windows 11", "e", "pi", "x", "10", "1.2.3", "192.168.1.1", "2026-11-12", "12/05/2026", "+39 333 1234567",
            "settings", "in", "km", "time", "time machine", "screen time", "today", "days", "2 in 1", "3 body problem", "log", "sin",
            "gimp 2.10", "- 5", "50%", "()", "100 cm in kg", "10 km in banana", "notes (old)", "c++", "report-2", "1:1 meeting"};
        for (const char *query : queries) {
            QTest::newRow(query) << QString::fromUtf8(query);
        }
    }
    void noFalseAnswers()
    {
        QFETCH(QString, query);
        for (const QLocale &locale : {english, italian}) {
            const SpotlightAnswer answer = ask(query, locale);
            QVERIFY2(!answer.isValid(), qPrintable(answer.result));
        }
    }

    void hostileInput()
    {
        QVERIFY(!ask(QString(u'(').repeated(190) + u"1"_s, english).isValid());
        QVERIFY(!ask(QString(u'-').repeated(190) + u"1"_s, english).isValid());
        QVERIFY(!ask(u"1/0"_s, english).isValid());
        QVERIFY(!ask(u"171!"_s, english).isValid());
        QVERIFY(!ask(u"9"_s.repeated(300), english).isValid());
    }

    void objectAndClipboard()
    {
        QLocale::setDefault(english);
        SpotlightAnswers answers;
        QSignalSpy changes(&answers, &SpotlightAnswers::answerChanged);
        answers.setQuery(u"6*7"_s);
        QVERIFY(answers.valid());
        QVERIFY(answers.copy());
        QCOMPARE(QGuiApplication::clipboard()->text(), u"42"_s);
        QVERIFY(!answers.copy(99));
        answers.setQuery(u"firefox"_s);
        QVERIFY(!answers.valid());
        QCOMPARE(answers.result(), u"42"_s);
        QVERIFY(!answers.copy());
        QCOMPARE(changes.count(), 2);
    }
};

QTEST_MAIN(SpotlightAnswersTest)

#include "spotlightanswerstest.moc"
