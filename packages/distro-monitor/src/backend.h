// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "core/autostart.h"
#include "core/grouping.h"
#include "core/sampler.h"
#include "rowsmodel.h"
#include "services.h"

#include <QProcess>
#include <QSet>
#include <QThread>
#include <QTimer>
#include <QVariantList>

class QWindow;

namespace KSysGuard
{
class ProcessController;
}

namespace Monitor
{
// Turns the readings into the rows of the page on screen and carries out
// what the person asks.
class Backend : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString page READ page WRITE setPage NOTIFY pageChanged)
    Q_PROPERTY(QString search READ search WRITE setSearch NOTIFY viewChanged)
    Q_PROPERTY(QString sortKey READ sortKey NOTIFY viewChanged)
    Q_PROPERTY(bool sortDescending READ sortDescending NOTIFY viewChanged)
    Q_PROPERTY(QString selected READ selected WRITE select NOTIFY selectionChanged)
    Q_PROPERTY(QVariantMap selection READ selection NOTIFY selectionChanged)
    Q_PROPERTY(Monitor::RowsModel *rows READ rows CONSTANT)
    Q_PROPERTY(QVariantMap totals READ totals NOTIFY sampledChanged)
    Q_PROPERTY(QVariantList resources READ resources NOTIFY sampledChanged)
    Q_PROPERTY(int interval READ interval WRITE setInterval NOTIFY intervalChanged)

public:
    explicit Backend(QObject *parent = nullptr);
    ~Backend() override;

    void setWindow(QWindow *window);

    QString page() const { return m_page; }
    void setPage(const QString &page);
    QString search() const { return m_search; }
    void setSearch(const QString &search);
    QString sortKey() const { return m_sortKey; }
    bool sortDescending() const { return m_sortDescending; }
    QString selected() const { return m_selected; }
    Q_INVOKABLE void select(const QString &key);
    QVariantMap selection() const;
    RowsModel *rows() { return &m_rows; }
    QVariantMap totals() const { return m_totals; }
    QVariantList resources() const { return m_resources; }
    int interval() const { return m_interval; }
    void setInterval(int ms);

    Q_INVOKABLE void sortBy(const QString &key);
    Q_INVOKABLE void toggleExpanded(const QString &key);
    // What ending the selected row means: "title" and "warning" when it
    // needs a confirmation first, nothing otherwise.
    Q_INVOKABLE QVariantMap endQuestion() const;
    Q_INVOKABLE void endSelected(bool force);
    Q_INVOKABLE void togglePriority();
    Q_INVOKABLE void toggleStartup();
    Q_INVOKABLE void controlService(const QString &action);
    // Opens a program, folder, file or address typed by the person; false
    // when nothing of that name exists.
    Q_INVOKABLE bool runTask(const QString &text);
    Q_INVOKABLE void openStartupSettings();
    Q_INVOKABLE void copyText(const QString &text);

Q_SIGNALS:
    void pageChanged();
    void viewChanged();
    void selectionChanged();
    void sampledChanged();
    void intervalChanged();
    void message(const QString &text);
    // The program did not end when asked; the person may force it.
    void stillRunning(const QString &name);

private:
    struct Target {
        QString name;
        QList<QPair<int, quint64>> processes; // pid and start time
        Risk risk = Risk::None;
        int nice = 0;
    };
    struct Usage {
        QString name;
        QString icon;
        quint64 cpuUsec = 0;
        quint64 readBytes = 0;
        quint64 writeBytes = 0;
        quint64 peak = 0;
        bool running = false;
    };

    void receive(const SnapshotPtr &snapshot);
    void updateActive();
    void loadCatalog();
    void loadStartup();
    void rebuild();
    void recordHistory(const QList<Group> &groups);
    void buildResources();
    void updateGpuHelper();
    bool eventFilter(QObject *watched, QEvent *event) override;

    QList<QVariantMap> processRows();
    QList<QVariantMap> detailRows();
    QList<QVariantMap> userRows();
    QList<QVariantMap> serviceRows();
    QList<QVariantMap> startupRows();
    QList<QVariantMap> historyRows();
    QVariantMap processRow(const Process &p, const QString &key, int depth);
    void sortRows(QList<QVariantMap> &rows) const;
    bool matches(const QString &name, int pid = 0) const;
    Target targetOf(const QString &key) const;
    QString userName(uint uid) const;

    QThread m_thread;
    Sampler *m_sampler;
    SnapshotPtr m_snapshot;
    AppCatalog m_catalog;
    QList<Group> m_groups;
    RowsModel m_rows;
    Services m_services;
    QList<StartupEntry> m_startup;
    QHash<QString, Usage> m_history;
    QHash<QString, QHash<QString, Usage>> m_historyUnits;
    QHash<QString, QVariantList> m_series;
    QVariantList m_resources;
    QVariantMap m_totals;
    QString m_page = QStringLiteral("processes");
    QString m_search;
    QString m_sortKey = QStringLiteral("memory");
    bool m_sortDescending = true;
    QString m_selected;
    QSet<QString> m_expanded;
    int m_interval = 2000;
    bool m_active = false;
    QWindow *m_window = nullptr;
    KSysGuard::ProcessController *m_controller;
    QProcess m_nvidia;
    QByteArray m_nvidiaBuffer;
    QStringList m_nvidiaValues;
    mutable QHash<uint, QString> m_users;
    QTimer m_serviceTimer;
};
}
