/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QString>

#include <atomic>

// Getting Bottles from the Windows App dialog (Nightly 3, Block 1 item 10).
// "Get Bottles" used to close the dialog and open the Store, and nothing was
// installed. Now the dialog installs Bottles (the Flathub app
// com.usebottles.bottles) itself and stays open: a progress bar with the
// percentage, what has been downloaded of how much, and the step; on success
// the answer becomes "Open with Bottles"; on failure it says in plain words
// what happened, with "Try Again"; Cancel stops the download and nothing stays
// half installed (the transaction deploys an app only when it is complete).
// Every time the dialog opens it looks for an existing Bottles (Flatpak, for
// the system and for the user, or a program of the system) and then offers
// "Open with Bottles" at once, never "Get Bottles".
namespace Bottles
{
inline constexpr const char *appId = "com.usebottles.bottles";

enum class Failure { None, Network, NoSpace, NotAllowed, NotFound, Cancelled, Other };

// The share of the whole installation, from the operations done, how many
// there are, and the share of the one running. 0 to 100.
int overallPercent(int done, int operations, int percent);

// The same, from bytes, when the sizes are known (total > 0).
int percentOfBytes(qint64 downloaded, qint64 total);

// What a failure really is, from the kind the library gave and its message.
// A missing connection often comes back as "ref not found" (the remote could
// not be read), so a network message wins over NotFound and Other; NotFound
// stays only when nothing in the message points to the network.
Failure refineFailure(Failure kind, const QString &detail);

// What the person reads, in plain words; empty for Cancelled and None.
QString failureMessage(Failure failure);

// The command that opens a program in Bottles: the program to start and its
// arguments, for a Flatpak or for a Bottles installed as a system program.
struct Command {
    QString program;
    QStringList arguments;
};
Command openCommand(bool flatpak, const QString &file);
}

class BottlesInstaller : public QObject
{
    Q_OBJECT
    // "checking", "missing", "installing", "installed" or "failed".
    Q_PROPERTY(QString state READ state NOTIFY changed)
    // 0 to 100 while installing, -1 while the size is not known yet.
    Q_PROPERTY(int progress READ progress NOTIFY changed)
    // "Step 2 of 3", empty before the first one.
    Q_PROPERTY(QString step READ step NOTIFY changed)
    // "35 MB of 140 MB", empty when the sizes are not known.
    Q_PROPERTY(QString sizes READ sizes NOTIFY changed)
    // Plain words, when state is "failed".
    Q_PROPERTY(QString error READ error NOTIFY changed)
    // The technical report, for the log and for support.
    Q_PROPERTY(QString details READ details NOTIFY changed)

public:
    explicit BottlesInstaller(QObject *parent = nullptr);
    ~BottlesInstaller() override;

    QString state() const;
    int progress() const;
    QString step() const;
    QString sizes() const;
    QString error() const;
    QString details() const;

    // Looks for an existing Bottles (no network). Called when the dialog opens.
    Q_INVOKABLE void refresh();
    // Installs it from Flathub; progress and the end come as changes.
    Q_INVOKABLE void install();
    // Stops the download; nothing stays half installed.
    Q_INVOKABLE void cancel();
    // Starts `file` in Bottles. False when it could not be started.
    Q_INVOKABLE bool openWith(const QString &file);

Q_SIGNALS:
    void changed();

private:
    void setState(const QString &state);
    void onProgress(int percent, qint64 downloaded, qint64 total, int step, int steps);
    void onFinished(int failure, const QString &details);

    QString m_state = QStringLiteral("checking");
    int m_progress = -1;
    QString m_step;
    QString m_sizes;
    QString m_error;
    QString m_details;
    bool m_flatpak = false;
    std::atomic<void *> m_cancellable{nullptr};
    bool m_running = false;
};
