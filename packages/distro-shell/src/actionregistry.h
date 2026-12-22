/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigWatcher>
#include <KSharedConfig>
#include <QAbstractListModel>
#include <QDBusContext>
#include <QFileSystemWatcher>
#include <QHash>
#include <QKeySequence>
#include <QStringList>
#include <QTimer>
#include <QUrl>

#include <functional>

class QAction;
class QDBusServiceWatcher;

// What the user's action menu offers is not decided here: every feature
// declares its actions in a file of the catalogue directory
// (/usr/share/@DISTRO_ID@/actions/<id>.action), and tells the registry,
// while it runs, whether the action is available and what it is called
// right now (docs/features/selvara-actions.md, ADR-0461).
struct ActionDefinition {
    QString id;
    QString name;
    // "Add Leaf to %1": the name of the action when it acts on an item;
    // %1 is the item's name. Empty when the action never says.
    QString targetName;
    QString icon;
    QString feature;
    // What the action can act on, preferred first: "file", "window",
    // "app".
    QStringList targets;
    // Not shown when there is nothing to act on.
    bool targetRequired = false;
    // The handler: a command line, or a service that implements
    // org.@DISTRO_ID@.ActionHandler at path.
    QString exec;
    QString service;
    QString path;
    QKeySequence defaultShortcut;
    int order = 0;
};

// What an action acts on right now.
struct ActionTarget {
    // "file", "window", "app" or "none".
    QString kind = QStringLiteral("none");
    QString name;
    QList<QUrl> urls;
    QString appId;
    QString windowTitle;
};

// The registry of the actions menu, and the model of the rows the menu
// shows: the available actions of the user's list, in the user's order.
class ActionRegistry : public QAbstractListModel, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.@DISTRO_ID@.Actions")
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    // The menu's own shortcut, as text for a person (Meta+A).
    Q_PROPERTY(QString menuShortcut READ menuShortcut NOTIFY shortcutsChanged)

public:
    enum Role {
        IdRole = Qt::UserRole + 1,
        TextRole,
        IconRole,
        ShortcutRole,
    };

    // Reads the catalogues of directories and the user's list from config;
    // the defaults are the system's.
    explicit ActionRegistry(QObject *parent = nullptr);
    ActionRegistry(const QStringList &directories, const KSharedConfig::Ptr &config, QObject *parent = nullptr);

    // Puts the registry on the session bus as /Actions.
    void exportOnBus();

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    int count() const;
    QString menuShortcut() const;

    QAction *menuAction() const;
    QAction *actionFor(const QString &id) const;
    // The ids of the rows, in order.
    QStringList shownIds() const;
    // Every action of the catalogue whose command exists, in the order of
    // the user's list: shown ones first, then the others.
    QList<ActionDefinition> definitions() const;

    // The shell's own commands: Meta+A, and how a handler is run (tests
    // replace them).
    using CommandRunner = std::function<void(const QString &program, const QStringList &arguments)>;
    using ServiceCaller = std::function<void(const ActionDefinition &definition, const ActionTarget &target)>;
    void setHandlers(const CommandRunner &command, const ServiceCaller &service);

    // What the feature running in another process says about its action,
    // or the shell about its own; an empty label means the plain name.
    void setStateFrom(const QString &id, bool available, const QString &label, const QString &owner = QString());
    // The files selected in Files (empty: none).
    void setSelection(const QList<QUrl> &urls, const QString &owner = QString());
    // The focused window and its application, taken when the menu is
    // requested (empty: none).
    Q_INVOKABLE void setWindowTarget(const QString &title, const QString &appName, const QString &appId);
    // Reads the user's list again (Settings changed it).
    void reloadList();
    // A feature's process is gone: what it said is not true any more.
    void forgetOwner(const QString &owner);
    // Runs the action of a row with the current target.
    Q_INVOKABLE void trigger(const QString &id);
    Q_INVOKABLE QString shortcutText(const QString &id) const;

    // D-Bus: org.@DISTRO_ID@.Actions on /Actions.
    // A JSON array of the known actions: id, name, icon, feature, shown,
    // shortcut, defaultShortcut.
    Q_INVOKABLE Q_SCRIPTABLE QString known() const;
    Q_INVOKABLE Q_SCRIPTABLE void setShortcut(const QString &id, const QString &keys);
    Q_INVOKABLE Q_SCRIPTABLE void setState(const QString &id, bool available, const QString &label);
    Q_INVOKABLE Q_SCRIPTABLE void setFileSelection(const QStringList &urls);

Q_SIGNALS:
    void countChanged();
    void shortcutsChanged();
    // A shortcut was pressed: the shell says what is in front now (the
    // window target) before the menu opens or the action runs.
    void targetNeeded();
    // The menu's shortcut was pressed.
    void menuRequested();

private:
    struct State {
        bool available = true;
        QString label;
        QString owner;
    };

    void loadCatalogue();
    void readList();
    void rebuild();
    void registerShortcuts();
    void watchOwner(const QString &owner);
    ActionTarget targetFor(const ActionDefinition &definition) const;
    QString textFor(const ActionDefinition &definition, const ActionTarget &target) const;
    bool isShown(const ActionDefinition &definition) const;
    QList<const ActionDefinition *> orderedDefinitions() const;
    void runCommand(const ActionDefinition &definition, const ActionTarget &target) const;

    QStringList m_directories;
    KSharedConfig::Ptr m_config;
    KConfigWatcher::Ptr m_configWatcher;
    QFileSystemWatcher m_directoryWatcher;
    QTimer m_reload;
    QDBusServiceWatcher *m_ownerWatcher = nullptr;

    QList<ActionDefinition> m_definitions;
    QStringList m_order;
    QStringList m_hidden;
    QHash<QString, State> m_states;
    QHash<QString, QAction *> m_actions;
    QAction *m_menuAction = nullptr;

    ActionTarget m_window;
    QList<QUrl> m_files;
    QString m_filesOwner;

    struct Row {
        QString id;
        QString text;
    };
    QList<Row> m_rows;
    CommandRunner m_runCommand;
    ServiceCaller m_callService;
};
