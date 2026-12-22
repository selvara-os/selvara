// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "chargelimit.h"

#include <QDir>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

namespace
{
void write(const QString &path, const QByteArray &text, QFileDevice::Permissions permissions = QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ReadGroup | QFileDevice::ReadOther)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile file(path);
    QVERIFY2(file.open(QIODevice::WriteOnly), qPrintable(path));
    file.write(text);
    file.close();
    file.setPermissions(permissions);
}

QByteArray read(const QString &path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().trimmed() : QByteArray();
}
}

// What the computer allows and the choice (ADR-0484, ADR-0486): the helper's
// answer as the page reads it, and, when BATTERY_CARE_HELPER names the
// helper script, the real helper on fake /sys trees: a laptop that allows
// the limit, one that does not, a desktop, a driver with one level only.
class ChargeLimitTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void parse_supported()
    {
        const auto probe = ChargeLimit::parseProbe("supported=yes\nreason=none\ndriver=thinkpad_acpi\nbatteries=BAT0\nchoices=60,80,85,90,95\nlimit=80\nend=80\nstart=75\n");
        QVERIFY(probe.supported);
        QCOMPARE(probe.choices, (QList<int>{60, 80, 85, 90, 95}));
        QCOMPARE(probe.limit, 80);
        QCOMPARE(probe.end, 80);
        QCOMPARE(probe.driver, u"thinkpad_acpi"_s);
    }

    void parse_off()
    {
        const auto probe = ChargeLimit::parseProbe("supported=yes\nreason=none\nchoices=60,80,85,90,95\nlimit=off\nend=100\n");
        QCOMPARE(probe.limit, 100);
    }

    void parse_unsupported()
    {
        const auto probe = ChargeLimit::parseProbe("supported=no\nreason=no-interface\ndriver=unknown\nbatteries=BAT0\nchoices=\nlimit=off\n");
        QVERIFY(!probe.supported);
        QCOMPARE(probe.reason, u"no-interface"_s);
        QVERIFY(probe.choices.isEmpty());
    }

    void parse_fixed()
    {
        const auto probe = ChargeLimit::parseProbe("supported=yes\nreason=none\ndriver=lg_laptop\nchoices=80\nlimit=off\n");
        QVERIFY(probe.supported);
        QCOMPARE(probe.choices, (QList<int>{80}));
        QCOMPARE(ChargeLimit::restrictionTextFor(probe.choices), u"This computer can only stop charging at 80%, so no other level can be chosen."_s);
        QCOMPARE(ChargeLimit::restrictionTextFor({60, 80}), QString());
    }

    void parse_neverOffersWhatTheSettingsDoNotKnow()
    {
        const auto probe = ChargeLimit::parseProbe("supported=yes\nchoices=77,80,100,abc,95\nlimit=70\n");
        QCOMPARE(probe.choices, (QList<int>{80, 95}));
        QCOMPARE(probe.limit, 100);
    }

    void parse_supportedWithNothingToChoose()
    {
        const auto probe = ChargeLimit::parseProbe("supported=yes\nchoices=\n");
        QVERIFY(!probe.supported);
        QCOMPARE(probe.reason, u"no-interface"_s);
    }

    void parse_garbage()
    {
        const auto probe = ChargeLimit::parseProbe("");
        QVERIFY(!probe.supported);
        QCOMPARE(probe.limit, 100);
    }

    void reasons()
    {
        QCOMPARE(ChargeLimit::reasonTextFor(u"no-battery"_s), u"This computer has no battery, so there is nothing to limit."_s);
        QVERIFY(ChargeLimit::reasonTextFor(u"no-interface"_s).contains(u"does not let the system limit"_s));
    }

    void results()
    {
        bool failed = true;
        QCOMPARE(ChargeLimit::resultText(80, 80, 0, &failed), u"The battery now stops charging at 80%."_s);
        QVERIFY(!failed);
        QCOMPARE(ChargeLimit::resultText(85, 80, 0, &failed), u"This computer stops charging at 80%, the nearest level it knows."_s);
        QVERIFY(!failed);
        QCOMPARE(ChargeLimit::resultText(100, 100, 0, &failed), u"The battery now charges all the way to full."_s);
        QVERIFY(!failed);
        ChargeLimit::resultText(80, -1, 126, &failed);
        QVERIFY(failed);
        ChargeLimit::resultText(80, -1, 3, &failed);
        QVERIFY(failed);
        ChargeLimit::resultText(80, -1, 1, &failed);
        QVERIFY(failed);
    }

    void realHelper()
    {
        const QString helper = qEnvironmentVariable("BATTERY_CARE_HELPER");
        if (helper.isEmpty()) {
            QSKIP("BATTERY_CARE_HELPER names the rendered helper script");
        }
        qputenv("BATTERY_CARE_WAIT", "0");

        // A laptop that allows the limit: the page offers the five levels,
        // 80 is written, and "off" puts the firmware's levels back.
        {
            QTemporaryDir root;
            QVERIFY(root.isValid());
            const QString bat = root.path() + u"/sys/class/power_supply/BAT0/"_s;
            write(bat + u"type"_s, "Battery\n");
            write(bat + u"charge_control_start_threshold"_s, "96\n");
            write(bat + u"charge_control_end_threshold"_s, "100\n");
            QDir().mkpath(root.path() + u"/sys/module/thinkpad_acpi"_s);
            qputenv("BATTERY_CARE_ROOT", root.path().toUtf8());

            ChargeLimit care(helper, QString());
            QSignalSpy changed(&care, &ChargeLimit::changed);
            care.refresh();
            QTRY_VERIFY(care.ready());
            QVERIFY(care.supported());
            QCOMPARE(care.choices().size(), 5);
            QCOMPARE(care.limit(), 100);
            QVERIFY(care.reasonText().isEmpty());

            care.choose(80);
            QTRY_VERIFY(!care.busy());
            QTRY_COMPARE(care.limit(), 80);
            QCOMPARE(read(bat + u"charge_control_end_threshold"_s), QByteArray("80"));
            QCOMPARE(read(bat + u"charge_control_start_threshold"_s), QByteArray("75"));
            QCOMPARE(care.message(), u"The battery now stops charging at 80%."_s);
            QVERIFY(!care.failed());

            care.choose(100);
            QTRY_VERIFY(!care.busy());
            QTRY_COMPARE(care.limit(), 100);
            QCOMPARE(read(bat + u"charge_control_end_threshold"_s), QByteArray("100"));
            QCOMPARE(read(bat + u"charge_control_start_threshold"_s), QByteArray("96"));
            QVERIFY(!QFile::exists(root.path() + u"/var/lib/selvara/battery-care.conf"_s));
        }

        // A laptop whose firmware has no limit.
        {
            QTemporaryDir root;
            write(root.path() + u"/sys/class/power_supply/BAT0/type"_s, "Battery\n");
            qputenv("BATTERY_CARE_ROOT", root.path().toUtf8());
            ChargeLimit care(helper, QString());
            care.refresh();
            QTRY_VERIFY(care.ready());
            QVERIFY(!care.supported());
            QCOMPARE(care.reason(), u"no-interface"_s);
            QVERIFY(!care.reasonText().isEmpty());
            QVERIFY(!care.allowed(80));
            care.choose(80);
            QVERIFY(!care.busy());
        }

        // A desktop.
        {
            QTemporaryDir root;
            write(root.path() + u"/sys/class/power_supply/AC/type"_s, "Mains\n");
            qputenv("BATTERY_CARE_ROOT", root.path().toUtf8());
            ChargeLimit care(helper, QString());
            care.refresh();
            QTRY_VERIFY(care.ready());
            QVERIFY(!care.supported());
            QCOMPARE(care.reason(), u"no-battery"_s);
        }

        // A driver that only knows 80 % and full.
        {
            QTemporaryDir root;
            write(root.path() + u"/sys/class/power_supply/BAT0/type"_s, "Battery\n");
            write(root.path() + u"/sys/class/power_supply/BAT0/charge_control_end_threshold"_s, "100\n");
            QDir().mkpath(root.path() + u"/sys/module/lg_laptop"_s);
            qputenv("BATTERY_CARE_ROOT", root.path().toUtf8());
            ChargeLimit care(helper, QString());
            care.refresh();
            QTRY_VERIFY(care.ready());
            QVERIFY(care.supported());
            QCOMPARE(care.choices(), (QVariantList{80}));
            QVERIFY(care.allowed(80));
            QVERIFY(!care.allowed(60));
            QVERIFY(care.allowed(100));
            QVERIFY(!care.restrictionText().isEmpty());
        }
        qunsetenv("BATTERY_CARE_ROOT");
    }
};

QTEST_GUILESS_MAIN(ChargeLimitTest)

#include "chargelimittest.moc"
