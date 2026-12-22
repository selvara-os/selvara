// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "appchooser.h"

#include "chooserpolicy.h"

#include <KConfig>
#include <KConfigGroup>
#include <KDesktopFile>
#include <KLocalizedString>

#include <QCoreApplication>
#include <QDebug>
#include <algorithm>
#include <QDBusConnection>
#include <QDBusAbstractAdaptor>
#include <QDirIterator>
#include <QHash>
#include <QFileInfo>
#include <QGuiApplication>
#include <QMimeDatabase>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>

using namespace Qt::StringLiterals;

namespace
{
// Applications of ours are chosen at once when they are the default.
const QString ownPrefix = u"@DISTRO_ID@-"_s;
constexpr int idleSeconds = 30;

QStringList withoutFirst(QStringList list)
{
    if (!list.isEmpty()) {
        list.removeFirst();
    }
    return list;
}

// An installed application, read from its desktop file. The KDE database of
// applications (KService) is not used: its first use builds it, which takes
// longer than the portal waits for an answer.
struct App {
    QString id;
    QString name;
    QString icon;
    QStringList mimeTypes;
    bool opensFiles = false;
    bool hidden = false;
};

// Every application of this session, the first of an id wins (the user's own
// folder comes first), by id as the portal writes it: "org.kde.kate".
const QHash<QString, App> &installedApps()
{
    static const QHash<QString, App> apps = [] {
        QHash<QString, App> list;
        const QStringList dirs = QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation);
        for (const QString &dir : dirs) {
            QDirIterator it(dir, {u"*.desktop"_s}, QDir::Files, QDirIterator::Subdirectories);
            while (it.hasNext()) {
                const QString path = it.next();
                QString id = QDir(dir).relativeFilePath(path);
                id = id.chopped(8).replace(u'/', u'-');
                if (list.contains(id)) {
                    continue;
                }
                const KDesktopFile desktop(path);
                const KConfigGroup group = desktop.desktopGroup();
                App app;
                app.id = id;
                app.name = desktop.readName();
                app.icon = desktop.readIcon();
                app.opensFiles = group.readEntry("Exec").contains(u'%');
                app.mimeTypes = group.readXdgListEntry("MimeType");
                const QStringList only = group.readXdgListEntry("OnlyShowIn");
                const QStringList notIn = group.readXdgListEntry("NotShowIn");
                app.hidden = desktop.noDisplay() || group.readEntry("Hidden", false) || group.readEntry("Type") != u"Application"_s
                    || (!only.isEmpty() && !only.contains(u"KDE"_s)) || notIn.contains(u"KDE"_s) || app.name.isEmpty();
                list.insert(id, app);
            }
        }
        return list;
    }();
    return apps;
}

bool installed(const QString &id)
{
    return installedApps().contains(id);
}

QVariantMap entryOf(const App &app, const QString &group)
{
    return {{u"id"_s, app.id}, {u"name"_s, app.name}, {u"icon"_s, app.icon}, {u"group"_s, group}};
}
}

// org.freedesktop.impl.portal.AppChooser
class ChooserAdaptor : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.impl.portal.AppChooser")
    Q_CLASSINFO("D-Bus Introspection",
                "  <interface name=\"org.freedesktop.impl.portal.AppChooser\">\n"
                "    <method name=\"ChooseApplication\">\n"
                "      <arg type=\"o\" name=\"handle\" direction=\"in\"/>\n"
                "      <arg type=\"s\" name=\"app_id\" direction=\"in\"/>\n"
                "      <arg type=\"s\" name=\"parent_window\" direction=\"in\"/>\n"
                "      <arg type=\"as\" name=\"choices\" direction=\"in\"/>\n"
                "      <annotation name=\"org.qtproject.QtDBus.QtTypeName.In4\" value=\"QVariantMap\"/>\n"
                "      <arg type=\"a{sv}\" name=\"options\" direction=\"in\"/>\n"
                "      <arg type=\"u\" name=\"response\" direction=\"out\"/>\n"
                "      <annotation name=\"org.qtproject.QtDBus.QtTypeName.Out1\" value=\"QVariantMap\"/>\n"
                "      <arg type=\"a{sv}\" name=\"results\" direction=\"out\"/>\n"
                "    </method>\n"
                "    <method name=\"UpdateChoices\">\n"
                "      <arg type=\"o\" name=\"handle\" direction=\"in\"/>\n"
                "      <arg type=\"as\" name=\"choices\" direction=\"in\"/>\n"
                "    </method>\n"
                "    <property name=\"version\" type=\"u\" access=\"read\"/>\n"
                "  </interface>\n")
    Q_PROPERTY(uint version READ version)

public:
    explicit ChooserAdaptor(AppChooser *chooser)
        : QDBusAbstractAdaptor(chooser)
        , m_chooser(chooser)
    {
    }

    uint version() const
    {
        return 2;
    }

public Q_SLOTS:
    // The answer is sent later, when the user has chosen: the reply is
    // delayed, and the values returned here are not used.
    uint ChooseApplication(const QDBusObjectPath &handle, const QString &appId, const QString &parentWindow, const QStringList &choices, const QVariantMap &options,
                           const QDBusMessage &message)
    {
        Q_UNUSED(parentWindow)
        qInfo().noquote() << "ChooseApplication from" << message.service() << "for" << options.value(u"content_type"_s).toString() << options.value(u"uri"_s).toString()
                          << "choices" << choices.join(u',');
        message.setDelayedReply(true);
        m_chooser->chooseApplication(handle, appId, choices, options, message);
        return 2;
    }

    void UpdateChoices(const QDBusObjectPath &handle, const QStringList &choices)
    {
        m_chooser->updateChoices(handle, choices);
    }

private:
    AppChooser *m_chooser;
};

// org.freedesktop.impl.portal.Request, exported at the handle of the
// question: the portal calls Close when the app withdraws it.
class RequestAdaptor : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.impl.portal.Request")
    Q_CLASSINFO("D-Bus Introspection",
                "  <interface name=\"org.freedesktop.impl.portal.Request\">\n"
                "    <method name=\"Close\"/>\n"
                "  </interface>\n")

public:
    RequestAdaptor(AppChooser *chooser, const QDBusObjectPath &handle, QObject *parent)
        : QDBusAbstractAdaptor(parent)
        , m_chooser(chooser)
        , m_handle(handle)
    {
    }

public Q_SLOTS:
    void Close()
    {
        m_chooser->close(m_handle);
    }

private:
    AppChooser *m_chooser;
    QDBusObjectPath m_handle;
};

AppChooser::AppChooser(QQmlEngine *engine, QObject *parent)
    : QObject(parent)
    , m_engine(engine)
    , m_idle(new QTimer(this))
{
    new ChooserAdaptor(this);
    QDBusConnection::sessionBus().registerObject(u"/org/freedesktop/portal/desktop"_s, this, QDBusConnection::ExportAdaptors);
    // Started by the bus for one question; it leaves when there is none.
    m_idle->setSingleShot(true);
    m_idle->setInterval(idleSeconds * 1000);
    connect(m_idle, &QTimer::timeout, this, [this] {
        if (!m_asking) {
            QCoreApplication::quit();
        }
    });
    m_idle->start();
}

QString AppChooser::subject() const
{
    const QUrl url(m_uri);
    if (url.isLocalFile()) {
        return QFileInfo(url.toLocalFile()).fileName();
    }
    return m_uri;
}

QString AppChooser::alwaysLabel() const
{
    if (m_contentType.startsWith(u"x-scheme-handler/"_s)) {
        return i18nc("@option:check", "Always open these links with this app");
    }
    const QString kind = m_contentType.isEmpty() ? QString() : QMimeDatabase().mimeTypeForName(m_contentType).comment();
    if (kind.isEmpty()) {
        return i18nc("@option:check", "Always open this kind of file with this app");
    }
    return i18nc("@option:check %1 is the name of a kind of file, such as PDF document", "Always open %1 with this app", kind);
}

QVariantList AppChooser::apps() const
{
    return m_apps;
}

QString AppChooser::preselected() const
{
    return m_lastChoice;
}

void AppChooser::build(const QStringList &choices)
{
    m_choices = choices;
    m_apps.clear();
    QStringList seen;
    const QHash<QString, App> &apps = installedApps();
    // What the portal recommends for this kind of file, in its order.
    for (const QString &choice : choices) {
        const QString id = ChooserPolicy::plainId(choice);
        const auto it = apps.constFind(id);
        if (ChooserPolicy::isInternalTool(id) || it == apps.constEnd() || it->hidden) {
            continue;
        }
        m_apps.append(entryOf(*it, u"recommended"_s));
        seen << id;
    }
    // The applications that declare this kind of file, then every other
    // application that opens files, each by name.
    QList<App> made;
    QList<App> others;
    for (const App &app : apps) {
        if (app.hidden || !app.opensFiles || ChooserPolicy::isInternalTool(app.id) || seen.contains(app.id)) {
            continue;
        }
        (!m_contentType.isEmpty() && app.mimeTypes.contains(m_contentType) ? made : others).append(app);
    }
    const auto byName = [](const App &x, const App &y) {
        return x.name.localeAwareCompare(y.name) < 0;
    };
    std::sort(made.begin(), made.end(), byName);
    std::sort(others.begin(), others.end(), byName);
    for (const App &app : std::as_const(made)) {
        m_apps.append(entryOf(app, u"recommended"_s));
    }
    for (const App &app : std::as_const(others)) {
        m_apps.append(entryOf(app, u"other"_s));
    }
}

void AppChooser::chooseApplication(const QDBusObjectPath &handle, const QString &appId, const QStringList &choices, const QVariantMap &options, const QDBusMessage &message)
{
    Q_UNUSED(appId)
    m_idle->stop();
    if (m_asking) {
        // One question at a time: the portal asks again when it is its turn.
        QDBusConnection::sessionBus().send(message.createReply({uint(2), QVariantMap{}}));
        return;
    }
    m_contentType = ChooserPolicy::contentTypeOfUri(options.value(u"content_type"_s).toString(), options.value(u"uri"_s).toString());
    m_uri = options.value(u"uri"_s).toString();
    if (m_uri.isEmpty()) {
        m_uri = options.value(u"filename"_s).toString();
    }
    m_lastChoice = ChooserPolicy::plainId(options.value(u"last_choice"_s).toString());

    // The default of ours, as Files opens it: no question.
    const QStringList files = ChooserPolicy::listFiles(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation),
                                                       withoutFirst(QStandardPaths::standardLocations(QStandardPaths::GenericConfigLocation)),
                                                       QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation),
                                                       withoutFirst(QStandardPaths::standardLocations(QStandardPaths::GenericDataLocation)));
    const QString preferred = ChooserPolicy::defaultFor(files, m_contentType, installed);
    const QString immediate = ChooserPolicy::immediateChoice(choices, preferred, ownPrefix);
    qInfo().noquote() << "type" << m_contentType << "default" << preferred << "answer at once:" << immediate;
    if (!immediate.isEmpty()) {
        const bool sent = QDBusConnection::sessionBus().send(message.createReply({uint(0), QVariantMap{{u"choice"_s, immediate}}}));
        qInfo() << "reply sent:" << sent;
        idleLater();
        return;
    }

    m_message = message;
    m_handle = handle;
    m_asking = true;
    qInfo() << "asking the user";
    build(choices);
    if (m_lastChoice.isEmpty() && !m_apps.isEmpty()) {
        m_lastChoice = m_apps.first().toMap().value(u"id"_s).toString();
    }
    // The portal can withdraw the question: its Request object.
    auto *request = new QObject(this);
    request->setObjectName(u"request"_s);
    new RequestAdaptor(this, handle, request);
    QDBusConnection::sessionBus().registerObject(handle.path(), request, QDBusConnection::ExportAdaptors);
    Q_EMIT changed();

    QQmlComponent component(m_engine, u"AppChooser"_s, u"ChooserWindow"_s);
    if (component.isError() || component.status() != QQmlComponent::Ready) {
        qWarning().noquote() << "the chooser window is not ready:" << component.status() << component.errorString();
    }
    auto *window = qobject_cast<QWindow *>(component.create());
    if (!window) {
        qWarning().noquote() << "the chooser window could not be made:" << component.errorString();
        finish(2, {});
        return;
    }
    m_window = window;
    connect(window, &QWindow::visibleChanged, this, [this](bool visible) {
        if (!visible && m_asking) {
            cancel();
        }
    });
    window->show();
    window->requestActivate();
    qInfo() << "chooser window shown:" << window->isVisible() << window->geometry() << "apps" << m_apps.size();
}

void AppChooser::updateChoices(const QDBusObjectPath &handle, const QStringList &choices)
{
    if (m_asking && handle == m_handle) {
        build(choices);
        Q_EMIT changed();
    }
}

void AppChooser::close(const QDBusObjectPath &handle)
{
    if (m_asking && handle == m_handle) {
        finish(1, {});
    }
}

void AppChooser::choose(const QString &id, bool always)
{
    if (!m_asking || id.isEmpty()) {
        return;
    }
    // "Always": the default for this kind of file, in the user's own list
    // that Files and every other app read.
    if (always && !m_contentType.isEmpty()) {
        KConfig config(u"mimeapps.list"_s, KConfig::NoGlobals);
        config.group(u"Default Applications"_s).writeEntry(m_contentType, QString(id + u".desktop"_s));
        config.sync();
    }
    finish(0, {{u"choice"_s, id}});
}

void AppChooser::cancel()
{
    if (m_asking) {
        finish(1, {});
    }
}

void AppChooser::finish(uint response, const QVariantMap &results)
{
    m_asking = false;
    QDBusConnection::sessionBus().unregisterObject(m_handle.path());
    if (const auto request = findChild<QObject *>(u"request"_s)) {
        request->deleteLater();
    }
    if (m_window) {
        QWindow *window = m_window;
        m_window.clear();
        window->disconnect(this);
        window->deleteLater();
    }
    QDBusConnection::sessionBus().send(m_message.createReply({response, results}));
    idleLater();
}

void AppChooser::idleLater()
{
    m_idle->start();
}

#include "appchooser.moc"
