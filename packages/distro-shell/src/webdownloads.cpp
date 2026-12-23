/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "webdownloads.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QHash>
#include <QPointer>
#include <QRegularExpression>
#include <QThreadPool>

#include <KLocalizedString>

#include <algorithm>

using namespace Qt::StringLiterals;

QString WebDownload::statusText() const
{
    return stalled ? i18nc("@info:status a download that receives nothing for a while", "Waiting") : i18nc("@info:status a transfer of an application", "Downloading");
}

WebDownloads::WebDownloads(const QString &folder, QObject *parent)
    : QObject(parent)
    , m_folder(folder)
{
    m_clock.start();
    m_timer.setInterval(1000);
    connect(&m_timer, &QTimer::timeout, this, &WebDownloads::read);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &WebDownloads::read);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this](const QString &path) {
        // A download that waited goes on: read it by the clock again.
        m_watcher.removePath(path);
        m_timer.start();
        read();
    });
    if (!m_folder.isEmpty() && QFileInfo(m_folder).isDir()) {
        m_watcher.addPath(m_folder);
        read();
    }
}

QList<QObject *> WebDownloads::downloads() const
{
    QList<QObject *> list;
    for (WebDownload *item : m_items) {
        if (item->shown) {
            list.append(item);
        }
    }
    return list;
}

QList<WebDownloads::Partial> WebDownloads::scan(const QString &folder)
{
    static const QRegularExpression random(u"^(.+)\\.[A-Za-z0-9_-]{8}(\\.[^.]+)$"_s);
    QList<Partial> found;
    const QDir dir(folder);
    const QFileInfoList files = dir.entryInfoList({u"*.part"_s, u"*.crdownload"_s}, QDir::Files | QDir::NoSymLinks, QDir::Time | QDir::Reversed);
    for (const QFileInfo &file : files) {
        const QString name = file.completeBaseName();
        Partial partial{file.absoluteFilePath(), dir.absoluteFilePath(name), name, file.size()};
        if (file.suffix() == "part"_L1) {
            const auto reserved = [&dir](const QString &candidate) {
                const QFileInfo info(dir.absoluteFilePath(candidate));
                return info.isFile() && info.size() == 0;
            };
            const QRegularExpressionMatch match = random.match(name);
            const QString plain = match.hasMatch() ? match.captured(1) + match.captured(2) : QString();
            if (!plain.isEmpty() && reserved(plain)) {
                partial.title = plain;
            } else if (!reserved(name)) {
                continue;
            }
            partial.finalPath = dir.absoluteFilePath(partial.title);
        } else if (name.startsWith("Unconfirmed "_L1)) {
            // Chromium has not settled on a name yet.
            continue;
        }
        found.append(partial);
    }
    return found;
}

void WebDownloads::read()
{
    if (m_reading) {
        m_again = true;
        return;
    }
    m_reading = true;
    // The finished files whose size decides between "done" and "cancelled".
    QStringList finals;
    for (const WebDownload *item : std::as_const(m_items)) {
        finals.append(item->finalPath);
    }
    QPointer<WebDownloads> self(this);
    QThreadPool::globalInstance()->start([self, folder = m_folder, finals] {
        const QList<Partial> found = scan(folder);
        QHash<QString, qint64> sizes;
        for (const QString &path : finals) {
            const QFileInfo info(path);
            sizes.insert(path, info.isFile() ? info.size() : -1);
        }
        QMetaObject::invokeMethod(
            qApp,
            [self, found, sizes] {
                if (!self) {
                    return;
                }
                self->m_reading = false;
                self->apply(found, self->m_clock.elapsed(), [&sizes](const QString &path) {
                    return sizes.value(path, -1);
                });
                self->watchIdle();
                if (self->m_again) {
                    self->m_again = false;
                    self->read();
                }
            },
            Qt::QueuedConnection);
    });
}

void WebDownloads::apply(const QList<Partial> &found, qint64 now, const std::function<qint64(const QString &)> &finalSize)
{
    bool listChanged = false;
    QList<WebDownload *> gone;
    for (WebDownload *item : std::as_const(m_items)) {
        const bool there = std::any_of(found.cbegin(), found.cend(), [item](const Partial &partial) {
            return partial.partPath == item->partPath;
        });
        if (!there) {
            item->finished = finalSize(item->finalPath) > 0;
            gone.append(item);
        }
    }
    for (WebDownload *item : std::as_const(gone)) {
        m_items.removeOne(item);
        listChanged |= item->shown;
    }

    for (const Partial &partial : found) {
        const auto known = std::find_if(m_items.cbegin(), m_items.cend(), [&partial](const WebDownload *item) {
            return item->partPath == partial.partPath;
        });
        if (known == m_items.cend()) {
            auto *item = new WebDownload(this);
            item->title = partial.title;
            item->partPath = partial.partPath;
            item->finalPath = partial.finalPath;
            item->bytes = partial.bytes;
            item->grownAt = now;
            item->readAt = now;
            m_items.append(item);
            continue;
        }
        WebDownload *item = *known;
        const qint64 grown = partial.bytes - item->bytes;
        if (grown > 0) {
            const qint64 rate = grown * 1000 / std::max<qint64>(1, now - item->readAt);
            // Smoothed, so that the figure can be read.
            item->speed = item->speed > 0 && !item->stalled ? (item->speed * 3 + rate) / 4 : rate;
            item->grownAt = now;
            item->stalled = false;
            if (!item->shown) {
                item->shown = true;
                listChanged = true;
            }
        } else if (now - item->grownAt >= StalledAfter) {
            item->stalled = true;
            item->speed = 0;
            if (item->shown && now - item->grownAt >= ForgottenAfter) {
                item->shown = false;
                listChanged = true;
            }
        }
        item->bytes = partial.bytes;
        item->readAt = now;
        Q_EMIT item->changed();
    }

    if (listChanged) {
        Q_EMIT downloadsChanged();
    }
    for (WebDownload *item : std::as_const(gone)) {
        item->deleteLater();
    }
}

void WebDownloads::watchIdle()
{
    const bool active = std::any_of(m_items.cbegin(), m_items.cend(), [](const WebDownload *item) {
        return item->shown || !item->stalled;
    });
    if (active) {
        if (!m_timer.isActive()) {
            m_timer.start();
        }
        return;
    }
    // Nothing to follow: wait for the folder, or for one of these to grow.
    m_timer.stop();
    for (const WebDownload *item : std::as_const(m_items)) {
        if (!m_watcher.files().contains(item->partPath)) {
            m_watcher.addPath(item->partPath);
        }
    }
}

#include "moc_webdownloads.cpp"
