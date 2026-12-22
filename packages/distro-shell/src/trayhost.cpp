/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "trayhost.h"

#include <QAction>
#include <QActionGroup>
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#include <QDateTime>
#include <QDirIterator>
#include <QFileInfo>
#include <QIcon>
#include <QMenu>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QtEndian>

#include <algorithm>
#include <functional>

using namespace Qt::StringLiterals;

namespace
{
const QString watcherService = u"org.kde.StatusNotifierWatcher"_s;
const QString watcherPath = u"/StatusNotifierWatcher"_s;
const QString kdeInterface = u"org.kde.StatusNotifierItem"_s;
const QString menuInterface = u"com.canonical.dbusmenu"_s;
// The desktop portal's item while a screen or a window is shared.
const QString portalId = u"xdg-desktop-portal-kde"_s;
}

// The StatusNotifierItem types (KDE's specification): an icon as ARGB32
// pixmaps in network byte order, and the tooltip.
struct SniPixmap {
    int width = 0;
    int height = 0;
    QByteArray bytes;
};
using SniPixmaps = QList<SniPixmap>;
struct SniToolTip {
    QString iconName;
    SniPixmaps image;
    QString title;
    QString text;
};
Q_DECLARE_METATYPE(SniPixmap)
Q_DECLARE_METATYPE(SniToolTip)

QDBusArgument &operator<<(QDBusArgument &argument, const SniPixmap &pixmap)
{
    argument.beginStructure();
    argument << pixmap.width << pixmap.height << pixmap.bytes;
    argument.endStructure();
    return argument;
}
const QDBusArgument &operator>>(const QDBusArgument &argument, SniPixmap &pixmap)
{
    argument.beginStructure();
    argument >> pixmap.width >> pixmap.height >> pixmap.bytes;
    argument.endStructure();
    return argument;
}
QDBusArgument &operator<<(QDBusArgument &argument, const SniToolTip &tip)
{
    argument.beginStructure();
    argument << tip.iconName << tip.image << tip.title << tip.text;
    argument.endStructure();
    return argument;
}
const QDBusArgument &operator>>(const QDBusArgument &argument, SniToolTip &tip)
{
    argument.beginStructure();
    argument >> tip.iconName >> tip.image >> tip.title >> tip.text;
    argument.endStructure();
    return argument;
}

namespace
{
// The pixmap closest to 64 pixels, as an image.
QImage bestImage(const SniPixmaps &pixmaps)
{
    const SniPixmap *best = nullptr;
    for (const SniPixmap &pixmap : pixmaps) {
        if (pixmap.width <= 0 || pixmap.height <= 0 || pixmap.bytes.size() < pixmap.width * pixmap.height * 4) {
            continue;
        }
        if (!best || std::abs(pixmap.width - 64) < std::abs(best->width - 64)) {
            best = &pixmap;
        }
    }
    if (!best) {
        return {};
    }
    QImage image(best->width, best->height, QImage::Format_ARGB32);
    const auto *source = reinterpret_cast<const quint32 *>(best->bytes.constData());
    for (int y = 0; y < best->height; ++y) {
        auto *line = reinterpret_cast<quint32 *>(image.scanLine(y));
        for (int x = 0; x < best->width; ++x) {
            line[x] = qFromBigEndian(source[y * best->width + x]);
        }
    }
    return image;
}

SniPixmaps pixmapsOf(const QVariant &value)
{
    SniPixmaps pixmaps;
    if (value.canConvert<QDBusArgument>()) {
        value.value<QDBusArgument>() >> pixmaps;
    }
    return pixmaps;
}

// An icon of one colour (and its transparency), drawn as a symbol in the
// bar's colour.
bool oneColour(const QImage &image)
{
    const QImage argb = image.convertToFormat(QImage::Format_ARGB32);
    for (int y = 0; y < argb.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(argb.constScanLine(y));
        for (int x = 0; x < argb.width(); ++x) {
            if (qAlpha(line[x]) < 32) {
                continue;
            }
            const int r = qRed(line[x]);
            const int g = qGreen(line[x]);
            const int b = qBlue(line[x]);
            if (std::max({r, g, b}) - std::min({r, g, b}) > 24) {
                return false;
            }
        }
    }
    return true;
}

// One entry of a DBusMenu layout: (ia{sv}av).
struct MenuNode {
    int id = 0;
    QVariantMap properties;
    QList<MenuNode> children;
};

MenuNode parseNode(const QDBusArgument &argument)
{
    MenuNode node;
    argument.beginStructure();
    argument >> node.id >> node.properties;
    argument.beginArray();
    while (!argument.atEnd()) {
        QDBusVariant child;
        argument >> child;
        node.children.append(parseNode(child.variant().value<QDBusArgument>()));
    }
    argument.endArray();
    argument.endStructure();
    return node;
}

// DBusMenu marks a mnemonic with "_" ("__" for a real one). Our menus
// show no mnemonics, as on macOS: the marks go, a literal "&" stays.
QString menuLabel(const QString &label)
{
    QString result;
    for (int i = 0; i < label.size(); ++i) {
        if (label.at(i) == u'_') {
            if (i + 1 < label.size() && label.at(i + 1) == u'_') {
                result += u'_';
                ++i;
            }
        } else if (label.at(i) == u'&') {
            result += u"&&"_s;
        } else {
            result += label.at(i);
        }
    }
    return result;
}
}

// One application's item: its address on the bus and what it shows.
class TrayItem : public QObject
{
public:
    QString address;
    QString service;
    QString path;
    QString interface = kdeInterface;
    QString id;
    QString title;
    QString status;
    QString iconSource;
    bool mask = false;
    QString toolTip;
    QString menuPath;
    bool itemIsMenu = false;
    bool loaded = false;
    int revision = 0;
    QTimer refresh;
};

class TrayImageProvider : public QQuickImageProvider
{
public:
    explicit TrayImageProvider(TrayHost *host)
        : QQuickImageProvider(QQuickImageProvider::Image)
        , m_host(host)
    {
    }
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override
    {
        QImage image = m_host ? m_host->pixmap(id) : QImage();
        if (size) {
            *size = image.size();
        }
        if (!image.isNull() && requestedSize.isValid()) {
            image = image.scaled(requestedSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        }
        return image;
    }

private:
    QPointer<TrayHost> m_host;
};

namespace
{
QHash<QString, QImage> s_pixmaps;
}

TrayHost::TrayHost(QObject *parent)
    : QAbstractListModel(parent)
{
    qDBusRegisterMetaType<SniPixmap>();
    qDBusRegisterMetaType<SniPixmaps>();
    qDBusRegisterMetaType<SniToolTip>();

    QDBusConnection bus = QDBusConnection::sessionBus();
    m_hostService = u"org.kde.StatusNotifierHost-%1"_s.arg(QCoreApplication::applicationPid());
    bus.registerService(m_hostService);

    bus.connect(watcherService, watcherPath, watcherService, u"StatusNotifierItemRegistered"_s, this, SLOT(onRegistered(QString)));
    bus.connect(watcherService, watcherPath, watcherService, u"StatusNotifierItemUnregistered"_s, this, SLOT(onUnregistered(QString)));

    // kded's watcher can start after the shell, and restart.
    auto watcher = new QDBusServiceWatcher(watcherService, bus, QDBusServiceWatcher::WatchForRegistration, this);
    connect(watcher, &QDBusServiceWatcher::serviceRegistered, this, &TrayHost::registerHost);
    // Items that leave the bus without unregistering.
    m_owners = new QDBusServiceWatcher(this);
    m_owners->setConnection(bus);
    m_owners->setWatchMode(QDBusServiceWatcher::WatchForUnregistration);
    connect(m_owners, &QDBusServiceWatcher::serviceUnregistered, this, [this](const QString &name) {
        const auto items = m_items;
        for (TrayItem *item : items) {
            if (item->service == name) {
                removeItem(item->address);
            }
        }
        m_owners->removeWatchedService(name);
    });
    registerHost();
}

TrayHost::~TrayHost()
{
    if (m_menu) {
        delete m_menu;
    }
    QDBusConnection::sessionBus().unregisterService(m_hostService);
}

void TrayHost::registerHost()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    QDBusMessage call = QDBusMessage::createMethodCall(watcherService, watcherPath, watcherService, u"RegisterStatusNotifierHost"_s);
    call << m_hostService;
    bus.asyncCall(call);

    QDBusMessage get = QDBusMessage::createMethodCall(watcherService, watcherPath, u"org.freedesktop.DBus.Properties"_s, u"Get"_s);
    get << watcherService << u"RegisteredStatusNotifierItems"_s;
    auto watcher = new QDBusPendingCallWatcher(bus.asyncCall(get), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusPendingReply<QDBusVariant> reply = *call;
        if (reply.isError()) {
            return;
        }
        const QStringList addresses = reply.value().variant().toStringList();
        for (const QString &address : addresses) {
            addItem(address);
        }
    });
}

void TrayHost::onRegistered(const QString &address)
{
    addItem(address);
}

void TrayHost::onUnregistered(const QString &address)
{
    removeItem(address);
}

void TrayHost::addItem(const QString &address)
{
    for (const TrayItem *item : std::as_const(m_items)) {
        if (item->address == address) {
            return;
        }
    }
    auto item = new TrayItem;
    item->setParent(this);
    item->address = address;
    // "service/path" or a service name alone, at the standard path.
    const int slash = address.indexOf(u'/');
    item->service = slash > 0 ? address.left(slash) : address;
    item->path = slash > 0 ? address.mid(slash) : u"/StatusNotifierItem"_s;
    m_items.append(item);
    m_owners->addWatchedService(item->service);

    item->refresh.setSingleShot(true);
    item->refresh.setInterval(30);
    connect(&item->refresh, &QTimer::timeout, this, [this, item] {
        itemChanged(item);
    });

    QDBusConnection bus = QDBusConnection::sessionBus();
    for (const char *signal : {"NewTitle", "NewIcon", "NewAttentionIcon", "NewOverlayIcon", "NewToolTip", "NewStatus", "NewMenu"}) {
        bus.connect(item->service, item->path, kdeInterface, QString::fromLatin1(signal), &item->refresh, SLOT(start()));
    }
    itemChanged(item);
}

void TrayHost::removeItem(const QString &address)
{
    for (TrayItem *item : std::as_const(m_items)) {
        if (item->address == address) {
            m_items.removeOne(item);
            QDBusConnection bus = QDBusConnection::sessionBus();
            for (const char *signal : {"NewTitle", "NewIcon", "NewAttentionIcon", "NewOverlayIcon", "NewToolTip", "NewStatus", "NewMenu"}) {
                bus.disconnect(item->service, item->path, kdeInterface, QString::fromLatin1(signal), &item->refresh, SLOT(start()));
            }
            s_pixmaps.remove(item->address + u'#' + QString::number(item->revision));
            const QList<TrayItem *> before = m_rows;
            m_rows = shown();
            if (before != m_rows) {
                beginResetModel();
                endResetModel();
                Q_EMIT countChanged();
            }
            updateScreenSharing();
            item->deleteLater();
            return;
        }
    }
}

// Reads every property again and updates the bar.
void TrayHost::itemChanged(TrayItem *item)
{
    QDBusMessage get = QDBusMessage::createMethodCall(item->service, item->path, u"org.freedesktop.DBus.Properties"_s, u"GetAll"_s);
    get << item->interface;
    auto watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(get), this);
    QPointer<TrayItem> guard(item);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, guard](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        if (!guard || !m_items.contains(guard.data())) {
            return;
        }
        TrayItem *item = guard.data();
        const QDBusPendingReply<QVariantMap> reply = *call;
        if (reply.isError()) {
            // The newer name of the interface, used by a few toolkits.
            if (item->interface == kdeInterface) {
                item->interface = u"org.freedesktop.StatusNotifierItem"_s;
                itemChanged(item);
            }
            return;
        }
        const QVariantMap properties = reply.value();
        item->id = properties.value(u"Id"_s).toString();
        item->title = properties.value(u"Title"_s).toString();
        item->status = properties.value(u"Status"_s).toString();
        item->menuPath = properties.value(u"Menu"_s).value<QDBusObjectPath>().path();
        item->itemIsMenu = properties.value(u"ItemIsMenu"_s).toBool();

        SniToolTip tip;
        if (properties.value(u"ToolTip"_s).canConvert<QDBusArgument>()) {
            properties.value(u"ToolTip"_s).value<QDBusArgument>() >> tip;
        }
        item->toolTip = tip.title.isEmpty() ? item->title : tip.title;

        // The attention icon while the item asks for it, else the icon:
        // by name (in the item's own folder when it gives one), else the
        // pixmaps.
        const bool attention = item->status == u"NeedsAttention"_s;
        QString name = properties.value(attention ? u"AttentionIconName"_s : u"IconName"_s).toString();
        SniPixmaps pixmaps = pixmapsOf(properties.value(attention ? u"AttentionIconPixmap"_s : u"IconPixmap"_s));
        if (attention && name.isEmpty() && pixmaps.isEmpty()) {
            name = properties.value(u"IconName"_s).toString();
            pixmaps = pixmapsOf(properties.value(u"IconPixmap"_s));
        }
        const QString themePath = properties.value(u"IconThemePath"_s).toString();
        QString source;
        bool mask = false;
        // A symbolic version from the icon theme when there is one.
        if (!name.isEmpty() && !name.endsWith(u"-symbolic"_s) && QIcon::hasThemeIcon(name + u"-symbolic"_s)) {
            name += u"-symbolic"_s;
        }
        if (name.endsWith(u"-symbolic"_s) || name.contains(u"-panel"_s) || name.contains(u"mono"_s)) {
            mask = true;
        }
        if (!name.isEmpty() && !themePath.isEmpty() && !QIcon::hasThemeIcon(name)) {
            QDirIterator files(themePath, {name + u".svg"_s, name + u".png"_s}, QDir::Files, QDirIterator::Subdirectories);
            if (files.hasNext()) {
                source = QUrl::fromLocalFile(files.next()).toString();
            }
        }
        if (source.isEmpty() && !name.isEmpty() && (name.startsWith(u'/') ? QFileInfo::exists(name) : true)) {
            source = name.startsWith(u'/') ? QUrl::fromLocalFile(name).toString() : name;
        }
        if (source.isEmpty()) {
            const QImage image = bestImage(pixmaps);
            if (!image.isNull()) {
                s_pixmaps.remove(item->address + u'#' + QString::number(item->revision));
                ++item->revision;
                const QString key = item->address + u'#' + QString::number(item->revision);
                s_pixmaps.insert(key, image);
                source = u"image://tray/"_s + QString::fromLatin1(QUrl::toPercentEncoding(key));
                mask = oneColour(image);
            }
        } else if (source.startsWith(u"file:"_s)) {
            mask = mask || oneColour(QImage(QUrl(source).toLocalFile()));
        }
        item->iconSource = source;
        item->mask = mask;
        item->loaded = true;

        const QList<TrayItem *> rows = shown();
        if (rows != m_rows) {
            beginResetModel();
            m_rows = rows;
            endResetModel();
            Q_EMIT countChanged();
        } else if (const int row = m_rows.indexOf(item); row >= 0) {
            Q_EMIT dataChanged(index(row), index(row));
        }
        updateScreenSharing();
    });
}

QList<TrayItem *> TrayHost::shown() const
{
    QList<TrayItem *> rows;
    for (TrayItem *item : m_items) {
        // Passive items are hidden, as the specification allows; the
        // portal's item is the Island's.
        if (item->loaded && item->status != u"Passive"_s && item->id != portalId) {
            rows.append(item);
        }
    }
    return rows;
}

int TrayHost::attention() const
{
    return m_attention;
}

void TrayHost::updateScreenSharing()
{
    const int asking = int(std::count_if(m_rows.cbegin(), m_rows.cend(), [](const TrayItem *item) {
        return item->status == u"NeedsAttention"_s;
    }));
    if (asking != m_attention) {
        m_attention = asking;
        Q_EMIT attentionChanged();
    }

    bool sharing = false;
    for (const TrayItem *item : std::as_const(m_items)) {
        if (item->loaded && item->id == portalId && item->status != u"Passive"_s) {
            sharing = true;
        }
    }
    if (sharing != m_screenSharing) {
        m_screenSharing = sharing;
        Q_EMIT screenSharingChanged();
    }
}

bool TrayHost::screenSharing() const
{
    return m_screenSharing;
}

int TrayHost::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_rows.size();
}

QVariant TrayHost::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_rows.size()) {
        return {};
    }
    const TrayItem *item = m_rows.at(index.row());
    switch (role) {
    case IdRole:
        return item->id;
    case TitleRole:
        return item->title;
    case IconRole:
        return item->iconSource;
    case ToolTipRole:
        return item->toolTip;
    case StatusRole:
        return item->status;
    case MaskRole:
        return item->mask;
    }
    return {};
}

QHash<int, QByteArray> TrayHost::roleNames() const
{
    return {{IdRole, "itemId"}, {TitleRole, "title"}, {IconRole, "icon"}, {ToolTipRole, "toolTip"}, {StatusRole, "status"}, {MaskRole, "mask"}};
}

QPoint TrayHost::globalPoint(QQuickItem *item) const
{
    return item ? item->mapToGlobal(QPointF(0, item->height())).toPoint() : QPoint();
}

void TrayHost::activate(int row, QQuickItem *anchor)
{
    if (row < 0 || row >= m_rows.size()) {
        return;
    }
    TrayItem *item = m_rows.at(row);
    if (item->itemIsMenu && !item->menuPath.isEmpty()) {
        popupMenu(item, anchor);
        return;
    }
    const QPoint point = globalPoint(anchor);
    QDBusMessage call = QDBusMessage::createMethodCall(item->service, item->path, item->interface, u"Activate"_s);
    call << point.x() << point.y();
    auto watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call), this);
    QPointer<TrayItem> guard(item);
    QPointer<QQuickItem> anchorGuard(anchor);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, guard, anchorGuard](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        // Items with only a menu (libappindicator) do not answer Activate.
        if (call->isError() && guard && !guard->menuPath.isEmpty()) {
            popupMenu(guard.data(), anchorGuard.data());
        }
    });
}

void TrayHost::secondaryActivate(int row, QQuickItem *anchor)
{
    if (row < 0 || row >= m_rows.size()) {
        return;
    }
    TrayItem *item = m_rows.at(row);
    const QPoint point = globalPoint(anchor);
    QDBusMessage call = QDBusMessage::createMethodCall(item->service, item->path, item->interface, u"SecondaryActivate"_s);
    call << point.x() << point.y();
    QDBusConnection::sessionBus().asyncCall(call);
}

void TrayHost::contextMenu(int row, QQuickItem *anchor)
{
    if (row < 0 || row >= m_rows.size()) {
        return;
    }
    TrayItem *item = m_rows.at(row);
    if (!item->menuPath.isEmpty()) {
        popupMenu(item, anchor);
        return;
    }
    const QPoint point = globalPoint(anchor);
    QDBusMessage call = QDBusMessage::createMethodCall(item->service, item->path, item->interface, u"ContextMenu"_s);
    call << point.x() << point.y();
    QDBusConnection::sessionBus().asyncCall(call);
}

void TrayHost::scroll(int row, int delta, bool horizontal)
{
    if (row < 0 || row >= m_rows.size()) {
        return;
    }
    TrayItem *item = m_rows.at(row);
    QDBusMessage call = QDBusMessage::createMethodCall(item->service, item->path, item->interface, u"Scroll"_s);
    call << delta << (horizontal ? u"horizontal"_s : u"vertical"_s);
    QDBusConnection::sessionBus().asyncCall(call);
}

void TrayHost::screenSharingMenu(QQuickItem *anchor)
{
    for (TrayItem *item : std::as_const(m_items)) {
        if (item->id == portalId && !item->menuPath.isEmpty()) {
            popupMenu(item, anchor);
            return;
        }
    }
}

// Loads the item's DBusMenu and hands it to the bar, which shows it (the
// rows are drawn by QML, the menu is only the model).
void TrayHost::popupMenu(TrayItem *item, QQuickItem *anchor)
{
    if (!anchor || !anchor->window() || item->menuPath.isEmpty()) {
        return;
    }
    const QString service = item->service;
    const QString path = item->menuPath;
    QDBusConnection bus = QDBusConnection::sessionBus();

    QDBusMessage getLayout = QDBusMessage::createMethodCall(service, path, menuInterface, u"GetLayout"_s);
    getLayout << 0 << -1 << QStringList();
    // The application may fill its menu now: AboutToShow is asked first and
    // the layout is fetched when it answers (or after 200 ms), without the
    // GUI thread waiting on the application.
    QDBusMessage aboutToShow = QDBusMessage::createMethodCall(service, path, menuInterface, u"AboutToShow"_s);
    aboutToShow << 0;
    auto prepare = new QDBusPendingCallWatcher(bus.asyncCall(aboutToShow, 200), this);
    QPointer<QQuickItem> anchorGuard(anchor);
    connect(prepare, &QDBusPendingCallWatcher::finished, this, [this, service, path, anchorGuard, getLayout](QDBusPendingCallWatcher *prepared) {
    prepared->deleteLater();
        auto watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(getLayout), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, service, path, anchorGuard](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusMessage reply = call->reply();
        if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().size() < 2 || !anchorGuard || !anchorGuard->window()) {
            return;
        }
        const MenuNode root = parseNode(reply.arguments().at(1).value<QDBusArgument>());

        menuClosed();
        auto menu = new QMenu;
        m_menu = menu;
        menu->setAttribute(Qt::WA_DeleteOnClose);

        const auto sendEvent = [service, path](int id, const QString &event) {
            QDBusMessage message = QDBusMessage::createMethodCall(service, path, menuInterface, u"Event"_s);
            message << id << event << QVariant::fromValue(QDBusVariant(QVariant(0))) << uint(QDateTime::currentSecsSinceEpoch());
            QDBusConnection::sessionBus().asyncCall(message);
        };
        std::function<void(QMenu *, const MenuNode &)> fill = [&](QMenu *target, const MenuNode &node) {
            QActionGroup *radios = nullptr;
            for (const MenuNode &child : node.children) {
                const QVariantMap &p = child.properties;
                if (!p.value(u"visible"_s, true).toBool()) {
                    continue;
                }
                if (p.value(u"type"_s).toString() == u"separator"_s) {
                    target->addSeparator();
                    radios = nullptr;
                    continue;
                }
                const QString label = menuLabel(p.value(u"label"_s).toString());
                QAction *action = nullptr;
                if (!child.children.isEmpty() || p.value(u"children-display"_s).toString() == u"submenu"_s) {
                    QMenu *sub = target->addMenu(label);
                    const int id = child.id;
                    connect(sub, &QMenu::aboutToShow, sub, [service, path, id] {
                        QDBusMessage message = QDBusMessage::createMethodCall(service, path, menuInterface, u"AboutToShow"_s);
                        message << id;
                        QDBusConnection::sessionBus().asyncCall(message);
                    });
                    fill(sub, child);
                    action = sub->menuAction();
                } else {
                    action = target->addAction(label);
                    const int id = child.id;
                    connect(action, &QAction::triggered, action, [sendEvent, id] {
                        sendEvent(id, u"clicked"_s);
                    });
                }
                action->setEnabled(p.value(u"enabled"_s, true).toBool());
                const QString iconName = p.value(u"icon-name"_s).toString();
                if (!iconName.isEmpty()) {
                    action->setIcon(QIcon::fromTheme(iconName));
                } else if (p.contains(u"icon-data"_s)) {
                    QImage image;
                    image.loadFromData(p.value(u"icon-data"_s).toByteArray());
                    if (!image.isNull()) {
                        action->setIcon(QIcon(QPixmap::fromImage(image)));
                    }
                }
                const QString toggle = p.value(u"toggle-type"_s).toString();
                if (toggle == u"checkmark"_s || toggle == u"radio"_s) {
                    action->setCheckable(true);
                    action->setChecked(p.value(u"toggle-state"_s).toInt() == 1);
                    if (toggle == u"radio"_s) {
                        if (!radios) {
                            radios = new QActionGroup(target);
                        }
                        radios->addAction(action);
                    }
                }
            }
        };
        fill(menu, root);
        if (menu->isEmpty()) {
            delete menu;
            return;
        }
        sendEvent(0, u"opened"_s);
        connect(menu, &QMenu::aboutToHide, menu, [sendEvent] {
            sendEvent(0, u"closed"_s);
        });
        // The bar draws it with the shell's own menu rows (TrayMenuPopup).
        Q_EMIT menuBuilt(menu->menuAction(), anchorGuard.data());
    });
    });
}

void TrayHost::menuClosed()
{
    if (m_menu) {
        // Tells the application, which connected to this signal.
        Q_EMIT m_menu->aboutToHide();
        m_menu->deleteLater();
        m_menu.clear();
    }
}

QQuickImageProvider *TrayHost::imageProvider()
{
    if (!m_provider) {
        m_provider = new TrayImageProvider(this);
    }
    return m_provider;
}

QImage TrayHost::pixmap(const QString &key) const
{
    return s_pixmaps.value(QUrl::fromPercentEncoding(key.toLatin1()));
}
