/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "screenshot.h"

#include "screenrecorder.h"

#include <KGlobalAccel>
#include <KLocalizedString>

#include <QAction>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QStandardPaths>
#include <QTimer>

using namespace Qt::StringLiterals;

namespace
{
// The wait between the bar closing and the picture: the bar's exit
// animation must be gone from the screen.
constexpr int captureDelayMs = 450;

QString screenshotsDirectory()
{
    QString pictures = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
    if (pictures.isEmpty()) {
        pictures = QDir::homePath() + u"/Pictures"_s;
    }
    return pictures + u"/Screenshots"_s;
}
}

Screenshot::Screenshot(QObject *parent)
    : QObject(parent)
    , m_action(new QAction(this))
{
    m_action->setObjectName(u"screenshot-bar"_s);
    m_action->setText(i18nc("@action global shortcut", "Screenshot Options"));
    m_action->setProperty("componentDisplayName", i18nc("@title global shortcut component", "Screenshot"));
    const QList<QKeySequence> keys{QKeySequence(Qt::META | Qt::SHIFT | Qt::Key_S)};
    KGlobalAccel::self()->setDefaultShortcut(m_action, keys);
    // Autoloading: the shortcut the user chose last time stays.
    KGlobalAccel::self()->setShortcut(m_action, keys);
    connect(m_action, &QAction::triggered, this, [this] {
        if (!m_recorder || !m_recorder->interrupt()) {
            Q_EMIT barRequested();
        }
    });
}

void Screenshot::setScreenRecorder(ScreenRecorder *recorder)
{
    m_recorder = recorder;
}

bool Screenshot::busy() const
{
    return m_process != nullptr;
}

void Screenshot::capture(const QString &mode)
{
    if (m_process) {
        return;
    }
    QStringList modeArguments;
    if (mode == u"area"_s) {
        modeArguments = {u"--region"_s};
    } else if (mode == u"window"_s) {
        modeArguments = {u"--activewindow"_s};
    } else if (mode == u"screen"_s) {
        modeArguments = {u"--fullscreen"_s};
    } else {
        return;
    }

    const QString directory = screenshotsDirectory();
    if (!QDir().mkpath(directory)) {
        Q_EMIT failed();
        return;
    }
    // "Screenshot 2026-11-16 at 09.12.33.png"; a second one in the same
    // second gets a number.
    const QString stamp = QDateTime::currentDateTime().toString(u"yyyy-MM-dd 'at' HH.mm.ss"_s);
    QString path = u"%1/Screenshot %2.png"_s.arg(directory, stamp);
    for (int n = 2; QFileInfo::exists(path); ++n) {
        path = u"%1/Screenshot %2 (%3).png"_s.arg(directory, stamp).arg(n);
    }

    m_path = path;
    m_process = new QProcess(this);
    Q_EMIT busyChanged();
    QTimer::singleShot(captureDelayMs, this, [this, modeArguments, path] {
        run(modeArguments, path);
    });
}

void Screenshot::run(const QStringList &modeArguments, const QString &path)
{
    // Background mode, no notification of its own (the preview replaces it),
    // the picture in the file. Spectacle's own copy to the clipboard keeps
    // it running until another application takes the selection, so the
    // clipboard history makes the copy (copyImageFile), once the file is
    // written.
    QStringList arguments{u"--background"_s, u"--nonotify"_s, u"--output"_s, path};
    arguments += modeArguments;
    connect(m_process, &QProcess::finished, this, [this, path](int exitCode, QProcess::ExitStatus status) {
        m_process->deleteLater();
        m_process = nullptr;
        Q_EMIT busyChanged();
        if (QFileInfo(path).size() > 0) {
            Q_EMIT captured(QUrl::fromLocalFile(path));
        } else if (status != QProcess::NormalExit || exitCode != 0) {
            // A cancelled area ends with no file and no error.
            Q_EMIT failed();
        }
    });
    connect(m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            m_process->deleteLater();
            m_process = nullptr;
            Q_EMIT busyChanged();
            Q_EMIT failed();
        }
    });
    m_process->start(u"spectacle"_s, arguments);
}

bool Screenshot::remove(const QUrl &file)
{
    const QString path = file.toLocalFile();
    return QFile::moveToTrash(path) || QFile::remove(path);
}
