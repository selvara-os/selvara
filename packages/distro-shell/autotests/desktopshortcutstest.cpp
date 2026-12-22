/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "desktopshortcuts.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

// "Add to Desktop" in a home folder of its own: what it makes is a link,
// never a copy; the same link is not made twice; a different thing with the
// same name keeps it.
class DesktopShortcutsTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void initTestCase();
    void init();

    void applicationIsALink();
    void applicationUnderOtherForms();
    void applicationBehindALink();
    void applicationWithItsNameTaken();
    void unknownApplication();
    void entryOutsideTheApplications();
    void fileIsALinkNeverACopy();
    void secondIdenticalLink();
    void renamedLinkCountsAsThere();
    void fileNameCollisions();
    void folderNameCollision();
    void brokenLinkKeepsItsName();
    void fileAlreadyOnTheDesktop();
    void notOnThisComputer();

private:
    QString desktop() const;
    QStringList onDesktop() const;
    QString makeFile(const QString &relative, const QByteArray &content = QByteArrayLiteral("content"));
    QString makeApplication(const QString &relative);

    QTemporaryDir m_home;
};

// A home folder of the test's own: the desktop and the applications are read
// from the environment.
void DesktopShortcutsTest::initTestCase()
{
    QVERIFY(m_home.isValid());
    const QByteArray home = QFile::encodeName(m_home.path());
    qputenv("HOME", home);
    qputenv("XDG_CONFIG_HOME", QByteArray(home + "/.config"));
    qputenv("XDG_DATA_HOME", QByteArray(home + "/.local/share"));
    qputenv("XDG_CACHE_HOME", QByteArray(home + "/.cache"));
    // No notification leaves the test.
    qputenv("DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent");
}

// Every test starts with an empty home.
void DesktopShortcutsTest::init()
{
    // Nothing is touched unless the desktop is the one of this test.
    QVERIFY(desktop().startsWith(m_home.path() + u'/'));
    for (const QString &folder : {u"Desktop"_s, u"Documents"_s, u"Downloads"_s, u"Pictures"_s, u"deploy"_s, u".local/share/applications"_s}) {
        QDir(m_home.path() + u'/' + folder).removeRecursively();
    }
}

QString DesktopShortcutsTest::desktop() const
{
    return QStandardPaths::writableLocation(QStandardPaths::DesktopLocation);
}

QStringList DesktopShortcutsTest::onDesktop() const
{
    return QDir(desktop()).entryList(QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot, QDir::Name);
}

QString DesktopShortcutsTest::makeFile(const QString &relative, const QByteArray &content)
{
    const QString path = m_home.path() + u'/' + relative;
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile file(path);
    if (!file.open(QIODevice::WriteOnly)) {
        return {};
    }
    file.write(content);
    return path;
}

QString DesktopShortcutsTest::makeApplication(const QString &relative)
{
    return makeFile(relative, QByteArrayLiteral("[Desktop Entry]\nType=Application\nName=Shortcut Test\nExec=true\n"));
}

void DesktopShortcutsTest::applicationIsALink()
{
    const QString entry = makeApplication(u".local/share/applications/org.example.shortcuttest.desktop"_s);
    DesktopShortcuts shortcuts;
    QSignalSpy added(&shortcuts, &DesktopShortcuts::added);

    QVERIFY(shortcuts.canAddApplication(u"org.example.shortcuttest.desktop"_s));
    QVERIFY(shortcuts.addApplication(u"org.example.shortcuttest.desktop"_s));

    const QFileInfo link(desktop() + u"/org.example.shortcuttest.desktop"_s);
    QVERIFY(link.isSymLink());
    QCOMPARE(link.symLinkTarget(), entry);
    QCOMPARE(added.count(), 1);
    QCOMPARE(added.first().first().toUrl(), QUrl::fromLocalFile(link.absoluteFilePath()));
}

void DesktopShortcutsTest::applicationUnderOtherForms()
{
    makeApplication(u".local/share/applications/org.example.shortcuttest.desktop"_s);
    DesktopShortcuts shortcuts;

    // A dock launcher's url, then the id without its ending: one link.
    QVERIFY(shortcuts.addApplication(u"applications:org.example.shortcuttest.desktop"_s));
    QVERIFY(shortcuts.addApplication(u"org.example.shortcuttest"_s));
    QCOMPARE(onDesktop(), QStringList{u"org.example.shortcuttest.desktop"_s});
}

void DesktopShortcutsTest::applicationBehindALink()
{
    // As Flatpak exports its entries: the applications folder holds a link.
    const QString real = makeApplication(u"deploy/org.example.linkedtest.desktop"_s);
    const QString exported = m_home.path() + u"/.local/share/applications/org.example.linkedtest.desktop"_s;
    QVERIFY(QDir().mkpath(QFileInfo(exported).absolutePath()));
    QVERIFY(QFile::link(real, exported));
    DesktopShortcuts shortcuts;

    QVERIFY(shortcuts.addApplication(u"org.example.linkedtest.desktop"_s));
    QVERIFY(shortcuts.addApplication(u"org.example.linkedtest.desktop"_s));

    QCOMPARE(onDesktop(), QStringList{u"org.example.linkedtest.desktop"_s});
    QCOMPARE(QFileInfo(desktop() + u"/org.example.linkedtest.desktop"_s).symLinkTarget(), exported);
}

void DesktopShortcutsTest::applicationWithItsNameTaken()
{
    const QString entry = makeApplication(u".local/share/applications/org.example.shortcuttest.desktop"_s);
    const QString own = makeFile(u"Desktop/org.example.shortcuttest.desktop"_s, "mine");
    DesktopShortcuts shortcuts;

    QVERIFY(shortcuts.addApplication(u"org.example.shortcuttest.desktop"_s));

    QCOMPARE(QFileInfo(desktop() + u"/org.example.shortcuttest (2).desktop"_s).symLinkTarget(), entry);
    QFile kept(own);
    QVERIFY(kept.open(QIODevice::ReadOnly));
    QCOMPARE(kept.readAll(), QByteArray("mine"));
}

void DesktopShortcutsTest::unknownApplication()
{
    DesktopShortcuts shortcuts;
    QSignalSpy failed(&shortcuts, &DesktopShortcuts::failed);

    QVERIFY(!shortcuts.canAddApplication(QString()));
    QVERIFY(!shortcuts.canAddApplication(u"org.example.not-installed.desktop"_s));
    QVERIFY(!shortcuts.addApplication(u"org.example.not-installed.desktop"_s));

    QCOMPARE(failed.count(), 1);
    QVERIFY(onDesktop().isEmpty());
}

void DesktopShortcutsTest::entryOutsideTheApplications()
{
    // A downloaded desktop entry is not an installed application.
    const QString downloaded = makeApplication(u"Downloads/downloaded.desktop"_s);
    DesktopShortcuts shortcuts;

    QVERIFY(!shortcuts.canAddApplication(downloaded));
    QVERIFY(!shortcuts.addApplication(downloaded));
    QVERIFY(onDesktop().isEmpty());
}

void DesktopShortcutsTest::fileIsALinkNeverACopy()
{
    const QString file = makeFile(u"Documents/notes.txt"_s);
    DesktopShortcuts shortcuts;

    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(file)));

    const QFileInfo link(desktop() + u"/notes.txt"_s);
    QVERIFY(link.isSymLink());
    QCOMPARE(link.symLinkTarget(), file);
    QCOMPARE(onDesktop(), QStringList{u"notes.txt"_s});
}

void DesktopShortcutsTest::secondIdenticalLink()
{
    const QString file = makeFile(u"Documents/notes.txt"_s);
    const QString folder = m_home.path() + u"/Pictures"_s;
    QVERIFY(QDir().mkpath(folder));
    DesktopShortcuts shortcuts;
    QSignalSpy added(&shortcuts, &DesktopShortcuts::added);

    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(file)));
    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(file)));
    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(folder)));
    // A folder's url may end in a slash.
    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(folder + u'/')));

    QCOMPARE(onDesktop(), (QStringList{u"Pictures"_s, u"notes.txt"_s}));
    QCOMPARE(added.count(), 2);
}

void DesktopShortcutsTest::renamedLinkCountsAsThere()
{
    const QString file = makeFile(u"Documents/notes.txt"_s);
    QVERIFY(QDir().mkpath(desktop()));
    QVERIFY(QFile::link(file, desktop() + u"/My notes"_s));
    DesktopShortcuts shortcuts;

    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(file)));
    QCOMPARE(onDesktop(), QStringList{u"My notes"_s});
}

void DesktopShortcutsTest::fileNameCollisions()
{
    const QString own = makeFile(u"Desktop/notes.txt"_s, "mine");
    const QString first = makeFile(u"Documents/notes.txt"_s, "first");
    const QString second = makeFile(u"Downloads/notes.txt"_s, "second");
    DesktopShortcuts shortcuts;

    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(first)));
    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(second)));
    // Again: its link is there already, under its number.
    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(second)));

    QCOMPARE(onDesktop(), (QStringList{u"notes (2).txt"_s, u"notes (3).txt"_s, u"notes.txt"_s}));
    QCOMPARE(QFileInfo(desktop() + u"/notes (2).txt"_s).symLinkTarget(), first);
    QCOMPARE(QFileInfo(desktop() + u"/notes (3).txt"_s).symLinkTarget(), second);
    QFile kept(own);
    QVERIFY(!QFileInfo(own).isSymLink());
    QVERIFY(kept.open(QIODevice::ReadOnly));
    QCOMPARE(kept.readAll(), QByteArray("mine"));
}

void DesktopShortcutsTest::folderNameCollision()
{
    // A folder's name has no ending to keep: the number comes last.
    QVERIFY(QDir().mkpath(desktop() + u"/Trip.2026"_s));
    const QString folder = m_home.path() + u"/Pictures/Trip.2026"_s;
    QVERIFY(QDir().mkpath(folder));
    DesktopShortcuts shortcuts;

    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(folder)));
    QCOMPARE(QFileInfo(desktop() + u"/Trip.2026 (2)"_s).symLinkTarget(), folder);
}

void DesktopShortcutsTest::brokenLinkKeepsItsName()
{
    const QString file = makeFile(u"Documents/notes.txt"_s);
    QVERIFY(QDir().mkpath(desktop()));
    QVERIFY(QFile::link(m_home.path() + u"/gone.txt"_s, desktop() + u"/notes.txt"_s));
    DesktopShortcuts shortcuts;

    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(file)));
    QCOMPARE(QFileInfo(desktop() + u"/notes (2).txt"_s).symLinkTarget(), file);
}

void DesktopShortcutsTest::fileAlreadyOnTheDesktop()
{
    const QString file = makeFile(u"Desktop/notes.txt"_s);
    DesktopShortcuts shortcuts;
    QSignalSpy added(&shortcuts, &DesktopShortcuts::added);

    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(file)));
    QVERIFY(shortcuts.addFile(QUrl::fromLocalFile(desktop())));

    QCOMPARE(onDesktop(), QStringList{u"notes.txt"_s});
    QCOMPARE(added.count(), 0);
}

void DesktopShortcutsTest::notOnThisComputer()
{
    DesktopShortcuts shortcuts;
    QSignalSpy failed(&shortcuts, &DesktopShortcuts::failed);

    QVERIFY(!shortcuts.addFile(QUrl(u"https://example.org/notes.txt"_s)));
    QVERIFY(!shortcuts.addFile(QUrl::fromLocalFile(m_home.path() + u"/gone.txt"_s)));
    QVERIFY(!shortcuts.addFile(QUrl()));

    QCOMPARE(failed.count(), 3);
    QVERIFY(onDesktop().isEmpty());
}

QTEST_GUILESS_MAIN(DesktopShortcutsTest)

#include "desktopshortcutstest.moc"
