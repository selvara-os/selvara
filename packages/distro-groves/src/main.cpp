/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "sleepservice.h"

#include <KSignalHandler>

#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMetaType>

#include <csignal>
#include <cstdio>

using namespace Qt::Literals::StringLiterals;

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setApplicationName(QStringLiteral(DISTRO_ID "-groves-sleep"));

    QCommandLineParser parser;
    parser.setApplicationDescription(u"Puts the apps of inactive Groves to sleep and wakes them."_s);
    parser.addHelpOption();
    const QCommandLineOption wakeRecorded(u"wake-recorded"_s, u"Wake every app an earlier run left asleep, then leave."_s);
    const QCommandLineOption check(u"check"_s, u"Print what would happen to the given units, as JSON lines, without freezing anything."_s);
    parser.addOption(wakeRecorded);
    parser.addOption(check);
    parser.addPositionalArgument(u"units"_s, u"With --check: the app units to look at."_s, u"[unit...]"_s);
    parser.process(app);

    qDBusRegisterMetaType<StringMap>();

    if (parser.isSet(wakeRecorded)) {
        return SleepService::wakeRecorded() == 0 ? 0 : 1;
    }

    if (parser.isSet(check)) {
        SleepService service(true);
        service.check(parser.positionalArguments(), [](const QByteArray &output) {
            std::fwrite(output.constData(), 1, size_t(output.size()), stdout);
            std::fflush(stdout);
            QCoreApplication::exit(0);
        });
        return app.exec();
    }

    // An earlier run that ended without waking its apps (it crashed, or was
    // started outside systemd and killed) is put right before anything else.
    SleepService::wakeRecorded();

    SleepService service(false);
    QDBusConnection bus = QDBusConnection::sessionBus();
    const QString name = QStringLiteral("org." DISTRO_ID ".Groves.Sleep");
    if (!bus.registerObject(QStringLiteral("/org/" DISTRO_ID "/Groves/Sleep"),
                            name,
                            &service,
                            QDBusConnection::ExportScriptableSlots | QDBusConnection::ExportScriptableSignals)) {
        qCritical("cannot register the D-Bus object");
        return 1;
    }
    if (!bus.registerService(name)) {
        qCritical("%s is already running", qPrintable(name));
        return 1;
    }

    // Leaving wakes every app: no app is ever left asleep by this process.
    auto leave = [&service] {
        service.wakeAllNow();
        QCoreApplication::quit();
    };
    KSignalHandler::self()->watchSignal(SIGTERM);
    KSignalHandler::self()->watchSignal(SIGINT);
    QObject::connect(KSignalHandler::self(), &KSignalHandler::signalReceived, &app, leave);
    QObject::connect(&service, &SleepService::idle, &app, leave);

    return app.exec();
}
