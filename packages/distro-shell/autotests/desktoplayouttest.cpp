/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "desktoplayout.h"

#include <QLocale>
#include <QTemporaryDir>
#include <QTimeZone>
#include <QtTest>

using namespace Qt::StringLiterals;

namespace
{
QCollator englishCollator()
{
    QCollator collator(QLocale(QLocale::English, QLocale::UnitedStates));
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    return collator;
}

DesktopLayout::Item item(const QString &name, const QString &kind, const QString &typeName = QString(), qint64 size = 0, int day = 1)
{
    return {name, name, kind, typeName, size, QDateTime(QDate(2026, 11, day), QTime(12, 0), QTimeZone::UTC)};
}

// The same icons for every order.
QList<DesktopLayout::Item> icons()
{
    return {
        item(u"Trash"_s, u"trash"_s),
        item(u"photo 10.png"_s, u"file"_s, u"PNG image"_s, 300, 2),
        item(u"Photo 2.png"_s, u"file"_s, u"PNG image"_s, 900, 5),
        item(u"Work"_s, u"folder"_s, u"Folder"_s, 4096, 3),
        item(u"USB"_s, u"disk"_s),
        item(u"notes.txt"_s, u"file"_s, u"Plain text document"_s, 10, 9),
        item(u"Home"_s, u"home"_s),
    };
}

void writeFile(const QString &path)
{
    QFile file(path);
    QVERIFY(file.open(QIODevice::WriteOnly));
    file.write("[Desktop Entry]\nType=Application\nName=Test\nExec=true\n");
}
}

class DesktopLayoutTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void sorting_data()
    {
        QTest::addColumn<QString>("sortBy");
        QTest::addColumn<QStringList>("expected");

        // Home and the drives first, folders before files, the Trash last.
        QTest::newRow("name") << u"name"_s
                              << QStringList{u"Home"_s, u"USB"_s, u"Work"_s, u"notes.txt"_s, u"Photo 2.png"_s, u"photo 10.png"_s, u"Trash"_s};
        QTest::newRow("newest first") << u"modified"_s
                                      << QStringList{u"Home"_s, u"USB"_s, u"Work"_s, u"notes.txt"_s, u"Photo 2.png"_s, u"photo 10.png"_s, u"Trash"_s};
        QTest::newRow("type") << u"type"_s
                              << QStringList{u"Home"_s, u"USB"_s, u"Work"_s, u"notes.txt"_s, u"Photo 2.png"_s, u"photo 10.png"_s, u"Trash"_s};
        QTest::newRow("largest first") << u"size"_s
                                       << QStringList{u"Home"_s, u"USB"_s, u"Work"_s, u"Photo 2.png"_s, u"photo 10.png"_s, u"notes.txt"_s, u"Trash"_s};
    }

    void sorting()
    {
        QFETCH(QString, sortBy);
        QFETCH(QStringList, expected);
        QCOMPARE(DesktopLayout::sorted(icons(), sortBy, englishCollator()), expected);
    }

    void dateAndTypeComeBeforeTheName()
    {
        const QList<DesktopLayout::Item> list = {
            item(u"a"_s, u"file"_s, u"Zip archive"_s, 1, 1),
            item(u"b"_s, u"file"_s, u"Audio"_s, 1, 8),
        };
        QCOMPARE(DesktopLayout::sorted(list, u"name"_s, englishCollator()), (QStringList{u"a"_s, u"b"_s}));
        QCOMPARE(DesktopLayout::sorted(list, u"modified"_s, englishCollator()), (QStringList{u"b"_s, u"a"_s}));
        QCOMPARE(DesktopLayout::sorted(list, u"type"_s, englishCollator()), (QStringList{u"b"_s, u"a"_s}));
    }

    void newIconsFillTheRightColumnFirst()
    {
        QStringList toSave;
        const auto cells = DesktopLayout::place({u"a"_s, u"b"_s, u"c"_s}, {}, 4, 2, &toSave);
        QCOMPARE(cells.value(u"a"_s), QPoint(0, 0));
        QCOMPARE(cells.value(u"b"_s), QPoint(0, 1));
        QCOMPARE(cells.value(u"c"_s), QPoint(1, 0));
        QCOMPARE(toSave, (QStringList{u"a"_s, u"b"_s, u"c"_s}));
    }

    void savedPlacesStayAndNewIconsTakeFreeCells()
    {
        const QHash<QString, QPoint> saved = {{u"b"_s, QPoint(0, 0)}, {u"c"_s, QPoint(3, 1)}};
        QStringList toSave;
        const auto cells = DesktopLayout::place({u"a"_s, u"b"_s, u"c"_s}, saved, 4, 2, &toSave);
        QCOMPARE(cells.value(u"b"_s), QPoint(0, 0));
        QCOMPARE(cells.value(u"c"_s), QPoint(3, 1));
        QCOMPARE(cells.value(u"a"_s), QPoint(0, 1));
        QCOMPARE(toSave, QStringList{u"a"_s});
    }

    void aPlaceOffASmallerScreenIsNotForgotten()
    {
        const QHash<QString, QPoint> saved = {{u"a"_s, QPoint(9, 5)}};
        QStringList toSave;
        const auto cells = DesktopLayout::place({u"a"_s}, saved, 4, 2, &toSave);
        QCOMPARE(cells.value(u"a"_s), QPoint(0, 0));
        QVERIFY(toSave.isEmpty());
    }

    void aFullGridGoesOnPastItsEdgeWithoutSaving()
    {
        QStringList toSave;
        const auto cells = DesktopLayout::place({u"a"_s, u"b"_s, u"c"_s}, {}, 1, 2, &toSave);
        QCOMPARE(cells.value(u"c"_s), QPoint(1, 0));
        QCOMPARE(toSave, (QStringList{u"a"_s, u"b"_s}));
    }

    void oneIconOnAnotherSwapsThem()
    {
        const QHash<QString, QPoint> cells = {{u"a"_s, QPoint(0, 0)}, {u"b"_s, QPoint(2, 1)}};
        const auto changes = DesktopLayout::moved(cells, {u"a"_s}, u"a"_s, QPoint(2, 1), 4, 4);
        QCOMPARE(changes.size(), 2);
        QCOMPARE(changes.value(u"a"_s), QPoint(2, 1));
        QCOMPARE(changes.value(u"b"_s), QPoint(0, 0));
    }

    void severalIconsKeepTheirShape()
    {
        const QHash<QString, QPoint> cells = {{u"a"_s, QPoint(0, 0)}, {u"b"_s, QPoint(0, 1)}, {u"c"_s, QPoint(2, 3)}};
        const auto changes = DesktopLayout::moved(cells, {u"a"_s, u"b"_s}, u"b"_s, QPoint(1, 2), 4, 4);
        QCOMPARE(changes.value(u"a"_s), QPoint(1, 1));
        QCOMPARE(changes.value(u"b"_s), QPoint(1, 2));
        QVERIFY(!changes.contains(u"c"_s));
    }

    void severalIconsNeverLandOnAnother()
    {
        const QHash<QString, QPoint> cells = {{u"a"_s, QPoint(0, 0)}, {u"b"_s, QPoint(0, 1)}, {u"c"_s, QPoint(2, 0)}};
        const auto changes = DesktopLayout::moved(cells, {u"a"_s, u"b"_s}, u"a"_s, QPoint(2, 0), 4, 4);
        QVERIFY(!changes.contains(u"c"_s));
        QSet<quint64> taken{DesktopLayout::cellKey(cells.value(u"c"_s))};
        for (const QString &id : {u"a"_s, u"b"_s}) {
            const QPoint cell = changes.value(id, cells.value(id));
            QVERIFY(DesktopLayout::fits(cell, 4, 4));
            QVERIFY(!taken.contains(DesktopLayout::cellKey(cell)));
            taken.insert(DesktopLayout::cellKey(cell));
        }
    }

    void aDropOutsideTheGridMovesNothing()
    {
        const QHash<QString, QPoint> cells = {{u"a"_s, QPoint(0, 0)}};
        QVERIFY(DesktopLayout::moved(cells, {u"a"_s}, u"a"_s, QPoint(4, 0), 4, 4).isEmpty());
        QVERIFY(DesktopLayout::moved(cells, {u"a"_s}, u"a"_s, QPoint(0, 0), 4, 4).isEmpty());
    }

    void trashCanBeMovedAndItsPlaceRestored()
    {
        const QList<DesktopLayout::Item> items{item(u"Trash"_s, u"trash"_s), item(u"Home"_s, u"home"_s)};
        const QStringList ordered{u"Home"_s, u"Trash"_s};
        auto fixed = DesktopLayout::fixedCells(items, ordered, 5);
        const auto initial = DesktopLayout::place(ordered, {}, 4, 5, nullptr, fixed);
        QCOMPARE(initial.value(u"Trash"_s), QPoint(0, 4));
        const auto changes = DesktopLayout::moved(initial, {u"Trash"_s}, u"Trash"_s, QPoint(2, 2), 4, 5, {u"Home"_s});
        QCOMPARE(changes.value(u"Trash"_s), QPoint(2, 2));
        fixed.remove(u"Trash"_s);
        const auto restored = DesktopLayout::place(ordered, changes, 4, 5, nullptr, fixed);
        QCOMPARE(restored.value(u"Trash"_s), QPoint(2, 2));
    }

    void systemPlacesKeepFixedCells()
    {
        const QList<DesktopLayout::Item> items{item(u"Trash"_s, u"trash"_s), item(u"Home"_s, u"home"_s), item(u"Disk"_s, u"disk"_s)};
        const QStringList ordered{u"Home"_s, u"Disk"_s, u"a"_s, u"Trash"_s};
        QList<DesktopLayout::Item> all = items;
        const auto fixed = DesktopLayout::fixedCells(all, ordered, 5);
        QCOMPARE(fixed.value(u"Home"_s), QPoint(0, 0));
        QCOMPARE(fixed.value(u"Disk"_s), QPoint(0, 1));
        QCOMPARE(fixed.value(u"Trash"_s), QPoint(0, 4));
        // A file saved on a fixed cell moves off it; the saved places of the
        // system places count for nothing.
        const QHash<QString, QPoint> saved{{u"a"_s, QPoint(0, 4)}, {u"Home"_s, QPoint(2, 2)}};
        const auto cells = DesktopLayout::place(ordered, saved, 4, 5, nullptr, fixed);
        QCOMPARE(cells.value(u"Home"_s), QPoint(0, 0));
        QCOMPARE(cells.value(u"a"_s), QPoint(0, 2));
        const QSet<QString> still{u"Home"_s, u"Disk"_s, u"Trash"_s};
        // They cannot be dragged, and a file dropped on one lands beside it.
        QVERIFY(DesktopLayout::moved(cells, {u"Trash"_s}, u"Trash"_s, QPoint(2, 2), 4, 5, still).isEmpty());
        const auto changes = DesktopLayout::moved(cells, {u"a"_s}, u"a"_s, QPoint(0, 4), 4, 5, still);
        QVERIFY(!changes.contains(u"Trash"_s));
        QCOMPARE(changes.value(u"a"_s), QPoint(0, 3));
    }

    void theArrowKeysFollowTheScreen()
    {
        // Column 0 is the rightmost.
        const QHash<QString, QPoint> cells = {{u"top"_s, QPoint(0, 0)},
                                              {u"below"_s, QPoint(0, 3)},
                                              {u"left"_s, QPoint(2, 0)},
                                              {u"lowLeft"_s, QPoint(1, 2)}};
        using DesktopLayout::Direction;
        QCOMPARE(DesktopLayout::neighbour(cells, u"top"_s, Direction::Down), u"below"_s);
        QCOMPARE(DesktopLayout::neighbour(cells, u"below"_s, Direction::Up), u"top"_s);
        // The same row first, even when another column is nearer.
        QCOMPARE(DesktopLayout::neighbour(cells, u"top"_s, Direction::Left), u"left"_s);
        QCOMPARE(DesktopLayout::neighbour(cells, u"left"_s, Direction::Right), u"top"_s);
        QCOMPARE(DesktopLayout::neighbour(cells, u"top"_s, Direction::Right), QString());
        QCOMPARE(DesktopLayout::visualOrder(cells), (QStringList{u"top"_s, u"below"_s, u"lowLeft"_s, u"left"_s}));
    }

    void renamingSelectsTheNameWithoutItsExtension()
    {
        QCOMPARE(DesktopLayout::renameSelectionLength(u"notes.txt"_s, false), 5);
        QCOMPARE(DesktopLayout::renameSelectionLength(u"backup.tar.gz"_s, false), 6);
        QCOMPARE(DesktopLayout::renameSelectionLength(u"Makefile"_s, false), 8);
        QCOMPARE(DesktopLayout::renameSelectionLength(u"2026.11 photos"_s, true), 14);
    }

    // Only what leads into an applications folder is an installed
    // application, which opens without a question.
    void onlyLinksToInstalledApplicationsAreApplications()
    {
        QTemporaryDir root;
        QVERIFY(root.isValid());
        const QDir dir(root.path());
        for (const QString &folder : {u"apps/kde"_s, u"exports"_s, u"flatpak"_s, u"downloads"_s, u"desktop"_s}) {
            QVERIFY(dir.mkpath(folder));
        }
        const QStringList applications = {dir.filePath(u"apps"_s), dir.filePath(u"exports"_s)};
        writeFile(dir.filePath(u"apps/one.desktop"_s));
        writeFile(dir.filePath(u"apps/kde/two.desktop"_s));
        writeFile(dir.filePath(u"flatpak/three.desktop"_s));
        writeFile(dir.filePath(u"downloads/evil.desktop"_s));
        writeFile(dir.filePath(u"desktop/copy.desktop"_s));

        QVERIFY(QFile::link(dir.filePath(u"apps/one.desktop"_s), dir.filePath(u"desktop/one.desktop"_s)));
        QVERIFY(QFile::link(dir.filePath(u"apps/kde/two.desktop"_s), dir.filePath(u"desktop/two.desktop"_s)));
        // As Flatpak exports its entries: a link that leaves the folder.
        QVERIFY(QFile::link(dir.filePath(u"flatpak/three.desktop"_s), dir.filePath(u"exports/three.desktop"_s)));
        QVERIFY(QFile::link(dir.filePath(u"exports/three.desktop"_s), dir.filePath(u"desktop/three.desktop"_s)));
        QVERIFY(QFile::link(dir.filePath(u"downloads/evil.desktop"_s), dir.filePath(u"desktop/evil.desktop"_s)));
        QVERIFY(QFile::link(dir.filePath(u"apps/gone.desktop"_s), dir.filePath(u"desktop/gone.desktop"_s)));

        const auto resolve = [&](const QString &name) {
            return DesktopLayout::installedApplication(dir.filePath(u"desktop/"_s + name), applications);
        };
        QCOMPARE(resolve(u"one.desktop"_s), dir.filePath(u"apps/one.desktop"_s));
        QCOMPARE(resolve(u"two.desktop"_s), dir.filePath(u"apps/kde/two.desktop"_s));
        QCOMPARE(resolve(u"three.desktop"_s), dir.filePath(u"exports/three.desktop"_s));
        QCOMPARE(resolve(u"evil.desktop"_s), QString());
        QCOMPARE(resolve(u"copy.desktop"_s), QString());
        QCOMPARE(resolve(u"gone.desktop"_s), QString());

        QCOMPARE(DesktopLayout::desktopFileId(dir.filePath(u"apps/one.desktop"_s), applications), u"one.desktop"_s);
        QCOMPARE(DesktopLayout::desktopFileId(dir.filePath(u"apps/kde/two.desktop"_s), applications), u"kde-two.desktop"_s);
    }
};

QTEST_GUILESS_MAIN(DesktopLayoutTest)
#include "desktoplayouttest.moc"
