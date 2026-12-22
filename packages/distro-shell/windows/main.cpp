/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// @DISTRO_NAME@ Windows apps (docs/beta1-spec.md 22.2, ADR-0351): opens a
// Windows program (.exe, .msi) with Wine like any other app. The first
// time a given file is opened, our dialog asks whether to open it; after
// that the same file opens at once. A notification says a Windows app is
// running. Wine's own windows (its configuration update, the Mono and
// Gecko installers) never show: the prefix is prepared without a display,
// and the two add-ons are turned off. A program that has a version made for
// @DISTRO_NAME@ (Twins, ADR-0472) is offered that version first, before
// anything of Wine starts.

#include <KLocalizedContext>
#include <KLocalizedString>

#include <QCommandLineParser>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QStandardPaths>
#include <QTextStream>

#include <optional>

#include "bottles.h"
#include "twins.h"

using namespace Qt::StringLiterals;

namespace
{
// Files the user agreed to open: path, size and change time, one a line.
QString approvalsFile()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@/windows-apps"_s;
}

QString keyOf(const QFileInfo &file)
{
    return file.canonicalFilePath() + u'\t' + QString::number(file.size()) + u'\t'
        + QString::number(file.lastModified().toSecsSinceEpoch());
}

bool approved(const QFileInfo &file)
{
    QFile list(approvalsFile());
    if (!list.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return false;
    }
    const QString key = keyOf(file);
    QTextStream in(&list);
    while (!in.atEnd()) {
        if (in.readLine() == key) {
            return true;
        }
    }
    return false;
}

void approve(const QFileInfo &file)
{
    QDir().mkpath(QFileInfo(approvalsFile()).absolutePath());
    QFile list(approvalsFile());
    if (list.open(QIODevice::Append | QIODevice::Text)) {
        QTextStream(&list) << keyOf(file) << u'\n';
    }
}

QString prefix()
{
    const QString fromEnvironment = qEnvironmentVariable("WINEPREFIX");
    return fromEnvironment.isEmpty() ? QDir::homePath() + u"/.wine"_s : fromEnvironment;
}

// Wine's environment: no Mono or Gecko (their installers are Wine-branded
// windows; programs that need them say so), no debug output.
QProcessEnvironment wineEnvironment()
{
    QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
    environment.insert(u"WINEDLLOVERRIDES"_s, u"mscoree,mshtml="_s);
    environment.insert(u"WINEDEBUG"_s, u"-all"_s);
    return environment;
}

void notifyRunning(const QFileInfo &file)
{
    QDBusMessage message = QDBusMessage::createMethodCall(u"org.freedesktop.Notifications"_s, u"/org/freedesktop/Notifications"_s,
                                                          u"org.freedesktop.Notifications"_s, u"Notify"_s);
    QVariantMap hints;
    hints.insert(u"desktop-entry"_s, u"@DISTRO_ID@-windows-app"_s);
    message << i18nc("@title the source of a notification", "Windows apps") << uint(0) << u"@DISTRO_ID@-windows-app"_s
            << i18nc("@title notification", "Running Windows app") << file.fileName() << QStringList() << hints << int(5000);
    QDBusConnection::sessionBus().call(message, QDBus::NoBlock);
}

void launch(const QFileInfo &file)
{
    notifyRunning(file);
    QStringList arguments;
    if (file.suffix().compare(u"msi"_s, Qt::CaseInsensitive) == 0) {
        arguments = {u"msiexec"_s, u"/i"_s, file.absoluteFilePath()};
    } else {
        arguments = {file.absoluteFilePath()};
    }
    QProcess process;
    process.setProgram(u"wine"_s);
    process.setArguments(arguments);
    process.setProcessEnvironment(wineEnvironment());
    process.setWorkingDirectory(file.absolutePath());
    process.startDetached();
}
}

// The dialog's side: the file's name, whether Wine is getting ready, and
// the two answers.
class WindowsApp : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString fileName READ fileName CONSTANT)
    Q_PROPERTY(QString filePath READ filePath CONSTANT)
    Q_PROPERTY(bool preparing READ preparing NOTIFY preparingChanged)
    Q_PROPERTY(bool hasTwin READ hasTwin CONSTANT)
    Q_PROPERTY(QString twinName READ twinName CONSTANT)

public:
    explicit WindowsApp(const QFileInfo &file, QObject *parent = nullptr)
        : QObject(parent)
        , m_file(file)
    {
    }

    QString fileName() const
    {
        return m_file.fileName();
    }
    QString filePath() const
    {
        return m_file.absoluteFilePath();
    }
    bool preparing() const
    {
        return m_preparing;
    }
    bool hasTwin() const
    {
        return m_twin.has_value();
    }
    QString twinName() const
    {
        return m_twin ? m_twin->name : QString();
    }
    void setTwin(const Twins::Twin &twin)
    {
        m_twin = twin;
    }

    // The version made for @DISTRO_NAME@: its page in the Store. Nothing is
    // installed from here; the user does that in the Store.
    Q_INVOKABLE void openTwin()
    {
        if (!m_twin) {
            return;
        }
        if (!QProcess::startDetached(u"@DISTRO_ID@-store"_s, {u"appstream://"_s + m_twin->storeId})) {
            QGuiApplication::exit(2);
            return;
        }
        QGuiApplication::exit(1);
    }
    // A Windows app with no version made for @DISTRO_NAME@: Bottles, from
    // Flathub, is a better home for it than a bare Wine. The dialog installs
    // it itself (BottlesInstaller) and, when it is there, starts the program
    // in it; `started` says whether that worked. The answer counts as the
    // user's yes to opening this file.
    Q_INVOKABLE void openInBottles(bool started)
    {
        if (!started) {
            QGuiApplication::exit(2);
            return;
        }
        approve(m_file);
        QGuiApplication::exit(0);
    }
    // "Use the Windows version anyway", with "Don't ask again for this app"
    // when ticked. The answer also counts as the user's yes to opening this
    // file, so the older question does not follow.
    Q_INVOKABLE void useWindowsVersion(bool dontAskAgain)
    {
        if (m_twin && dontAskAgain) {
            Twins::dismiss(Twins::dismissedPath(), m_twin->id);
        }
        open();
    }

    Q_INVOKABLE void open()
    {
        approve(m_file);
        prepareThenLaunch();
    }
    Q_INVOKABLE void cancel()
    {
        QGuiApplication::exit(1);
    }

    // The first Windows app of the user: Wine sets up its prefix, without
    // a display so that its own update window never shows.
    void prepareThenLaunch()
    {
        if (QFileInfo::exists(prefix() + u"/system.reg"_s)) {
            launch(m_file);
            QGuiApplication::exit(0);
            return;
        }
        m_preparing = true;
        Q_EMIT preparingChanged();
        auto boot = new QProcess(this);
        QProcessEnvironment environment = wineEnvironment();
        environment.remove(u"DISPLAY"_s);
        environment.remove(u"WAYLAND_DISPLAY"_s);
        boot->setProcessEnvironment(environment);
        connect(boot, &QProcess::finished, this, [this, environment] {
            // Installed Windows apps get their own launcher entries, but
            // Wine does not take over the user's file types (text, images)
            // with its own programs.
            auto associations = new QProcess(this);
            associations->setProcessEnvironment(environment);
            connect(associations, &QProcess::finished, this, [this] {
                launch(m_file);
                QGuiApplication::exit(0);
            });
            associations->start(u"wine"_s, {u"reg"_s, u"add"_s, u"HKCU\\Software\\Wine\\FileOpenAssociations"_s, u"/v"_s, u"Enable"_s,
                                             u"/d"_s, u"N"_s, u"/f"_s});
        });
        connect(boot, &QProcess::errorOccurred, this, [](QProcess::ProcessError) {
            QGuiApplication::exit(2);
        });
        boot->start(u"wineboot"_s, {u"-i"_s});
    }

Q_SIGNALS:
    void preparingChanged();

private:
    QFileInfo m_file;
    bool m_preparing = false;
    std::optional<Twins::Twin> m_twin;
};

int main(int argc, char **argv)
{
    // The check box of the offer comes from our controls style.
    qputenv("QT_QUICK_CONTROLS_STYLE", "org.@DISTRO_ID@.controls");
    QGuiApplication app(argc, argv);
    app.setApplicationName(u"@DISTRO_ID@-windows-app"_s);
    app.setDesktopFileName(u"@DISTRO_ID@-windows-app"_s);
    KLocalizedString::setApplicationDomain("@DISTRO_ID@-shell");

    QCommandLineParser parser;
    parser.addPositionalArgument(u"file"_s, i18nc("@info:shell", "The Windows program to open"));
    const QCommandLineOption identifyOption(u"identify"_s, i18nc("@info:shell", "Say whether the program has a version made for @DISTRO_NAME@, and open nothing"));
    parser.addOption(identifyOption);
    parser.process(app);
    if (parser.positionalArguments().isEmpty()) {
        return 2;
    }
    const QFileInfo file(parser.positionalArguments().constFirst());
    if (!file.exists()) {
        return 2;
    }

    std::optional<Twins::Match> twin;
    const QString listPath = Twins::shippedListPath();
    if (!listPath.isEmpty()) {
        const Twins::List list = Twins::loadList(listPath);
        if (!list.isValid()) {
            qWarning("The list of native versions cannot be used: %s", qPrintable(list.error));
        } else {
            twin = Twins::identify(list, file);
        }
    }
    const bool dismissed = twin && Twins::isDismissed(Twins::dismissedPath(), twin->twin.id);
    if (parser.isSet(identifyOption)) {
        QTextStream out(stdout);
        out << "twin=" << (twin ? twin->twin.id : u"none"_s);
        if (twin) {
            out << " via=" << (twin->via == Twins::Via::VersionResource ? u"version"_s : u"name"_s);
        }
        out << " dismissed=" << (dismissed ? u"yes"_s : u"no"_s) << Qt::endl;
        return twin ? 0 : 3;
    }

    WindowsApp windowsApp(file);
    if (twin && !dismissed) {
        windowsApp.setTwin(twin->twin);
    } else if (approved(file)) {
        windowsApp.prepareThenLaunch();
        return app.exec();
    }

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    engine.rootContext()->setContextProperty(u"WindowsApp"_s, &windowsApp);
    // Looks for an existing Bottles each time the dialog opens.
    BottlesInstaller bottles;
    engine.rootContext()->setContextProperty(u"BottlesInstaller"_s, &bottles);
    engine.load(QUrl(u"qrc:/windows/Dialog.qml"_s));
    if (engine.rootObjects().isEmpty()) {
        return 2;
    }
    return app.exec();
}

#include "main.moc"
