/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "autostart.h"

#include <QFile>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

// "Open at Login" in the dock's menu (ADR-0438).
class AutostartTest : public QObject
{
    Q_OBJECT

    static QString writeEntry(const QString &folder, const QString &name, const QString &extra = {})
    {
        QDir().mkpath(folder);
        const QString path = folder + u'/' + name;
        QFile file(path);
        file.open(QIODevice::WriteOnly);
        file.write("[Desktop Entry]\nType=Application\nName=Test\nExec=test\n" + extra.toUtf8());
        return path;
    }

private Q_SLOTS:
    void offUntilTurnedOn()
    {
        QTemporaryDir dir;
        const QString autostart = dir.path() + u"/autostart"_s;
        const QString entry = writeEntry(dir.path() + u"/apps"_s, u"org.test.App.desktop"_s);
        QVERIFY(!Autostart::isEnabled(autostart, u"org.test.App.desktop"_s));
        QVERIFY(Autostart::setEnabled(autostart, u"org.test.App.desktop"_s, entry, true));
        QVERIFY(Autostart::isEnabled(autostart, u"org.test.App.desktop"_s));
        // The id with or without the suffix names the same entry.
        QVERIFY(Autostart::isEnabled(autostart, u"org.test.App"_s));
        QVERIFY(QFile::exists(autostart + u"/org.test.App.desktop"_s));
    }

    void turnedOffRemovesTheCopyOnly()
    {
        QTemporaryDir dir;
        const QString autostart = dir.path() + u"/autostart"_s;
        const QString entry = writeEntry(dir.path() + u"/apps"_s, u"org.test.App.desktop"_s);
        QVERIFY(Autostart::setEnabled(autostart, u"org.test.App"_s, entry, true));
        QVERIFY(Autostart::setEnabled(autostart, u"org.test.App"_s, entry, false));
        QVERIFY(!Autostart::isEnabled(autostart, u"org.test.App"_s));
        QVERIFY(QFile::exists(entry));
        // Off again with nothing there is fine.
        QVERIFY(Autostart::setEnabled(autostart, u"org.test.App"_s, entry, false));
    }

    void hiddenEntryCountsAsOff()
    {
        QTemporaryDir dir;
        const QString autostart = dir.path() + u"/autostart"_s;
        writeEntry(autostart, u"org.test.App.desktop"_s, u"Hidden=true\n"_s);
        QVERIFY(!Autostart::isEnabled(autostart, u"org.test.App"_s));
        QVERIFY(Autostart::setEnabled(autostart, u"org.test.App"_s, QString(), true));
        QVERIFY(Autostart::isEnabled(autostart, u"org.test.App"_s));
    }

    void withoutAnEntryNothingIsWritten()
    {
        QTemporaryDir dir;
        QVERIFY(!Autostart::setEnabled(dir.path() + u"/autostart"_s, u"org.test.App"_s, QString(), true));
    }
};

QTEST_GUILESS_MAIN(AutostartTest)

#include "autostarttest.moc"
