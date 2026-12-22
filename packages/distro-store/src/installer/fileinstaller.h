// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "failure.h"
#include "fileinfo.h"
#include "packagekitbackend.h"

#include <KLocalizedString>

#include <QObject>
#include <QPointer>
#include <QStringList>

typedef struct _GCancellable GCancellable;

// The question that opens with a file the user double-clicked (a .deb, an
// AppImage, a .flatpakref, an archive...): what the file is, what it does
// to the computer, and the button that installs it. Nothing is run or
// installed before the user asks.
class FileInstaller : public QObject
{
    Q_OBJECT

    Q_PROPERTY(Phase phase READ phase NOTIFY changed)
    Q_PROPERTY(QString fileName READ fileName CONSTANT)
    Q_PROPERTY(QString title READ title NOTIFY changed)
    Q_PROPERTY(QString subtitle READ subtitle NOTIFY changed)
    Q_PROPERTY(QString summary READ summary NOTIFY changed)
    Q_PROPERTY(QStringList facts READ facts NOTIFY changed)
    // A warning in plain words, shown with a caution sign; empty for none.
    Q_PROPERTY(QString warning READ warning NOTIFY changed)
    // Why the file cannot be used here; the buttons that install go away.
    Q_PROPERTY(QString blocked READ blocked NOTIFY changed)
    Q_PROPERTY(QString iconSource READ iconSource NOTIFY changed)
    Q_PROPERTY(int progress READ progress NOTIFY changed)
    // What happened, after the work.
    Q_PROPERTY(QString message READ message NOTIFY changed)
    Q_PROPERTY(QString errorDetails READ errorDetails NOTIFY changed)
    Q_PROPERTY(QString installLabel READ installLabel NOTIFY changed)
    Q_PROPERTY(QString runLabel READ runLabel NOTIFY changed)
    Q_PROPERTY(QString searchLabel READ searchLabel NOTIFY changed)
    Q_PROPERTY(bool canOpen READ canOpen NOTIFY changed)
    Q_PROPERTY(QString openLabel READ openLabel NOTIFY changed)
    Q_PROPERTY(bool canCancel READ canCancel NOTIFY changed)
    // After a failure: whether Try again does anything (install again, or
    // open again when only the opening failed).
    Q_PROPERTY(bool canRetry READ canRetry NOTIFY changed)
    // The app is already on this computer: the file updates or replaces it.
    Q_PROPERTY(bool update READ isUpdate NOTIFY changed)
    // The title of the window, the title while it works, and the line
    // under the progress bar: they follow what the file is and whether it
    // installs, updates or unpacks.
    Q_PROPERTY(QString windowTitle READ windowTitle NOTIFY changed)
    Q_PROPERTY(QString workingTitle READ workingTitle NOTIFY changed)
    Q_PROPERTY(QString workingHint READ workingHint NOTIFY changed)
    // A picture that stands for the file when it carries none of its own.
    Q_PROPERTY(QString fallbackIcon READ fallbackIcon NOTIFY changed)
    // Where the file comes from is still being checked: the question is
    // shown, the install button waits.
    Q_PROPERTY(bool checking READ isChecking NOTIFY changed)

public:
    enum Phase {
        Loading,
        Ask,
        Working,
        Done,
        Failed,
    };
    Q_ENUM(Phase)

    explicit FileInstaller(const QString &path, QObject *parent = nullptr);
    ~FileInstaller() override;

    // Reads the file; ready() follows.
    void start();

    Phase phase() const { return m_phase; }
    QString fileName() const;
    QString title() const { return m_title; }
    QString subtitle() const;
    QString summary() const { return m_info.summary; }
    QStringList facts() const { return m_facts; }
    QString warning() const { return m_warning; }
    QString blocked() const { return m_info.blocked; }
    QString iconSource() const { return m_iconSource; }
    int progress() const { return m_progress; }
    QString message() const { return m_message; }
    bool canRetry() const { return m_launchFailed || !installLabel().isEmpty(); }
    QString errorDetails() const { return m_errorDetails; }
    QString installLabel() const;
    // Whether the app a file carries is already on this computer (a .deb
    // known to dpkg, a Flatpak app known to flatpak, an AppImage with a menu
    // entry). Runs programs: never on the interface thread.
    static bool alreadyInstalled(const FileInfo::Info &info, const QString &applicationsDir);
    // What each way of failing says to the person: what happened and what
    // to do. `what` is the sentence for a failure with no special wording.
    static QString failureText(const Failure &failure, const QString &what);
    QString runLabel() const;
    QString searchLabel() const;
    bool canOpen() const { return m_phase == Done && (!m_openDesktop.isEmpty() || !m_folder.isEmpty()); }
    QString openLabel() const { return m_folder.isEmpty() ? i18nc("@action:button", "Open") : i18nc("@action:button", "Show the files"); }
    bool canCancel() const { return m_canCancel; }
    bool isUpdate() const { return m_update; }
    bool isChecking() const { return m_checking; }
    QString windowTitle() const;
    QString workingTitle() const;
    QString workingHint() const;
    QString fallbackIcon() const;

    Q_INVOKABLE void install();
    Q_INVOKABLE void run();
    Q_INVOKABLE void searchStore();
    Q_INVOKABLE void openInstalled();
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void retry();
    Q_INVOKABLE void showFolder();

    FileInfo::Kind kind() const { return m_info.kind; }
    // The kind, for tests and the command line.
    QString describe() const;

Q_SIGNALS:
    void changed();
    // The question has its words: the window can show.
    void ready();
    void finished();

private:
    void launchFailed(const QString &details);
    void setPhase(Phase phase);
    void fail(const Failure &failure, const QString &what);
    void succeed(const QString &message, const QString &desktopPath = {});
    void checkTrust();
    void checkInstalled();
    void installDeb();
    void installAppImage();
    void finishAppImage();
    void installFlatpak();
    void installArchive();
    void extractArchive(const QString &destination, const QString &strip, bool openFolder);
    QString writeIcon(const QString &slugName) const;
    QString writeEntry(const QString &slugName, const QString &name, const QString &exec, const QString &workDir, const QString &icon, const QString &kind, const QString &target) const;
    QString applicationsDir() const;
    QString nameFromFileName() const;
    QString installFailure() const;

    const QString m_path;
    FileInfo::Info m_info;
    Phase m_phase = Loading;
    QString m_title;
    QStringList m_facts;
    QString m_warning;
    QString m_iconSource;
    QString m_iconFile;
    int m_progress = -1;
    QString m_message;
    QString m_errorDetails;
    QString m_openDesktop;
    QString m_folder;
    bool m_canCancel = false;
    bool m_trusted = false;
    bool m_launchFailed = false;
    QString m_doneMessage;
    bool m_trustKnown = false;
    GCancellable *m_cancellable = nullptr;
    PackageKitBackend *m_packageKit = nullptr;
    QString m_tempDir;
    // An app of the same name that an archive installed before.
    FileInfo::Installed m_installed;
    bool m_fromInternet = false;
    bool m_update = false;
    bool m_checking = false;

    friend class InstallerTestAccess;
};
