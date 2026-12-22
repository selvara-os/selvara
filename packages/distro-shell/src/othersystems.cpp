/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "othersystems.h"

#include <QDBusAbstractAdaptor>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#include <QProcess>
#include <QTimer>
#include <QVariantMap>

using namespace Qt::StringLiterals;

namespace
{
const QString helper = u"/usr/libexec/@DISTRO_ID@/other-system"_s;
const QString shutdownService = u"org.kde.Shutdown"_s;

// A property of a system service, or an invalid variant.
QVariant systemProperty(const QString &service, const QString &path, const QString &interface, const QString &name)
{
    auto message = QDBusMessage::createMethodCall(service, path, u"org.freedesktop.DBus.Properties"_s, u"Get"_s);
    message.setArguments({interface, name});
    const QDBusReply<QDBusVariant> reply = QDBusConnection::systemBus().call(message, QDBus::Block, 2000);
    return reply.isValid() ? reply.value().variant() : QVariant();
}
}

// The action "restart-other-system" of the Actions menu
// (data/actions/restart-other-system.action) runs here.
class OtherSystemsActionHandler : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.@DISTRO_ID@.ActionHandler")

public:
    explicit OtherSystemsActionHandler(OtherSystems *parent)
        : QDBusAbstractAdaptor(parent)
        , m_systems(parent)
    {
    }

public Q_SLOTS:
    void trigger(const QString &id, const QVariantMap &target)
    {
        Q_UNUSED(id)
        Q_UNUSED(target)
        m_systems->askRestart(QString());
    }

private:
    OtherSystems *m_systems;
};

OtherSystems::OtherSystems(QObject *parent)
    : QObject(parent)
{
    m_run = [this](const QString &program, const QStringList &arguments, std::function<void(int, const QString &)> done) {
        auto process = new QProcess(this);
        process->setProcessChannelMode(QProcess::SeparateChannels);
        connect(process, &QProcess::finished, this, [process, done](int code, QProcess::ExitStatus status) {
            const QString output = QString::fromUtf8(process->readAllStandardOutput());
            if (status != QProcess::NormalExit) {
                code = -1;
            }
            const QByteArray errors = process->readAllStandardError().trimmed();
            if (code != 0 && !errors.isEmpty()) {
                qWarning("other-system: %s", errors.constData());
            }
            process->deleteLater();
            done(code, output);
        });
        connect(process, &QProcess::errorOccurred, this, [process, done](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                process->deleteLater();
                done(-1, QString());
            }
        });
        process->start(program, arguments);
    };
    new OtherSystemsActionHandler(this);
    QTimer::singleShot(0, this, &OtherSystems::refresh);
}

void OtherSystems::exportOnBus()
{
    QDBusConnection::sessionBus().registerObject(u"/OtherSystems"_s, this,
                                                 QDBusConnection::ExportScriptableInvokables | QDBusConnection::ExportScriptableSlots
                                                     | QDBusConnection::ExportAdaptors);
}

void OtherSystems::setRunner(const Runner &runner)
{
    m_run = runner;
}

QVariantList OtherSystems::parse(const QString &output)
{
    QVariantList systems;
    const QStringList lines = output.split(u'\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const QStringList fields = line.split(u'\t');
        if (fields.size() != 3 || fields.at(0).isEmpty() || fields.at(2).trimmed().isEmpty()) {
            continue;
        }
        systems.append(QVariantMap{{u"id"_s, fields.at(0)}, {u"kind"_s, fields.at(1)}, {u"name"_s, fields.at(2).trimmed()}});
    }
    return systems;
}

QVariantList OtherSystems::systems() const
{
    return m_systems;
}

bool OtherSystems::busy() const
{
    return m_busy;
}

QString OtherSystems::nameOf(const QString &id) const
{
    for (const QVariant &system : m_systems) {
        const QVariantMap map = system.toMap();
        if (map.value(u"id"_s).toString() == id) {
            return map.value(u"name"_s).toString();
        }
    }
    return {};
}

QStringList OtherSystems::ids() const
{
    QStringList list;
    for (const QVariant &system : m_systems) {
        list << system.toMap().value(u"id"_s).toString();
    }
    return list;
}

void OtherSystems::refresh()
{
    m_run(helper, {u"list"_s}, [this](int code, const QString &output) {
        const QVariantList systems = code == 0 ? parse(output) : QVariantList();
        if (systems != m_systems) {
            m_systems = systems;
            Q_EMIT systemsChanged();
        }
    });
}

void OtherSystems::askRestart(const QString &id)
{
    const QString chosen = id.isEmpty() && !m_systems.isEmpty() ? m_systems.constFirst().toMap().value(u"id"_s).toString() : id;
    const QString name = nameOf(chosen);
    if (name.isEmpty()) {
        return;
    }
    Q_EMIT restartRequested(chosen, name);
}

void OtherSystems::setBusy(bool busy)
{
    if (m_busy != busy) {
        m_busy = busy;
        Q_EMIT busyChanged();
    }
}

void OtherSystems::restartInto(const QString &id)
{
    const QString name = nameOf(id);
    if (name.isEmpty() || m_busy) {
        return;
    }
    setBusy(true);
    m_run(u"pkexec"_s, {helper, u"restart-into"_s, id}, [this, id, name](int code, const QString &) {
        setBusy(false);
        if (code != 0) {
            Q_EMIT restartFailed(id, name);
            return;
        }
        watchForCancel();
        QDBusConnection::sessionBus().asyncCall(
            QDBusMessage::createMethodCall(shutdownService, u"/Shutdown"_s, u"org.kde.Shutdown"_s, u"logoutAndReboot"_s));
    });
}

// ksmserver's logout ends with the restart, or with its service leaving the
// bus when an application cancels it (plasma-shutdown quits). The choice
// is taken back only when the computer is not going down by then.
void OtherSystems::watchForCancel()
{
    if (!m_shutdownWatcher) {
        m_shutdownWatcher = new QDBusServiceWatcher(shutdownService, QDBusConnection::sessionBus(), QDBusServiceWatcher::WatchForUnregistration, this);
        connect(m_shutdownWatcher, &QDBusServiceWatcher::serviceUnregistered, this, [this] {
            QTimer::singleShot(3000, this, &OtherSystems::cancelIfStillRunning);
        });
    }
}

void OtherSystems::cancelIfStillRunning()
{
    const QVariant preparing =
        systemProperty(u"org.freedesktop.login1"_s, u"/org/freedesktop/login1"_s, u"org.freedesktop.login1.Manager"_s, u"PreparingForShutdown"_s);
    const QVariant state =
        systemProperty(u"org.freedesktop.systemd1"_s, u"/org/freedesktop/systemd1"_s, u"org.freedesktop.systemd1.Manager"_s, u"SystemState"_s);
    if (preparing.toBool() || state.toString() == u"stopping"_s) {
        return;
    }
    m_run(u"pkexec"_s, {helper, u"cancel"_s}, [](int, const QString &) {});
}

#include "othersystems.moc"
