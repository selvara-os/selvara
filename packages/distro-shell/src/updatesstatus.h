/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigWatcher>

#include <QFileSystemWatcher>
#include <QHash>
#include <QObject>
#include <QTimer>

// What the Activity Island, the dock and the notifications say about
// updates (ADR-0224, ADR-0456, Nightly 3). One source: the updates-count
// helper of @DISTRO_ID@-desktop, which counts what apt can upgrade (the
// system updates, as Settings > Software Update does) and, apart, the app
// updates Flatpak has (as the Store does), from the lists already on disk
// with no network. The two are never added: the apps only mark the Store's
// icon in the dock (appCount), nothing else.
//
// What is shown is never a number of packages, but the name of the update:
// "Nightly 3 available" for a release, "Security Update available" for
// Debian's updates. After "Update Tonight" nothing is shown but a quiet
// "Updates tonight" with Cancel and Update Now (scheduled); the update
// comes back only when the install failed, with the reason (failed). The
// user can dismiss it; it stays hidden until a different update waits
// (signature).
//
// Counted again when the lists or the installed packages change, the
// Store or the daily check has finished one (the stamp file in the user's
// cache), or the user's choices change; nothing runs otherwise.
class UpdatesStatus : public QObject
{
    Q_OBJECT
    // The system updates waiting, 0 or more; never shown as a number.
    Q_PROPERTY(int systemCount READ systemCount NOTIFY changed)
    // The app updates waiting (Flatpak): only the Store's dock badge.
    Q_PROPERTY(int appCount READ appCount NOTIFY changed)
    // "release", "security" or "none".
    Q_PROPERTY(QString kind READ kind NOTIFY changed)
    // The name of what is waiting, in the user's language: "Nightly 3
    // available", "Security Update available".
    Q_PROPERTY(QString title READ title NOTIFY changed)
    // The same in the few words the dock's section has room for: "Nightly 3",
    // "Security Update"; or "Update failed" for a failed install.
    Q_PROPERTY(QString shortTitle READ shortTitle NOTIFY changed)
    // An update waits, and the island and the dock should say so: not
    // dismissed, not chosen for tonight, and not failed.
    Q_PROPERTY(bool visible READ visible NOTIFY changed)
    // "Update Tonight" was chosen and the update is downloaded.
    Q_PROPERTY(bool scheduled READ scheduled NOTIFY changed)
    // The last install did not work and the user has not seen it yet.
    Q_PROPERTY(bool failed READ failed NOTIFY changed)
    Q_PROPERTY(QString failureTitle READ failureTitle NOTIFY changed)
    // What happened, in plain words.
    Q_PROPERTY(QString failureReason READ failureReason NOTIFY changed)

public:
    explicit UpdatesStatus(QObject *parent = nullptr);

    int systemCount() const;
    int appCount() const;
    QString kind() const;
    QString title() const;
    QString shortTitle() const;
    bool visible() const;
    bool scheduled() const;
    bool failed() const;
    QString failureTitle() const;
    QString failureReason() const;
    // Whether this update was already told about (see UpdatesNotifier).
    QString signature() const;

    // The helper's "key=value" lines.
    static QHash<QString, QString> parseStatus(const QString &text);
    // The headline of an update: kind is "release" or "security", label the
    // release name ("Canopy Beta 1 Nightly 3"), possibly empty.
    static QString titleFor(const QString &kind, const QString &label, bool shortForm = false);
    // The reason shown for a failed install: the one the update helper
    // wrote, else a plain sentence for the result.
    static QString reasonFor(const QString &result, const QString &written);

    // Hides the update until a different one waits.
    Q_INVOKABLE void dismiss();
    // Hides the failure until the next one.
    Q_INVOKABLE void dismissFailure();
    // Takes back "Update Tonight": the update shows again, to be installed
    // when the user chooses.
    Q_INVOKABLE void cancelTonight();
    // Restarts now to install the downloaded update.
    Q_INVOKABLE void updateNow();

Q_SIGNALS:
    void changed();
    // The pending update became visible (a different one than before).
    void appeared();

private:
    void recount();
    void reread();
    bool pending() const;

    QFileSystemWatcher m_watcher;
    KConfigWatcher::Ptr m_configWatcher;
    QTimer m_settle;
    QHash<QString, QString> m_status;
    QString m_failureResult;
    QString m_failureReason;
    QString m_failureTime;
    bool m_scheduled = false;
    bool m_visible = false;
    bool m_failed = false;
    bool m_running = false;
};
