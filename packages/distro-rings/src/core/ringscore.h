// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QDateTime>
#include <QFileSystemWatcher>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class QProcess;

// The system's rings as the session sees them (ADR-0465): what
// /usr/libexec/@DISTRO_ID@/rings writes into /run/@DISTRO_ID@/rings, and
// the helper's commands through pkexec. Shared by the Rings app and
// Settings > Rings. The texts are the QML's: everything here is data.
class RingsCore : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool supported READ supported NOTIFY changed)
    // "live", "chroot", "layout" or empty.
    Q_PROPERTY(QString unsupportedReason READ unsupportedReason NOTIFY changed)
    // Oldest first: maps with name, time (a date), kind, protected,
    // bootable, from (the ring a way-back ring leads back from), note.
    Q_PROPERTY(QVariantList rings READ rings NOTIFY changed)
    Q_PROPERTY(int count READ count NOTIFY changed)
    Q_PROPERTY(bool automatic READ automatic NOTIFY changed)
    Q_PROPERTY(int limit READ limit NOTIFY changed)
    Q_PROPERTY(int freeShare READ freeShare NOTIFY changed)
    Q_PROPERTY(qint64 available READ available NOTIFY changed)
    Q_PROPERTY(qint64 size READ size NOTIFY changed)
    // "none", "count" (more rings than the limit) or "space".
    Q_PROPERTY(QString attention READ attention NOTIFY changed)
    // The ring the system goes back to at the next restart.
    Q_PROPERTY(QString pending READ pending NOTIFY changed)
    // Who asked for the going back (the helper's source word) and when.
    Q_PROPERTY(QString pendingSource READ pendingSource NOTIFY changed)
    Q_PROPERTY(QDateTime pendingTime READ pendingTime NOTIFY changed)
    // A request the helper will refuse at shutdown (too old, made before
    // this start): the ring and why (ADR-0949).
    Q_PROPERTY(QString stale READ stale NOTIFY changed)
    Q_PROPERTY(QString staleReason READ staleReason NOTIFY changed)
    // The ring a failed driver change offers as a way back (nothing is
    // scheduled), and when it was offered.
    Q_PROPERTY(QString offer READ offer NOTIFY changed)
    Q_PROPERTY(QDateTime offerTime READ offerTime NOTIFY changed)
    // The ring the computer was started from (the boot menu).
    Q_PROPERTY(QString booted READ booted NOTIFY changed)
    Q_PROPERTY(QString protectedRing READ protectedRing NOTIFY changed)
    // The last going back: the ring, its way back, when.
    Q_PROPERTY(QString resultRing READ resultRing NOTIFY changed)
    Q_PROPERTY(QString resultWayBack READ resultWayBack NOTIFY changed)
    // "went-back", "refused" or "failed", and why (a word: too-old,
    // other-start, no-record, unknown-source, from-the-future, gone, disk,
    // way-back, replace) and who asked.
    Q_PROPERTY(QString resultKind READ resultKind NOTIFY changed)
    Q_PROPERTY(QString resultReason READ resultReason NOTIFY changed)
    Q_PROPERTY(QString resultSource READ resultSource NOTIFY changed)
    Q_PROPERTY(QDateTime resultTime READ resultTime NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool helperAvailable READ helperAvailable CONSTANT)

public:
    explicit RingsCore(QObject *parent = nullptr);
    ~RingsCore() override;

    bool supported() const { return m_supported; }
    QString unsupportedReason() const { return m_reason; }
    QVariantList rings() const { return m_rings; }
    int count() const { return m_rings.size(); }
    bool automatic() const { return m_automatic; }
    int limit() const { return m_limit; }
    int freeShare() const { return m_freeShare; }
    qint64 available() const { return m_available; }
    qint64 size() const { return m_size; }
    QString attention() const { return m_attention; }
    QString pending() const { return m_pending; }
    QString pendingSource() const { return m_pendingSource; }
    QDateTime pendingTime() const { return m_pendingTime; }
    QString stale() const { return m_stale; }
    QString staleReason() const { return m_staleReason; }
    QString resultKind() const { return m_resultKind; }
    QString resultReason() const { return m_resultReason; }
    QString resultSource() const { return m_resultSource; }
    QString offer() const { return m_offer; }
    QDateTime offerTime() const { return m_offerTime; }
    QString booted() const { return m_booted; }
    QString protectedRing() const { return m_protected; }
    QString resultRing() const { return m_resultRing; }
    QString resultWayBack() const { return m_resultWayBack; }
    QDateTime resultTime() const { return m_resultTime; }
    bool busy() const { return m_busy; }
    bool helperAvailable() const;

    // One ring's fields, or an empty map.
    Q_INVOKABLE QVariantMap ring(const QString &name) const;
    // What changed after the ring: updates (count), updated (lines),
    // appsAdded and appsRemoved (names in the user's language),
    // packagesAdded and packagesRemoved (counts, apps included), settings
    // (paths), untilNow (true for the newest ring).
    Q_INVOKABLE QVariantMap changes(const QString &name) const;
    // Everything going back to NAME undoes: the changes after NAME and
    // after every newer ring, merged (apps installed later and removed
    // again are left out). appsAdded, appsRemoved, updates, settings.
    Q_INVOKABLE QVariantMap changesSince(const QString &name) const;

    // Reads the files again; refresh() also asks the helper to look again
    // (no password).
    Q_INVOKABLE void reload();
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void newRing(const QString &note);
    Q_INVOKABLE void deleteRing(const QString &name);
    // Go back to NAME at the next shutdown (asked by "app", or by
    // "driver-failure" for the ring a failed driver change offered); then
    // restartNow() asks the
    // session to log out and restart, so apps can ask to save first.
    Q_INVOKABLE void goBack(const QString &name);
    Q_INVOKABLE void cancelGoBack();
    Q_INVOKABLE void restartNow();
    Q_INVOKABLE void setAutomatic(bool on);
    Q_INVOKABLE void setLimit(int limit);
    Q_INVOKABLE void setFreeShare(int percent);

    // Whether a going back made at WENTBACK is still news at NOW: not older
    // than a day, and no update installed since (an update ring in RINGS,
    // as rings() gives them, newer than it).
    static bool goingBackIsNews(const QDateTime &wentBack, const QDateTime &now, const QVariantList &rings);

    // The helper, through pkexec, waiting for it: its standard output, or
    // an empty string with ok false. For the command line and the
    // recovery view.
    static QString runHelper(const QStringList &arguments, bool *ok, int *exitCode = nullptr);
    static QString helperPath();
    static QString runDir();

Q_SIGNALS:
    void changed();
    void busyChanged();
    // ACTION is the helper's command; CODE its exit status (126 and 127:
    // the password dialog was dismissed).
    void finished(const QString &action, bool ok, int code, const QString &output);

private:
    void run(const QString &action, const QStringList &arguments);
    void watch();

    QFileSystemWatcher m_watcher;
    QTimer m_settle;
    QProcess *m_process = nullptr;
    bool m_busy = false;

    bool m_supported = false;
    QString m_reason;
    QVariantList m_rings;
    bool m_automatic = true;
    int m_limit = 10;
    int m_freeShare = 10;
    qint64 m_available = 0;
    qint64 m_size = 0;
    QString m_attention = QStringLiteral("none");
    QString m_pending;
    QString m_booted;
    QString m_offer;
    QDateTime m_offerTime;
    QString m_pendingSource;
    QDateTime m_pendingTime;
    QString m_stale;
    QString m_staleReason;
    QString m_resultKind;
    QString m_resultReason;
    QString m_resultSource;
    QString m_protected;
    QString m_resultRing;
    QString m_resultWayBack;
    QDateTime m_resultTime;
};
