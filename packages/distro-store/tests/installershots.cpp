// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

// Pictures of the file installer's window (not installed), made offscreen
// with the window's own pages: the question about a real file, then the states
// the work passes through, each captured at the given moments after it starts so
// that the crossing over can be looked at frame by frame.
//
//   installershots FILE STATES PREFIX
//
// STATES is a list separated by commas: ask, working:PERCENT (-1 for an
// unknown amount, cancel only when the name ends with +cancel), done,
// done-open, failed-network, failed-other, failed-nothing, details.
// SHOT_OFFSETS lists the milliseconds after each state at which a picture is
// taken (default 0,70,140,250,450,1300). Needs the design package's QML module
// (QML_IMPORT_PATH); SHOT_THEME is Dark (default) or Light.

#include "fileinstaller.h"
#include "installertestaccess.h"

#include <KLocalizedContext>
#include <KLocalizedString>

#include <QElapsedTimer>
#include <QGuiApplication>
#include <QIcon>
#include <QImage>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTextStream>
#include <QThread>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(InstallerAppPlugin)

using namespace Qt::StringLiterals;

namespace
{
QTextStream out(stdout);

void wait(int ms)
{
    QElapsedTimer timer;
    timer.start();
    while (timer.elapsed() < ms) {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 10);
        QThread::msleep(4);
    }
}
}

int main(int argc, char **argv)
{
    qputenv("QT_QPA_PLATFORM", "offscreen");
    qputenv("QT_QUICK_BACKEND", "software");
    qputenv("QT_QUICK_CONTROLS_STYLE", "org.@DISTRO_ID@.controls");
    QGuiApplication app(argc, argv);
    KLocalizedString::setApplicationDomain("@DISTRO_ID@-store");
    if (qEnvironmentVariableIsSet("SHOT_ICON_THEME")) {
        QIcon::setThemeName(qEnvironmentVariable("SHOT_ICON_THEME"));
    }
    const QStringList args = app.arguments().mid(1);
    if (args.size() < 3) {
        out << "usage: installershots FILE STATES PREFIX\n";
        return 2;
    }
    const QString prefix = args.at(2);
    QList<int> offsets;
    for (const QString &part : qEnvironmentVariable("SHOT_OFFSETS", u"0,70,140,250,450,1300"_s).split(u','))
        offsets << part.toInt();

    FileInstaller installer(args.at(0));
    qmlRegisterSingletonInstance("InstallerPrivate", 1, 0, "Installer", &installer);
    QQmlEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    // Offscreen there is no desktop palette: the theme is named instead.
    if (QObject *tokens = engine.singletonInstance<QObject *>("org.@DISTRO_ID@.design", "Tokens")) {
        tokens->setProperty("appearanceOverride", qEnvironmentVariable("SHOT_THEME", u"Dark"_s));
    }
    QQmlComponent component(&engine, u"InstallerApp"_s, u"Dialog"_s);
    QObject *root = component.create();
    if (!root) {
        out << component.errorString() << Qt::endl;
        return 1;
    }
    auto window = qobject_cast<QQuickWindow *>(root);
    installer.start();
    QElapsedTimer timer;
    timer.start();
    while (installer.phase() == FileInstaller::Loading && timer.elapsed() < 15000)
        wait(50);
    out << "first window after " << timer.elapsed() << " ms, phase " << int(installer.phase()) << Qt::endl;
    // The question has crossed over and the springs are at rest.
    wait(1500);

    const QStringList states = args.at(1).split(u',');
    int index = 0;
    for (const QString &state : states) {
        const QString name = state.section(u':', 0, 0);
        const int number = state.section(u':', 1, 1).toInt();
        Failure failure;
        if (name == u"working"_s) {
            InstallerTestAccess::working(installer, number, state.endsWith(u"+cancel"_s));
        } else if (name == u"done"_s) {
            InstallerTestAccess::succeed(installer, installer.title() + u" is installed."_s);
        } else if (name == u"done-open"_s) {
            InstallerTestAccess::succeed(installer, installer.title() + u" is installed."_s, u"/usr/share/applications/@DISTRO_ID@-store.desktop"_s);
        } else if (name == u"failed-network"_s) {
            failure.kind = Failure::Network;
            InstallerTestAccess::fail(installer, failure, QString());
        } else if (name == u"failed-other"_s || name == u"details"_s) {
            failure.kind = Failure::Other;
            failure.detail = u"E: Sub-process /usr/bin/dpkg returned an error code (1)\nE: Unable to correct problems, you have held broken packages.\nThe following packages have unmet dependencies:\n libexample1 : Depends: libother (>= 2.4) but 2.3-1 is to be installed"_s;
            InstallerTestAccess::fail(installer, failure, installer.title() + u" could not be installed. Try again. If it fails again, download the file again."_s);
        } else if (name == u"failed-nothing"_s) {
            failure.kind = Failure::Cancelled;
            InstallerTestAccess::fail(installer, failure, QString());
        } else if (name != u"ask"_s) {
            out << "unknown state " << name << Qt::endl;
            return 2;
        }
        if (name == u"details"_s) {
            window->setProperty("showDetails", true);
        }
        if (qEnvironmentVariableIsSet("SHOT_SIZES")) {
            QStringList sizes;
            for (const char *page : {"askPage", "workingPage", "donePage", "failedPage"}) {
                if (auto *item = window->findChild<QQuickItem *>(QString::fromLatin1(page))) {
                    sizes << QStringLiteral("%1=%2").arg(QString::fromLatin1(page)).arg(item->implicitHeight());
                }
            }
            out << "window " << window->height() << " " << sizes.join(u' ') << Qt::endl;
        }
        QElapsedTimer since;
        since.start();
        for (const int offset : std::as_const(offsets)) {
            while (since.elapsed() < offset)
                wait(2);
            const QImage grab = window->grabWindow();
            const QString path = QStringLiteral("%1-%2-%3-%4.png").arg(prefix).arg(index).arg(name).arg(offset, 4, 10, QLatin1Char('0'));
            grab.save(path);
            out << "saved " << path << " " << grab.width() << "x" << grab.height() << Qt::endl;
        }
        ++index;
    }
    delete root;
    return 0;
}
