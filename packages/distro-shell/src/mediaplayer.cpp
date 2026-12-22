/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "mediaplayer.h"
#include "seekhold.h"

#include <QDBusArgument>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QStandardPaths>
#include <QUrl>

#include <KLocalizedString>
#include <KService>

#include "appsmodel.h"

using namespace Qt::StringLiterals;

namespace
{
const QString mprisPrefix = u"org.mpris.MediaPlayer2."_s;
const QString mprisPath = u"/org/mpris/MediaPlayer2"_s;
const QString rootInterface = u"org.mpris.MediaPlayer2"_s;
const QString playerInterface = u"org.mpris.MediaPlayer2.Player"_s;
const QString trackListInterface = u"org.mpris.MediaPlayer2.TrackList"_s;
const QString propertiesInterface = u"org.freedesktop.DBus.Properties"_s;
const QString dbusService = u"org.freedesktop.DBus"_s;
const QString dbusPath = u"/org/freedesktop/DBus"_s;
// The id MPRIS reserves for "no track".
const QString noTrack = u"/org/mpris/MediaPlayer2/TrackList/NoTrack"_s;
// GetTracksMetadata in parts of this many ids.
constexpr int metadataBatch = 64;

QVariantMap toMap(const QVariant &value)
{
    if (value.canConvert<QDBusArgument>()) {
        return qdbus_cast<QVariantMap>(value.value<QDBusArgument>());
    }
    return value.toMap();
}

QString pathOf(const QVariant &value)
{
    if (value.canConvert<QDBusObjectPath>()) {
        return value.value<QDBusObjectPath>().path();
    }
    return value.toString();
}

QStringList artistOf(const QVariantMap &metadata)
{
    const QVariant artist = metadata.value(u"xesam:artist"_s);
    if (artist.canConvert<QDBusArgument>()) {
        return qdbus_cast<QStringList>(artist.value<QDBusArgument>());
    }
    return artist.toStringList();
}

template<typename Reply, typename Done>
void whenDone(QObject *context, const QDBusPendingCall &call, Done done)
{
    auto *watcher = new QDBusPendingCallWatcher(call, context);
    QObject::connect(watcher, &QDBusPendingCallWatcher::finished, context, [done](QDBusPendingCallWatcher *self) {
        self->deleteLater();
        const Reply reply = *self;
        done(reply);
    });
}
}

QUrl MprisArt::localUrl(const QString &artUrl)
{
    if (artUrl.isEmpty()) {
        return {};
    }
    const QUrl url(artUrl);
    if (url.isLocalFile()) {
        return url;
    }
    // Some players give a plain path.
    if (url.scheme().isEmpty() && artUrl.startsWith(u'/')) {
        return QUrl::fromLocalFile(artUrl);
    }
    return {};
}

bool MprisArt::isRemote(const QString &artUrl)
{
    return !artUrl.isEmpty() && localUrl(artUrl).isEmpty();
}

// MediaPlayer ----------------------------------------------------------------

MediaPlayer::MediaPlayer(QObject *parent, const QDBusConnection &bus)
    : QObject(parent)
    , m_bus(bus)
{
    m_bus.connect(dbusService, dbusPath, dbusService, u"NameOwnerChanged"_s, this, SLOT(onNameOwnerChanged(QString, QString, QString)));
    // Every player's changes, told apart by their sender.
    m_bus.connect(QString(), mprisPath, propertiesInterface, u"PropertiesChanged"_s, this, SLOT(onPropertiesChanged(QString, QVariantMap, QStringList, QDBusMessage)));
    m_bus.connect(QString(), mprisPath, playerInterface, u"Seeked"_s, this, SLOT(onSeeked(qlonglong, QDBusMessage)));

    const auto list = QDBusMessage::createMethodCall(dbusService, dbusPath, dbusService, u"ListNames"_s);
    whenDone<QDBusPendingReply<QStringList>>(this, m_bus.asyncCall(list), [this](const QDBusPendingReply<QStringList> &reply) {
        if (!reply.isValid()) {
            return;
        }
        for (const QString &name : reply.value()) {
            if (name.startsWith(mprisPrefix)) {
                addPlayer(name);
            }
        }
    });
}

void MediaPlayer::addPlayer(const QString &name)
{
    if (!m_players.contains(name)) {
        m_players.append(name);
        m_states.insert(name, State());
    }
    auto owner = QDBusMessage::createMethodCall(dbusService, dbusPath, dbusService, u"GetNameOwner"_s);
    owner << name;
    whenDone<QDBusPendingReply<QString>>(this, m_bus.asyncCall(owner), [this, name](const QDBusPendingReply<QString> &reply) {
        if (reply.isValid() && m_players.contains(name)) {
            m_owners.insert(reply.value(), name);
        }
    });
    readAll(name, rootInterface);
    readAll(name, playerInterface);
}

void MediaPlayer::removePlayer(const QString &name)
{
    m_players.removeAll(name);
    m_states.remove(name);
    if (m_manual == name) {
        // The chosen source went away: back to Automatic.
        m_manual.clear();
    }
    for (auto it = m_owners.begin(); it != m_owners.end();) {
        it = it.value() == name ? m_owners.erase(it) : std::next(it);
    }
    choosePlayer();
}

void MediaPlayer::readAll(const QString &name, const QString &interface)
{
    auto message = QDBusMessage::createMethodCall(name, mprisPath, propertiesInterface, u"GetAll"_s);
    message << interface;
    whenDone<QDBusPendingReply<QVariantMap>>(this, m_bus.asyncCall(message), [this, name, interface](const QDBusPendingReply<QVariantMap> &reply) {
        if (reply.isValid()) {
            merge(name, interface, reply.value());
        }
    });
}

void MediaPlayer::merge(const QString &name, const QString &interface, const QVariantMap &values)
{
    auto it = m_states.find(name);
    if (it == m_states.end()) {
        return;
    }
    QVariantMap &target = interface == rootInterface ? it->root : it->player;
    const bool wasPlaying = target.value(u"PlaybackStatus"_s).toString() == u"Playing"_s;
    for (auto value = values.constBegin(); value != values.constEnd(); ++value) {
        target.insert(value.key(), value.key() == u"Metadata"_s ? QVariant(toMap(value.value())) : value.value());
    }
    if (interface == playerInterface && !wasPlaying && target.value(u"PlaybackStatus"_s).toString() == u"Playing"_s) {
        it->playingSince = QDateTime::currentMSecsSinceEpoch();
    }
    choosePlayer();
}

void MediaPlayer::onNameOwnerChanged(const QString &name, const QString &oldOwner, const QString &newOwner)
{
    if (!name.startsWith(mprisPrefix)) {
        return;
    }
    if (!oldOwner.isEmpty()) {
        m_owners.remove(oldOwner);
    }
    if (newOwner.isEmpty()) {
        removePlayer(name);
    } else {
        m_owners.insert(newOwner, name);
        addPlayer(name);
    }
}

void MediaPlayer::onPropertiesChanged(const QString &interface, const QVariantMap &changed, const QStringList &invalidated, const QDBusMessage &message)
{
    if (interface != rootInterface && interface != playerInterface) {
        return;
    }
    // The sender's unique name, from the message being delivered.
    const QString name = m_owners.value(message.service());
    if (name.isEmpty()) {
        return;
    }
    merge(name, interface, changed);
    if (!invalidated.isEmpty()) {
        readAll(name, interface);
    }
}

void MediaPlayer::onSeeked(qlonglong position, const QDBusMessage &message)
{
    if (m_owners.value(message.service()) != m_current) {
        return;
    }
    takePosition(position / 1e6);
}

void MediaPlayer::takePosition(qreal seconds)
{
    if (m_sought.isValid() && SeekHold::isStale(seconds, m_soughtTo, m_sought.elapsed())) {
        return;
    }
    m_position = seconds;
    Q_EMIT positionChanged();
}

bool MediaPlayer::hasTrack(const State &state)
{
    const QString status = state.player.value(u"PlaybackStatus"_s).toString();
    if (status != u"Playing"_s && status != u"Paused"_s) {
        return false;
    }
    const QVariantMap metadata = state.player.value(u"Metadata"_s).toMap();
    const QString id = pathOf(metadata.value(u"mpris:trackid"_s));
    return (!id.isEmpty() && id != noTrack) || !metadata.value(u"xesam:title"_s).toString().isEmpty()
        || metadata.value(u"mpris:length"_s).toLongLong() > 0;
}

void MediaPlayer::choosePlayer()
{
    // The one that started playing last; while none plays, the one shown
    // stays while it has a track loaded, else the newest player with a
    // track, else the one shown, else the newest player.
    QString chosen;
    qint64 since = -1;
    // A choice by hand holds until that player disappears.
    const bool byHand = m_players.contains(m_manual);
    if (byHand) {
        chosen = m_manual;
    }
    for (const QString &name : std::as_const(m_players)) {
        if (byHand) {
            break;
        }
        const State &state = m_states[name];
        if (state.player.value(u"PlaybackStatus"_s).toString() == u"Playing"_s && state.playingSince >= since) {
            chosen = name;
            since = state.playingSince;
        }
    }
    if (chosen.isEmpty() && m_players.contains(m_current) && hasTrack(m_states[m_current])) {
        chosen = m_current;
    }
    for (auto name = m_players.crbegin(); chosen.isEmpty() && name != m_players.crend(); ++name) {
        if (hasTrack(m_states[*name])) {
            chosen = *name;
        }
    }
    if (chosen.isEmpty()) {
        chosen = m_players.contains(m_current) ? m_current : (m_players.isEmpty() ? QString() : m_players.constLast());
    }
    if (chosen != m_current) {
        m_current = chosen;
        m_position = 0;
        m_sought.invalidate();
        Q_EMIT serviceChanged();
        Q_EMIT positionChanged();
    }
    Q_EMIT changed();
}

const MediaPlayer::State *MediaPlayer::current() const
{
    const auto it = m_states.constFind(m_current);
    return it == m_states.constEnd() ? nullptr : &it.value();
}

bool MediaPlayer::available() const
{
    return !m_current.isEmpty();
}

QString MediaPlayer::service() const
{
    return m_current;
}

QString MediaPlayer::nameForDesktopEntry(const QString &desktopEntry)
{
    if (desktopEntry.isEmpty()) {
        return {};
    }
    KService::Ptr service = KService::serviceByDesktopName(desktopEntry);
    if (!service) {
        service = KService::serviceByStorageId(desktopEntry + u".desktop"_s);
    }
    if (!service) {
        return {};
    }
    const QString name = AppsModel::appName(desktopEntry + u".desktop"_s, service->name());
    // A desktop entry named after its source package is no human name.
    return name.startsWith(u'@') && name.contains(u'/') ? QString() : name;
}

QString MediaPlayer::playerLabel(const QString &desktopEntry, const QString &identity, const QString &url)
{
    const auto capitalised = [](QString text) {
        if (!text.isEmpty()) {
            text[0] = text.at(0).toUpper();
        }
        return text;
    };
    const QString entryName = nameForDesktopEntry(desktopEntry);
    const QString lowered = (desktopEntry + u' ' + identity).toLower();
    static const QStringList browsers = {u"firefox"_s, u"librewolf"_s, u"chrom"_s, u"brave"_s, u"vivaldi"_s, u"opera"_s,
                                         u"edge"_s, u"zen"_s, u"floorp"_s, u"epiphany"_s, u"falkon"_s};
    bool isBrowser = false;
    for (const QString &browser : browsers) {
        isBrowser = isBrowser || lowered.contains(browser);
    }
    const QUrl address(url);
    if (isBrowser && address.scheme().startsWith(u"http"_s) && !address.host().isEmpty()) {
        QString host = address.host().toLower();
        if (host.startsWith(u"www."_s)) {
            host.remove(0, 4);
        }
        if (host == u"music.youtube.com"_s) {
            return i18nc("@item a music site that plays in the browser", "YouTube Music");
        }
        if (host == u"youtube.com"_s || host.endsWith(u".youtube.com"_s)) {
            return i18nc("@item a video site that plays in the browser", "YouTube");
        }
        const QStringList labels = host.split(u'.');
        if (labels.size() >= 2) {
            return capitalised(labels.at(labels.size() - 2));
        }
    }
    if (!entryName.isEmpty()) {
        return entryName;
    }
    QString name = identity.trimmed();
    if (name.startsWith(u'@')) {
        // A package-style name ("@vendor/client"): the vendor is the name.
        name = name.mid(1).section(u'/', 0, 0);
    }
    if (!name.isEmpty() && !name.contains(u'/')) {
        return capitalised(name);
    }
    return i18nc("@item a media player without a name of its own", "Media player");
}

QString MediaPlayer::identity() const
{
    const State *state = current();
    if (!state) {
        return {};
    }
    return playerLabel(state->root.value(u"DesktopEntry"_s).toString(), state->root.value(u"Identity"_s).toString(),
                       state->player.value(u"Metadata"_s).toMap().value(u"xesam:url"_s).toString());
}

QString MediaPlayer::desktopEntry() const
{
    const State *state = current();
    return state ? state->root.value(u"DesktopEntry"_s).toString() : QString();
}

QString MediaPlayer::title() const
{
    const State *state = current();
    return state ? state->player.value(u"Metadata"_s).toMap().value(u"xesam:title"_s).toString() : QString();
}

QString MediaPlayer::artist() const
{
    const State *state = current();
    return state ? artistOf(state->player.value(u"Metadata"_s).toMap()).join(u", "_s) : QString();
}

QString MediaPlayer::playerIcon() const
{
    const QString entry = desktopEntry();
    if (entry.isEmpty()) {
        return u"audio-x-generic"_s;
    }
    const QString own = AppsModel::appIcon(entry + u".desktop"_s, QString());
    if (!own.isEmpty()) {
        return own;
    }
    KService::Ptr service = KService::serviceByDesktopName(entry);
    if (!service) {
        service = KService::serviceByStorageId(entry + u".desktop"_s);
    }
    return service && !service->icon().isEmpty() ? service->icon() : u"audio-x-generic"_s;
}

namespace
{
QString artCacheDir()
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + u"/mpris-art"_s;
}

bool isWebArt(const QString &artUrl)
{
    const QUrl url(artUrl);
    return url.scheme() == u"https"_s || url.scheme() == u"http"_s;
}
}

QUrl MediaPlayer::cachedArt(const QString &artUrl) const
{
    const QString hash = QString::fromLatin1(QCryptographicHash::hash(artUrl.toUtf8(), QCryptographicHash::Sha1).toHex());
    const QString path = artCacheDir() + u'/' + hash;
    if (QFileInfo::exists(path)) {
        return QUrl::fromLocalFile(path);
    }
    // Only while the player plays, and only the address it names.
    if (playing()) {
        fetchArt(artUrl);
    }
    return {};
}

void MediaPlayer::fetchArt(const QString &artUrl) const
{
    if (m_artFetching.contains(artUrl)) {
        return;
    }
    m_artFetching.insert(artUrl);
    if (!m_art) {
        m_art = new QNetworkAccessManager(const_cast<MediaPlayer *>(this));
        m_art->setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
    }
    QNetworkRequest request{QUrl(artUrl)};
    request.setTransferTimeout(10000);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    QNetworkReply *reply = m_art->get(request);
    auto *self = const_cast<MediaPlayer *>(this);
    connect(reply, &QNetworkReply::finished, self, [self, reply, artUrl] {
        reply->deleteLater();
        const QByteArray data = reply->readAll();
        // A picture of a sensible size only.
        if (reply->error() == QNetworkReply::NoError && !data.isEmpty() && data.size() < 8 * 1024 * 1024) {
            QDir().mkpath(artCacheDir());
            // Old pictures go: a week.
            const QDateTime old = QDateTime::currentDateTime().addDays(-7);
            const QFileInfoList files = QDir(artCacheDir()).entryInfoList(QDir::Files);
            for (const QFileInfo &file : files) {
                if (file.lastModified() < old) {
                    QFile::remove(file.absoluteFilePath());
                }
            }
            const QString hash = QString::fromLatin1(QCryptographicHash::hash(artUrl.toUtf8(), QCryptographicHash::Sha1).toHex());
            QFile file(artCacheDir() + u'/' + hash);
            if (file.open(QIODevice::WriteOnly)) {
                file.write(data);
                file.close();
            }
        }
        self->m_artFetching.remove(artUrl);
        Q_EMIT self->changed();
    });
}

QUrl MediaPlayer::artUrl() const
{
    const State *state = current();
    if (!state) {
        return {};
    }
    const QString art = state->player.value(u"Metadata"_s).toMap().value(u"mpris:artUrl"_s).toString();
    const QUrl local = MprisArt::localUrl(art);
    if (!local.isEmpty() || !isWebArt(art)) {
        return local;
    }
    return cachedArt(art);
}

bool MediaPlayer::artRemote() const
{
    const State *state = current();
    if (!state) {
        return false;
    }
    const QString art = state->player.value(u"Metadata"_s).toMap().value(u"mpris:artUrl"_s).toString();
    return MprisArt::isRemote(art) && artUrl().isEmpty();
}

bool MediaPlayer::playing() const
{
    const State *state = current();
    return state && state->player.value(u"PlaybackStatus"_s).toString() == u"Playing"_s;
}

bool MediaPlayer::loaded() const
{
    const State *state = current();
    return state && hasTrack(*state);
}

QString MediaPlayer::trackId() const
{
    const State *state = current();
    return state ? pathOf(state->player.value(u"Metadata"_s).toMap().value(u"mpris:trackid"_s)) : QString();
}

bool MediaPlayer::canSeek() const
{
    const State *state = current();
    return state && state->player.value(u"CanSeek"_s).toBool() && trackId() != noTrack && length() > 0;
}

bool MediaPlayer::hasTrackList() const
{
    const State *state = current();
    return state && state->root.value(u"HasTrackList"_s).toBool();
}

qreal MediaPlayer::length() const
{
    const State *state = current();
    return state ? state->player.value(u"Metadata"_s).toMap().value(u"mpris:length"_s).toLongLong() / 1e6 : 0;
}

qreal MediaPlayer::position() const
{
    return m_position;
}

void MediaPlayer::call(const QString &method)
{
    if (!m_current.isEmpty()) {
        m_bus.asyncCall(QDBusMessage::createMethodCall(m_current, mprisPath, playerInterface, method));
    }
}

void MediaPlayer::refreshPosition()
{
    if (m_current.isEmpty()) {
        return;
    }
    QDBusMessage message = QDBusMessage::createMethodCall(m_current, mprisPath, propertiesInterface, u"Get"_s);
    message << playerInterface << u"Position"_s;
    whenDone<QDBusPendingReply<QDBusVariant>>(this, m_bus.asyncCall(message), [this, player = m_current](const QDBusPendingReply<QDBusVariant> &reply) {
        if (reply.isValid() && player == m_current) {
            takePosition(reply.value().variant().toLongLong() / 1e6);
        }
    });
}

void MediaPlayer::setPosition(qreal seconds)
{
    if (!canSeek()) {
        return;
    }
    const qreal target = qBound<qreal>(0, seconds, length());
    const QString track = trackId();
    if (track.startsWith(u'/')) {
        auto message = QDBusMessage::createMethodCall(m_current, mprisPath, playerInterface, u"SetPosition"_s);
        message << QVariant::fromValue(QDBusObjectPath(track)) << qlonglong(target * 1e6);
        m_bus.asyncCall(message);
    } else {
        // No usable track id: a jump relative to the place last read.
        auto message = QDBusMessage::createMethodCall(m_current, mprisPath, playerInterface, u"Seek"_s);
        message << qlonglong((target - m_position) * 1e6);
        m_bus.asyncCall(message);
    }
    // Shown at once; the player's Seeked signal or the next read corrects it.
    m_position = target;
    m_soughtTo = target;
    m_sought.start();
    Q_EMIT positionChanged();
}

QVariantList MediaPlayer::sources() const
{
    QVariantList list;
    for (const QString &name : m_players) {
        const auto it = m_states.constFind(name);
        if (it == m_states.constEnd() || !hasTrack(it.value())) {
            continue;
        }
        const QString identity = playerLabel(it->root.value(u"DesktopEntry"_s).toString(), it->root.value(u"Identity"_s).toString(),
                                             it->player.value(u"Metadata"_s).toMap().value(u"xesam:url"_s).toString());
        list.append(QVariantMap{{u"service"_s, name},
                                {u"identity"_s, identity},
                                {u"desktopEntry"_s, it->root.value(u"DesktopEntry"_s).toString()},
                                {u"playing"_s, it->player.value(u"PlaybackStatus"_s).toString() == u"Playing"_s}});
    }
    return list;
}

QString MediaPlayer::selectedSource() const
{
    return m_manual;
}

void MediaPlayer::selectSource(const QString &service)
{
    const QString wanted = m_players.contains(service) ? service : QString();
    if (wanted == m_manual) {
        return;
    }
    m_manual = wanted;
    choosePlayer();
}

bool MediaPlayer::raise()
{
    const State *state = current();
    if (!state || !state->root.value(u"CanRaise"_s).toBool()) {
        return false;
    }
    m_bus.asyncCall(QDBusMessage::createMethodCall(m_current, mprisPath, rootInterface, u"Raise"_s));
    return true;
}

void MediaPlayer::playPause()
{
    call(u"PlayPause"_s);
}

void MediaPlayer::next()
{
    call(u"Next"_s);
}

void MediaPlayer::previous()
{
    call(u"Previous"_s);
}

// MediaQueue -----------------------------------------------------------------

MediaQueue::MediaQueue(MediaPlayer *player, QObject *parent, const QDBusConnection &bus)
    : QAbstractListModel(parent)
    , m_player(player)
    , m_bus(bus)
{
    qDBusRegisterMetaType<QList<QDBusObjectPath>>();
    m_bus.connect(QString(),
                  mprisPath,
                  trackListInterface,
                  u"TrackListReplaced"_s,
                  this,
                  SLOT(onTrackListReplaced(QList<QDBusObjectPath>, QDBusObjectPath, QDBusMessage)));
    m_bus.connect(QString(), mprisPath, trackListInterface, u"TrackAdded"_s, this, SLOT(onTrackAdded(QVariantMap, QDBusObjectPath, QDBusMessage)));
    m_bus.connect(QString(), mprisPath, trackListInterface, u"TrackRemoved"_s, this, SLOT(onTrackRemoved(QDBusObjectPath, QDBusMessage)));
    m_bus.connect(QString(),
                  mprisPath,
                  trackListInterface,
                  u"TrackMetadataChanged"_s,
                  this,
                  SLOT(onTrackMetadataChanged(QDBusObjectPath, QVariantMap, QDBusMessage)));
    m_bus.connect(QString(), mprisPath, propertiesInterface, u"PropertiesChanged"_s, this, SLOT(onPropertiesChanged(QString, QVariantMap, QStringList, QDBusMessage)));
    connect(m_player, &MediaPlayer::serviceChanged, this, &MediaQueue::attach);
    connect(m_player, &MediaPlayer::changed, this, [this] {
        // HasTrackList can change while the player runs.
        if (!m_available && m_player->hasTrackList()) {
            probe();
        }
        updateCurrent();
    });
    attach();
}

void MediaQueue::detach()
{
    ++m_generation;
    m_owner.clear();
    m_introspected = false;
    if (!m_tracks.isEmpty()) {
        beginResetModel();
        m_tracks.clear();
        endResetModel();
        Q_EMIT countChanged();
    }
    setAvailable(false);
    updateCurrent();
}

void MediaQueue::attach()
{
    detach();
    m_service = m_player ? m_player->service() : QString();
    if (m_service.isEmpty()) {
        return;
    }
    const quint64 generation = m_generation;
    auto owner = QDBusMessage::createMethodCall(dbusService, dbusPath, dbusService, u"GetNameOwner"_s);
    owner << m_service;
    whenDone<QDBusPendingReply<QString>>(this, m_bus.asyncCall(owner), [this, generation](const QDBusPendingReply<QString> &reply) {
        if (generation == m_generation && reply.isValid()) {
            m_owner = reply.value();
        }
    });
    probe();
}

void MediaQueue::probe()
{
    if (m_service.isEmpty()) {
        return;
    }
    if (m_player->hasTrackList()) {
        fetchTracks();
        return;
    }
    if (m_introspected) {
        return;
    }
    m_introspected = true;
    // A player may serve the interface and still say it has none (VLC 3.0).
    const quint64 generation = m_generation;
    auto message = QDBusMessage::createMethodCall(m_service, mprisPath, u"org.freedesktop.DBus.Introspectable"_s, u"Introspect"_s);
    whenDone<QDBusPendingReply<QString>>(this, m_bus.asyncCall(message), [this, generation](const QDBusPendingReply<QString> &reply) {
        if (generation != m_generation || !reply.isValid()) {
            return;
        }
        if (reply.value().contains(u"\"%1\""_s.arg(trackListInterface))) {
            fetchTracks();
        }
    });
}

void MediaQueue::fetchTracks()
{
    const quint64 generation = m_generation;
    auto message = QDBusMessage::createMethodCall(m_service, mprisPath, propertiesInterface, u"Get"_s);
    message << trackListInterface << u"Tracks"_s;
    whenDone<QDBusPendingReply<QDBusVariant>>(this, m_bus.asyncCall(message), [this, generation](const QDBusPendingReply<QDBusVariant> &reply) {
        if (generation != m_generation) {
            return;
        }
        if (!reply.isValid()) {
            // No list after all: no Queue tab.
            setAvailable(false);
            return;
        }
        const QVariant value = reply.value().variant();
        const QList<QDBusObjectPath> paths =
            value.canConvert<QDBusArgument>() ? qdbus_cast<QList<QDBusObjectPath>>(value.value<QDBusArgument>()) : value.value<QList<QDBusObjectPath>>();
        QStringList ids;
        ids.reserve(paths.size());
        for (const QDBusObjectPath &path : paths) {
            ids.append(path.path());
        }
        setAvailable(true);
        setTracks(ids);
    });
}

void MediaQueue::setTracks(const QStringList &ids)
{
    beginResetModel();
    m_tracks.clear();
    for (const QString &id : ids) {
        m_tracks.append(Track{id, {}, {}, {}, 0});
    }
    endResetModel();
    Q_EMIT countChanged();
    updateCurrent();
    fetchMetadata(ids);
}

void MediaQueue::fetchMetadata(const QStringList &ids)
{
    const quint64 generation = m_generation;
    for (qsizetype start = 0; start < ids.size(); start += metadataBatch) {
        QList<QDBusObjectPath> part;
        for (const QString &id : ids.mid(start, metadataBatch)) {
            part.append(QDBusObjectPath(id));
        }
        auto message = QDBusMessage::createMethodCall(m_service, mprisPath, trackListInterface, u"GetTracksMetadata"_s);
        message << QVariant::fromValue(part);
        auto *watcher = new QDBusPendingCallWatcher(m_bus.asyncCall(message), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, generation](QDBusPendingCallWatcher *self) {
            self->deleteLater();
            const QDBusMessage reply = self->reply();
            if (generation != m_generation || reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
                return;
            }
            const auto list = qdbus_cast<QList<QVariantMap>>(reply.arguments().constFirst().value<QDBusArgument>());
            for (const QVariantMap &metadata : list) {
                const QString id = pathOf(metadata.value(u"mpris:trackid"_s));
                const int row = rowOf(id);
                if (row >= 0) {
                    m_tracks[row] = trackFrom(id, metadata);
                    Q_EMIT dataChanged(index(row), index(row));
                }
            }
        });
    }
}

MediaQueue::Track MediaQueue::trackFrom(const QString &id, const QVariantMap &metadata)
{
    Track track;
    track.id = id;
    track.title = metadata.value(u"xesam:title"_s).toString();
    track.artist = artistOf(metadata).join(u", "_s);
    track.artUrl = MprisArt::localUrl(metadata.value(u"mpris:artUrl"_s).toString());
    track.length = metadata.value(u"mpris:length"_s).toLongLong() / 1e6;
    return track;
}

bool MediaQueue::fromCurrent(const QDBusMessage &message) const
{
    return m_available && !m_owner.isEmpty() && message.service() == m_owner;
}

void MediaQueue::onTrackListReplaced(const QList<QDBusObjectPath> &tracks, const QDBusObjectPath &, const QDBusMessage &message)
{
    if (!fromCurrent(message)) {
        return;
    }
    QStringList ids;
    for (const QDBusObjectPath &path : tracks) {
        ids.append(path.path());
    }
    ++m_generation;
    setTracks(ids);
}

void MediaQueue::onTrackAdded(const QVariantMap &metadata, const QDBusObjectPath &afterTrack, const QDBusMessage &message)
{
    if (!fromCurrent(message)) {
        return;
    }
    const QString id = pathOf(metadata.value(u"mpris:trackid"_s));
    if (id.isEmpty() || rowOf(id) >= 0) {
        return;
    }
    // After the given track; NoTrack puts it first, an unknown one last.
    int at = int(m_tracks.size());
    if (afterTrack.path() == noTrack) {
        at = 0;
    } else if (const int after = rowOf(afterTrack.path()); after >= 0) {
        at = after + 1;
    }
    beginInsertRows({}, at, at);
    m_tracks.insert(at, trackFrom(id, metadata));
    endInsertRows();
    Q_EMIT countChanged();
    updateCurrent();
}

void MediaQueue::onTrackRemoved(const QDBusObjectPath &trackId, const QDBusMessage &message)
{
    if (!fromCurrent(message)) {
        return;
    }
    const int row = rowOf(trackId.path());
    if (row < 0) {
        return;
    }
    beginRemoveRows({}, row, row);
    m_tracks.removeAt(row);
    endRemoveRows();
    Q_EMIT countChanged();
    updateCurrent();
}

void MediaQueue::onTrackMetadataChanged(const QDBusObjectPath &trackId, const QVariantMap &metadata, const QDBusMessage &message)
{
    if (!fromCurrent(message)) {
        return;
    }
    const int row = rowOf(trackId.path());
    if (row < 0) {
        return;
    }
    // The id may change with the metadata (the spec allows it).
    const QString newId = pathOf(metadata.value(u"mpris:trackid"_s));
    m_tracks[row] = trackFrom(newId.isEmpty() ? trackId.path() : newId, metadata);
    Q_EMIT dataChanged(index(row), index(row));
    updateCurrent();
}

void MediaQueue::onPropertiesChanged(const QString &interface, const QVariantMap &changed, const QStringList &invalidated, const QDBusMessage &message)
{
    if (interface != trackListInterface || !fromCurrent(message)) {
        return;
    }
    // Tracks is only ever announced as invalidated.
    if (changed.contains(u"Tracks"_s) || invalidated.contains(u"Tracks"_s)) {
        ++m_generation;
        fetchTracks();
    }
}

void MediaQueue::setAvailable(bool available)
{
    if (m_available != available) {
        m_available = available;
        Q_EMIT availableChanged();
    }
}

void MediaQueue::updateCurrent()
{
    const int row = m_player ? rowOf(m_player->trackId()) : -1;
    if (row == m_current) {
        return;
    }
    const int old = m_current;
    m_current = row;
    if (old >= 0 && old < m_tracks.size()) {
        Q_EMIT dataChanged(index(old), index(old), {CurrentRole});
    }
    if (row >= 0) {
        Q_EMIT dataChanged(index(row), index(row), {CurrentRole});
    }
    Q_EMIT currentIndexChanged();
}

int MediaQueue::rowOf(const QString &id) const
{
    if (id.isEmpty()) {
        return -1;
    }
    for (int row = 0; row < m_tracks.size(); ++row) {
        if (m_tracks.at(row).id == id) {
            return row;
        }
    }
    return -1;
}

bool MediaQueue::available() const
{
    return m_available;
}

int MediaQueue::currentIndex() const
{
    return m_current;
}

int MediaQueue::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_tracks.size());
}

QVariant MediaQueue::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_tracks.size()) {
        return {};
    }
    const Track &track = m_tracks.at(index.row());
    switch (role) {
    case TrackIdRole:
        return track.id;
    case Qt::DisplayRole:
    case TitleRole:
        return track.title;
    case ArtistRole:
        return track.artist;
    case ArtUrlRole:
        return track.artUrl;
    case LengthRole:
        return track.length;
    case CurrentRole:
        return index.row() == m_current;
    }
    return {};
}

QHash<int, QByteArray> MediaQueue::roleNames() const
{
    return {
        {TrackIdRole, "trackId"},
        {TitleRole, "title"},
        {ArtistRole, "artist"},
        {ArtUrlRole, "artUrl"},
        {LengthRole, "length"},
        {CurrentRole, "current"},
    };
}

void MediaQueue::goTo(int row)
{
    if (row < 0 || row >= m_tracks.size() || m_service.isEmpty()) {
        return;
    }
    auto message = QDBusMessage::createMethodCall(m_service, mprisPath, trackListInterface, u"GoTo"_s);
    message << QVariant::fromValue(QDBusObjectPath(m_tracks.at(row).id));
    m_bus.asyncCall(message);
}
