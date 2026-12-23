/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KPluginMetaData>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QUrl>
#include <QVariantList>
#include <QWidget>

#include <memory>

class HardwarePresence;
class KQuickConfigModule;
class QQmlEngine;

// The pages of @DISTRO_NAME@ Settings (ADR-0167): our own modules and the
// KDE modules hosted until each is replaced, in our sections and with our
// names. Qt Quick modules load into the window; the few KDE modules still
// written with widgets open in a window of their own.
class SettingsBackend : public QObject
{
    Q_OBJECT
    // [{ id, title, pages: [{ id, name, tab, icon, keywords, widgets }] }], only the
    // pages installed on this system; pages for missing hardware are hidden.
    Q_PROPERTY(QVariantList sections READ sections NOTIFY sectionsChanged)
    // The page to open first: the one asked for on the command line, or
    // the home page.
    Q_PROPERTY(QString startPage READ startPage NOTIFY startPageChanged)

public:
    SettingsBackend(std::shared_ptr<QQmlEngine> engine, QObject *parent = nullptr);

    QVariantList sections() const;
    QString startPage() const;
    // What the first page shows of this computer.
    Q_INVOKABLE QString computerName() const;
    // The processor and the memory, in one line.
    Q_INVOKABLE QString computerFacts() const;
    // { share: 0 to 1 used, text: "120 GB free of 500 GB" }
    Q_INVOKABLE QVariantMap systemDrive() const;
    Q_INVOKABLE QUrl wallpaper(bool dark) const;
    // Asks the window to show a page (a second launch with a page id).
    void requestPage(const QString &id);
    // The window of the last KDE page opened on its own (one that is not in
    // the sidebar), while it is open.
    QWidget *pageDialog() const { return m_pageDialog; }

    // The module of a Qt Quick page, loaded once and kept; null for a page
    // that is missing or written with widgets.
    Q_INVOKABLE QObject *module(const QString &id);
    // A page written with widgets, in its own window.
    Q_INVOKABLE void openWidgetPage(const QString &id);
    Q_INVOKABLE void apply(const QString &id);
    Q_INVOKABLE void reset(const QString &id);
    Q_INVOKABLE void restoreDefaults(const QString &id);

Q_SIGNALS:
    void startPageChanged();
    void sectionsChanged();
    void pageRequested(const QString &id);

private:
    KPluginMetaData metaData(const QString &id) const;
    void buildSections();

    std::shared_ptr<QQmlEngine> m_engine;
    QVariantList m_sections;
    QHash<QString, KPluginMetaData> m_metaData;
    QHash<QString, QPointer<KQuickConfigModule>> m_modules;
    QPointer<QWidget> m_pageDialog;
    QString m_startPage;
    HardwarePresence *m_hardware;
};
