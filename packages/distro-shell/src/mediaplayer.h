/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QAbstractListModel>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QElapsedTimer>
#include <QHash>
#include <QNetworkAccessManager>
#include <QSet>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QStringList>
#include <QUrl>
#include <QVariantMap>

// Artwork named by a player is shown from a file on this computer. An
// http(s) address the playing player names is fetched once, only while it
// plays, kept in the user's cache and shown from there (Nightly 4, item
// 16, ADR-0865: a connection the user starts by playing the track, listed
// in the privacy allow-list); anything else that is not local is never
// loaded.
namespace MprisArt
{
// The local file of an mpris:artUrl value, or an empty URL.
QUrl localUrl(const QString &artUrl);
// The value names something, but not a local file.
bool isRemote(const QString &artUrl);
}

// The media player shown by the Activity Island and the Control Center,
// through the MPRIS D-Bus interface (org.mpris.MediaPlayer2). The most
// recently playing player wins; while nothing plays the one shown stays.
// Everything is read asynchronously and kept from the players' own
// PropertiesChanged signals: the shell never waits for a player (spec 2.0
// point 6, ADR-0498).
class MediaPlayer : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool available READ available NOTIFY changed)
    // The player's bus name (org.mpris.MediaPlayer2.*), empty when none.
    Q_PROPERTY(QString service READ service NOTIFY serviceChanged)
    // The player's human name (see playerLabel): its desktop entry, the site
    // for a browser, or its MPRIS Identity made readable ("@vendor/client"
    // becomes "Vendor").
    Q_PROPERTY(QString identity READ identity NOTIFY changed)
    // The player's desktop entry id without ".desktop" (MPRIS DesktopEntry).
    Q_PROPERTY(QString desktopEntry READ desktopEntry NOTIFY changed)
    // The icon of the player's own application, for when there is no
    // artwork (a generic audio icon when it has none).
    Q_PROPERTY(QString playerIcon READ playerIcon NOTIFY changed)
    Q_PROPERTY(QString title READ title NOTIFY changed)
    Q_PROPERTY(QString artist READ artist NOTIFY changed)
    // The artwork, only when it is a local file; empty otherwise.
    Q_PROPERTY(QUrl artUrl READ artUrl NOTIFY changed)
    // The player named artwork that is not on this computer: it is not
    // loaded and a placeholder shows instead.
    Q_PROPERTY(bool artRemote READ artRemote NOTIFY changed)
    Q_PROPERTY(bool playing READ playing NOTIFY changed)
    // The player has a track loaded, playing or paused: the Island keeps
    // showing it until the app closes or the track is unloaded (Nightly 2
    // decision, no timeout). Stopped, or no metadata, is unloaded.
    Q_PROPERTY(bool loaded READ loaded NOTIFY changed)
    // mpris:trackid of what plays, for SetPosition.
    Q_PROPERTY(QString trackId READ trackId NOTIFY changed)
    // The player says it can seek (CanSeek) and the track has a length:
    // the place in the track can be moved. Without a track id the move
    // goes through the relative Seek method.
    Q_PROPERTY(bool canSeek READ canSeek NOTIFY changed)
    // The root property HasTrackList, as the player says it.
    Q_PROPERTY(bool hasTrackList READ hasTrackList NOTIFY changed)
    // The length of what plays and the place in it, in seconds; 0 when
    // the player does not say. The place is read when refreshPosition()
    // is called and when the player announces a jump (Seeked).
    Q_PROPERTY(qreal length READ length NOTIFY changed)
    Q_PROPERTY(qreal position READ position NOTIFY positionChanged)
    // Every player that has media, for the Island's source menu: a list of
    // { service, identity, desktopEntry, playing }, in the order they
    // appeared. With one entry or none the menu has nothing to choose.
    Q_PROPERTY(QVariantList sources READ sources NOTIFY changed)
    // The player the user chose by hand; empty means Automatic, which
    // follows the one that started playing last. A choice holds until that
    // player goes away, then it is Automatic again.
    Q_PROPERTY(QString selectedSource READ selectedSource NOTIFY changed)

public:
    explicit MediaPlayer(QObject *parent = nullptr, const QDBusConnection &bus = QDBusConnection::sessionBus());

    // The human name of the application with this desktop entry id
    // (without ".desktop"), or an empty string.
    static QString nameForDesktopEntry(const QString &desktopEntry);
    // The name shown for a player: its application's name, or for a browser
    // the site that plays (from xesam:url), or a readable form of its MPRIS
    // Identity; "Media player" only when nothing names it.
    static QString playerLabel(const QString &desktopEntry, const QString &identity, const QString &url);

    bool available() const;
    QString service() const;
    QString identity() const;
    QString desktopEntry() const;
    QString playerIcon() const;
    QString title() const;
    QString artist() const;
    QUrl artUrl() const;
    bool artRemote() const;
    bool playing() const;
    bool loaded() const;
    QString trackId() const;
    bool canSeek() const;
    bool hasTrackList() const;
    qreal length() const;
    qreal position() const;

    QVariantList sources() const;
    QString selectedSource() const;

    // Chooses the player to follow by its bus name; an empty name (or one
    // that is not there) is Automatic.
    Q_INVOKABLE void selectSource(const QString &service);
    // Raises the player's window through MPRIS Raise(); false when it
    // cannot be raised.
    Q_INVOKABLE bool raise();
    Q_INVOKABLE void playPause();
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();
    // Asks the player where it is, without waiting for the answer.
    Q_INVOKABLE void refreshPosition();
    // Moves to this place of the current track (seconds).
    Q_INVOKABLE void setPosition(qreal seconds);

Q_SIGNALS:
    void changed();
    void serviceChanged();
    void positionChanged();

private Q_SLOTS:
    void onNameOwnerChanged(const QString &name, const QString &oldOwner, const QString &newOwner);
    // QtDBus passes the delivered message as a last QDBusMessage parameter.
    void onPropertiesChanged(const QString &interface, const QVariantMap &changed, const QStringList &invalidated, const QDBusMessage &message);
    void onSeeked(qlonglong position, const QDBusMessage &message);

private:
    struct State {
        QVariantMap root;
        QVariantMap player;
        // When it last started playing, to find the most recent one.
        qint64 playingSince = 0;
    };

    // The cached file of a remote artwork address; starts the one fetch
    // when the playing player names it and it is not cached yet.
    QUrl cachedArt(const QString &artUrl) const;
    void fetchArt(const QString &artUrl) const;
    mutable QNetworkAccessManager *m_art = nullptr;
    mutable QSet<QString> m_artFetching;

    void addPlayer(const QString &name);
    void removePlayer(const QString &name);
    void readAll(const QString &name, const QString &interface);
    void merge(const QString &name, const QString &interface, const QVariantMap &values);
    void choosePlayer();
    void call(const QString &method);
    const State *current() const;
    static bool hasTrack(const State &state);

    QDBusConnection m_bus;
    // Player bus names in the order they appeared.
    QStringList m_players;
    // Their unique names, to tell which one sent a signal.
    QHash<QString, QString> m_owners;
    QHash<QString, State> m_states;
    QString m_current;
    // The player chosen by hand, empty for Automatic.
    QString m_manual;
    qreal m_position = 0;
    // Takes a place the player reports, unless it is the one it left a
    // moment ago (seekhold.h).
    void takePosition(qreal seconds);
    QElapsedTimer m_sought;
    qreal m_soughtTo = 0;
};

// The track list of the player MediaPlayer shows (MPRIS
// org.mpris.MediaPlayer2.TrackList), for the Island's Queue tab. A player
// has a queue when it says so (HasTrackList) or when its introspection
// data lists the interface: VLC 3.0 serves the interface but says false
// (docs/features/island-v2.md, ADR-0498). Metadata comes with
// GetTracksMetadata and the interface's signals; nothing is polled.
class MediaQueue : public QAbstractListModel
{
    Q_OBJECT
    // The player has a track list: the Queue tab shows.
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    // The row of what plays, -1 when it is not in the list.
    Q_PROPERTY(int currentIndex READ currentIndex NOTIFY currentIndexChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)

public:
    enum Roles {
        TrackIdRole = Qt::UserRole + 1,
        TitleRole,
        ArtistRole,
        ArtUrlRole,
        LengthRole,
        CurrentRole,
    };
    Q_ENUM(Roles)

    explicit MediaQueue(MediaPlayer *player, QObject *parent = nullptr, const QDBusConnection &bus = QDBusConnection::sessionBus());

    bool available() const;
    int currentIndex() const;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    // Plays the track of this row.
    Q_INVOKABLE void goTo(int row);

Q_SIGNALS:
    void availableChanged();
    void currentIndexChanged();
    void countChanged();

private Q_SLOTS:
    void onTrackListReplaced(const QList<QDBusObjectPath> &tracks, const QDBusObjectPath &current, const QDBusMessage &message);
    void onTrackAdded(const QVariantMap &metadata, const QDBusObjectPath &afterTrack, const QDBusMessage &message);
    void onTrackRemoved(const QDBusObjectPath &trackId, const QDBusMessage &message);
    void onTrackMetadataChanged(const QDBusObjectPath &trackId, const QVariantMap &metadata, const QDBusMessage &message);
    void onPropertiesChanged(const QString &interface, const QVariantMap &changed, const QStringList &invalidated, const QDBusMessage &message);

private:
    struct Track {
        QString id;
        QString title;
        QString artist;
        QUrl artUrl;
        qreal length = 0;
    };
    static Track trackFrom(const QString &id, const QVariantMap &metadata);

    void attach();
    void detach();
    void probe();
    void setAvailable(bool available);
    void fetchTracks();
    void fetchMetadata(const QStringList &ids);
    void setTracks(const QStringList &ids);
    void updateCurrent();
    int rowOf(const QString &id) const;
    // The signal comes from the player shown.
    bool fromCurrent(const QDBusMessage &message) const;

    QPointer<MediaPlayer> m_player;
    QDBusConnection m_bus;
    QString m_service;
    QString m_owner;
    // Answers for an older player or an older list are dropped.
    quint64 m_generation = 0;
    bool m_available = false;
    bool m_introspected = false;
    QList<Track> m_tracks;
    int m_current = -1;
};
