/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "sessioncontrol.h"

#include "autostart.h"
#include "sessionrestore.h"

#include <KIO/ApplicationLauncherJob>
#include <KIO/CommandLauncherJob>
#include <KIO/OpenUrlJob>
#include <KService>
#include <KUser>

#include <wayland-client.h>

#include <QGuiApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusArgument>
#include <QDBusReply>
#include <QDBusVariant>
#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QMimeDatabase>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTimer>
#include <QXmlStreamReader>

#include <algorithm>
#include <csignal>
#include <sys/stat.h>
#include <unistd.h>

using namespace Qt::StringLiterals;

namespace
{
void callSession(const QString &service, const QString &path, const QString &interface, const QString &method)
{
    QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(service, path, interface, method));
}
}

QString SessionControl::sessionType() const
{
    return qEnvironmentVariable("XDG_SESSION_TYPE");
}

namespace
{
// The keys held while a file from another window is dragged over the shell.
// KWin gives the keyboard to the window under a drag together with the
// modifier state (wl_keyboard enter and modifiers; DragAndDropInputFilter,
// takeActivity), but sends no key event, so Qt's own idea of the held keys
// stays empty. A keyboard object of our own follows enter, leave and
// modifiers. (KWin 6.3.6's org_kde_kwin_keystate reports Ctrl and Shift as
// not pressed while they are held: traced in the VM.)
struct KeyboardWatch {
    wl_keyboard *keyboard = nullptr;
    bool focused = false;
    uint32_t mask = 0;
};
KeyboardWatch keyboardWatch;

void onKeymap(void *, wl_keyboard *, uint32_t, int32_t fd, uint32_t)
{
    close(fd);
}
void onEnter(void *, wl_keyboard *, uint32_t, wl_surface *, wl_array *)
{
    keyboardWatch.focused = true;
}
void onLeave(void *, wl_keyboard *, uint32_t, wl_surface *)
{
    keyboardWatch.focused = false;
    keyboardWatch.mask = 0;
}
void onKey(void *, wl_keyboard *, uint32_t, uint32_t, uint32_t, uint32_t)
{
}
void onModifiers(void *, wl_keyboard *, uint32_t, uint32_t depressed, uint32_t latched, uint32_t, uint32_t)
{
    keyboardWatch.mask = depressed | latched;
}
void onRepeatInfo(void *, wl_keyboard *, int32_t, int32_t)
{
}
const wl_keyboard_listener keyboardListener = {onKeymap, onEnter, onLeave, onKey, onModifiers, onRepeatInfo};

void watchKeyboard()
{
    auto *wayland = qGuiApp ? qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>() : nullptr;
    if (keyboardWatch.keyboard || !wayland || !wayland->seat()) {
        return;
    }
    keyboardWatch.keyboard = wl_seat_get_keyboard(wayland->seat());
    wl_keyboard_add_listener(keyboardWatch.keyboard, &keyboardListener, nullptr);
}
}

SessionControl::SessionControl(QObject *parent)
    : QObject(parent)
{
    watchKeyboard();
}

int SessionControl::activeModifiers() const
{
    Qt::KeyboardModifiers modifiers = QGuiApplication::keyboardModifiers();
    if (!keyboardWatch.keyboard) {
        // X11 (the Safe Graphics session): the server knows the keys.
        modifiers |= QGuiApplication::queryKeyboardModifiers();
    } else if (keyboardWatch.focused) {
        // The core modifiers of every XKB keymap: Shift, Lock, Control,
        // Mod1 (Alt), Mod2, Mod3, Mod4 (Super), Mod5.
        const uint32_t mask = keyboardWatch.mask;
        if (mask & (1u << 0)) {
            modifiers |= Qt::ShiftModifier;
        }
        if (mask & (1u << 2)) {
            modifiers |= Qt::ControlModifier;
        }
        if (mask & (1u << 3)) {
            modifiers |= Qt::AltModifier;
        }
        if (mask & (1u << 6)) {
            modifiers |= Qt::MetaModifier;
        }
    }
    return int(modifiers);
}

QString SessionControl::iconForUrl(const QUrl &url) const
{
    const QMimeDatabase mimes;
    const QString icon = url.isLocalFile() ? mimes.mimeTypeForFile(url.toLocalFile()).iconName() : mimes.mimeTypeForUrl(url).iconName();
    return icon.isEmpty() ? u"unknown"_s : icon;
}

void SessionControl::launch(const QString &desktopId)
{
    const KService::Ptr service = KService::serviceByDesktopName(desktopId);
    if (!service) {
        qWarning("No application %s", qPrintable(desktopId));
        return;
    }
    auto job = new KIO::ApplicationLauncherJob(service);
    job->start();
}

void SessionControl::openSettings(const QString &page)
{
    auto job = new KIO::CommandLauncherJob(QStringLiteral("@DISTRO_ID@-settings"), {page});
    // Startup feedback and the dock icon of the application.
    job->setDesktopName(QStringLiteral("@DISTRO_ID@-settings"));
    job->start();
}

namespace
{
KService::Ptr serviceFor(const QString &desktopId)
{
    return KService::serviceByStorageId(desktopId.endsWith(u".desktop"_s) ? desktopId : desktopId + u".desktop"_s);
}
}

bool SessionControl::autostartEnabled(const QString &desktopId) const
{
    return !desktopId.isEmpty() && Autostart::isEnabled(Autostart::directory(), desktopId);
}

void SessionControl::setAutostart(const QString &desktopId, bool enabled)
{
    const KService::Ptr service = serviceFor(desktopId);
    Autostart::setEnabled(Autostart::directory(), desktopId, service ? service->entryPath() : QString(), enabled);
}

bool SessionControl::canShowInFiles(const QString &desktopId) const
{
    const KService::Ptr service = serviceFor(desktopId);
    return service && QFile::exists(service->entryPath()) && service->storageId() != u"org.kde.dolphin.desktop"_s;
}

QString SessionControl::userName() const
{
    const KUser user(KUser::UseRealUserID);
    const QString full = user.property(KUser::FullName).toString().trimmed();
    return full.isEmpty() ? user.loginName() : full;
}

QUrl SessionControl::userPicture() const
{
    const QString path = KUser(KUser::UseRealUserID).faceIconPath();
    return path.isEmpty() ? QUrl() : QUrl::fromLocalFile(path);
}

void SessionControl::showInFiles(const QString &desktopId)
{
    const KService::Ptr service = serviceFor(desktopId);
    if (!service) {
        return;
    }
    auto job = new KIO::CommandLauncherJob(QStringLiteral("dolphin"), {QStringLiteral("--select"), service->entryPath()});
    job->setDesktopName(QStringLiteral("org.kde.dolphin"));
    job->start();
}

void SessionControl::showFile(const QUrl &url)
{
    if (!url.isLocalFile()) {
        return;
    }
    auto job = new KIO::CommandLauncherJob(QStringLiteral("dolphin"), {QStringLiteral("--select"), url.toLocalFile()});
    job->setDesktopName(QStringLiteral("org.kde.dolphin"));
    job->start();
}

void SessionControl::openRecentFiles()
{
    // kio-extras' recentlyused worker, which reads the same local list as
    // recentDocuments() (TODO(verify): the worker is installed with
    // kio-extras on the system; checked in the VM run of the taskbar).
    auto job = new KIO::CommandLauncherJob(QStringLiteral("dolphin"), {QStringLiteral("recentlyused:/files")});
    job->setDesktopName(QStringLiteral("org.kde.dolphin"));
    job->start();
}

void SessionControl::openUrl(const QUrl &url)
{
    auto job = new KIO::OpenUrlJob(url);
    job->start();
}

// KDE and GTK applications record documents in recently-used.xbel.
QVariantList SessionControl::recentDocuments(int limit) const
{
    QFile file(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/recently-used.xbel"_s);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    struct Entry {
        QUrl url;
        QDateTime modified;
    };
    QList<Entry> entries;
    QXmlStreamReader xml(&file);
    while (!xml.atEnd()) {
        if (xml.readNext() == QXmlStreamReader::StartElement && xml.name() == u"bookmark"_s) {
            const auto attributes = xml.attributes();
            const QUrl url(attributes.value(u"href"_s).toString());
            const QDateTime modified = QDateTime::fromString(attributes.value(u"modified"_s).toString(), Qt::ISODate);
            if (url.isLocalFile() && QFileInfo(url.toLocalFile()).isFile()) {
                entries.append({url, modified});
            }
        }
    }
    std::sort(entries.begin(), entries.end(), [](const Entry &a, const Entry &b) {
        return a.modified > b.modified;
    });
    QVariantList result;
    QMimeDatabase mimes;
    for (const Entry &entry : std::as_const(entries)) {
        if (result.size() >= limit) {
            break;
        }
        const QString file = entry.url.toLocalFile();
        result.append(QVariantMap{
            {u"name"_s, entry.url.fileName()},
            {u"url"_s, entry.url},
            {u"path"_s, file},
            {u"iconName"_s, mimes.mimeTypeForFile(file).iconName()},
            {u"modified"_s, entry.modified.toLocalTime()},
            {u"suffix"_s, QFileInfo(file).suffix().toUpper().left(4)},
        });
    }
    return result;
}

// Applications started from the shell run in their own unit of the user's
// systemd: ending the unit ends every process of the application, and the
// unit is then reset, so a forced quit does not show as a failed unit. A
// process outside such a unit is killed directly. Every call to systemd is
// asynchronous: the shell's main thread never waits for it, also when the
// service manager is slow under memory pressure (ADR-0172). Returns whether
// the request was started (the process exists and belongs to the user).
bool SessionControl::forceQuit(int pid)
{
    if (pid <= 1) {
        return false;
    }
    struct stat info;
    const QByteArray proc = QByteArray("/proc/") + QByteArray::number(pid);
    if (::stat(proc.constData(), &info) != 0 || info.st_uid != ::getuid()) {
        return false;
    }

    const QString systemd = u"org.freedesktop.systemd1"_s;
    const QString manager = u"org.freedesktop.systemd1.Manager"_s;
    auto bus = QDBusConnection::sessionBus();
    auto find = QDBusMessage::createMethodCall(systemd, u"/org/freedesktop/systemd1"_s, manager, u"GetUnitByPID"_s);
    find.setArguments({uint(pid)});
    auto found = new QDBusPendingCallWatcher(bus.asyncCall(find, 2000), this);
    connect(found, &QDBusPendingCallWatcher::finished, this, [this, pid, bus, systemd](QDBusPendingCallWatcher *call) mutable {
        call->deleteLater();
        const QDBusPendingReply<QDBusObjectPath> unit = *call;
        if (unit.isError()) {
            ::kill(pid, SIGKILL);
            return;
        }
        const QString path = unit.value().path();
        auto get = QDBusMessage::createMethodCall(systemd, path, u"org.freedesktop.DBus.Properties"_s, u"Get"_s);
        get.setArguments({u"org.freedesktop.systemd1.Unit"_s, u"Id"_s});
        auto named = new QDBusPendingCallWatcher(bus.asyncCall(get, 2000), this);
        connect(named, &QDBusPendingCallWatcher::finished, this, [this, pid, bus, systemd, path](QDBusPendingCallWatcher *call) mutable {
            call->deleteLater();
            const QDBusPendingReply<QDBusVariant> id = *call;
            const QString unitName = id.isError() ? QString() : id.value().variant().toString();
            // Only application units (app-<desktop id>@<n>.service or
            // app-<desktop id>-<n>.scope), never the session's own services.
            static const QRegularExpression appUnit(u"^(app-.+)[@-][^@-]+\\.(service|scope)$"_s);
            const auto match = appUnit.match(unitName);
            if (!match.hasMatch()) {
                ::kill(pid, SIGKILL);
                return;
            }
            auto kill = QDBusMessage::createMethodCall(systemd, path, u"org.freedesktop.systemd1.Unit"_s, u"Kill"_s);
            kill.setArguments({u"all"_s, int(SIGKILL)});
            const QString base = match.captured(1);
            auto killed = new QDBusPendingCallWatcher(bus.asyncCall(kill, 2000), this);
            connect(killed, &QDBusPendingCallWatcher::finished, this, [this, pid, base](QDBusPendingCallWatcher *call) {
                call->deleteLater();
                if (call->isError()) {
                    ::kill(pid, SIGKILL);
                    return;
                }
                QTimer::singleShot(1000, this, [this, base] {
                    resetFailedUnits(base);
                });
            });
        });
    });
    return true;
}

namespace
{
// The start time of PID in clock ticks since boot (field 22 of /proc/PID/stat), 0 when it is gone.
qulonglong startTimeOf(int pid)
{
    QFile file(u"/proc/%1/stat"_s.arg(pid));
    if (!file.open(QIODevice::ReadOnly)) {
        return 0;
    }
    const QByteArray text = file.readAll();
    // The name in parentheses may hold spaces: count from the last ")".
    const QList<QByteArray> fields = text.mid(text.lastIndexOf(')') + 2).split(' ');
    // State is field 3: field 22 is the 20th after it.
    return fields.size() > 19 ? fields.at(19).toULongLong() : 0;
}
}

void SessionControl::forceQuitAfter(int pid, int delayMs)
{
    const qulonglong started = startTimeOf(pid);
    if (started == 0) {
        return;
    }
    QTimer::singleShot(delayMs, this, [this, pid, started] {
        if (startTimeOf(pid) == started) {
            forceQuit(pid);
        }
    });
}

// Forgets the failed state of the units of one application (BASE is
// "app-<desktop id>"), without waiting for the service manager.
void SessionControl::resetFailedUnits(const QString &base)
{
    auto bus = QDBusConnection::sessionBus();
    const QString systemd = u"org.freedesktop.systemd1"_s;
    auto list = QDBusMessage::createMethodCall(systemd, u"/org/freedesktop/systemd1"_s, u"org.freedesktop.systemd1.Manager"_s, u"ListUnitsByPatterns"_s);
    list.setArguments({QStringList{u"failed"_s}, QStringList{base + u"@*"_s, base + u"-*"_s}});
    auto listed = new QDBusPendingCallWatcher(bus.asyncCall(list, 2000), this);
    connect(listed, &QDBusPendingCallWatcher::finished, this, [bus, systemd](QDBusPendingCallWatcher *call) mutable {
        call->deleteLater();
        const QDBusMessage reply = call->reply();
        if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
            return;
        }
        // a(ssssssouso): the first field of each entry is the unit name.
        const QDBusArgument units = reply.arguments().constFirst().value<QDBusArgument>();
        units.beginArray();
        while (!units.atEnd()) {
            QString name, description, load, active, sub, following, jobType;
            QDBusObjectPath unitPath, jobPath;
            uint jobId;
            units.beginStructure();
            units >> name >> description >> load >> active >> sub >> following >> unitPath >> jobId >> jobType >> jobPath;
            units.endStructure();
            auto reset = QDBusMessage::createMethodCall(systemd, u"/org/freedesktop/systemd1"_s, u"org.freedesktop.systemd1.Manager"_s, u"ResetFailedUnit"_s);
            reset.setArguments({name});
            bus.asyncCall(reset);
        }
        units.endArray();
    });
}

bool SessionControl::reopenWindows() const
{
    return SessionRestore::reopenWindows();
}

void SessionControl::setReopenWindows(bool reopen)
{
    SessionRestore::setReopenWindows(reopen);
}

void SessionControl::lockScreen()
{
    callSession(u"org.freedesktop.ScreenSaver"_s, u"/ScreenSaver"_s, u"org.freedesktop.ScreenSaver"_s, u"Lock"_s);
}

void SessionControl::sleep()
{
    auto message = QDBusMessage::createMethodCall(u"org.freedesktop.login1"_s,
                                                  u"/org/freedesktop/login1"_s,
                                                  u"org.freedesktop.login1.Manager"_s,
                                                  u"Suspend"_s);
    message.setArguments({true});
    QDBusConnection::systemBus().asyncCall(message);
}

void SessionControl::restart()
{
    callSession(u"org.kde.Shutdown"_s, u"/Shutdown"_s, u"org.kde.Shutdown"_s, u"logoutAndReboot"_s);
}

void SessionControl::shutDown()
{
    callSession(u"org.kde.Shutdown"_s, u"/Shutdown"_s, u"org.kde.Shutdown"_s, u"logoutAndShutdown"_s);
}

void SessionControl::logOut()
{
    callSession(u"org.kde.Shutdown"_s, u"/Shutdown"_s, u"org.kde.Shutdown"_s, u"logout"_s);
}
