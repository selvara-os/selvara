/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "sessionrestore.h"

#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QTemporaryDir>
#include <QTest>

// "Reopen windows when logging back in" (Nightly 3, Block 3, item 2): the
// session manager's own setting in ksmserverrc, which the question before
// restarting, shutting down and logging out reads and writes.
class SessionRestoreTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void init();

    void defaultIsOn();
    void writesEmptySession();
    void writesRestorePreviousLogout();
    void keepsTheOtherSettings();
    void unknownValueReadsAsOff();
    void writesOnlyWhenItChanges();

private:
    QString write(const QString &contents);
    QString read() const;

    QTemporaryDir m_dir;
    QString m_path;
};

void SessionRestoreTest::init()
{
    m_path = m_dir.filePath(QStringLiteral("ksmserverrc"));
    QFile::remove(m_path);
}

QString SessionRestoreTest::write(const QString &contents)
{
    QFile file(m_path);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        return QString();
    }
    file.write(contents.toUtf8());
    file.close();
    return m_path;
}

QString SessionRestoreTest::read() const
{
    QFile file(m_path);
    if (!file.open(QIODevice::ReadOnly)) {
        return QString();
    }
    return QString::fromUtf8(file.readAll());
}

// A fresh install has no key yet: the windows come back.
void SessionRestoreTest::defaultIsOn()
{
    QVERIFY(!QFile::exists(m_path));
    QVERIFY(SessionRestore::reopenWindows(m_path));
    // Reading the default writes nothing.
    QVERIFY(!QFile::exists(m_path));
}

void SessionRestoreTest::writesEmptySession()
{
    SessionRestore::setReopenWindows(false, m_path);
    QVERIFY(read().contains(QStringLiteral("loginMode=emptySession")));
    QVERIFY(!SessionRestore::reopenWindows(m_path));
}

void SessionRestoreTest::writesRestorePreviousLogout()
{
    SessionRestore::setReopenWindows(false, m_path);
    SessionRestore::setReopenWindows(true, m_path);
    QVERIFY(read().contains(QStringLiteral("loginMode=restorePreviousLogout")));
    QVERIFY(!read().contains(QStringLiteral("emptySession")));
    QVERIFY(SessionRestore::reopenWindows(m_path));
}

// ksmserver keeps its other settings in the same file.
void SessionRestoreTest::keepsTheOtherSettings()
{
    write(QStringLiteral("[General]\nconfirmLogout=false\nloginMode=emptySession\n\n[Effect-KWin]\nBlurStrength=7\n"));
    QVERIFY(!SessionRestore::reopenWindows(m_path));
    SessionRestore::setReopenWindows(true, m_path);
    const QString contents = read();
    QVERIFY(contents.contains(QStringLiteral("confirmLogout=false")));
    QVERIFY(contents.contains(QStringLiteral("BlurStrength=7")));
    QVERIFY(contents.contains(QStringLiteral("loginMode=restorePreviousLogout")));
    QVERIFY(SessionRestore::reopenWindows(m_path));
}

// A named session of an older KDE is not the windows of the last logout.
void SessionRestoreTest::unknownValueReadsAsOff()
{
    write(QStringLiteral("[General]\nloginMode=restoreSavedSession\n"));
    QVERIFY(!SessionRestore::reopenWindows(m_path));
}

void SessionRestoreTest::writesOnlyWhenItChanges()
{
    SessionRestore::setReopenWindows(true, m_path);
    const QString first = read();
    QVERIFY(!first.isEmpty());
    // Nothing to change: the file keeps the time it was written at, so
    // the session manager sees no change.
    const QDateTime before = QFileInfo(m_path).lastModified();
    QTest::qWait(1100);
    SessionRestore::setReopenWindows(true, m_path);
    QCOMPARE(QFileInfo(m_path).lastModified(), before);
    QCOMPARE(read(), first);
}

QTEST_GUILESS_MAIN(SessionRestoreTest)

#include "sessionrestoretest.moc"
