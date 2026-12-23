// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
#include "backend.h"

#include <KAboutData>
#include <KDBusService>
#include <KLocalizedContext>
#include <KLocalizedString>
#include <QApplication>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QCommandLineParser>
#include <QDir>
#include <QFile>
#include <QIcon>
#include <QProcess>
#include <QSet>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimer>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>

using namespace Qt::StringLiterals;

static bool runSystemctl(const QStringList &arguments)
{
    QProcess process;
    process.start(QStringLiteral("systemctl"), QStringList{QStringLiteral("--user")} + arguments);
    if (!process.waitForStarted(1000) || !process.waitForFinished(1500)) {
        process.kill();
        process.waitForFinished(500);
        return false;
    }
    return process.exitStatus() == QProcess::NormalExit && process.exitCode() == 0;
}

static void scheduleNextReminder(SelvaraCalendar::CalendarStore *store)
{
    const QString unitName = QStringLiteral(APP_ID) + QStringLiteral("-reminder.timer");
    const QString config = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + u"/systemd/user"_s;
    const QString timerPath = config + u"/"_s + unitName;
    QDir().mkpath(config);
    const QDateTime next = store->nextReminder();
    if (!next.isValid()) {
        runSystemctl({u"disable"_s, u"--now"_s, unitName});
        QFile::remove(timerPath);
        runSystemctl({u"daemon-reload"_s});
        return;
    }
    QSaveFile file(timerPath);
    if (!file.open(QIODevice::WriteOnly)) {
        return;
    }
    const QString calendarTime = next.toUTC().toString(u"yyyy-MM-dd HH:mm:ss 'UTC'"_s);
    const QByteArray unit = QStringLiteral("[Unit]\nDescription=Selvara Calendar reminder timer\n\n[Timer]\nOnCalendar=%1\nPersistent=true\nAccuracySec=1s\nUnit=%2-reminder.service\n\n[Install]\nWantedBy=timers.target\n")
                                .arg(calendarTime)
                                .arg(QStringLiteral(APP_ID))
                                .toUtf8();
    if (file.write(unit) != unit.size() || !file.commit()) {
        return;
    }
    runSystemctl({u"daemon-reload"_s});
    runSystemctl({u"enable"_s, unitName});
    runSystemctl({u"restart"_s, unitName});
}

static void deliverDueReminders(SelvaraCalendar::CalendarStore *store)
{
    const QDateTime now = QDateTime::currentDateTime();
    const auto reminders = store->dueReminders(now.addSecs(-600), now.addSecs(2));
    QDBusInterface notifications(QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("/org/freedesktop/Notifications"),
                                 QStringLiteral("org.freedesktop.Notifications"), QDBusConnection::sessionBus());
    // Reminders already shown are remembered for a day, so a timer that runs
    // twice never shows the same one twice.
    const QString seenPath = store->folder() + u"/reminders-shown.txt"_s;
    QSet<QString> seen;
    QStringList kept;
    if (QFile file(seenPath); file.open(QIODevice::ReadOnly)) {
        for (const QString &line : QString::fromUtf8(file.readAll()).split(u'\n', Qt::SkipEmptyParts)) {
            const qint64 at = line.section(u'|', -1).toLongLong();
            if (at > now.addDays(-1).toMSecsSinceEpoch()) {
                seen.insert(line);
                kept.append(line);
            }
        }
    }
    if (notifications.isValid()) {
        for (const auto &item : reminders) {
            const auto reminder = item.toMap();
            const QString key = reminder.value(u"uid"_s).toString() + u"|"_s + QString::number(reminder.value(u"triggerMs"_s).toLongLong());
            if (seen.contains(key)) {
                continue;
            }
            kept.append(key);
            notifications.call(QStringLiteral("Notify"), QStringLiteral("Calendar"), uint(0), QStringLiteral(APP_ID),
                               reminder.value(u"title"_s).toString(), QString(), QStringList(), QVariantMap(), qint32(0));
        }
    }
    QSaveFile seenFile(seenPath);
    if (seenFile.open(QIODevice::WriteOnly)) {
        seenFile.write(kept.join(u'\n').toUtf8());
        seenFile.commit();
        QFile::setPermissions(seenPath, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    }
    scheduleNextReminder(store);
}

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    KLocalizedString::setApplicationDomain(TRANSLATION_DOMAIN);
    KAboutData about(QStringLiteral(APP_ID), i18nc("@title:window", "@DISTRO_BRAND@ Calendar"), QStringLiteral(APP_VERSION),
                     i18nc("@info", "Organize local events and reminders"), KAboutLicense::GPL_V3);
    about.setDesktopFileName(QStringLiteral(APP_ID));
    about.setOrganizationDomain(QByteArrayLiteral("@DISTRO_ID@.org"));
    KAboutData::setApplicationData(about);
    app.setApplicationName(QStringLiteral(APP_ID));
    // The window says "Calendar" alone, not the full name after it (ADR-0453).
    QGuiApplication::setApplicationDisplayName(QString());
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral(APP_ID)));

    QCommandLineParser parser;
    about.setupCommandLine(&parser);
    parser.addPositionalArgument(QStringLiteral("files"), i18nc("@info:shell", "Calendar files to open"), QStringLiteral("[files...]") );
    QCommandLineOption deliverOption(QStringLiteral("deliver-reminders"), i18nc("@option", "Deliver due calendar reminders"));
    parser.addOption(deliverOption);
    QCommandLineOption captureOption(QStringLiteral("test-capture"), i18nc("@option", "Save the calendar window for a visual test"), QStringLiteral("file"));
    parser.addOption(captureOption);
    parser.process(app);
    about.processCommandLine(&parser);

    SelvaraCalendar::Backend backend;
    if (parser.isSet(deliverOption)) {
        deliverDueReminders(backend.store());
        return 0;
    }
    scheduleNextReminder(backend.store());
    QTimer reminderDebounce;
    reminderDebounce.setSingleShot(true);
    reminderDebounce.setInterval(500);
    QObject::connect(backend.store(), &SelvaraCalendar::CalendarStore::changed, &reminderDebounce, [&] {
        reminderDebounce.start();
    });
    QObject::connect(&reminderDebounce, &QTimer::timeout, &app, [&] {
        scheduleNextReminder(backend.store());
    });
    KDBusService service(KDBusService::Unique);
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    engine.rootContext()->setContextProperty(u"backend"_s, &backend);
    engine.rootContext()->setContextProperty(u"initialCalendarView"_s, qEnvironmentVariable("SELVARA_TEST_VIEW", QStringLiteral("month")));
    engine.rootContext()->setContextProperty(u"initialAppearance"_s, qEnvironmentVariable("SELVARA_TEST_APPEARANCE", QStringLiteral("System")));
    engine.loadFromModule(QStringLiteral("SelvaraCalendar"), QStringLiteral("Main"));
    if (engine.rootObjects().isEmpty()) {
        return 1;
    }
    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    if (!window) {
        return 1;
    }
    QObject::connect(&service, &KDBusService::activateRequested, window,
                     [window, &backend](const QStringList &arguments, const QString &) {
                         window->show();
                         window->requestActivate();
                         backend.openUrls(arguments);
                     });
    backend.openUrls(parser.positionalArguments());
    if (parser.isSet(captureOption)) {
        const QString outputPath = parser.value(captureOption);
        window->requestActivate();
        QTimer::singleShot(1800, window, [window, outputPath, &app] {
            const QImage image = window->grabWindow();
            if (image.isNull() || !image.save(outputPath)) {
                qWarning("The calendar window could not be captured");
                app.exit(2);
                return;
            }
            app.exit(0);
        });
    }
    return app.exec();
}
