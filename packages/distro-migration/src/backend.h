// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "core/browserimport.h"
#include "core/inspector.h"
#include "core/pickmodel.h"
#include "diskscan.h"

#include <QObject>
#include <QProcess>
#include <QVariantList>
#include <QVariantMap>

#include <atomic>
#include <functional>

namespace Migration
{

// Everything the window shows and does: looking for other systems, what can
// be taken from one, and the import itself (docs: Migration Assistant).
class Backend : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QVariantList systems READ systems NOTIFY systemsChanged)
    Q_PROPERTY(QString scanMessage READ scanMessage NOTIFY systemsChanged)
    Q_PROPERTY(QObject *picker READ picker CONSTANT)
    Q_PROPERTY(QVariantMap options READ options NOTIFY optionsChanged)
    Q_PROPERTY(double progress READ progress NOTIFY progressChanged)
    Q_PROPERTY(QString stepText READ stepText NOTIFY progressChanged)
    Q_PROPERTY(QVariantList report READ report NOTIFY reportChanged)

public:
    explicit Backend(QObject *parent = nullptr);
    ~Backend() override;

    bool busy() const { return m_busy; }
    QVariantList systems() const { return m_systemList; }
    QString scanMessage() const { return m_scanMessage; }
    QObject *picker() { return &m_picker; }
    QVariantMap options() const { return m_options; }
    double progress() const { return m_progress; }
    QString stepText() const { return m_stepText; }
    QVariantList report() const { return m_report; }

    // Opens the other disks for reading and looks for systems on them.
    Q_INVOKABLE void scan();
    // Looks at what one user of one system holds.
    Q_INVOKABLE void inspect(int system, int user);
    // What an import of SELECTION means: the lines of the summary, whether
    // passwords are involved and whether there is room for the files.
    Q_INVOKABLE QVariantMap plan(const QVariantMap &selection);
    Q_INVOKABLE void start(const QVariantMap &selection);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE QString sizeText(double bytes) const;
    // Closes the disks that were opened for reading.
    Q_INVOKABLE void finishSession();

Q_SIGNALS:
    void busyChanged();
    void systemsChanged();
    void optionsChanged();
    void progressChanged();
    void reportChanged();
    void scanned();
    void inspected();
    void importFinished();

private:
    struct Job;
    void setBusy(bool busy);
    void setProgress(double progress, const QString &text);
    void addReport(const QString &kind, const QString &text);
    void nextStep();
    void finishImport();

    void importFolders();
    void importBrowsers(const QVariantMap &selection);
    void importWifi();
    void installFlatpaks(const QStringList &ids, const QStringList &names);
    void installNatives(const QStringList &names);

    QString destinationFolder(const QString &key) const;
    QString importedName() const;

    bool m_busy = false;
    QList<OpenDisk> m_disks;
    QStringList m_openedByUs;
    QList<SourceSystem> m_found;
    QVariantList m_systemList;
    QString m_scanMessage;

    int m_system = -1;
    int m_user = -1;
    QVariantMap m_options;
    QList<BrowserItem> m_browsers;
    PickModel m_picker;

    // The import.
    QList<std::function<void()>> m_steps;
    int m_stepIndex = 0;
    std::atomic_bool m_cancel{false};
    double m_progress = 0;
    QString m_stepText;
    QVariantList m_report;
    QVariantMap m_selection;
    double m_stepWeight = 1;
    qint64 m_totalBytes = 0;
};

}
