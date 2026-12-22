/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "desktopmodel.h"

#include <KDirLister>

#include <QApplication>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QtTest>

#include <memory>

#include <unistd.h>

using namespace Qt::StringLiterals;

namespace
{
QString desktopPath(const QString &name = QString())
{
    return QStandardPaths::writableLocation(QStandardPaths::DesktopLocation) + u"/"_s + name;
}

QString dataPath(const QString &name)
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/"_s + name;
}

void writeFile(const QString &path, const QByteArray &content = "text\n")
{
    QDir().mkpath(QFileInfo(path).path());
    QFile file(path);
    QVERIFY(file.open(QIODevice::WriteOnly));
    file.write(content);
}

// The model as the desktop surface sets it up.
std::unique_ptr<DesktopModel> desktopOn(const QString &screen)
{
    auto model = std::make_unique<DesktopModel>();
    model->setRows(6);
    model->setColumns(8);
    model->setScreenName(screen);
    return model;
}

QPoint cellOf(const DesktopModel &model, const QString &id)
{
    const QVariantMap entry = model.entry(id);
    return QPoint(entry.value(u"column"_s, -1).toInt(), entry.value(u"cellRow"_s, -1).toInt());
}

bool has(const DesktopModel &model, const QString &id)
{
    return !model.entry(id).isEmpty();
}
}

class DesktopModelTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void init()
    {
        // The folder itself stays: KIO keeps the listing of a folder it has
        // shown, and stops watching one that was removed.
        QVERIFY(QDir().mkpath(desktopPath()));
        const QFileInfoList left = QDir(desktopPath()).entryInfoList(QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot);
        for (const QFileInfo &item : left) {
            if (item.isDir() && !item.isSymLink()) {
                QVERIFY(QDir(item.filePath()).removeRecursively());
            } else {
                QVERIFY(QFile::remove(item.filePath()));
            }
        }
        QDir(dataPath(u"Trash"_s)).removeRecursively();
        QFile::remove(dataPath(u"@DISTRO_ID@/desktop"_s));
        writeFile(desktopPath(u"b.txt"_s));
        writeFile(desktopPath(u"a.txt"_s));
        QVERIFY(QDir().mkpath(desktopPath(u"Work"_s)));
        // One test must not see the files of the one before it.
        KDirLister lister;
        QSignalSpy listed(&lister, &KCoreDirLister::completed);
        lister.openUrl(QUrl::fromLocalFile(desktopPath()), KDirLister::Reload);
        QVERIFY(listed.wait());
    }

    void whatTheDesktopShows()
    {
        writeFile(desktopPath(u".secret"_s));
        writeFile(desktopPath(u"hidden.desktop"_s), "[Desktop Entry]\nType=Application\nName=Hidden\nExec=true\nHidden=true\n");
        // Downloaded, not trusted: shown as the file it is.
        writeFile(desktopPath(u"download.desktop"_s), "[Desktop Entry]\nType=Application\nName=Holiday photo\nExec=true\n");
        // The build runs the tests as root, and KDE trusts every file of
        // root's: the download belongs to somebody else.
        if (geteuid() == 0) {
            QCOMPARE(chown(QFile::encodeName(desktopPath(u"download.desktop"_s)).constData(), 65534, 65534), 0);
        }
        const QString installed = dataPath(u"applications/org.example.App.desktop"_s);
        writeFile(installed, "[Desktop Entry]\nType=Application\nName=Example App\nIcon=example\nExec=true\n");
        QVERIFY(QFile::link(installed, desktopPath(u"org.example.App.desktop"_s)));

        const auto model = desktopOn(u"eDP-1"_s);
        QTRY_VERIFY(has(*model, u"file:a.txt"_s) && has(*model, u"file:org.example.App.desktop"_s)
                    && has(*model, u"file:download.desktop"_s));
        QCOMPARE(model->rowCount(), 6);
        QVERIFY(!has(*model, u"file:.secret"_s));
        QVERIFY(!has(*model, u"file:hidden.desktop"_s));
        // The Trash is shown by default, Home is not.
        QVERIFY(has(*model, u"trash"_s));
        QVERIFY(!has(*model, u"home"_s));
        QCOMPARE(model->entry(u"file:Work"_s).value(u"kind"_s).toString(), u"folder"_s);

        const QVariantMap application = model->entry(u"file:org.example.App.desktop"_s);
        QCOMPARE(application.value(u"kind"_s).toString(), u"app"_s);
        QCOMPARE(application.value(u"name"_s).toString(), u"Example App"_s);
        QCOMPARE(application.value(u"iconName"_s).toString(), u"example"_s);
        QCOMPARE(application.value(u"canRename"_s).toBool(), false);

        const QVariantMap download = model->entry(u"file:download.desktop"_s);
        QCOMPARE(download.value(u"kind"_s).toString(), u"file"_s);
        QCOMPARE(download.value(u"name"_s).toString(), u"download.desktop"_s);

        // An installed application is asked for, not run by the model.
        QSignalSpy launch(model.get(), &DesktopModel::launchRequested);
        model->open({u"file:org.example.App.desktop"_s});
        QCOMPARE(launch.count(), 1);
        QCOMPARE(launch.first().at(0).toString(), u"org.example.App.desktop"_s);

        // Only files of the Desktop folder can go to the Trash.
        QCOMPARE(model->fileUrls({u"trash"_s, u"file:a.txt"_s}),
                 QStringList{QUrl::fromLocalFile(desktopPath(u"a.txt"_s)).toString()});

        model->setShowTrash(false);
        model->setShowHome(true);
        QTRY_VERIFY(has(*model, u"home"_s));
        QVERIFY(!has(*model, u"trash"_s));

        model->setShowIcons(false);
        QTRY_COMPARE(model->rowCount(), 0);
        model->setShowIcons(true);
        QTRY_VERIFY(has(*model, u"file:a.txt"_s));
    }

    void iconsStartInTheOrderOfSortBy()
    {
        const auto model = desktopOn(u"eDP-1"_s);
        QTRY_VERIFY(has(*model, u"file:b.txt"_s));
        QCOMPARE(model->orderedIds(), (QStringList{u"file:Work"_s, u"file:a.txt"_s, u"file:b.txt"_s, u"trash"_s}));
        QCOMPARE(cellOf(*model, u"file:Work"_s), QPoint(0, 0));
        QCOMPARE(model->idsBetween(u"file:b.txt"_s, u"file:a.txt"_s), (QStringList{u"file:a.txt"_s, u"file:b.txt"_s}));
        QCOMPARE(model->idStartingWith(u"b"_s, u"file:Work"_s), u"file:b.txt"_s);
        QCOMPARE(model->neighbourOf(u"file:Work"_s, Qt::Key_Down), u"file:a.txt"_s);
        QCOMPARE(model->idForUrl(QUrl::fromLocalFile(desktopPath(u"Work/"_s))), u"file:Work"_s);
    }

    void placesAreKeptForEachScreen()
    {
        {
            const auto model = desktopOn(u"eDP-1"_s);
            QTRY_VERIFY(has(*model, u"file:b.txt"_s));
            model->move(u"file:a.txt"_s, {u"file:a.txt"_s}, 3, 4);
            QCOMPARE(cellOf(*model, u"file:a.txt"_s), QPoint(3, 4));
        }
        {
            const auto model = desktopOn(u"eDP-1"_s);
            QTRY_VERIFY(has(*model, u"file:b.txt"_s));
            QCOMPARE(cellOf(*model, u"file:a.txt"_s), QPoint(3, 4));
        }
        const auto other = desktopOn(u"HDMI-A-1"_s);
        QTRY_VERIFY(has(*other, u"file:b.txt"_s));
        QCOMPARE(cellOf(*other, u"file:a.txt"_s), QPoint(0, 1));
    }

    void newFilesTakeFreeCellsAndArrangeSortsAgain()
    {
        const auto model = desktopOn(u"eDP-1"_s);
        QTRY_VERIFY(has(*model, u"file:b.txt"_s));
        const QPoint before = cellOf(*model, u"file:a.txt"_s);
        // Sorts before everything, and still moves nothing.
        writeFile(desktopPath(u"0.txt"_s));
        QTRY_VERIFY(has(*model, u"file:0.txt"_s));
        QCOMPARE(cellOf(*model, u"file:a.txt"_s), before);
        QCOMPARE(cellOf(*model, u"file:0.txt"_s), QPoint(0, 3));
        // The Trash stays in the bottom cell.
        QCOMPARE(cellOf(*model, u"trash"_s), QPoint(0, 5));

        model->move(u"file:b.txt"_s, {u"file:b.txt"_s}, 5, 5);
        model->arrange();
        QCOMPARE(model->orderedIds(),
                 (QStringList{u"file:Work"_s, u"file:0.txt"_s, u"file:a.txt"_s, u"file:b.txt"_s, u"trash"_s}));
        QCOMPARE(cellOf(*model, u"file:b.txt"_s), QPoint(0, 3));
    }

    void aDroppedFileGoesWhereItWasLetGo()
    {
        const auto model = desktopOn(u"eDP-1"_s);
        QTRY_VERIFY(has(*model, u"file:b.txt"_s));
        model->expectFiles({QUrl::fromLocalFile(u"/somewhere/new.txt"_s).toString()}, 4, 2);
        writeFile(desktopPath(u"new.txt"_s));
        QTRY_VERIFY(has(*model, u"file:new.txt"_s));
        QCOMPARE(cellOf(*model, u"file:new.txt"_s), QPoint(4, 2));
    }

    void aRenamedFileKeepsItsPlace()
    {
        const auto model = desktopOn(u"eDP-1"_s);
        QTRY_VERIFY(has(*model, u"file:b.txt"_s));
        model->move(u"file:a.txt"_s, {u"file:a.txt"_s}, 3, 4);
        QSignalSpy changed(model.get(), &DesktopModel::idChanged);
        model->expectRename(QUrl::fromLocalFile(desktopPath(u"a.txt"_s)), QUrl::fromLocalFile(desktopPath(u"z.txt"_s)));
        QVERIFY(QFile::rename(desktopPath(u"a.txt"_s), desktopPath(u"z.txt"_s)));
        QTRY_VERIFY(has(*model, u"file:z.txt"_s) && !has(*model, u"file:a.txt"_s));
        QTRY_COMPARE(cellOf(*model, u"file:z.txt"_s), QPoint(3, 4));
        QVERIFY(!changed.isEmpty());
    }

    void nothingIsLaidOutBeforeTheScreenHasASize()
    {
        DesktopModel model;
        model.setScreenName(u"eDP-1"_s);
        QTest::qWait(500);
        QCOMPARE(model.rowCount(), 0);
        QVERIFY(!QFileInfo::exists(dataPath(u"@DISTRO_ID@/desktop"_s)));
    }

    void theTrashShowsWhetherItHoldsSomething()
    {
        const auto model = desktopOn(u"eDP-1"_s);
        QTRY_VERIFY(has(*model, u"trash"_s));
        QVERIFY(model->trashEmpty());
        QCOMPARE(model->entry(u"trash"_s).value(u"iconName"_s).toString(), u"user-trash"_s);
        writeFile(dataPath(u"Trash/files/old.txt"_s));
        model->refresh();
        QTRY_VERIFY(!model->trashEmpty());
        QCOMPARE(model->entry(u"trash"_s).value(u"iconName"_s).toString(), u"user-trash-full"_s);
    }
};

// A home of the test's own, set before anything asks where the folders are.
int main(int argc, char **argv)
{
    QTemporaryDir home;
    if (!home.isValid()) {
        return 1;
    }
    qputenv("HOME", home.path().toUtf8());
    qputenv("XDG_DATA_HOME", (home.path() + u"/data"_s).toUtf8());
    qputenv("XDG_CONFIG_HOME", (home.path() + u"/config"_s).toUtf8());
    qputenv("XDG_CACHE_HOME", (home.path() + u"/cache"_s).toUtf8());
    QApplication app(argc, argv);
    DesktopModelTest test;
    return QTest::qExec(&test, argc, argv);
}

#include "desktopmodeltest.moc"
