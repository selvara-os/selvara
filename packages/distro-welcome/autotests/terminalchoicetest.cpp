// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <QTemporaryDir>
#include <QTest>

#include <KConfigGroup>

#include "terminalchoice.h"

using namespace Qt::StringLiterals;

class TerminalChoiceTest : public QObject
{
    Q_OBJECT
private:
    QTemporaryDir m_dir;

    KSharedConfig::Ptr config(const QString &name, const QString &content = {})
    {
        const QString path = m_dir.filePath(name);
        QFile file(path);
        if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            qFatal("cannot write %s", qPrintable(path));
        }
        file.write(content.toUtf8());
        file.close();
        // A new object each time: nothing is shared between the cases.
        return KSharedConfig::openConfig(path, KConfig::SimpleConfig);
    }

    static QString service(const KSharedConfig::Ptr &globals)
    {
        globals->reparseConfiguration();
        return globals->group(u"General"_s).readEntry("TerminalService", QString());
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_dir.isValid());
    }

    void oldDefaultMovesOnce()
    {
        auto globals = config(u"g1"_s, u"[General]\nTerminalApplication=alacritty\nTerminalService=Alacritty.desktop\nfont=Geist\n"_s);
        auto shared = config(u"s1"_s);
        QVERIFY(TerminalChoice::migrate(globals, shared));
        QCOMPARE(service(globals), QString());
        QCOMPARE(globals->group(u"General"_s).readEntry("TerminalApplication", QString()), QString());
        QCOMPARE(globals->group(u"General"_s).readEntry("font", QString()), u"Geist"_s);
        // The person picks Alacritty again afterwards: it stays.
        globals->group(u"General"_s).writeEntry("TerminalService", u"Alacritty.desktop"_s);
        globals->sync();
        QVERIFY(!TerminalChoice::migrate(globals, shared));
        QCOMPARE(service(globals), u"Alacritty.desktop"_s);
    }

    void otherChoicesStay_data()
    {
        QTest::addColumn<QString>("content");
        QTest::newRow("Konsole") << u"[General]\nTerminalApplication=konsole\nTerminalService=org.kde.konsole.desktop\n"_s;
        QTest::newRow("another program") << u"[General]\nTerminalApplication=xterm\nTerminalService=xterm.desktop\n"_s;
        QTest::newRow("nothing chosen") << u"[General]\nfont=Geist\n"_s;
        QTest::newRow("kitty chosen") << u"[General]\nTerminalService=kitty.desktop\n"_s;
    }
    void otherChoicesStay()
    {
        QFETCH(QString, content);
        auto globals = config(u"g2"_s, content);
        auto shared = config(u"s2"_s);
        const QString before = service(globals);
        QVERIFY(!TerminalChoice::migrate(globals, shared));
        QCOMPARE(service(globals), before);
        // Marked as done, so that a later choice of Alacritty is respected.
        QVERIFY(shared->group(u"Migrations"_s).readEntry("TerminalKitty", false));
    }

    void pinsAreRenamed()
    {
        const QString path = m_dir.filePath(u"pins"_s);
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("[Dock]\nLaunchers=applications:org.kde.dolphin.desktop,applications:Alacritty.desktop,applications:thunderbird.desktop\n");
        file.close();
        TerminalChoice::renamePins(path);
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(file.readAll(), QByteArray("[Dock]\nLaunchers=applications:org.kde.dolphin.desktop,applications:kitty.desktop,applications:thunderbird.desktop\n"));
        file.close();
        // A file that is not there is left alone.
        TerminalChoice::renamePins(m_dir.filePath(u"missing"_s));
        QVERIFY(!QFileInfo::exists(m_dir.filePath(u"missing"_s)));
    }

    void fallback_data()
    {
        QTest::addColumn<QString>("start");
        QTest::addColumn<bool>("gl33");
        QTest::addColumn<bool>("gles2");
        QTest::addColumn<bool>("alacritty");
        QTest::addColumn<bool>("konsole");
        QTest::addColumn<QString>("result");
        const QString kitty = u"kitty.desktop"_s;
        QTest::newRow("kitty runs") << kitty << true << false << true << true << kitty;
        QTest::newRow("only ES 2.0: Alacritty") << kitty << false << true << true << true << u"Alacritty.desktop"_s;
        QTest::newRow("only ES 2.0, no Alacritty: Konsole") << kitty << false << true << false << true << u"org.kde.konsole.desktop"_s;
        QTest::newRow("neither: Konsole") << kitty << false << false << true << true << u"org.kde.konsole.desktop"_s;
        QTest::newRow("nothing else installed") << kitty << false << false << false << false << kitty;
        QTest::newRow("another choice stays") << u"org.kde.konsole.desktop"_s << false << false << true << true << u"org.kde.konsole.desktop"_s;
    }
    void fallback()
    {
        QFETCH(QString, start);
        QFETCH(bool, gl33);
        QFETCH(bool, gles2);
        QFETCH(bool, alacritty);
        QFETCH(bool, konsole);
        QFETCH(QString, result);
        auto globals = config(u"g3"_s, u"[General]\nTerminalService=%1\n"_s.arg(start));
        TerminalChoice::applyFallback(globals, {gl33, gles2}, alacritty, konsole);
        QCOMPARE(service(globals), result);
    }
};

QTEST_GUILESS_MAIN(TerminalChoiceTest)
#include "terminalchoicetest.moc"
