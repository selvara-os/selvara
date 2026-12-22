// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "quicklookbackend.h"

#include <QCryptographicHash>
#include <QDir>
#include <QImage>
#include <QStandardPaths>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QTextDocument>

// The files Quick Look moves through, and that nothing of a look is left
// after it: the view inside Files lives as long as its window.
class BackendTest : public QObject
{
    Q_OBJECT

private:
    QTemporaryDir m_dir;
    QString path(const QString &name) const
    {
        return m_dir.filePath(name);
    }
    void write(const QString &name, const QByteArray &data)
    {
        QFile file(path(name));
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(data);
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_dir.isValid());
        write(QStringLiteral("b.txt"), "second\n");
        write(QStringLiteral("a.txt"), "first\n");
        QVERIFY(QDir(m_dir.path()).mkdir(QStringLiteral("folder")));
    }

    void movesInTheGivenOrder()
    {
        QuickLookBackend backend;
        QSignalSpy selected(&backend, &QuickLookBackend::selected);
        backend.setFiles({path(QStringLiteral("b.txt")), path(QStringLiteral("folder")), path(QStringLiteral("a.txt"))}, path(QStringLiteral("b.txt")));
        QCOMPARE(backend.kind(), QStringLiteral("text"));
        QCOMPARE(backend.text(), QStringLiteral("second\n"));
        QCOMPARE(backend.count(), 3);
        backend.previous();
        QCOMPARE(backend.position(), 1);
        backend.next();
        QCOMPARE(backend.kind(), QStringLiteral("folder"));
        QTRY_COMPARE(backend.details(), QStringLiteral("Empty folder"));
        backend.next();
        backend.next();
        QCOMPARE(backend.path(), path(QStringLiteral("a.txt")));
        QCOMPARE(selected.count(), 3);
        QCOMPARE(selected.last().at(0).toString(), path(QStringLiteral("a.txt")));
    }

    void aVideoShowsItsThumbnailAtOnce()
    {
        QStandardPaths::setTestModeEnabled(true);
        write(QStringLiteral("clip.mp4"), "not really a video");
        const QByteArray uri = QUrl::fromLocalFile(path(QStringLiteral("clip.mp4"))).toEncoded();
        const QString folder = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + QStringLiteral("/thumbnails/large");
        QVERIFY(QDir().mkpath(folder));
        const QString thumbnail = folder + QLatin1Char('/') + QString::fromLatin1(QCryptographicHash::hash(uri, QCryptographicHash::Md5).toHex()) + QStringLiteral(".png");
        QImage picture(256, 128, QImage::Format_RGB32);
        picture.fill(Qt::black);
        QVERIFY(picture.save(thumbnail));
        QuickLookBackend backend;
        backend.setFiles({}, path(QStringLiteral("clip.mp4")));
        QCOMPARE(backend.kind(), QStringLiteral("video"));
        QCOMPARE(backend.poster(), QUrl::fromLocalFile(thumbnail));
        QCOMPARE(backend.contentAspect(), 2.0);
        backend.clear();
        QVERIFY(backend.poster().isEmpty());
        QVERIFY(QFile::remove(thumbnail));
        QVERIFY(QFile::remove(path(QStringLiteral("clip.mp4"))));
        QStandardPaths::setTestModeEnabled(false);
    }

    void leavesNothingAfterClear()
    {
        QuickLookBackend backend;
        backend.setFiles({}, path(QStringLiteral("folder")));
        backend.clear();
        QCOMPARE(backend.count(), 0);
        QCOMPARE(backend.position(), 0);
        QVERIFY(backend.path().isEmpty());
        QVERIFY(backend.kind().isEmpty());
        QVERIFY(backend.text().isEmpty());
        // The folder measured for the look that ended does not come back.
        QTest::qWait(200);
        QVERIFY(backend.details().isEmpty());
        backend.next();
        backend.previous();
        QVERIFY(backend.path().isEmpty());
        QVERIFY(backend.neighbourPicture(1).isEmpty());
    }

    void frameDriverVariableIsTakenBack()
    {
        const char *variable = "@DISTRO_ID@_NO_FRAME_DRIVER";
        qunsetenv(variable);
        QuickLookBackend backend;
        backend.holdFrameDriver(true);
        QVERIFY(qEnvironmentVariableIsSet(variable));
        backend.clear();
        QVERIFY(!qEnvironmentVariableIsSet(variable));
        // A value the session set stays.
        qputenv(variable, "1");
        backend.holdFrameDriver(true);
        backend.clear();
        QVERIFY(qEnvironmentVariableIsSet(variable));
        qunsetenv(variable);
    }
};

QTEST_MAIN(BackendTest)

#include "backendtest.moc"
