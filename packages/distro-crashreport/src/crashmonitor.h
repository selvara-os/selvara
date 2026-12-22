// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QHash>
#include <QObject>
#include <QPointer>
#include <QVariantMap>

#include "flatpakapplication.h"

class QProcess;
class TraceCollector;
class QQmlEngine;
class QWindow;

// Watches this user's journal for crashes recorded by systemd-coredump and,
// when the user chose to be offered crash reports ([CrashReports] Offer in
// @DISTRO_ID@rc, set by the Welcome app), offers to report each one
// (ADR-0140). Nothing leaves the computer unless the user opens the report
// in the browser and submits it there.
class CrashMonitor : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString title READ title NOTIFY reportChanged)
    Q_PROPERTY(QString report READ report NOTIFY reportChanged)
    // True while the stack trace is being read: the report is not final.
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    // Non-empty when function names can be added by installing this
    // package of debug symbols (needs the network, only on request).
    Q_PROPERTY(QString symbolsAvailable READ symbolsAvailable NOTIFY symbolsChanged)
    Q_PROPERTY(bool installingSymbols READ installingSymbols NOTIFY symbolsChanged)
    Q_PROPERTY(QString symbolsError READ symbolsError NOTIFY symbolsChanged)

public:
    explicit CrashMonitor(QQmlEngine *engine, QObject *parent = nullptr);
    ~CrashMonitor() override;

    QString title() const;
    QString report() const;
    bool busy() const;
    QString symbolsAvailable() const;
    bool installingSymbols() const;
    QString symbolsError() const;

    // Downloads and installs the debug symbols of the crashed program,
    // then reads the trace again. Only runs when the user asks.
    Q_INVOKABLE void installSymbols();

    // Opens the prefilled issue with the text as the user left it.
    Q_INVOKABLE void openIssue(const QString &title, const QString &body);

Q_SIGNALS:
    void reportChanged();
    void busyChanged();
    void symbolsChanged();

private Q_SLOTS:
    void readJournal();
    void onActionInvoked(uint id, const QString &action);
    void onNotificationClosed(uint id, uint reason);

private:
    void offer(const QVariantMap &entry, int attempt = 1);
    void showReport(const QVariantMap &entry);
    void collect();
    void composeReport(const QString &trace);
    void startJournal();

    QQmlEngine *m_engine;
    QProcess *m_journal;
    QHash<uint, QVariantMap> m_pending;
    QPointer<QWindow> m_window;
    QString m_title;
    QString m_report;
    QVariantMap m_current;
    QString m_package;
    FlatpakApplication::Details m_flatpak;
    QString m_journalTrace;
    TraceCollector *m_collector = nullptr;
    bool m_busy = false;
    QString m_symbols;
    bool m_installing = false;
    QString m_symbolsError;
};
