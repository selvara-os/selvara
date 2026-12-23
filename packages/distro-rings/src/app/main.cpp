// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "noticewatcher.h"
#include "ringfiles.h"
#include "ringscore.h"

#include <KAboutData>
#include <KLocalizedContext>
#include <KLocalizedString>

#include <QApplication>
#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDir>
#include <QFileInfo>
#include <QLockFile>
#include <QFile>
#include <QIcon>
#include <QLocale>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QStandardPaths>
#include <QTextStream>
#include <QTimer>

#include <cstdio>

using namespace Qt::StringLiterals;

namespace
{

QString kindText(const QString &kind)
{
    if (kind == u"update"_s) {
        return i18nc("@info why a ring was made", "Before an update");
    }
    if (kind == u"apps"_s) {
        return i18nc("@info why a ring was made", "Before installing or removing apps");
    }
    if (kind == u"driver"_s) {
        return i18nc("@info why a ring was made", "Before installing a driver");
    }
    if (kind == u"way-back"_s) {
        return i18nc("@info why a ring was made", "Before going back");
    }
    return i18nc("@info why a ring was made", "Made by you");
}

// "rings new [NOTE]": a ring now, as the app's New Ring does.
int commandNew(const QString &note)
{
    QTextStream out(stdout);
    QTextStream err(stderr);
    bool ok = false;
    int code = 0;
    const QString name = RingsCore::runHelper({u"take"_s, u"manual"_s, note.simplified().left(200)}, &ok, &code);
    if (!ok) {
        if (code == 3) {
            err << i18nc("@info:shell", "Rings can only be made on an installed system.") << Qt::endl;
        } else if (code == 126 || code == 127) {
            err << i18nc("@info:shell", "No ring was made: permission was not given.") << Qt::endl;
        } else {
            err << i18nc("@info:shell", "The ring could not be made.") << Qt::endl;
        }
        return 1;
    }
    out << i18nc("@info:shell %1 is a ring's name", "Made the ring %1.", name) << Qt::endl;
    return 0;
}

// "rings list": the rings, newest first.
int commandList()
{
    QTextStream out(stdout);
    RingsCore core;
    if (!core.supported()) {
        out << i18nc("@info:shell", "Rings can only be made on an installed system.") << Qt::endl;
        return 0;
    }
    const QVariantList rings = core.rings();
    for (qsizetype i = rings.size() - 1; i >= 0; --i) {
        const QVariantMap ring = rings[i].toMap();
        QString line = ring.value(u"name"_s).toString() + u"  "_s
            + QLocale().toString(ring.value(u"time"_s).toDateTime(), QLocale::ShortFormat) + u"  "_s + kindText(ring.value(u"kind"_s).toString());
        if (!ring.value(u"note"_s).toString().isEmpty()) {
            line += u"  “"_s + ring.value(u"note"_s).toString() + u"”"_s;
        }
        if (ring.value(u"protected"_s).toBool()) {
            line += u"  ("_s + i18nc("@info:shell", "always kept") + u')';
        }
        out << line << Qt::endl;
    }
    return 0;
}

QString whenText(const QDateTime &time)
{
    return QLocale().toString(time, QLocale::ShortFormat);
}

QString agoText(const QDateTime &time)
{
    const int hours = static_cast<int>(qMax<qint64>(0, time.secsTo(QDateTime::currentDateTime())) / 3600);
    if (hours < 1) {
        return i18nc("@info notification how long ago the system went back", "This happened less than an hour ago.");
    }
    return i18ncp("@info notification how long ago the system went back", "This happened %1 hour ago.", "This happened %1 hours ago.", hours);
}

// A notification through the session's server. TIMEOUT 0: it stays until
// it is closed. Returns its id, or 0.
uint postNotification(const QString &title, const QString &body, const QStringList &actions, uint replaces, int timeout, bool critical)
{
    QDBusMessage message = QDBusMessage::createMethodCall(u"org.freedesktop.Notifications"_s,
                                                          u"/org/freedesktop/Notifications"_s,
                                                          u"org.freedesktop.Notifications"_s,
                                                          u"Notify"_s);
    QVariantMap hints{{u"desktop-entry"_s, u"@DISTRO_ID@-rings"_s}};
    if (critical) {
        hints.insert(u"urgency"_s, QVariant::fromValue(uchar(2)));
        hints.insert(u"resident"_s, true);
    }
    message << i18nc("@title the app's full name", "@DISTRO_BRAND@ Rings") << replaces << u"@DISTRO_ID@-rings"_s << title << body << actions << hints << timeout;
    const QDBusMessage reply = QDBusConnection::sessionBus().call(message);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return 0;
    }
    return reply.arguments().constFirst().toUInt();
}

void closeNotification(uint id)
{
    QDBusConnection::sessionBus().call(QDBusMessage::createMethodCall(u"org.freedesktop.Notifications"_s,
                                                                      u"/org/freedesktop/Notifications"_s,
                                                                      u"org.freedesktop.Notifications"_s,
                                                                      u"CloseNotification"_s)
                                       << id);
}

QString readState(const QString &file)
{
    QFile f(file);
    if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return QString::fromUtf8(f.readAll()).trimmed();
    }
    return {};
}

void writeState(const QString &file, const QString &text)
{
    QDir().mkpath(QFileInfo(file).absolutePath());
    QFile f(file);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        f.write(text.toUtf8() + '\n');
    }
}

// "rings notice": at login and when the rings' state changes, one
// notification for each new reason to look at the rings (ADR-0467), the
// last going back (told once, with the way to undo it), and, for as long as
// a going back waits for the shutdown, the notice that says so, with Cancel
// (ADR-0949).
int commandNotice(QCoreApplication &app)
{
    auto &core = *new RingsCore(&app);
    const QString stateDir = QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation) + u"/@DISTRO_ID@"_s;
    const QString stateFile = stateDir + u"/rings-notice"_s;
    const QString resultFile = stateDir + u"/rings-result-seen"_s;
    auto *open = new int(0);
    auto *pending = new PendingNotice*(nullptr);
    const auto maybeQuit = [&app, open, pending] {
        if (*open <= 0 && !*pending) {
            app.quit();
        }
    };
    auto bus = QDBusConnection::sessionBus();
    const QString service = u"org.freedesktop.Notifications"_s;
    const QString path = u"/org/freedesktop/Notifications"_s;
    const auto watch = [&](uint id) {
        ++*open;
        auto *watcher = new NoticeWatcher(id, [open, maybeQuit] {
            --*open;
            maybeQuit();
        }, &app);
        bus.connect(service, path, service, u"ActionInvoked"_s, watcher, SLOT(actionInvoked(uint, QString)));
        bus.connect(service, path, service, u"NotificationClosed"_s, watcher, SLOT(notificationClosed(uint, uint)));
    };

    // The last going back or refusal, told once.
    if (core.supported() && core.resultTime().isValid()) {
        const QString stamp = QString::number(core.resultTime().toSecsSinceEpoch());
        if (readState(resultFile) != stamp) {
            writeState(resultFile, stamp);
            const QString ringTime = core.ring(core.resultRing()).value(u"time"_s).toDateTime().isValid() ? whenText(core.ring(core.resultRing()).value(u"time"_s).toDateTime()) : QString();
            uint id = 0;
            if (core.resultKind() == u"refused"_s || core.resultKind() == u"failed"_s) {
                id = postNotification(i18nc("@title notification", "The system did not go back"),
                                      i18nc("@info notification %1 is a date and time",
                                            "A request to go back to %1 was not carried out, so nothing was changed. Open Rings if you still want to go back.", ringTime),
                                      {u"default"_s, i18nc("@action:button", "Open Rings"), u"open"_s, i18nc("@action:button", "Open Rings")}, 0, 0, true);
            } else if (!core.resultRing().isEmpty() && RingsCore::goingBackIsNews(core.resultTime(), QDateTime::currentDateTime(), core.rings())) {
                const QVariantMap wayBack = core.ring(core.resultWayBack());
                // News, not a question: it leaves the screen by itself and
                // stays in the history. Undo is never the first button.
                id = postNotification(i18nc("@title notification %1 is a date and time", "The system went back to %1", ringTime),
                                      agoText(core.resultTime()) + u' '
                                          + i18nc("@info notification %1 is a date and time",
                                                  "How it was before is kept as the ring of %1. Changed your mind? You can undo this.",
                                                  wayBack.isEmpty() ? QString() : whenText(wayBack.value(u"time"_s).toDateTime())),
                                      {u"default"_s, i18nc("@action:button", "Open Rings"), u"open"_s, i18nc("@action:button", "Open Rings"),
                                       u"undo"_s, i18nc("@action:button", "Undo…")}, 0, -1, false);
            }
            if (id != 0) {
                watch(id);
            }
        }
    }

    // A driver change that could not be cleaned: the way back is offered,
    // once per offer, until the person answers; nothing is scheduled.
    if (core.supported() && !core.offer().isEmpty() && core.pending().isEmpty() && core.offerTime().isValid()) {
        const QString offerFile = stateDir + u"/rings-offer-seen"_s;
        const QString stamp = QString::number(core.offerTime().toSecsSinceEpoch());
        if (readState(offerFile) != stamp) {
            writeState(offerFile, stamp);
            const QDateTime ringTime = core.ring(core.offer()).value(u"time"_s).toDateTime();
            const uint id = postNotification(i18nc("@title notification", "The driver change did not finish"),
                                             i18nc("@info notification %1 is a date and time",
                                                   "The computer could not be put back as it was. You can go back to how it was on %1. Nothing happens unless you confirm.",
                                                   ringTime.isValid() ? whenText(ringTime) : QString()),
                                             {u"default"_s, i18nc("@action:button", "Open Rings"), u"offer"_s, i18nc("@action:button", "Go Back…")}, 0, 0, true);
            if (id != 0) {
                watch(id);
            }
        }
    }

    // A reason to look at the rings.
    QString last = readState(stateFile);
    const QString now = core.supported() ? core.attention() : u"none"_s;
    if (now != last) {
        writeState(stateFile, now);
        if (now != u"none"_s) {
            const QString title = i18nc("@title notification", "Rings need your attention");
            const QString body = now == u"space"_s
                ? i18nc("@info notification", "Free space on the disk is running low. Choose which Rings to keep: nothing is deleted without you.")
                : i18nc("@info notification %1 is a number", "There are more Rings than the %1 you chose. Choose what to do: nothing is deleted without you.", core.limit());
            const uint id = postNotification(title, body, {u"default"_s, i18nc("@action:button", "Open Rings"), u"open"_s, i18nc("@action:button", "Open Rings")}, 0, -1, false);
            if (id == 0) {
                return 1;
            }
            watch(id);
        }
    }

    // A going back that waits for the shutdown: one process keeps the notice
    // while it lasts (a second one, from the login and from the state
    // change, leaves it to the first).
    static QLockFile lock(QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + u"/@DISTRO_ID@-rings-pending.lock"_s);
    lock.setStaleLockTime(0);
    if (core.supported() && !core.pending().isEmpty() && lock.tryLock(0)) {
        auto *notice = new PendingNotice(&core, [](const QString &title, const QString &body, const QStringList &actions, uint replaces) {
            return postNotification(title, body, actions, replaces, 0, true);
        }, closeNotification, [pending, maybeQuit](bool active) {
            if (!active) {
                *pending = nullptr;
                maybeQuit();
            }
        }, &app);
        *pending = notice;
        bus.connect(service, path, service, u"ActionInvoked"_s, notice, SLOT(actionInvoked(uint, QString)));
        bus.connect(service, path, service, u"NotificationClosed"_s, notice, SLOT(notificationClosed(uint, uint)));
        QObject::connect(&core, &RingsCore::changed, notice, [notice] { notice->update(); });
        notice->update();
        if (!*pending) {
            // No going back is waiting: nothing to keep.
            lock.unlock();
        }
    }
    if (*open <= 0 && !*pending) {
        return 0;
    }
    // The answers to the notices above, at most ten minutes (the pending
    // notice has no end but its request).
    QTimer::singleShot(10 * 60 * 1000, &app, [pending, &app] {
        if (!*pending) {
            app.quit();
        }
    });
    return -1;
}

} // namespace

int main(int argc, char *argv[])
{
    const QString command = argc > 1 ? QString::fromLocal8Bit(argv[1]) : QString();
    if (command == u"new"_s || command == u"list"_s || command == u"notice"_s) {
        QCoreApplication app(argc, argv);
        KLocalizedString::setApplicationDomain(TRANSLATION_DOMAIN);
        if (command == u"new"_s) {
            return commandNew(argc > 2 ? QString::fromLocal8Bit(argv[2]) : QString());
        }
        if (command == u"list"_s) {
            return commandList();
        }
        const int result = commandNotice(app);
        return result < 0 ? app.exec() : result;
    }

    QApplication app(argc, argv);
    KLocalizedString::setApplicationDomain(TRANSLATION_DOMAIN);
    KAboutData about(QStringLiteral(APP_ID),
                     i18nc("@title the app's full name", "@DISTRO_BRAND@ Rings"),
                     QStringLiteral(APP_VERSION),
                     i18nc("@info", "Go back to how the system was before a change"),
                     KAboutLicense::GPL_V3);
    about.setDesktopFileName(QStringLiteral(APP_ID));
    KAboutData::setApplicationData(about);
    QGuiApplication::setApplicationDisplayName(QString());
    QApplication::setWindowIcon(QIcon::fromTheme(QStringLiteral("@DISTRO_ID@-rings")));

    QCommandLineParser parser;
    about.setupCommandLine(&parser);
    parser.addPositionalArgument(u"new"_s, i18nc("@info:shell", "Make a ring now, with an optional note"), u"[new [note] | list | undo]"_s);
    parser.process(app);
    about.processCommandLine(&parser);

    auto *core = new RingsCore(&app);
    auto *files = new RingFiles(&app);
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    engine.rootContext()->setContextProperty(u"rings"_s, core);
    engine.rootContext()->setContextProperty(u"ringFiles"_s, files);
    // "undo": opens on the question for the way back (from the notice after
    // a going back); the answer is still the user's.
    engine.rootContext()->setContextProperty(u"startupAction"_s, parser.positionalArguments().value(0));
    engine.loadFromModule("Rings", "Main");
    if (engine.rootObjects().isEmpty()) {
        return 1;
    }
    // The helper looks again (no password): the changes up to now.
    if (core->helperAvailable()) {
        core->refresh();
    }
    return app.exec();
}
