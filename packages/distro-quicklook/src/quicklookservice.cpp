/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "quicklookservice.h"
#include "quicklookbackend.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QFileInfo>
#include <QLoggingCategory>

#include <algorithm>
#include <optional>

using namespace std::chrono_literals;

Q_LOGGING_CATEGORY(QUICKLOOK_TIMING, "org.@DISTRO_ID@.quicklook.timing", QtWarningMsg)

QuickLookService::QuickLookService(QuickLookBackend *backend, bool resident, QObject *parent)
    : QObject(parent)
    , m_backend(backend)
    , m_resident(resident)
{
    connect(m_backend, &QuickLookBackend::selected, this, &QuickLookService::Selected);
    m_callerWatcher.setWatchMode(QDBusServiceWatcher::WatchForUnregistration);
    connect(&m_callerWatcher, &QDBusServiceWatcher::serviceUnregistered, this, &QuickLookService::Close);
    // The shell has no signal for the active window: it is asked while a
    // look is open, and only then.
    m_ownerCheck.setInterval(250ms);
    connect(&m_ownerCheck, &QTimer::timeout, this, &QuickLookService::checkOwner);
    // A resident Quick Look leaves after ten minutes without a look.
    m_idle.setSingleShot(true);
    m_idle.setInterval(10min);
    connect(&m_idle, &QTimer::timeout, qApp, &QCoreApplication::quit);
    if (m_resident) {
        m_idle.start();
    }
}

namespace
{
// Where the caller's window is on the screen: a Wayland app does not know
// it, the shell does (org.@DISTRO_ID@.ActiveWindow). Only when the active
// window belongs to the caller; an empty point otherwise.
std::optional<QPoint> callerWindowOrigin(const QDBusConnection &bus, const QString &caller, int windowWidth, int windowHeight)
{
    if (windowWidth <= 0 || windowHeight <= 0) {
        return std::nullopt;
    }
    const auto pid = bus.interface()->servicePid(caller);
    auto call = [&bus](const QString &method) {
        return QDBusMessage::createMethodCall(QStringLiteral("org.kde.plasmashell"), QStringLiteral("/ActiveWindow"), QStringLiteral("org.@DISTRO_ID@.ActiveWindow"), method);
    };
    const QDBusReply<int> activePid = bus.call(call(QStringLiteral("Pid")), QDBus::Block, 100);
    if (!pid.isValid() || !activePid.isValid() || activePid.value() != int(pid.value())) {
        return std::nullopt;
    }
    const QDBusReply<QRect> frame = bus.call(call(QStringLiteral("Geometry")), QDBus::Block, 100);
    if (!frame.isValid() || frame.value().width() < windowWidth || frame.value().height() < windowHeight) {
        return std::nullopt;
    }
    // The decoration: the same border on the sides and at the bottom, the
    // rest at the top (the title bar).
    const int side = (frame.value().width() - windowWidth) / 2;
    const int top = frame.value().height() - windowHeight - side;
    return frame.value().topLeft() + QPoint(side, top);
}
}

void QuickLookService::Show(const QStringList &files, const QString &current, int x, int y, int width, int height, bool vertical, int windowWidth, int windowHeight)
{
    QRect origin;
    if (width > 0 && height > 0) {
        if (const auto window = callerWindowOrigin(connection(), message().service(), windowWidth, windowHeight)) {
            origin = QRect(*window + QPoint(x, y), QSize(width, height));
        }
    }
    showAt(files, current, origin, vertical);
    follow(message().service());
}

void QuickLookService::follow(const QString &caller)
{
    m_callerWatcher.setConnection(connection());
    m_callerWatcher.setWatchedServices({caller});
    m_callerPid = connection().interface()->servicePid(caller).value();
    if (m_callerPid != 0) {
        m_ownerCheck.start();
    }
}

void QuickLookService::checkOwner()
{
    const auto call = QDBusMessage::createMethodCall(QStringLiteral("org.kde.plasmashell"), QStringLiteral("/ActiveWindow"),
                                                     QStringLiteral("org.@DISTRO_ID@.ActiveWindow"), QStringLiteral("Pid"));
    auto *pending = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call, 1000), this);
    connect(pending, &QDBusPendingCallWatcher::finished, this, [this, pending] {
        pending->deleteLater();
        const QDBusPendingReply<int> active = *pending;
        // 0: no window, or a part of the desktop itself.
        if (!active.isError() && m_ownerCheck.isActive() && active.value() > 0 && uint(active.value()) != m_callerPid
            && active.value() != QCoreApplication::applicationPid()) {
            m_ownerCheck.stop();
            Close();
        }
    });
}

void QuickLookService::showAt(const QStringList &files, const QString &current, const QRect &origin, bool vertical)
{
    if (!m_since.isValid() || !m_open) {
        m_since.start();
    }
    m_idle.stop();
    m_origin = origin;
    m_vertical = vertical;
    m_backend->setFiles(files, QFileInfo(current).absoluteFilePath());
    m_open = true;
    Q_EMIT showRequested();
}

void QuickLookService::Close()
{
    if (m_open) {
        Q_EMIT closeRequested();
    }
}

void QuickLookService::Prepare()
{
    if (m_resident && !m_open) {
        m_idle.start();
        Q_EMIT warmUpRequested();
    }
}

void QuickLookService::notifyShown()
{
    // QT_LOGGING_RULES="org.@DISTRO_ID@.quicklook.timing.info=true" prints
    // the time from the request to the first frame (item 12 budget).
    if (m_since.isValid()) {
        qCInfo(QUICKLOOK_TIMING) << "first frame" << m_since.elapsed() << "ms after the request";
    }
}

void QuickLookService::reportFrames(const QString &animation, const QList<qreal> &intervals)
{
    if (!QUICKLOOK_TIMING().isInfoEnabled() || intervals.isEmpty()) {
        return;
    }
    QList<qreal> sorted = intervals;
    std::sort(sorted.begin(), sorted.end());
    const auto at = [&sorted](qreal q) {
        return sorted.at(qMin(sorted.size() - 1, qsizetype(q * sorted.size())));
    };
    // A frame is late when it took more than one and a half display frames.
    const qreal budget = 1000.0 / 60.0 * 1.5;
    const auto late = std::count_if(sorted.cbegin(), sorted.cend(), [budget](qreal ms) {
        return ms > budget;
    });
    qCInfo(QUICKLOOK_TIMING) << animation << "frames" << sorted.size() << "p50" << at(0.5) << "ms p99" << at(0.99) << "ms max" << sorted.last() << "ms late" << late;
}

void QuickLookService::notifyClosed()
{
    if (!m_open) {
        return;
    }
    m_open = false;
    m_ownerCheck.stop();
    m_callerWatcher.setWatchedServices({});
    Q_EMIT Closed();
    // With NVIDIA's own driver a window that is shown again keeps an EGL
    // surface the compositor has already dropped: every later look draws
    // into a dead surface ("eglSwapBuffers failed with 0x300d") and nothing
    // appears (Nightly 4, item 6). There the process leaves after each look
    // and the next one starts a fresh window; elsewhere the resident window
    // is reused as before.
    static const bool freshWindowPerLook = QFileInfo::exists(QStringLiteral("/proc/driver/nvidia/version"));
    if (m_resident && !freshWindowPerLook) {
        m_idle.start();
    } else {
        QCoreApplication::quit();
    }
}
