/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "emojimodel.h"

#include <QBuffer>
#include <QDataStream>
#include <QFile>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

class EmojiModelTest : public QObject
{
    Q_OBJECT

private:
    static void write(const QString &file, const QList<EmojiModel::Emoji> &list)
    {
        QByteArray bytes;
        QBuffer buffer(&bytes);
        buffer.open(QIODevice::WriteOnly);
        QDataStream stream(&buffer);
        stream.setVersion(QDataStream::Qt_5_15);
        stream.setByteOrder(QDataStream::LittleEndian);
        stream << quint32(list.size());
        for (const EmojiModel::Emoji &emoji : list) {
            stream << emoji.text.toUtf8() << emoji.name.toUtf8() << qint32(emoji.category) << quint32(1) << emoji.words.toUtf8();
        }
        buffer.close();
        QFile out(file);
        QVERIFY(out.open(QIODevice::WriteOnly));
        out.write(qCompress(bytes));
    }

private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
    }

    void plainForms()
    {
        int tone = 0;
        QCOMPARE(EmojiModel::plain(u"👋🏽"_s, &tone), u"👋"_s);
        QCOMPARE(tone, 3);
        QCOMPARE(EmojiModel::plain(u"❤️"_s, &tone), u"❤"_s);
        QCOMPARE(tone, 0);
        EmojiModel::plain(u"🫱🏻‍🫲🏿"_s, &tone);
        QCOMPARE(tone, -1);
    }

    void listSearchAndTones()
    {
        QTemporaryDir dir;
        write(dir.filePath(u"en.dict"_s), {{u"😀"_s, u"grinning face"_s, u"happy"_s, 1, {}},
                                           {u"👋"_s, u"waving hand"_s, u"hello"_s, 2, {}},
                                           {u"👋🏽"_s, u"waving hand: medium skin tone"_s, u"hello"_s, 2, {}},
                                           {u"🌿"_s, u"herb"_s, u"happy leaf"_s, 4, {}}});
        EmojiModel model(nullptr, dir.path());
        model.load();
        model.setCategory(2);
        QCOMPARE(model.rowCount(), 1);
        model.setTone(3);
        QCOMPARE(model.data(model.index(0), EmojiModel::TextRole).toString(), u"👋🏽"_s);
        // No tone of that kind in the dictionary: the standard one.
        model.setTone(1);
        QCOMPARE(model.data(model.index(0), EmojiModel::TextRole).toString(), u"👋"_s);
        model.setTone(0);
        model.setQuery(u"HAPPY"_s);
        QCOMPARE(model.rowCount(), 2);
        model.setQuery(u"happy leaf"_s);
        QCOMPARE(model.rowCount(), 1);
        model.setQuery(QString());
        QCOMPARE(model.rowCount(), 1);
    }

    void missingDictionary()
    {
        EmojiModel model(nullptr, u"/nonexistent"_s);
        model.load();
        QCOMPARE(model.rowCount(), 0);
        model.copy(0);
    }
};

QTEST_GUILESS_MAIN(EmojiModelTest)
#include "emojimodeltest.moc"
