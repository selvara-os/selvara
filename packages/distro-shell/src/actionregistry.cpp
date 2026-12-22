/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "actionregistry.h"

#include <KConfig>
#include <KConfigGroup>
#include <KGlobalAccel>
#include <KIO/CommandLauncherJob>
#include <KLocalizedString>
#include <KShell>

#include <QAction>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusServiceWatcher>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
const QString menuId = u"open-menu"_s;
const QString component = u"@DISTRO_ID@-actions"_s;

QKeySequence menuDefault()
{
    return QKeySequence(Qt::META | Qt::Key_A);
}

QStringList systemDirectories()
{
    return QStandardPaths::locateAll(QStandardPaths::GenericDataLocation, u"@DISTRO_ID@/actions"_s, QStandardPaths::LocateDirectory);
}

QString languageForCatalogue()
{
    const QStringList languages = KLocalizedString::languages();
    return languages.isEmpty() ? QLocale().name() : languages.constFirst();
}

// The program a command line starts, with no arguments.
QString programOf(const QString &exec)
{
    const QStringList words = KShell::splitArgs(exec);
    return words.isEmpty() ? QString() : words.constFirst();
}

bool executableExists(const QString &program)
{
    if (program.isEmpty()) {
        return false;
    }
    if (QDir::isAbsolutePath(program)) {
        return QFileInfo(program).isExecutable();
    }
    return !QStandardPaths::findExecutable(program).isEmpty();
}

QString keysText(const QList<QKeySequence> &keys, QKeySequence::SequenceFormat format)
{
    QStringList parts;
    for (const QKeySequence &key : keys) {
        if (!key.isEmpty()) {
            parts << key.toString(format);
        }
    }
    return parts.join(u"; "_s);
}
}

ActionRegistry::ActionRegistry(QObject *parent)
    : ActionRegistry(systemDirectories(), KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), parent)
{
}

ActionRegistry::ActionRegistry(const QStringList &directories, const KSharedConfig::Ptr &config, QObject *parent)
    : QAbstractListModel(parent)
    , m_directories(directories)
    , m_config(config)
    , m_menuAction(new QAction(this))
{
    m_runCommand = [](const QString &program, const QStringList &arguments) {
        auto job = new KIO::CommandLauncherJob(program, arguments);
        job->start();
    };
    m_callService = [](const ActionDefinition &definition, const ActionTarget &target) {
        QStringList urls;
        for (const QUrl &url : target.urls) {
            urls << url.toString(QUrl::FullyEncoded);
        }
        auto message = QDBusMessage::createMethodCall(definition.service, definition.path, u"org.@DISTRO_ID@.ActionHandler"_s, u"trigger"_s);
        message.setArguments({definition.id,
                              QVariantMap{{u"kind"_s, target.kind},
                                          {u"name"_s, target.name},
                                          {u"urls"_s, urls},
                                          {u"appId"_s, target.appId},
                                          {u"windowTitle"_s, target.windowTitle}}});
        QDBusConnection::sessionBus().asyncCall(message);
    };

    m_menuAction->setObjectName(menuId);
    m_menuAction->setText(i18nc("@action global shortcut", "Open the Actions Menu"));
    m_menuAction->setProperty("componentName", component);
    m_menuAction->setProperty("componentDisplayName", i18nc("@title global shortcut component", "Actions"));
    m_actions.insert(menuId, m_menuAction);
    KGlobalAccel::self()->setDefaultShortcut(m_menuAction, {menuDefault()});
    // Autoloading: the shortcut the user chose last time stays.
    KGlobalAccel::self()->setShortcut(m_menuAction, {menuDefault()});
    connect(m_menuAction, &QAction::triggered, this, [this] {
        Q_EMIT targetNeeded();
        Q_EMIT menuRequested();
    });

    m_reload.setSingleShot(true);
    m_reload.setInterval(300);
    connect(&m_reload, &QTimer::timeout, this, [this] {
        loadCatalogue();
        rebuild();
    });
    connect(&m_directoryWatcher, &QFileSystemWatcher::directoryChanged, &m_reload, qOverload<>(&QTimer::start));
    for (const QString &directory : m_directories) {
        m_directoryWatcher.addPath(directory);
    }

    m_configWatcher = KConfigWatcher::create(m_config);
    connect(m_configWatcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"Actions"_s) {
            reloadList();
        }
    });

    readList();
    loadCatalogue();
    rebuild();
}

void ActionRegistry::exportOnBus()
{
    QDBusConnection::sessionBus().registerObject(u"/Actions"_s, this, QDBusConnection::ExportScriptableInvokables);
}

int ActionRegistry::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant ActionRegistry::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_rows.size()) {
        return {};
    }
    const Row &row = m_rows.at(index.row());
    switch (role) {
    case IdRole:
        return row.id;
    case Qt::DisplayRole:
    case TextRole:
        return row.text;
    case IconRole:
        for (const ActionDefinition &definition : m_definitions) {
            if (definition.id == row.id) {
                return definition.icon;
            }
        }
        return {};
    case ShortcutRole:
        return shortcutText(row.id);
    }
    return {};
}

QHash<int, QByteArray> ActionRegistry::roleNames() const
{
    return {{IdRole, "actionId"}, {TextRole, "text"}, {IconRole, "iconName"}, {ShortcutRole, "shortcut"}};
}

int ActionRegistry::count() const
{
    return int(m_rows.size());
}

QString ActionRegistry::menuShortcut() const
{
    return shortcutText(menuId);
}

QAction *ActionRegistry::menuAction() const
{
    return m_menuAction;
}

QAction *ActionRegistry::actionFor(const QString &id) const
{
    return m_actions.value(id);
}

QStringList ActionRegistry::shownIds() const
{
    QStringList ids;
    for (const Row &row : m_rows) {
        ids << row.id;
    }
    return ids;
}

QString ActionRegistry::shortcutText(const QString &id) const
{
    const QAction *action = m_actions.value(id);
    return action ? keysText(KGlobalAccel::self()->shortcut(action), QKeySequence::NativeText) : QString();
}

void ActionRegistry::setHandlers(const CommandRunner &command, const ServiceCaller &service)
{
    m_runCommand = command;
    m_callService = service;
}

void ActionRegistry::loadCatalogue()
{
    QList<ActionDefinition> found;
    const QString language = languageForCatalogue();
    for (const QString &directory : std::as_const(m_directories)) {
        const QStringList files = QDir(directory).entryList({u"*.action"_s}, QDir::Files, QDir::Name);
        for (const QString &file : files) {
            const QString id = QFileInfo(file).completeBaseName();
            const bool seen = std::any_of(found.cbegin(), found.cend(), [&id](const ActionDefinition &other) {
                return other.id == id;
            });
            if (seen) {
                continue;
            }
            KConfig config(directory + u'/' + file, KConfig::SimpleConfig);
            config.setLocale(language);
            const KConfigGroup group = config.group(u"Action"_s);
            ActionDefinition definition;
            definition.id = id;
            definition.name = group.readEntry("Name", QString());
            definition.targetName = group.readEntry("TargetName", QString());
            definition.icon = group.readEntry("Icon", QString());
            definition.feature = group.readEntry("Feature", QString());
            definition.targets = group.readEntry("Targets", QStringList());
            definition.targetRequired = group.readEntry("TargetRequired", false);
            definition.exec = group.readEntry("Exec", QString());
            definition.service = group.readEntry("Service", QString());
            definition.path = group.readEntry("Path", QString());
            definition.defaultShortcut = QKeySequence::fromString(group.readEntry("DefaultShortcut", QString()), QKeySequence::PortableText);
            definition.order = group.readEntry("Order", 1000);

            const bool oneHandler = definition.exec.isEmpty() != (definition.service.isEmpty() || definition.path.isEmpty());
            if (definition.name.isEmpty() || definition.icon.isEmpty() || !oneHandler || id == menuId) {
                qWarning("Action %s of %s is not complete: it is ignored", qPrintable(id), qPrintable(directory));
                continue;
            }
            if (!definition.targetName.isEmpty() && !definition.targetName.contains(u"%1"_s)) {
                qWarning("Action %s: TargetName has no %%1: it is ignored", qPrintable(id));
                continue;
            }
            // The feature is installed when its program is.
            if (!definition.exec.isEmpty()) {
                const QString tryExec = group.readEntry("TryExec", QString());
                if (!executableExists(tryExec.isEmpty() ? programOf(definition.exec) : tryExec)) {
                    continue;
                }
            }
            found << definition;
        }
    }
    std::stable_sort(found.begin(), found.end(), [](const ActionDefinition &a, const ActionDefinition &b) {
        return a.order != b.order ? a.order < b.order : a.id < b.id;
    });
    m_definitions = found;
    registerShortcuts();
}

void ActionRegistry::reloadList()
{
    m_config->reparseConfiguration();
    readList();
    rebuild();
}

void ActionRegistry::readList()
{
    const KConfigGroup group(m_config, u"Actions"_s);
    m_order = group.readEntry("Order", QStringList());
    m_hidden = group.readEntry("Hidden", QStringList());
}

void ActionRegistry::registerShortcuts()
{
    for (const ActionDefinition &definition : std::as_const(m_definitions)) {
        QAction *action = m_actions.value(definition.id);
        if (!action) {
            action = new QAction(this);
            action->setObjectName(definition.id);
            action->setProperty("componentName", component);
            action->setProperty("componentDisplayName", i18nc("@title global shortcut component", "Actions"));
            m_actions.insert(definition.id, action);
            const QString id = definition.id;
            connect(action, &QAction::triggered, this, [this, id] {
                Q_EMIT targetNeeded();
                trigger(id);
            });
        }
        action->setText(definition.name);
        const QList<QKeySequence> keys = definition.defaultShortcut.isEmpty() ? QList<QKeySequence>() : QList<QKeySequence>{definition.defaultShortcut};
        KGlobalAccel::self()->setDefaultShortcut(action, keys);
        KGlobalAccel::self()->setShortcut(action, keys);
    }
}

QList<const ActionDefinition *> ActionRegistry::orderedDefinitions() const
{
    QList<const ActionDefinition *> list;
    for (const QString &id : m_order) {
        for (const ActionDefinition &definition : m_definitions) {
            if (definition.id == id && !std::any_of(list.cbegin(), list.cend(), [&id](const ActionDefinition *other) {
                    return other->id == id;
                })) {
                list << &definition;
            }
        }
    }
    for (const ActionDefinition &definition : m_definitions) {
        if (!std::any_of(list.cbegin(), list.cend(), [&definition](const ActionDefinition *other) {
                return other->id == definition.id;
            })) {
            list << &definition;
        }
    }
    return list;
}

QList<ActionDefinition> ActionRegistry::definitions() const
{
    QList<ActionDefinition> list;
    for (const ActionDefinition *definition : orderedDefinitions()) {
        list << *definition;
    }
    return list;
}

bool ActionRegistry::isShown(const ActionDefinition &definition) const
{
    return !m_hidden.contains(definition.id);
}

ActionTarget ActionRegistry::targetFor(const ActionDefinition &definition) const
{
    for (const QString &kind : definition.targets) {
        ActionTarget target;
        target.kind = kind;
        target.appId = m_window.appId;
        target.windowTitle = m_window.windowTitle;
        if (kind == u"file"_s && !m_files.isEmpty()) {
            target.urls = m_files;
            target.name = m_files.size() == 1 ? m_files.constFirst().fileName() : i18np("%1 file", "%1 files", m_files.size());
            return target;
        }
        if (kind == u"window"_s && !m_window.windowTitle.isEmpty()) {
            target.name = m_window.windowTitle;
            return target;
        }
        if (kind == u"app"_s && !m_window.name.isEmpty()) {
            target.name = m_window.name;
            return target;
        }
    }
    return {};
}

QString ActionRegistry::textFor(const ActionDefinition &definition, const ActionTarget &target) const
{
    const State state = m_states.value(definition.id);
    if (!state.label.isEmpty()) {
        return state.label;
    }
    if (target.kind != u"none"_s && !definition.targetName.isEmpty()) {
        return definition.targetName.arg(target.name);
    }
    return definition.name;
}

void ActionRegistry::rebuild()
{
    QList<Row> rows;
    for (const ActionDefinition *definition : orderedDefinitions()) {
        if (!isShown(*definition) || !m_states.value(definition->id).available) {
            continue;
        }
        const ActionTarget target = targetFor(*definition);
        if (definition->targetRequired && target.kind == u"none"_s) {
            continue;
        }
        rows << Row{definition->id, textFor(*definition, target)};
    }

    const int before = int(m_rows.size());
    const bool sameIds = rows.size() == m_rows.size() && std::equal(rows.cbegin(), rows.cend(), m_rows.cbegin(), [](const Row &a, const Row &b) {
                             return a.id == b.id;
                         });
    if (sameIds) {
        m_rows = rows;
        if (!rows.isEmpty()) {
            Q_EMIT dataChanged(index(0), index(int(rows.size()) - 1));
        }
    } else {
        beginResetModel();
        m_rows = rows;
        endResetModel();
    }
    if (before != int(m_rows.size())) {
        Q_EMIT countChanged();
    }
}

void ActionRegistry::setStateFrom(const QString &id, bool available, const QString &label, const QString &owner)
{
    State state;
    state.available = available;
    state.label = label;
    state.owner = owner;
    if (available && label.isEmpty() && owner.isEmpty()) {
        m_states.remove(id);
    } else {
        m_states.insert(id, state);
    }
    if (!owner.isEmpty()) {
        watchOwner(owner);
    }
    rebuild();
}

void ActionRegistry::setSelection(const QList<QUrl> &urls, const QString &owner)
{
    m_files = urls;
    m_filesOwner = urls.isEmpty() ? QString() : owner;
    if (!m_filesOwner.isEmpty()) {
        watchOwner(m_filesOwner);
    }
    rebuild();
}

void ActionRegistry::setWindowTarget(const QString &title, const QString &appName, const QString &appId)
{
    m_window.windowTitle = title;
    m_window.name = appName;
    m_window.appId = appId;
    rebuild();
}

void ActionRegistry::watchOwner(const QString &owner)
{
    if (!m_ownerWatcher) {
        m_ownerWatcher = new QDBusServiceWatcher(this);
        m_ownerWatcher->setConnection(QDBusConnection::sessionBus());
        m_ownerWatcher->setWatchMode(QDBusServiceWatcher::WatchForUnregistration);
        connect(m_ownerWatcher, &QDBusServiceWatcher::serviceUnregistered, this, &ActionRegistry::forgetOwner);
    }
    if (!m_ownerWatcher->watchedServices().contains(owner)) {
        m_ownerWatcher->addWatchedService(owner);
    }
}

void ActionRegistry::forgetOwner(const QString &owner)
{
    for (auto it = m_states.begin(); it != m_states.end();) {
        it = it->owner == owner ? m_states.erase(it) : std::next(it);
    }
    if (m_filesOwner == owner) {
        m_files.clear();
        m_filesOwner.clear();
    }
    if (m_ownerWatcher) {
        m_ownerWatcher->removeWatchedService(owner);
    }
    rebuild();
}

void ActionRegistry::trigger(const QString &id)
{
    const auto it = std::find_if(m_definitions.cbegin(), m_definitions.cend(), [&id](const ActionDefinition &definition) {
        return definition.id == id;
    });
    if (it == m_definitions.cend() || !m_states.value(id).available) {
        return;
    }
    const ActionTarget target = targetFor(*it);
    if (it->targetRequired && target.kind == u"none"_s) {
        return;
    }
    if (!it->exec.isEmpty()) {
        runCommand(*it, target);
    } else {
        m_callService(*it, target);
    }
}

void ActionRegistry::runCommand(const ActionDefinition &definition, const ActionTarget &target) const
{
    QStringList words;
    for (const QString &word : KShell::splitArgs(definition.exec)) {
        if (word == u"%u"_s) {
            if (!target.urls.isEmpty()) {
                words << target.urls.constFirst().toString(QUrl::FullyEncoded);
            }
        } else if (word == u"%U"_s) {
            for (const QUrl &url : target.urls) {
                words << url.toString(QUrl::FullyEncoded);
            }
        } else {
            words << word;
        }
    }
    if (words.isEmpty()) {
        return;
    }
    const QString program = words.takeFirst();
    m_runCommand(program, words);
}

QString ActionRegistry::known() const
{
    QJsonArray actions;
    for (const ActionDefinition *definition : orderedDefinitions()) {
        if (!m_states.value(definition->id).available) {
            continue;
        }
        const QAction *action = m_actions.value(definition->id);
        actions.append(QJsonObject{{u"id"_s, definition->id},
                                   {u"name"_s, definition->name},
                                   {u"icon"_s, definition->icon},
                                   {u"feature"_s, definition->feature},
                                   {u"order"_s, definition->order},
                                   {u"shown"_s, isShown(*definition)},
                                   {u"shortcut"_s, action ? keysText(KGlobalAccel::self()->shortcut(action), QKeySequence::PortableText) : QString()},
                                   {u"defaultShortcut"_s, keysText({definition->defaultShortcut}, QKeySequence::PortableText)}});
    }
    const QJsonObject all{{u"menuShortcut"_s, keysText(KGlobalAccel::self()->shortcut(m_menuAction), QKeySequence::PortableText)},
                          {u"defaultMenuShortcut"_s, keysText({menuDefault()}, QKeySequence::PortableText)},
                          {u"actions"_s, actions}};
    return QString::fromUtf8(QJsonDocument(all).toJson(QJsonDocument::Compact));
}

void ActionRegistry::setShortcut(const QString &id, const QString &keys)
{
    QAction *action = m_actions.value(id);
    if (!action) {
        return;
    }
    QList<QKeySequence> list = QKeySequence::listFromString(keys, QKeySequence::PortableText);
    list.removeAll(QKeySequence());
    KGlobalAccel::self()->setShortcut(action, list, KGlobalAccel::NoAutoloading);
    if (!m_rows.isEmpty()) {
        Q_EMIT dataChanged(index(0), index(int(m_rows.size()) - 1), {ShortcutRole});
    }
    Q_EMIT shortcutsChanged();
}

void ActionRegistry::setState(const QString &id, bool available, const QString &label)
{
    setStateFrom(id, available, label, calledFromDBus() ? message().service() : QString());
}

void ActionRegistry::setFileSelection(const QStringList &urls)
{
    QList<QUrl> list;
    for (const QString &url : urls) {
        list << QUrl::fromUserInput(url);
    }
    setSelection(list, calledFromDBus() ? message().service() : QString());
}
