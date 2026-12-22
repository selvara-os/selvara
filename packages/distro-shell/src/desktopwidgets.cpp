/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "desktopwidgets.h"
#include "taskbarwidgets.h"

#include "bluetoothbattery.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QTimeZone>
#include <QUrl>
#include <QUrlQuery>

#include <KConfigGroup>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
constexpr auto GeocodingUrl = "https://geocoding-api.open-meteo.com/v1/search";
constexpr auto ForecastUrl = "https://api.open-meteo.com/v1/forecast";

QString layoutKey(const QString &screen)
{
    return u"Layout_"_s + screen;
}

// The region's locale, which decides a measurement system: the session's
// LC_MEASUREMENT or LC_ALL when set, then the region KDE records in
// plasma-localerc, then the system locale. A user whose language is English
// but whose region is Italy therefore gets Celsius (item 22).
QLocale measurementLocale()
{
    for (const char *name : {"LC_MEASUREMENT", "LC_ALL"}) {
        const QString value = qEnvironmentVariable(name);
        if (!value.isEmpty() && value != u"C"_s && value != u"POSIX"_s) {
            const QLocale locale(value);
            if (locale.measurementSystem() != QLocale::MetricSystem || locale.territory() != QLocale::AnyTerritory) {
                return locale;
            }
        }
    }
    const KConfig localerc(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/plasma-localerc"_s, KConfig::SimpleConfig);
    const QString region = localerc.group(u"Formats"_s).readEntry("LANG", QString());
    if (!region.isEmpty()) {
        const QLocale locale(region);
        if (locale.territory() != QLocale::AnyTerritory) {
            return locale;
        }
    }
    return QLocale::system();
}
}

DesktopWidgets::DesktopWidgets(QObject *parent)
    : QObject(parent)
    , m_config(KSharedConfig::openConfig())
{    const KConfigGroup group(m_config, u"Widgets"_s);
    if (group.readEntry("WeatherEnabled", false)) {
        m_state = u"loading"_s;
        m_place = group.readEntry("WeatherPlace", QString());
    }
}

DesktopWidgets::~DesktopWidgets() = default;

bool DesktopWidgets::weatherEnabled() const
{
    return m_state != u"off"_s;
}

QString DesktopWidgets::weatherState() const
{
    return m_state;
}

QString DesktopWidgets::weatherCity() const
{
    return KConfigGroup(m_config, u"Widgets"_s).readEntry("WeatherCity", QString());
}

QString DesktopWidgets::weatherPlace() const
{
    return m_place;
}

int DesktopWidgets::weatherTemperature() const
{
    return m_temperature;
}

int DesktopWidgets::weatherCode() const
{
    return m_code;
}

QString DesktopWidgets::weatherUnits() const
{
    const QString units = KConfigGroup(m_config, u"Widgets"_s).readEntry("Units", u"auto"_s);
    return units == u"celsius"_s || units == u"fahrenheit"_s ? units : u"auto"_s;
}

bool DesktopWidgets::weatherFahrenheit() const
{
    const QString units = weatherUnits();
    if (units == u"celsius"_s) {
        return false;
    }
    if (units == u"fahrenheit"_s) {
        return true;
    }
    return measurementLocale().measurementSystem() == QLocale::ImperialUSSystem;
}

void DesktopWidgets::setWeatherUnits(const QString &units)
{
    const QString value = units == u"celsius"_s || units == u"fahrenheit"_s ? units : u"auto"_s;
    if (value == weatherUnits()) {
        return;
    }
    KConfigGroup(m_config, u"Widgets"_s).writeEntry("Units", value);
    m_config->sync();
    Q_EMIT weatherChanged();
}

QVariantList DesktopWidgets::layout(const QString &screen) const
{
    const QString json = KConfigGroup(m_config, u"Widgets"_s).readEntry(layoutKey(screen), QString());
    QVariantList out;
    const auto array = QJsonDocument::fromJson(json.toUtf8()).array();
    for (const auto &value : array) {
        const QJsonObject object = value.toObject();
        const QString type = object.value(u"type"_s).toString();
        const QString id = object.value(u"id"_s).toString();
        if (type.isEmpty() || id.isEmpty()) {
            continue;
        }
        QVariantMap settings;
        const QJsonObject saved = object.value(u"settings"_s).toObject();
        for (auto it = saved.begin(); it != saved.end(); ++it) {
            settings.insert(it.key(), it.value().toString());
        }
        out.append(QVariantMap{{u"id"_s, id},
                               {u"type"_s, type},
                               {u"column"_s, object.value(u"column"_s).toInt()},
                               {u"row"_s, object.value(u"row"_s).toInt()},
                               // 0: the kind's own size, for a widget saved
                               // before widgets could be resized.
                               {u"columns"_s, object.value(u"columns"_s).toInt()},
                               {u"rows"_s, object.value(u"rows"_s).toInt()},
                               {u"settings"_s, settings}});
    }
    return out;
}

void DesktopWidgets::saveLayout(const QString &screen, const QVariantList &widgets)
{
    QJsonArray array;
    for (const QVariant &widget : widgets) {
        const QVariantMap map = widget.toMap();
        QJsonObject settings;
        const QVariantMap saved = map.value(u"settings"_s).toMap();
        for (auto it = saved.begin(); it != saved.end(); ++it) {
            settings.insert(it.key(), it.value().toString());
        }
        array.append(QJsonObject{{u"id"_s, map.value(u"id"_s).toString()},
                                 {u"type"_s, map.value(u"type"_s).toString()},
                                 {u"column"_s, map.value(u"column"_s).toInt()},
                                 {u"row"_s, map.value(u"row"_s).toInt()},
                                 {u"columns"_s, map.value(u"columns"_s).toInt()},
                                 {u"rows"_s, map.value(u"rows"_s).toInt()},
                                 {u"settings"_s, settings}});
    }
    KConfigGroup group(m_config, u"Widgets"_s);
    group.writeEntry(layoutKey(screen), QString::fromUtf8(QJsonDocument(array).toJson(QJsonDocument::Compact)));
    m_config->sync();

    pruneWeather();
}

void DesktopWidgets::pruneWeather()
{
    if (!weatherEnabled()) {
        return;
    }
    const KConfigGroup group(m_config, u"Widgets"_s);
    const QStringList keys = group.keyList();
    for (const QString &key : keys) {
        if (key.startsWith(u"Layout_"_s) && group.readEntry(key, QString()).contains(u"\"weather\""_s)) {
            return;
        }
    }
    const auto taskbar = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
    taskbar->reparseConfiguration();
    if (!TaskbarWidgetList::read(taskbar).contains(u"weather"_s)) {
        disableWeather();
    }
}

QString DesktopWidgets::notesPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@/widgets/notes.txt"_s;
}

// One file per widget, named by the widget's own id. The id is made by the
// shell ("notes-1712345678901"); anything else is kept out of the path.
QString DesktopWidgets::notePath(const QString &id)
{
    static const QRegularExpression safe(u"[^A-Za-z0-9_-]"_s);
    QString name = id;
    name.replace(safe, QString());
    if (name.isEmpty()) {
        name = u"notes"_s;
    }
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@/widgets/notes/"_s + name
        + u".txt"_s;
}

QString DesktopWidgets::loadNote(const QString &id)
{
    const QString path = notePath(id);
    // Nightly 2.2 kept one note for the whole desktop. The first Notes
    // widget after the update takes it over, once, and keeps writing it
    // under its own name from then on.
    if (!QFile::exists(path)) {
        KConfigGroup group(m_config, u"Widgets"_s);
        if (!group.readEntry("NotesMoved", false)) {
            group.writeEntry("NotesMoved", true);
            m_config->sync();
            QFile old(notesPath());
            if (old.open(QIODevice::ReadOnly)) {
                const QString text = QString::fromUtf8(old.readAll());
                saveNote(id, text);
                return text;
            }
        }
    }
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QString::fromUtf8(file.readAll());
}

void DesktopWidgets::saveNote(const QString &id, const QString &text)
{
    const QString path = notePath(id);
    QDir().mkpath(QFileInfo(path).absolutePath());
    QSaveFile file(path);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(text.toUtf8());
        file.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
        file.commit();
    }
}

// The disks and drives of this computer, with how full they are. Only real
// devices (/dev/...): memories, Btrfs subvolumes of the same disk and the
// pseudo file systems have no place in a Disk Space widget, and neither has
// the small partition the computer starts from.
QVariantList DesktopWidgets::disks() const
{
    QList<QStorageInfo> volumes = QStorageInfo::mountedVolumes();
    std::sort(volumes.begin(), volumes.end(), [](const QStorageInfo &a, const QStorageInfo &b) {
        if ((a.rootPath() == u"/"_s) != (b.rootPath() == u"/"_s)) {
            return a.rootPath() == u"/"_s;
        }
        return a.rootPath() < b.rootPath();
    });
    QVariantList out;
    for (const QStorageInfo &volume : volumes) {
        const QString device = QString::fromUtf8(volume.device());
        const qint64 total = volume.bytesTotal();
        if (!volume.isValid() || !volume.isReady() || total <= 0 || !device.startsWith(u"/dev/"_s)
            || volume.rootPath().startsWith(u"/boot"_s)) {
            continue;
        }
        // Each disk once, under its first place: "/" comes before the others.
        if (std::any_of(out.cbegin(), out.cend(), [&device](const QVariant &disk) {
                return disk.toMap().value(u"device"_s).toString() == device;
            })) {
            continue;
        }
        const qint64 available = volume.bytesAvailable();
        out.append(QVariantMap{{u"name"_s, volume.displayName()},
                               {u"path"_s, volume.rootPath()},
                               {u"device"_s, device},
                               {u"size"_s, total},
                               {u"used"_s, total - available},
                               {u"available"_s, available},
                               {u"percent"_s, int(100 * (total - available) / total)},
                               {u"fileSystem"_s, QString::fromUtf8(volume.fileSystemType())}});
    }
    return out;
}

QString DesktopWidgets::picturesPath() const
{
    const QString pictures = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
    if (!pictures.isEmpty() && QFileInfo(pictures).isDir()) {
        return pictures;
    }
    return QStandardPaths::writableLocation(QStandardPaths::HomeLocation);
}

// The folders under a path, for the chooser of the Photos widget.
QVariantList DesktopWidgets::folders(const QString &path) const
{
    QVariantList out;
    const QDir dir(path);
    const QFileInfoList entries =
        dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::Readable, QDir::Name | QDir::IgnoreCase);
    for (const QFileInfo &entry : entries) {
        if (entry.fileName().startsWith(u'.')) {
            continue;
        }
        out.append(QVariantMap{{u"name"_s, entry.fileName()}, {u"path"_s, entry.absoluteFilePath()}});
    }
    return out;
}

QStringList DesktopWidgets::pictures(const QString &path) const
{
    static const QStringList filters = {u"*.jpg"_s, u"*.jpeg"_s, u"*.png"_s, u"*.webp"_s, u"*.gif"_s,
                                        u"*.bmp"_s, u"*.avif"_s, u"*.jxl"_s, u"*.svg"_s};
    QStringList out;
    const QDir dir(path);
    const QFileInfoList entries = dir.entryInfoList(filters, QDir::Files | QDir::Readable, QDir::Time);
    for (const QFileInfo &entry : entries) {
        out.append(entry.absoluteFilePath());
    }
    return out;
}

QString DesktopWidgets::timeInZone(const QString &zone, bool withSeconds) const
{
    const QTimeZone tz(zone.toUtf8());
    const QDateTime now = QDateTime::currentDateTime();
    const QDateTime there = tz.isValid() ? now.toTimeZone(tz) : now;
    // 12 or 24 hours as in the rest of the shell.
    QString format = QLocale().timeFormat(QLocale::ShortFormat);
    if (withSeconds && !format.contains(u"ss"_s)) {
        format.replace(u"mm"_s, u"mm:ss"_s);
    }
    return QLocale().toString(there, format);
}

int DesktopWidgets::dayOffsetInZone(const QString &zone) const
{
    const QTimeZone tz(zone.toUtf8());
    const QDateTime now = QDateTime::currentDateTime();
    if (!tz.isValid()) {
        return 0;
    }
    return int(now.date().daysTo(now.toTimeZone(tz).date()));
}

int DesktopWidgets::offsetMinutesInZone(const QString &zone) const
{
    const QTimeZone tz(zone.toUtf8());
    return tz.isValid() ? int(tz.offsetFromUtc(QDateTime::currentDateTime()) / 60) : 0;
}

QString DesktopWidgets::zoneAbbreviation(const QString &zone) const
{
    const QTimeZone tz(zone.toUtf8());
    return tz.isValid() ? tz.abbreviation(QDateTime::currentDateTime()) : QString();
}

// The Bluetooth devices that report a battery level. BlueZ keeps their
// level under org.bluez.Battery1; some of them report it in steps of ten,
// and then the widget shows "~" (directive item 23).
QVariantList DesktopWidgets::bluetoothBatteries()
{
    QVariantList out;
    // Never start BlueZ for this: a call to a service that is not running
    // makes D-Bus activate it and wait (25 s when it is missing, Nightly 4
    // item 74).
    const QDBusConnectionInterface *busInterface = QDBusConnection::systemBus().interface();
    if (!busInterface || !busInterface->isServiceRegistered(u"org.bluez"_s)) {
        return out;
    }
    const QDBusMessage reply = QDBusConnection::systemBus().call(
        QDBusMessage::createMethodCall(u"org.bluez"_s, u"/"_s, u"org.freedesktop.DBus.ObjectManager"_s,
                                       u"GetManagedObjects"_s),
        QDBus::Block, 3000);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return out;
    }
    if (!m_bluez) {
        m_bluez = std::make_unique<BluetoothBattery>();
    }
    // The reply is keyed by object path (ADR-0948).
    return BluetoothBattery::levels(BluetoothBattery::managedObjects(reply), m_bluez->sources());
}

QNetworkAccessManager *DesktopWidgets::network()
{
    // Created on the first use: with the weather off there is none.
    if (!m_network) {
        m_network = new QNetworkAccessManager(this);
    }
    return m_network;
}

void DesktopWidgets::setState(const QString &state)
{
    m_state = state;
    Q_EMIT weatherChanged();
}

void DesktopWidgets::enableWeather(const QString &city)
{
    const QString name = city.trimmed();
    if (name.isEmpty()) {
        return;
    }
    KConfigGroup group(m_config, u"Widgets"_s);
    group.writeEntry("WeatherEnabled", true);
    group.writeEntry("WeatherCity", name);
    group.deleteEntry("WeatherLatitude");
    group.deleteEntry("WeatherLongitude");
    group.writeEntry("WeatherPlace", QString());
    m_config->sync();
    m_place.clear();
    setState(u"loading"_s);
    refreshWeather();
}

void DesktopWidgets::disableWeather()
{
    KConfigGroup group(m_config, u"Widgets"_s);
    for (const char *key : {"WeatherEnabled", "WeatherCity", "WeatherPlace", "WeatherLatitude", "WeatherLongitude"}) {
        group.deleteEntry(key);
    }
    m_config->sync();
    if (m_reply) {
        m_reply->deleteLater();
        m_reply = nullptr;
    }
    m_place.clear();
    setState(u"off"_s);
}

void DesktopWidgets::refreshWeather()
{
    if (!weatherEnabled()) {
        return;
    }
    const KConfigGroup group(m_config, u"Widgets"_s);
    const QString city = group.readEntry("WeatherCity", QString());
    if (city.isEmpty()) {
        return;
    }
    if (group.hasKey("WeatherLatitude") && group.hasKey("WeatherLongitude")) {
        fetchForecast();
        return;
    }
    // Once: only the name of the city is sent.
    QUrl url(QString::fromLatin1(GeocodingUrl));
    QUrlQuery query;
    query.addQueryItem(u"name"_s, city);
    query.addQueryItem(u"count"_s, u"1"_s);
    query.addQueryItem(u"language"_s, u"en"_s);
    query.addQueryItem(u"format"_s, u"json"_s);
    url.setQuery(query);
    QNetworkRequest request(url);
    request.setTransferTimeout(15000);
    request.setHeader(QNetworkRequest::UserAgentHeader, u"desktop-widgets"_s);
    QNetworkReply *reply = network()->get(request);
    m_reply = reply;
    connect(reply, &QNetworkReply::finished, this, [this, reply, city]() {
        reply->deleteLater();
        if (!weatherEnabled() || KConfigGroup(m_config, u"Widgets"_s).readEntry("WeatherCity", QString()) != city) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            setState(u"offline"_s);
            return;
        }
        const auto results = QJsonDocument::fromJson(reply->readAll()).object().value(u"results"_s).toArray();
        if (results.isEmpty()) {
            setState(u"notfound"_s);
            return;
        }
        const QJsonObject first = results.first().toObject();
        QString place = first.value(u"name"_s).toString();
        const QString country = first.value(u"country"_s).toString();
        if (!country.isEmpty()) {
            place += u", "_s + country;
        }
        KConfigGroup group(m_config, u"Widgets"_s);
        group.writeEntry("WeatherLatitude", first.value(u"latitude"_s).toDouble());
        group.writeEntry("WeatherLongitude", first.value(u"longitude"_s).toDouble());
        group.writeEntry("WeatherPlace", place);
        m_config->sync();
        m_place = place;
        fetchForecast();
    });
}

void DesktopWidgets::fetchForecast()
{
    const KConfigGroup group(m_config, u"Widgets"_s);
    QUrl url(QString::fromLatin1(ForecastUrl));
    QUrlQuery query;
    query.addQueryItem(u"latitude"_s, QString::number(group.readEntry("WeatherLatitude", 0.0), 'f', 4));
    query.addQueryItem(u"longitude"_s, QString::number(group.readEntry("WeatherLongitude", 0.0), 'f', 4));
    query.addQueryItem(u"current"_s, u"temperature_2m,weather_code"_s);
    query.addQueryItem(u"timezone"_s, u"auto"_s);
    url.setQuery(query);
    QNetworkRequest request(url);
    request.setTransferTimeout(15000);
    request.setHeader(QNetworkRequest::UserAgentHeader, u"desktop-widgets"_s);
    QNetworkReply *reply = network()->get(request);
    m_reply = reply;
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        reply->deleteLater();
        if (!weatherEnabled()) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            setState(u"offline"_s);
            return;
        }
        const QJsonObject current = QJsonDocument::fromJson(reply->readAll()).object().value(u"current"_s).toObject();
        if (!current.contains(u"temperature_2m"_s)) {
            setState(u"offline"_s);
            return;
        }
        m_temperature = qRound(current.value(u"temperature_2m"_s).toDouble());
        m_code = current.value(u"weather_code"_s).toInt();
        if (m_place.isEmpty()) {
            m_place = KConfigGroup(m_config, u"Widgets"_s).readEntry("WeatherPlace", QString());
        }
        setState(u"ready"_s);
    });
}
