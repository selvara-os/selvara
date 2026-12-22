/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "fileshelf.h"

#include <QDir>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

// The files kept on the shelf: local files only, each once, shown by their
// names, removed by row. Without the Temporary program the shelf never
// touches the files themselves; with it, each file is copied to Temporary
// and only the copy is ever deleted (ADR-0929).
class FileShelfTest : public QObject
{
    Q_OBJECT

private:
    // A stand-in for the Temporary program with its JSON interface: it copies
    // into its own folder, and says what it did.
    QString makeProgram(const QString &dir)
    {
        const QString path = dir + u"/temporary"_s;
        // The stand-in is a file of its own; copied where it works.
        if (!QFile::copy(QStringLiteral(QT_TESTCASE_SOURCEDIR "/autotests/data/fake-temporary.sh"), path)) {
            return {};
        }
        QFile::setPermissions(path, QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
        return path;
    }

    static QString original(const QString &dir, const QString &name)
    {
        const QString path = dir + u"/files/"_s + name;
        QDir().mkpath(dir + u"/files"_s);
        QFile file(path);
        file.open(QIODevice::WriteOnly);
        file.write("an invented file\n");
        return path;
    }

private Q_SLOTS:
    void addsLocalFilesOnce()
    {
        FileShelf shelf(nullptr, QString());
        QSignalSpy count(&shelf, &FileShelf::countChanged);
        QVERIFY(shelf.add(QStringLiteral("file:///home/user/Documents/report%20final.pdf")));
        QVERIFY(!shelf.add(QStringLiteral("file:///home/user/Documents/report%20final.pdf")));
        QVERIFY(shelf.add(QStringLiteral("/home/user/notes.txt")));
        QCOMPARE(shelf.count(), 2);
        QCOMPARE(count.count(), 2);
    }

    void rejectsRemoteAddresses()
    {
        FileShelf shelf(nullptr, QString());
        QVERIFY(!shelf.add(QStringLiteral("https://example.org/file.pdf")));
        QVERIFY(!shelf.add(QString()));
        QCOMPARE(shelf.count(), 0);
    }

    void namesAreDecoded()
    {
        FileShelf shelf(nullptr, QString());
        QVERIFY(shelf.add(QStringLiteral("file:///home/user/report%20final.pdf")));
        const QModelIndex index = shelf.index(0, 0);
        QCOMPARE(shelf.data(index, FileShelf::NameRole).toString(), QStringLiteral("report final.pdf"));
        QCOMPARE(shelf.data(index, FileShelf::UrlRole).toString(), QStringLiteral("file:///home/user/report%20final.pdf"));
    }

    void removeAndClear()
    {
        FileShelf shelf(nullptr, QString());
        shelf.add(QStringLiteral("/tmp/a.txt"));
        shelf.add(QStringLiteral("/tmp/b.txt"));
        shelf.add(QStringLiteral("/tmp/c.txt"));
        shelf.remove(1);
        QCOMPARE(shelf.count(), 2);
        QCOMPARE(shelf.data(shelf.index(1, 0), FileShelf::NameRole).toString(), QStringLiteral("c.txt"));
        shelf.remove(7);
        QCOMPARE(shelf.count(), 2);
        shelf.clear();
        QCOMPARE(shelf.count(), 0);
        QVERIFY(shelf.add(QStringLiteral("/tmp/a.txt")));
    }
    void dropPutsACopyInTemporary()
    {
        QTemporaryDir dir;
        FileShelf shelf(nullptr, makeProgram(dir.path()));
        const QString source = original(dir.path(), u"report final.pdf"_s);
        QVERIFY(shelf.add(source));
        // The copy is made off the main thread of the shell: the row comes
        // when it is done, and the same file is not taken twice meanwhile.
        QVERIFY(!shelf.add(source));
        QTRY_COMPARE(shelf.count(), 1);
        const QString copy = dir.path() + u"/Temporary/report final.pdf"_s;
        QVERIFY(QFile::exists(copy));
        QVERIFY(QFile::exists(source));
        const QModelIndex index = shelf.index(0, 0);
        QCOMPARE(QUrl(shelf.data(index, FileShelf::UrlRole).toString()).toLocalFile(), copy);
        QCOMPARE(shelf.data(index, FileShelf::NameRole).toString(), u"report final.pdf"_s);
        // Once it is listed it is not taken again.
        QVERIFY(!shelf.add(source));
    }

    void removingDeletesOnlyTheCopy()
    {
        QTemporaryDir dir;
        FileShelf shelf(nullptr, makeProgram(dir.path()));
        const QString one = original(dir.path(), u"one.txt"_s);
        const QString two = original(dir.path(), u"two.txt"_s);
        QVERIFY(shelf.add(one));
        QVERIFY(shelf.add(two));
        QTRY_COMPARE(shelf.count(), 2);
        const QString copyOne = dir.path() + u"/Temporary/one.txt"_s;
        const QString copyTwo = dir.path() + u"/Temporary/two.txt"_s;
        shelf.remove(0);
        QCOMPARE(shelf.count(), 1);
        QTRY_VERIFY(!QFile::exists(copyOne));
        QVERIFY(QFile::exists(one));
        QVERIFY(QFile::exists(copyTwo));
        // It can be dropped again once taken off.
        QVERIFY(shelf.add(one));
        QTRY_COMPARE(shelf.count(), 2);
        shelf.clear();
        QCOMPARE(shelf.count(), 0);
        QTRY_VERIFY(!QFile::exists(copyOne) && !QFile::exists(copyTwo));
        QVERIFY(QFile::exists(one) && QFile::exists(two));
    }

    void aCopyThatFailsSaysSo()
    {
        QTemporaryDir dir;
        FileShelf shelf(nullptr, makeProgram(dir.path()));
        QSignalSpy failed(&shelf, &FileShelf::copyFailed);
        QVERIFY(shelf.add(original(dir.path(), u"bad.bin"_s)));
        QTRY_COMPARE(failed.count(), 1);
        QCOMPARE(failed.at(0).at(0).toString(), u"bad.bin"_s);
        QCOMPARE(failed.at(0).at(1).toString(), u"There is not enough free space."_s);
        QCOMPARE(shelf.count(), 0);
        // Another file is not held back by it.
        QVERIFY(shelf.add(original(dir.path(), u"good.bin"_s)));
        QTRY_COMPARE(shelf.count(), 1);
    }

    void aProgramThatIsMissingSaysSo()
    {
        QTemporaryDir dir;
        FileShelf shelf(nullptr, dir.path() + u"/not-there"_s);
        QSignalSpy failed(&shelf, &FileShelf::copyFailed);
        QVERIFY(shelf.add(original(dir.path(), u"a.txt"_s)));
        QTRY_COMPARE(failed.count(), 1);
        QCOMPARE(shelf.count(), 0);
    }
};

QTEST_GUILESS_MAIN(FileShelfTest)
#include "fileshelftest.moc"
