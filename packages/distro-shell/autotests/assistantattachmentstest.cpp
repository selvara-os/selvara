/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "assistantattachments.h"

#include <QFile>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

class AssistantAttachmentsTest : public QObject
{
    Q_OBJECT

    static bool writeFile(const QString &path, const QByteArray &bytes)
    {
        QFile file(path);
        return file.open(QIODevice::WriteOnly) && file.write(bytes) == bytes.size();
    }

private Q_SLOTS:
    void selectedTextIsLimitedAndPathIsNotTransmitted()
    {
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        const QString path = directory.filePath(u"notes.md"_s);
        QVERIFY(writeFile(path, "Budget notes\nprivate entry"));

        AssistantAttachments attachments;
        QVERIFY(attachments.addFile(QUrl::fromLocalFile(path)));
        QCOMPARE(attachments.count(), 1);
        QCOMPARE(attachments.data(attachments.index(0), AssistantAttachments::FileNameRole).toString(), u"notes.md"_s);
        const QString prompt = attachments.promptContext();
        QVERIFY(prompt.contains(u"Budget notes\nprivate entry"_s));
        QVERIFY(prompt.contains(u"notes.md"_s));
        QVERIFY(!prompt.contains(directory.path()));
        QVERIFY(!attachments.transcriptSummary().contains(u"private entry"_s));
        QVERIFY(attachments.transcriptSummary().contains(u"notes.md"_s));
    }

    void rejectsUnsupportedAndInvalidText()
    {
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        const QString image = directory.filePath(u"image.png"_s);
        const QString invalid = directory.filePath(u"invalid.txt"_s);
        QVERIFY(writeFile(image, "not actually an image"));
        QVERIFY(writeFile(invalid, QByteArray::fromHex("fffe00")));

        AssistantAttachments attachments;
        QVERIFY(!attachments.addFile(QUrl::fromLocalFile(image)));
        QVERIFY(!attachments.error().isEmpty());
        QVERIFY(!attachments.addFile(QUrl::fromLocalFile(invalid)));
        QCOMPARE(attachments.count(), 0);
        QVERIFY(!attachments.addFile(QUrl(u"https://example.invalid/doc.txt"_s)));
    }

    void enforcesPerFileAndTotalLimits()
    {
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        const QByteArray firstPart(200 * 1024, 'x');
        const QByteArray secondPart(200 * 1024, 'y');
        const QByteArray totalOverflow(120 * 1024, 'z');
        const QString first = directory.filePath(u"first.txt"_s);
        const QString second = directory.filePath(u"second.txt"_s);
        const QString third = directory.filePath(u"third.txt"_s);
        QVERIFY(writeFile(first, firstPart));
        QVERIFY(writeFile(second, secondPart));
        QVERIFY(writeFile(third, totalOverflow));

        AssistantAttachments attachments;
        QVERIFY(attachments.addFile(QUrl::fromLocalFile(first)));
        QVERIFY(attachments.addFile(QUrl::fromLocalFile(second)));
        QVERIFY(!attachments.addFile(QUrl::fromLocalFile(third)));
        QCOMPARE(attachments.count(), 2);

        const QString large = directory.filePath(u"large.md"_s);
        QVERIFY(writeFile(large, QByteArray(256 * 1024 + 1, 'x')));
        QVERIFY(!attachments.addFile(QUrl::fromLocalFile(large)));
        attachments.remove(0);
        attachments.remove(0);
        QCOMPARE(attachments.count(), 0);
        attachments.clear();
        QVERIFY(attachments.error().isEmpty());
    }
};

QTEST_GUILESS_MAIN(AssistantAttachmentsTest)
#include "assistantattachmentstest.moc"
