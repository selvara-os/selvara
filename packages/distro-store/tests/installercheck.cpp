// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

// The file installer's behaviour that no picture shows: whether an app is
// already there (with made-up dpkg-query and flatpak programs first in PATH),
// what every failure says, that Done, Close, Cancel and Esc end the program,
// that work that cannot be stopped is not cut off, and that Open starts the
// app through KIO and ends the program. The window tests need the design
// package's QML module (QML_IMPORT_PATH); without it they are skipped.

#include <QTest>

#include "fileinfo.h"
#include "fileinstaller.h"
#include "installertestaccess.h"
#include "quitwiring.h"

#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QGuiApplication>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTimer>
#include <QtQml/qqmlextensionplugin.h>

#include <KLocalizedContext>

Q_IMPORT_QML_PLUGIN(InstallerAppPlugin)

using namespace Qt::StringLiterals;

namespace
{
void writeScript(const QString &path, const QString &body)
{
    QFile file(path);
    QVERIFY(file.open(QIODevice::WriteOnly));
    file.write("#!/bin/sh\n" + body.toUtf8());
    file.close();
    file.setPermissions(QFile::permissions(path) | QFile::ExeOwner | QFile::ExeGroup | QFile::ExeOther);
}
}

class InstallerCheck : public QObject
{
    Q_OBJECT

private:
    QTemporaryDir m_dir;
    QString m_unknown;
    FileInstaller *m_installer = nullptr;
    QQmlEngine *m_engine = nullptr;
    QString m_skip;

    FileInfo::Info debInfo(const QString &name = u"hellodeb"_s) const
    {
        FileInfo::Info info;
        info.kind = FileInfo::Kind::Deb;
        info.title = u"Hello"_s;
        info.debName = name;
        return info;
    }

    // A window of the dialog over the one installer of these tests.
    QQuickWindow *dialog()
    {
        if (!m_skip.isEmpty()) {
            return nullptr;
        }
        QQmlComponent component(m_engine, u"InstallerApp"_s, u"Dialog"_s);
        QObject *root = component.create();
        if (!root) {
            m_skip = component.errorString();
            return nullptr;
        }
        auto window = qobject_cast<QQuickWindow *>(root);
        Q_ASSERT(window);
        return window;
    }

    static QPoint centre(QQuickWindow *window, const QString &name)
    {
        auto *item = window->findChild<QQuickItem *>(name);
        return item ? item->mapToScene(QPointF(item->width() / 2, item->height() / 2)).toPoint() : QPoint(-1, -1);
    }

    // Waits for the springs of the crossing over to come to rest.
    static void settle()
    {
        QTest::qWait(1200);
    }

    // Runs the event loop until the program asks to quit: 0 when it did,
    // 99 when it did not within the time.
    static int runUntilQuit(const std::function<void()> &action, int ms = 6000)
    {
        QTimer watchdog;
        watchdog.setSingleShot(true);
        QObject::connect(&watchdog, &QTimer::timeout, [] {
            QCoreApplication::exit(99);
        });
        watchdog.start(ms);
        QTimer::singleShot(0, action);
        const int code = QCoreApplication::exec();
        watchdog.stop();
        return code;
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_dir.isValid());
        const QString bin = m_dir.filePath(u"bin"_s);
        QVERIFY(QDir().mkpath(bin));
        // dpkg-query and flatpak with answers the tests choose in the environment.
        writeScript(bin + u"/dpkg-query"_s, u"[ -n \"$FAKE_SLEEP\" ] && sleep \"$FAKE_SLEEP\"\nprintf '%s' \"$FAKE_DPKG\"\n[ -n \"$FAKE_DPKG\" ]\n"_s);
        writeScript(bin + u"/flatpak"_s, u"[ -n \"$FAKE_SLEEP\" ] && sleep \"$FAKE_SLEEP\"\n[ \"$1\" = info ] && [ \"$FAKE_FLATPAK\" = yes ]\n"_s);
        qputenv("PATH", (bin + u':' + QString::fromLocal8Bit(qgetenv("PATH"))).toLocal8Bit());

        m_unknown = m_dir.filePath(u"mystery.xyz"_s);
        QFile file(m_unknown);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("nothing a program knows\n");
        file.close();

        m_installer = new FileInstaller(m_unknown, this);
        qmlRegisterSingletonInstance("InstallerPrivate", 1, 0, "Installer", m_installer);
        quitWithTheWindow(*qobject_cast<QGuiApplication *>(QCoreApplication::instance()), *m_installer);
        QSignalSpy ready(m_installer, &FileInstaller::ready);
        m_installer->start();
        QVERIFY(ready.wait(5000));
        QCOMPARE(m_installer->phase(), FileInstaller::Failed);

        m_engine = new QQmlEngine(this);
        m_engine->rootContext()->setContextObject(new KLocalizedContext(m_engine));
    }

    // Whether the app is already there, as dpkg and flatpak say.

    void alreadyInstalledDeb_data()
    {
        QTest::addColumn<QString>("status");
        QTest::addColumn<bool>("expected");
        QTest::newRow("installed") << u"installed"_s << true;
        QTest::newRow("removed, settings kept") << u"config-files"_s << false;
        QTest::newRow("not known") << QString() << false;
    }
    void alreadyInstalledDeb()
    {
        QFETCH(QString, status);
        QFETCH(bool, expected);
        qputenv("FAKE_DPKG", status.toUtf8());
        QCOMPARE(FileInstaller::alreadyInstalled(debInfo(), m_dir.filePath(u"applications"_s)), expected);
        qunsetenv("FAKE_DPKG");
    }

    void alreadyInstalledDebWithoutName()
    {
        qputenv("FAKE_DPKG", "installed");
        QVERIFY(!FileInstaller::alreadyInstalled(debInfo(QString()), m_dir.filePath(u"applications"_s)));
        qunsetenv("FAKE_DPKG");
    }

    void alreadyInstalledFlatpak_data()
    {
        QTest::addColumn<int>("kind");
        QTest::addColumn<QString>("answer");
        QTest::addColumn<bool>("expected");
        QTest::newRow("ref, installed") << int(FileInfo::Kind::FlatpakRef) << u"yes"_s << true;
        QTest::newRow("bundle, installed") << int(FileInfo::Kind::FlatpakBundle) << u"yes"_s << true;
        QTest::newRow("ref, not installed") << int(FileInfo::Kind::FlatpakRef) << u"no"_s << false;
    }
    void alreadyInstalledFlatpak()
    {
        QFETCH(int, kind);
        QFETCH(QString, answer);
        QFETCH(bool, expected);
        FileInfo::Info info;
        info.kind = FileInfo::Kind(kind);
        info.debName = u"org.example.Hello"_s;
        qputenv("FAKE_FLATPAK", answer.toUtf8());
        QCOMPARE(FileInstaller::alreadyInstalled(info, m_dir.filePath(u"applications"_s)), expected);
        qunsetenv("FAKE_FLATPAK");
    }

    void alreadyInstalledAppImage()
    {
        const QString applications = m_dir.filePath(u"apps-menu"_s);
        QVERIFY(QDir().mkpath(applications));
        const QString target = m_dir.filePath(u"Hello.AppImage"_s);
        QFile program(target);
        QVERIFY(program.open(QIODevice::WriteOnly));
        program.close();
        FileInfo::Info info;
        info.kind = FileInfo::Kind::AppImage;
        info.title = u"Hello App"_s;
        QVERIFY(!FileInstaller::alreadyInstalled(info, applications));

        const QString entry = applications + u"/@DISTRO_ID@-app-hello-app.desktop"_s;
        QFile menu(entry);
        QVERIFY(menu.open(QIODevice::WriteOnly));
        menu.write(QStringLiteral("[Desktop Entry]\nType=Application\nName=Hello App\nX-@DISTRO_BRAND@-Local-Kind=appimage\nX-@DISTRO_BRAND@-Local-Path=%1\n").arg(target).toUtf8());
        menu.close();
        QVERIFY(FileInstaller::alreadyInstalled(info, applications));

        // The file it starts is gone: it is not installed any more.
        QVERIFY(QFile::remove(target));
        QVERIFY(!FileInstaller::alreadyInstalled(info, applications));
    }

    // A program that hangs means "not known"; it never keeps the question waiting for long.
    void alreadyInstalledDoesNotWaitForAHangingProgram()
    {
        qputenv("FAKE_SLEEP", "20");
        qputenv("FAKE_DPKG", "installed");
        QElapsedTimer timer;
        timer.start();
        QVERIFY(!FileInstaller::alreadyInstalled(debInfo(), m_dir.filePath(u"applications"_s)));
        QVERIFY2(timer.elapsed() < 5000, qPrintable(QString::number(timer.elapsed())));
        qunsetenv("FAKE_SLEEP");
        qunsetenv("FAKE_DPKG");
    }

    // The words.

    void updateWording()
    {
        InstallerTestAccess::setInfo(*m_installer, debInfo(), false);
        QCOMPARE(m_installer->installLabel(), u"Install"_s);
        QCOMPARE(m_installer->windowTitle(), u"Install App"_s);
        QVERIFY(m_installer->workingTitle().startsWith(u"Installing"_s));
        InstallerTestAccess::setInfo(*m_installer, debInfo(), true);
        QCOMPARE(m_installer->installLabel(), u"Update"_s);
        QCOMPARE(m_installer->windowTitle(), u"Update App"_s);
        QVERIFY(m_installer->workingTitle().startsWith(u"Updating"_s));
        QVERIFY(m_installer->workingHint().contains(u"update"_s));
        // Only what goes through the system asks for a password.
        FileInfo::Info image;
        image.kind = FileInfo::Kind::AppImage;
        image.title = u"Hello"_s;
        InstallerTestAccess::setInfo(*m_installer, image, true);
        QCOMPARE(m_installer->installLabel(), u"Update"_s);
        QVERIFY(m_installer->workingHint().isEmpty());
        // Unpacking is not installing.
        FileInfo::Info files;
        files.kind = FileInfo::Kind::FilesArchive;
        files.title = u"papers"_s;
        InstallerTestAccess::setInfo(*m_installer, files, false);
        QVERIFY(m_installer->workingTitle().startsWith(u"Unpacking"_s));
    }

    // Every way of failing says what happened and what to do, in plain words.

    void failureTexts_data()
    {
        QTest::addColumn<int>("kind");
        QTest::addColumn<QString>("expected");
        QTest::newRow("network") << int(Failure::Network) << u"try again"_s;
        QTest::newRow("no space") << int(Failure::NoSpace) << u"Remove some files"_s;
        QTest::newRow("not allowed") << int(Failure::NotAllowed) << u"Try again and enter your password"_s;
        QTest::newRow("cancelled") << int(Failure::Cancelled) << u"Nothing was changed"_s;
        QTest::newRow("busy") << int(Failure::Busy) << u"Try again when"_s;
        QTest::newRow("needed") << int(Failure::Needed) << u"Look for another version"_s;
        QTest::newRow("not found") << int(Failure::NotFound) << u"Try again later"_s;
        QTest::newRow("other") << int(Failure::Other) << u"Try again"_s;
    }
    void failureTexts()
    {
        QFETCH(int, kind);
        QFETCH(QString, expected);
        Failure failure;
        failure.kind = Failure::Kind(kind);
        failure.detail = u"E: something the system said\n"_s;
        const QString what = u"Hello could not be installed. Try again."_s;
        const QString text = FileInstaller::failureText(failure, what);
        QVERIFY2(text.contains(expected, Qt::CaseInsensitive), qPrintable(text));
        QVERIFY(!text.contains(u"E:"_s));
        // Through the dialog's own path: the window shows this text, and the
        // system's words only as details of a failure nothing explains.
        InstallerTestAccess::setInfo(*m_installer, debInfo(), false);
        InstallerTestAccess::fail(*m_installer, failure, what);
        QCOMPARE(m_installer->phase(), FileInstaller::Failed);
        QCOMPARE(m_installer->message(), text);
        QCOMPARE(m_installer->errorDetails().isEmpty(), failure.kind != Failure::Other);
    }

    // No jargon: the words of tests/lint/banned-words.txt, when that file is there.
    void noJargonInTheWords()
    {
        QFile list(qEnvironmentVariable("SELVARA_BANNED_WORDS", QStringLiteral(BANNED_WORDS_FILE)));
        if (!list.open(QIODevice::ReadOnly)) {
            QSKIP("tests/lint/banned-words.txt is not next to this package");
        }
        QStringList words;
        for (const QByteArray &line : list.readAll().split('\n')) {
            const QString word = QString::fromUtf8(line).trimmed();
            if (!word.isEmpty() && !word.startsWith(u'#')) {
                words << word;
            }
        }
        QStringList sentences;
        for (const int kind : {int(Failure::Network), int(Failure::NoSpace), int(Failure::NotAllowed), int(Failure::Cancelled), int(Failure::Busy), int(Failure::Needed), int(Failure::NotFound)}) {
            Failure failure;
            failure.kind = Failure::Kind(kind);
            sentences << FileInstaller::failureText(failure, QString());
        }
        for (const bool update : {false, true}) {
            for (const auto kind : {FileInfo::Kind::Deb, FileInfo::Kind::AppImage, FileInfo::Kind::FilesArchive, FileInfo::Kind::Unknown}) {
                FileInfo::Info info;
                info.kind = kind;
                info.title = u"Hello"_s;
                InstallerTestAccess::setInfo(*m_installer, info, update);
                sentences << m_installer->installLabel() << m_installer->windowTitle() << m_installer->workingTitle() << m_installer->workingHint();
            }
        }
        for (const QString &sentence : std::as_const(sentences)) {
            for (const QString &word : std::as_const(words)) {
                const QRegularExpression whole(u"\\b"_s + QRegularExpression::escape(word) + u"\\b"_s, QRegularExpression::CaseInsensitiveOption);
                QVERIFY2(!whole.match(sentence).hasMatch(), qPrintable(u"\""_s + word + u"\" in: "_s + sentence));
            }
        }
    }

    // Work that cannot be stopped is not cut off by Cancel, and the dialog says so.

    void cancelDoesNotCutOffWork()
    {
        InstallerTestAccess::setInfo(*m_installer, debInfo(), false);
        InstallerTestAccess::working(*m_installer, 40, false);
        // Nothing quits within the time: the exit code is the timer's.
        QCOMPARE(runUntilQuit([this] {
            m_installer->cancel();
            QTimer::singleShot(500, [] {
                QCoreApplication::exit(7);
            });
        }, 3000), 7);
        QCOMPARE(m_installer->phase(), FileInstaller::Working);
    }

    // Done, Close, Cancel, Esc and Return end the program.

    void windowButtonsQuit_data()
    {
        QTest::addColumn<int>("phase");
        QTest::addColumn<QString>("button");
        QTest::addColumn<int>("key");
        QTest::newRow("Done") << int(FileInstaller::Done) << u"done"_s << 0;
        QTest::newRow("Done, Return") << int(FileInstaller::Done) << QString() << int(Qt::Key_Return);
        QTest::newRow("Done, Esc") << int(FileInstaller::Done) << QString() << int(Qt::Key_Escape);
        QTest::newRow("Failed, Close") << int(FileInstaller::Failed) << u"closeFailed"_s << 0;
        // Nothing to try again for a file that is not an app: Close is the main button.
        QTest::newRow("Failed, nothing to retry, Return") << int(FileInstaller::Failed) << QString() << int(Qt::Key_Return);
        QTest::newRow("Failed, Esc") << int(FileInstaller::Failed) << QString() << int(Qt::Key_Escape);
        QTest::newRow("Ask, Cancel") << int(FileInstaller::Ask) << u"closeAsk"_s << 0;
        QTest::newRow("Ask, Esc") << int(FileInstaller::Ask) << QString() << int(Qt::Key_Escape);
    }
    void windowButtonsQuit()
    {
        QFETCH(int, phase);
        QFETCH(QString, button);
        QFETCH(int, key);
        FileInfo::Info info = debInfo();
        info.version = u"1.0"_s;
        if (QTest::currentDataTag() == QByteArray("Failed, nothing to retry, Return")) {
            info.kind = FileInfo::Kind::Unknown;
        }
        InstallerTestAccess::setInfo(*m_installer, info, false);
        switch (FileInstaller::Phase(phase)) {
        case FileInstaller::Done:
            InstallerTestAccess::succeed(*m_installer, u"Hello is installed."_s);
            break;
        case FileInstaller::Failed: {
            Failure failure;
            failure.kind = Failure::Network;
            InstallerTestAccess::fail(*m_installer, failure, QString());
            break;
        }
        default:
            InstallerTestAccess::ask(*m_installer);
            break;
        }
        QQuickWindow *window = dialog();
        if (!window) {
            QSKIP(qPrintable(u"the window needs the design package's QML module: "_s + m_skip));
        }
        QVERIFY(QTest::qWaitForWindowExposed(window));
        settle();
        const int code = runUntilQuit([window, button, key] {
            if (!button.isEmpty()) {
                QTest::mouseClick(window, Qt::LeftButton, {}, centre(window, button));
            } else {
                QTest::keyClick(window, Qt::Key(key));
            }
        });
        QCOMPARE(code, 0);
        delete window;
    }

    // Return on a failure that can be tried again presses "Try again".
    void returnOnAFailureTriesAgain()
    {
        InstallerTestAccess::setInfo(*m_installer, debInfo(), false);
        Failure failure;
        failure.kind = Failure::Network;
        InstallerTestAccess::fail(*m_installer, failure, QString());
        QQuickWindow *window = dialog();
        if (!window) {
            QSKIP(qPrintable(u"the window needs the design package's QML module: "_s + m_skip));
        }
        QVERIFY(QTest::qWaitForWindowExposed(window));
        settle();
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_COMPARE(m_installer->phase(), FileInstaller::Ask);
        delete window;
    }

    void escapeDuringUnstoppableWorkKeepsTheWindow()
    {
        InstallerTestAccess::setInfo(*m_installer, debInfo(), false);
        InstallerTestAccess::working(*m_installer, 10, false);
        QQuickWindow *window = dialog();
        if (!window) {
            QSKIP(qPrintable(u"the window needs the design package's QML module: "_s + m_skip));
        }
        QVERIFY(QTest::qWaitForWindowExposed(window));
        settle();
        QTest::keyClick(window, Qt::Key_Escape);
        QTest::qWait(300);
        QVERIFY(window->isVisible());
        QCOMPARE(m_installer->phase(), FileInstaller::Working);
        // The window says it cannot be stopped, and its button is off.
        auto *cancel = window->findChild<QQuickItem *>(u"cancelWork"_s);
        QVERIFY(cancel);
        QVERIFY(!cancel->isEnabled());
        delete window;
    }

    // Open starts the app through KIO, which gives it the token to come to
    // the front, and then ends the program. (Whether the app really comes to
    // the front is the compositor's: only the real session shows it.)

    void openStartsTheAppThroughKioAndQuits()
    {
        const QString marker = m_dir.filePath(u"opened.txt"_s);
        const QString desktop = m_dir.filePath(u"fake-app.desktop"_s);
        QFile file(desktop);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(QStringLiteral("[Desktop Entry]\nType=Application\nName=Fake app\nExec=/bin/sh -c \"echo opened > '%1'\"\n").arg(marker).toUtf8());
        file.close();
        file.setPermissions(file.permissions() | QFile::ExeOwner);
        InstallerTestAccess::setInfo(*m_installer, debInfo(), false);
        InstallerTestAccess::succeed(*m_installer, u"Hello is installed."_s, desktop);
        QVERIFY(m_installer->canOpen());
        QCOMPARE(m_installer->openLabel(), u"Open"_s);
        QCOMPARE(runUntilQuit([this] {
            m_installer->openInstalled();
        }, 9000), 0);
        QTRY_VERIFY_WITH_TIMEOUT(QFile::exists(marker), 4000);
    }

    void openWithNothingToOpenQuitsAtOnce()
    {
        InstallerTestAccess::setInfo(*m_installer, debInfo(), false);
        InstallerTestAccess::succeed(*m_installer, u"Hello is installed."_s);
        QVERIFY(!m_installer->canOpen());
        QCOMPARE(runUntilQuit([this] {
            m_installer->openInstalled();
        }), 0);
    }
};

int main(int argc, char **argv)
{
    qputenv("QT_QPA_PLATFORM", "offscreen");
    qputenv("QT_QUICK_CONTROLS_STYLE", "org.@DISTRO_ID@.controls");
    QGuiApplication app(argc, argv);
    KLocalizedString::setApplicationDomain("@DISTRO_ID@-store");
    QCoreApplication::setAttribute(Qt::AA_DontUseNativeDialogs);
    InstallerCheck check;
    return QTest::qExec(&check, argc, argv);
}

#include "installercheck.moc"
