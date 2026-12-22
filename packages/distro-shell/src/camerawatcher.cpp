/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "camerawatcher.h"

#include <QDir>
#include <QFile>
#include <QSocketNotifier>
#include <QThreadPool>

#include <dirent.h>
#include <fcntl.h>
#include <sys/inotify.h>
#include <sys/stat.h>
#include <unistd.h>

#include <array>
#include <cerrno>
#include <climits>
#include <cstring>

using namespace Qt::StringLiterals;

namespace
{
// Several opens and closes come together (an application probing every
// camera, a call starting): one scan after they settle.
constexpr int settleMs = 250;
// Without inotify on the devices, the old interval.
constexpr int fallbackMs = 3000;

constexpr uint32_t deviceEvents = IN_OPEN | IN_CLOSE_WRITE | IN_CLOSE_NOWRITE;
// A device file appears or goes (a camera plugged in), or its permissions
// change (the login grants the user access to it).
constexpr uint32_t directoryEvents = IN_CREATE | IN_DELETE | IN_ATTRIB | IN_MOVED_TO | IN_MOVED_FROM;

bool isCameraName(const char *name)
{
    return std::strncmp(name, "video", 5) == 0;
}

QString readLink(const char *path)
{
    std::array<char, PATH_MAX> buffer;
    const ssize_t length = ::readlink(path, buffer.data(), buffer.size() - 1);
    if (length <= 0) {
        return {};
    }
    return QString::fromLocal8Bit(buffer.data(), length);
}

QString programOf(const QByteArray &processDirectory, const char *pid)
{
    QString program = readLink(QByteArray(processDirectory + '/' + pid + "/exe").constData());
    // The file was replaced by an update while the program runs.
    const QString deleted = u" (deleted)"_s;
    if (program.endsWith(deleted)) {
        program.chop(deleted.size());
    }
    // Without access to the executable (another mount namespace), the
    // first word of the command line.
    if (program.isEmpty()) {
        QFile commandLine(QString::fromLocal8Bit(processDirectory + '/' + pid + "/cmdline"));
        if (commandLine.open(QIODevice::ReadOnly)) {
            const QByteArray all = commandLine.read(4096);
            program = QString::fromLocal8Bit(all.left(all.indexOf('\0')));
        }
    }
    return program.section(u'/', -1);
}
}

CameraWatcher::CameraWatcher(QObject *parent, const QString &deviceDirectory, const QString &processDirectory)
    : QObject(parent)
    , m_deviceDirectory(QDir::cleanPath(deviceDirectory))
    , m_processDirectory(QDir::cleanPath(processDirectory))
{
    m_pool.setMaxThreadCount(1);
    m_settle.setSingleShot(true);
    m_settle.setInterval(settleMs);
    connect(&m_settle, &QTimer::timeout, this, &CameraWatcher::startScan);
    m_fallback.setInterval(fallbackMs);
    connect(&m_fallback, &QTimer::timeout, this, &CameraWatcher::startScan);

    m_inotify = ::inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
    if (m_inotify >= 0) {
        m_notifier = new QSocketNotifier(m_inotify, QSocketNotifier::Read, this);
        connect(m_notifier, &QSocketNotifier::activated, this, &CameraWatcher::readEvents);
        m_directoryWatch = ::inotify_add_watch(m_inotify, QFile::encodeName(m_deviceDirectory).constData(), directoryEvents);
    }
    watchDevices();
    startScan();
}

CameraWatcher::~CameraWatcher()
{
    // A scan still running reports to this object: it ends first.
    m_pool.waitForDone();
    if (m_inotify >= 0) {
        ::close(m_inotify);
    }
}

CameraWatcher::Holder CameraWatcher::holder() const
{
    return m_holder;
}

bool CameraWatcher::watching() const
{
    return !m_fallback.isActive();
}

int CameraWatcher::scans() const
{
    return m_scans;
}

bool CameraWatcher::isMediaServer(const QString &program)
{
    // The media server holds a camera on behalf of applications it does not
    // name through the device.
    const QString name = program.section(u'/', -1);
    return name == u"pipewire"_s || name == u"wireplumber"_s;
}

// Every camera device file gets its own watch; the watches of the devices
// gone are dropped by the kernel (IN_IGNORED).
void CameraWatcher::watchDevices()
{
    bool complete = m_inotify >= 0 && m_directoryWatch >= 0;
    if (m_inotify >= 0) {
        const QByteArray directory = QFile::encodeName(m_deviceDirectory);
        if (DIR *dir = ::opendir(directory.constData())) {
            while (const dirent *entry = ::readdir(dir)) {
                if (!isCameraName(entry->d_name)) {
                    continue;
                }
                const QByteArray path = directory + '/' + entry->d_name;
                const int watch = ::inotify_add_watch(m_inotify, path.constData(), deviceEvents);
                if (watch >= 0) {
                    m_deviceWatches.insert(watch, QString::fromLocal8Bit(entry->d_name));
                } else {
                    complete = false;
                }
            }
            ::closedir(dir);
        } else {
            complete = false;
        }
    }
    if (complete) {
        m_fallback.stop();
    } else if (!m_fallback.isActive()) {
        m_fallback.start();
    }
}

void CameraWatcher::readEvents()
{
    alignas(inotify_event) char buffer[4096];
    bool devicesChanged = false;
    bool deviceUsed = false;
    for (;;) {
        const ssize_t length = ::read(m_inotify, buffer, sizeof buffer);
        if (length <= 0) {
            break;
        }
        for (ssize_t offset = 0; offset < length;) {
            const auto *event = reinterpret_cast<const inotify_event *>(buffer + offset);
            offset += sizeof(inotify_event) + event->len;
            if (event->mask & IN_IGNORED) {
                m_deviceWatches.remove(event->wd);
                continue;
            }
            if (event->wd == m_directoryWatch) {
                if (event->len > 0 && isCameraName(event->name)) {
                    devicesChanged = true;
                }
                continue;
            }
            if (event->mask & deviceEvents) {
                deviceUsed = true;
            }
        }
    }
    if (devicesChanged) {
        watchDevices();
    }
    if (devicesChanged || deviceUsed) {
        requestScan();
    }
}

void CameraWatcher::requestScan()
{
    m_settle.start();
}

void CameraWatcher::startScan()
{
    if (m_scanning) {
        m_scanAgain = true;
        return;
    }
    m_scanning = true;
    ++m_scans;
    const QString devices = m_deviceDirectory;
    const QString processes = m_processDirectory;
    const uint uid = ::getuid();
    m_pool.start([this, devices, processes, uid] {
        const Holder holder = scan(devices, processes, uid);
        // The destructor waits for this task, so the object is alive here.
        QMetaObject::invokeMethod(
            this,
            [this, holder] {
                finishScan(holder);
            },
            Qt::QueuedConnection);
    });
}

void CameraWatcher::finishScan(const Holder &holder)
{
    m_scanning = false;
    const bool different = holder.inUse != m_holder.inUse || holder.pid != m_holder.pid || holder.program != m_holder.program;
    m_holder = holder;
    if (different) {
        Q_EMIT changed();
    }
    if (m_scanAgain) {
        m_scanAgain = false;
        startScan();
    }
}

CameraWatcher::Holder CameraWatcher::scan(const QString &deviceDirectory, const QString &processDirectory, uint uid)
{
    Holder result;
    const QString prefix = deviceDirectory + u"/video"_s;
    // No camera at all (most desktop computers): nothing can hold one.
    bool anyCamera = false;
    if (DIR *devices = ::opendir(QFile::encodeName(deviceDirectory).constData())) {
        while (const dirent *entry = ::readdir(devices)) {
            if (isCameraName(entry->d_name)) {
                anyCamera = true;
                break;
            }
        }
        ::closedir(devices);
    }
    if (!anyCamera) {
        return result;
    }
    const QByteArray proc = QFile::encodeName(processDirectory);
    DIR *processes = ::opendir(proc.constData());
    if (!processes) {
        return result;
    }
    while (const dirent *process = ::readdir(processes)) {
        const char *pid = process->d_name;
        if (*pid < '0' || *pid > '9') {
            continue;
        }
        const QByteArray processPath = proc + '/' + pid;
        struct stat info;
        if (::stat(processPath.constData(), &info) != 0 || info.st_uid != uid) {
            continue;
        }
        const QByteArray fdPath = processPath + "/fd";
        DIR *fds = ::opendir(fdPath.constData());
        if (!fds) {
            continue;
        }
        bool holds = false;
        while (const dirent *fd = ::readdir(fds)) {
            if (fd->d_name[0] == '.') {
                continue;
            }
            const QByteArray link = fdPath + '/' + fd->d_name;
            if (readLink(link.constData()).startsWith(prefix)) {
                holds = true;
                break;
            }
        }
        ::closedir(fds);
        if (!holds) {
            continue;
        }
        result.inUse = true;
        // Behind the media server there may be an application that opens
        // the device itself: the search goes on for it.
        const QString program = programOf(proc, pid);
        if (!program.isEmpty() && !isMediaServer(program)) {
            result.pid = QByteArray(pid).toUInt();
            result.program = program;
            break;
        }
    }
    ::closedir(processes);
    return result;
}
