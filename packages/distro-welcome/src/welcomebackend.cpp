// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "welcomebackend.h"

#include "batterycare.h"
#include "terminalchoice.h"

#include <KConfigGroup>
#include <KFormat>
#include <KIO/CommandLauncherJob>
#include <KLocalizedString>
#include <KPluginMetaData>
#include <KQuickConfigModule>
#include <KQuickConfigModuleLoader>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDBusVariant>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QOffscreenSurface>
#include <QOpenGLContext>
#include <QSurfaceFormat>
#include <QProcess>
#include <QQuickItem>
#include <QStandardPaths>
#include <QTimer>

using namespace Qt::StringLiterals;

// Debug messages stay off unless asked for with
// QT_LOGGING_RULES="@DISTRO_ID@.welcome.features.debug=true".
Q_LOGGING_CATEGORY(lcFeatures, "@DISTRO_ID@.welcome.features", QtInfoMsg)

namespace
{
const QString timedate = u"org.freedesktop.timedate1"_s;
const QString timedatePath = u"/org/freedesktop/timedate1"_s;
// The Accounts page of Settings, when it is installed.
const QString accountsModule = u"kcm_kaccounts"_s;
const QString autoUpdatesHelper = QStringLiteral(AUTO_UPDATES_HELPER);

// The languages the feature list is written in.
const QStringList featureLanguages = {u"en"_s, u"it"_s, u"fr"_s, u"de"_s, u"es"_s, u"nl"_s};

// The text of the first of the user's languages the list has; English
// otherwise.
QString pickText(const QJsonObject &texts)
{
    const QStringList languages = KLocalizedString::languages();
    for (const QString &language : languages) {
        const QString code = language.left(2).toLower();
        if (featureLanguages.contains(code) && texts.contains(code)) {
            return texts.value(code).toString();
        }
    }
    return texts.value(u"en"_s).toString();
}

void writeShared(const KSharedConfig::Ptr &config, const QString &group, const char *key, const QVariant &value)
{
    KConfigGroup entry = config->group(group);
    entry.writeEntry(key, value, KConfig::Notify);
    config->sync();
}
}

WelcomeBackend::WelcomeBackend(std::shared_ptr<QQmlEngine> engine, QObject *parent)
    : QObject(parent)
    , m_engine(std::move(engine))
    , m_globals(KSharedConfig::openConfig(u"kdeglobals"_s))
    , m_shared(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
    , m_sharedWatcher(KConfigWatcher::create(m_shared))
    , m_batteryCare(new BatteryCare(u"/usr/libexec/@DISTRO_ID@/battery-care"_s, QStandardPaths::findExecutable(u"pkexec"_s), this))
{
    connect(m_sharedWatcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"Graphics"_s) {
            Q_EMIT changed();
        }
    });
    auto get = QDBusMessage::createMethodCall(timedate, timedatePath, u"org.freedesktop.DBus.Properties"_s, u"Get"_s);
    get.setArguments({timedate, u"NTP"_s});
    const QDBusReply<QDBusVariant> ntp = QDBusConnection::systemBus().call(get, QDBus::Block, 2000);
    m_networkTime = ntp.isValid() && ntp.value().variant().toBool();
    readAutoSecurity();
    loadFeatures();
    // Only a computer with a battery has the question (ADR-0484).
    if (hasBattery()) {
        m_batteryCare->refresh();
    }
}

QObject *WelcomeBackend::batteryCare() const
{
    return m_batteryCare;
}

bool WelcomeBackend::finished()
{
    return KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s)->group(u"Welcome"_s).readEntry("Finished", false);
}

void WelcomeBackend::applyTerminalFallback()
{
    // The default terminal is kitty (ADR-0942). Whoever had Alacritty as
    // the old default gets it changed once; the graphics that cannot run
    // kitty get Alacritty, or Konsole.
    const KSharedConfig::Ptr globals = KSharedConfig::openConfig(u"kdeglobals"_s);
    if (TerminalChoice::migrate(globals, KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))) {
        const QString shell = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/@DISTRO_ID@-shellrc"_s;
        const QString launchpad = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@-shell/launchpad.json"_s;
        TerminalChoice::renamePins(shell);
        TerminalChoice::renamePins(launchpad);
    }
    globals->reparseConfiguration();
    const bool alacritty = !QStandardPaths::findExecutable(u"alacritty"_s).isEmpty();
    const bool konsole = !QStandardPaths::findExecutable(u"konsole"_s).isEmpty();
    // The graphics are looked at only when a terminal could be switched.
    if ((alacritty || konsole) && globals->group(u"General"_s).readEntry("TerminalService", QString()) == QString::fromLatin1(TerminalChoice::kittyService)) {
        TerminalChoice::applyFallback(globals, terminalGraphics(), alacritty, konsole);
    }
}

QString WelcomeBackend::launcherStyle() const
{
    const QString style = m_shared->group(u"Launcher"_s).readEntry("Style", u"fullscreen"_s);
    return style == u"panel"_s || style == u"search"_s ? style : u"fullscreen"_s;
}

void WelcomeBackend::setLauncherStyle(const QString &style)
{
    writeShared(m_shared, u"Launcher"_s, "Style", style == u"panel"_s || style == u"search"_s ? style : u"fullscreen"_s);
    Q_EMIT changed();
}

bool WelcomeBackend::dockMagnification() const
{
    return m_shared->group(u"Dock"_s).readEntry("TaskbarMagnification", 1.0) > 1.0;
}

void WelcomeBackend::setDockMagnification(bool on)
{
    KConfigGroup group = m_shared->group(u"Dock"_s);
    group.writeEntry("TaskbarMagnification", on ? 1.6 : 1.0, KConfig::Notify);
    group.sync();
    Q_EMIT changed();
}

bool WelcomeBackend::dockAutoHide() const
{
    return m_shared->group(u"Dock"_s).readEntry("AutoHide", false);
}

void WelcomeBackend::setDockAutoHide(bool hide)
{
    writeShared(m_shared, u"Dock"_s, "AutoHide", hide);
    Q_EMIT changed();
}

bool WelcomeBackend::checkUpdates() const
{
    return m_shared->group(u"Updates"_s).readEntry("CheckDaily", false);
}

// The daily check (ADR-0455): the user's key is read by the daily check of
// the session; the system's part, apt's daily refresh of the package lists,
// is switched by the same helper as the security updates.
void WelcomeBackend::setCheckUpdates(bool check)
{
    writeShared(m_shared, u"Updates"_s, "CheckDaily", check);
    if (autoSecurityAvailable()) {
        auto process = new QProcess(this);
        connect(process, &QProcess::finished, process, &QObject::deleteLater);
        process->start(u"pkexec"_s, {autoUpdatesHelper, u"check"_s, check ? u"on"_s : u"off"_s});
    }
    Q_EMIT changed();
}

bool WelcomeBackend::autoSecurityUpdates() const
{
    return m_autoSecurity;
}

// The system helper of @DISTRO_ID@-base applies it (polkit lets the active
// local user turn it on without a password and asks for it to turn it off,
// ADR-0972); the choice is also kept in [Updates] AutoSecurity (ADR-0237).
void WelcomeBackend::setAutoSecurityUpdates(bool automatic)
{
    if (automatic == m_autoSecurity) {
        return;
    }
    m_autoSecurity = automatic;
    if (!autoSecurityAvailable()) {
        writeShared(m_shared, u"Updates"_s, "AutoSecurity", automatic);
    } else {
        auto process = new QProcess(this);
        connect(process, &QProcess::finished, this, [this, process] {
            process->deleteLater();
            // What the system says is kept: turning off asks for a password,
            // and the person may close that window.
            readAutoSecurity();
            writeShared(m_shared, u"Updates"_s, "AutoSecurity", m_autoSecurity);
            Q_EMIT changed();
        });
        process->start(u"pkexec"_s, {autoUpdatesHelper, automatic ? u"on"_s : u"off"_s});
    }
    Q_EMIT changed();
}

void WelcomeBackend::readAutoSecurity()
{
    if (!autoSecurityAvailable()) {
        m_autoSecurity = m_shared->group(u"Updates"_s).readEntry("AutoSecurity", true);
        return;
    }
    QProcess status;
    status.start(autoUpdatesHelper, {u"status"_s});
    status.waitForFinished(5000);
    m_autoSecurity = status.readAllStandardOutput().trimmed() == "on";
}

bool WelcomeBackend::autoSecurityAvailable() const
{
    return QFileInfo(autoUpdatesHelper).isExecutable() && !QStandardPaths::findExecutable(u"pkexec"_s).isEmpty();
}

bool WelcomeBackend::accountsPageAvailable() const
{
    return KPluginMetaData(u"plasma/kcms/systemsettings/"_s + accountsModule).isValid();
}

void WelcomeBackend::openAccountsPage()
{
    // Through the launcher: it brings an activation token, so a Settings
    // window that is already open comes to the front on the page.
    auto job = new KIO::CommandLauncherJob(u"@DISTRO_ID@-settings"_s, {accountsModule});
    job->setDesktopName(u"@DISTRO_ID@-settings"_s);
    job->start();
}

void WelcomeBackend::openApp(const QString &id)
{
    static const QHash<QString, QString> commands = {
        {u"files"_s, u"dolphin"_s},
        {u"settings"_s, u"@DISTRO_ID@-settings"_s},
        {u"store"_s, u"@DISTRO_ID@-store"_s},
        {u"preview"_s, u"@DISTRO_ID@-preview"_s},
        {u"text-editor"_s, u"@DISTRO_ID@-text-editor"_s},
        {u"rings"_s, u"@DISTRO_ID@-rings"_s},
        {u"migration"_s, u"@DISTRO_ID@-migration"_s},
        {u"screenshot"_s, u"spectacle"_s},
    };
    const auto it = commands.constFind(id);
    if (it != commands.constEnd()) {
        // From the setup the Migration Assistant starts looking at once.
        QProcess::startDetached(*it, id == u"migration"_s ? QStringList{u"--look"_s} : QStringList());
    }
}

QVariantMap WelcomeBackend::otherSystem() const
{
    return m_otherSystem;
}

void WelcomeBackend::lookForOtherSystem()
{
    auto *process = new QProcess(this);
    connect(process, &QProcess::errorOccurred, process, &QObject::deleteLater);
    connect(process, &QProcess::finished, this, [this, process] {
        process->deleteLater();
        const QJsonArray disks = QJsonDocument::fromJson(process->readAllStandardOutput()).object().value(u"blockdevices"_s).toArray();
        // What the Migration Assistant can read, not in use by this system,
        // and larger than a USB stick with an installer.
        static const QStringList readable = {u"ext4"_s, u"ext3"_s, u"btrfs"_s, u"xfs"_s, u"f2fs"_s};
        constexpr double smallest = 8e9;
        double largest = 0;
        QVariantMap other{{u"found"_s, false}, {u"label"_s, QString()}, {u"size"_s, QString()}};
        for (const QJsonValue &value : disks) {
            const QJsonObject disk = value.toObject();
            const double size = disk.value(u"size"_s).toDouble();
            bool used = false;
            const QJsonArray points = disk.value(u"mountpoints"_s).toArray();
            for (const QJsonValue &point : points) {
                used = used || !point.toString().isEmpty();
            }
            if (used || size < smallest || size <= largest || !readable.contains(disk.value(u"fstype"_s).toString())) {
                continue;
            }
            largest = size;
            other = {{u"found"_s, true},
                     {u"label"_s, disk.value(u"label"_s).toString()},
                     {u"size"_s, KFormat().formatByteSize(size, 0, KFormat::MetricBinaryDialect)}};
        }
        if (other != m_otherSystem) {
            m_otherSystem = other;
            Q_EMIT otherSystemChanged();
        }
    });
    process->start(u"lsblk"_s, {u"--json"_s, u"--bytes"_s, u"--list"_s, u"--output"_s, u"FSTYPE,LABEL,SIZE,MOUNTPOINTS"_s});
}

QString WelcomeBackend::taskbarPosition() const
{
    const QString position = m_shared->group(u"Taskbar"_s).readEntry("Position", u"bottom"_s);
    return position == u"top"_s || position == u"left"_s || position == u"right"_s ? position : u"bottom"_s;
}

void WelcomeBackend::setTaskbarPosition(const QString &position)
{
    writeShared(m_shared, u"Taskbar"_s, "Position", position);
    Q_EMIT changed();
}

QString WelcomeBackend::iconFamily() const
{
    return m_globals->group(u"Icons"_s).readEntry("Theme", u"WhiteSur-dark"_s).startsWith(u"Papirus"_s) ? u"Papirus"_s : u"WhiteSur"_s;
}

void WelcomeBackend::setIconFamily(const QString &family)
{
    const bool dark = m_globals->group(u"General"_s).readEntry("ColorScheme", QString()).endsWith(u"Dark"_s);
    QString theme;
    if (family == u"Papirus"_s) {
        // Papirus-Dark with the dark tiles of our apps (@DISTRO_ID@-icons, ADR-0457).
        theme = dark ? u"Papirus-Dark-@DISTRO_NAME@"_s : u"Papirus"_s;
    } else {
        theme = dark ? u"WhiteSur-dark"_s : u"WhiteSur"_s;
    }
    QProcess::startDetached(QStringLiteral(PLASMA_CHANGEICONS), {theme});
    // plasma-changeicons writes the setting; read it again afterwards.
    QTimer::singleShot(500, this, [this] {
        m_globals->reparseConfiguration();
        Q_EMIT changed();
    });
}

TerminalChoice::Graphics WelcomeBackend::terminalGraphics()
{
    QOffscreenSurface surface;
    surface.create();
    // kitty and Alacritty ask for an OpenGL 3.3 core context; on Mesa the
    // default context (compatibility profile) can say 3.0 where the core one
    // reaches 4.x, so the question is asked the way they ask it.
    QSurfaceFormat core;
    core.setVersion(3, 3);
    core.setProfile(QSurfaceFormat::CoreProfile);
    QOpenGLContext coreContext;
    coreContext.setFormat(core);
    if (coreContext.create() && coreContext.makeCurrent(&surface)) {
        const bool ok = coreContext.format().version() >= qMakePair(3, 3);
        coreContext.doneCurrent();
        if (ok) {
            return {true, false};
        }
    }
    // Where no desktop context of 3.3 exists, OpenGL ES 2.0 is the other
    // thing Alacritty runs on.
    QSurfaceFormat es;
    es.setRenderableType(QSurfaceFormat::OpenGLES);
    es.setVersion(2, 0);
    QOpenGLContext esContext;
    esContext.setFormat(es);
    if (esContext.create() && esContext.makeCurrent(&surface)) {
        const bool ok = esContext.isOpenGLES() && esContext.format().majorVersion() >= 2;
        esContext.doneCurrent();
        return {false, ok};
    }
    return {};
}

bool WelcomeBackend::autoReduced() const
{
    return m_shared->group(u"Graphics"_s).readEntry("AutoReduced", false);
}

QString WelcomeBackend::autoReducedReason() const
{
    // The kind is worded here, in the page's language; the stored sentence
    // is the fallback (ADR-0282).
    const KConfigGroup graphics = m_shared->group(u"Graphics"_s);
    const QString kind = graphics.readEntry("ReasonKind", QString());
    if (kind == u"nvidia-free-driver"_s) {
        return i18nc("@info reason for reduced effects", "This computer's NVIDIA graphics card runs on the free driver, which keeps it at low speed.");
    }
    if (kind == u"no-acceleration"_s) {
        return i18nc("@info reason for reduced effects", "Graphics acceleration is not available on this computer.");
    }
    return graphics.readEntry("Reason", QString());
}

void WelcomeBackend::keepFullEffects()
{
    KConfigGroup group = m_shared->group(u"Graphics"_s);
    group.writeEntry("AutoReduced", false, KConfig::Notify);
    m_shared->sync();
    Q_EMIT changed();
}

bool WelcomeBackend::offerCrashReports() const
{
    return m_shared->group(u"CrashReports"_s).readEntry("Offer", false);
}

void WelcomeBackend::setOfferCrashReports(bool offer)
{
    KConfigGroup group = m_shared->group(u"CrashReports"_s);
    group.writeEntry("Offer", offer, KConfig::Notify);
    m_shared->sync();
    Q_EMIT changed();
}

bool WelcomeBackend::networkTime() const
{
    return m_networkTime;
}

// timedated asks for the administrator password through the polkit agent.
void WelcomeBackend::setNetworkTime(bool enabled)
{
    auto set = QDBusMessage::createMethodCall(timedate, timedatePath, timedate, u"SetNTP"_s);
    set.setArguments({enabled, true});
    set.setInteractiveAuthorizationAllowed(true);
    const QDBusMessage reply = QDBusConnection::systemBus().call(set, QDBus::Block, 120000);
    if (reply.type() == QDBusMessage::ReplyMessage) {
        m_networkTime = enabled;
    }
    Q_EMIT changed();
}

QQuickItem *WelcomeBackend::modulePage(const QString &pluginId)
{
    const KPluginMetaData metaData(u"plasma/kcms/systemsettings/"_s + pluginId);
    const auto result = KQuickConfigModuleLoader::loadModule(metaData, this, {}, m_engine);
    if (!result.plugin) {
        qWarning("Cannot load %s: %s", qPrintable(pluginId), qPrintable(result.errorString));
        return nullptr;
    }
    result.plugin->load();
    return result.plugin->mainUi();
}

void WelcomeBackend::finish()
{
    KConfigGroup group = m_shared->group(u"Welcome"_s);
    group.writeEntry("Finished", true);
    m_shared->sync();
    QGuiApplication::quit();
}

// The feature list is shared with the installer slideshow and installed by
// @DISTRO_ID@-features (ADR-0425). A missing or broken list leaves the
// feature pages out; the rest of the app is unaffected.
void WelcomeBackend::loadFeatures()
{
    const QString path = QStandardPaths::locate(QStandardPaths::GenericDataLocation, u"@DISTRO_ID@/features/manifest.json"_s);
    QFile file(path);
    if (path.isEmpty() || !file.open(QIODevice::ReadOnly)) {
        qWarning("The feature list is missing: no feature pages.");
        return;
    }
    QJsonParseError error;
    const QJsonDocument document = QJsonDocument::fromJson(file.readAll(), &error);
    if (error.error != QJsonParseError::NoError || !document.isObject()) {
        qWarning("The feature list is not valid: %s", qPrintable(error.errorString()));
        return;
    }
    const QDir videos(QFileInfo(path).absolutePath() + u"/videos"_s);
    const bool battery = hasBattery();
    const QJsonArray list = document.object().value(u"features"_s).toArray();
    for (const QJsonValue &value : list) {
        const QJsonObject feature = value.toObject();
        if (!feature.value(u"welcome"_s).toBool()) {
            continue;
        }
        if (feature.value(u"welcomeOnlyWith"_s).toString() == u"battery"_s && !battery) {
            continue;
        }
        const QString id = feature.value(u"id"_s).toString();
        const QString videoPath = videos.filePath(feature.value(u"video"_s).toString());
        QUrl videoUrl;
        if (QFileInfo(videoPath).size() > 0) {
            videoUrl = QUrl::fromLocalFile(videoPath);
        } else {
            qCDebug(lcFeatures, "No video for %s (%s): the placeholder is shown.", qPrintable(id), qPrintable(videoPath));
        }

        QVariantList settings;
        const QJsonArray entries = feature.value(u"settings"_s).toArray();
        for (const QJsonValue &item : entries) {
            const QJsonObject entry = item.toObject();
            // A setting whose feature is not built yet has no switch.
            if (entry.value(u"status"_s).toString() != u"ready"_s) {
                continue;
            }
            const QString settingId = entry.value(u"id"_s).toString();
            const QString kind = entry.value(u"kind"_s).toString();
            QVariantMap map{
                {u"id"_s, settingId},
                {u"kind"_s, kind},
                {u"builtin"_s, entry.value(u"builtin"_s).toString()},
                {u"label"_s, pickText(entry.value(u"label"_s).toObject())},
                {u"description"_s, pickText(entry.value(u"description"_s).toObject())},
                {u"dependsOn"_s, entry.value(u"dependsOn"_s).toString()},
            };
            if (kind != u"builtin"_s) {
                const QJsonObject config = entry.value(u"config"_s).toObject();
                FeatureSetting setting;
                setting.file = config.value(u"file"_s).toString();
                setting.group = config.value(u"group"_s).toString();
                setting.key = config.value(u"key"_s).toString();
                setting.fallback = config.value(u"default"_s).toVariant();
                setting.toggle = kind == u"toggle"_s;
                QVariantList options;
                const QJsonArray choices = entry.value(u"options"_s).toArray();
                for (const QJsonValue &choice : choices) {
                    const QJsonObject option = choice.toObject();
                    const QVariant optionValue = option.value(u"value"_s).toVariant();
                    setting.choices.append(optionValue);
                    options.append(QVariantMap{{u"value"_s, optionValue}, {u"label"_s, pickText(option.value(u"label"_s).toObject())}});
                }
                map.insert(u"options"_s, options);
                m_featureSettings.insert(settingId, setting);
            }
            settings.append(map);
        }
        m_features.append(QVariantMap{
            {u"id"_s, id},
            {u"title"_s, pickText(feature.value(u"title"_s).toObject())},
            {u"line"_s, pickText(feature.value(u"line"_s).toObject())},
            {u"videoUrl"_s, videoUrl},
            {u"settings"_s, settings},
        });
    }
}

QVariantList WelcomeBackend::features() const
{
    return m_features;
}

QVariant WelcomeBackend::readFeatureSetting(const FeatureSetting &setting) const
{
    const KConfigGroup group = KSharedConfig::openConfig(setting.file)->group(setting.group);
    const QByteArray key = setting.key.toUtf8();
    if (setting.toggle) {
        return group.readEntry(key.constData(), setting.fallback.toBool());
    }
    // The stored text or number, matched to the choice it spells.
    const QString stored = group.readEntry(key.constData(), setting.fallback.toString());
    for (const QVariant &choice : setting.choices) {
        if (choice.toString() == stored) {
            return choice;
        }
    }
    return setting.fallback;
}

QVariantMap WelcomeBackend::featureValues() const
{
    QVariantMap values;
    for (auto it = m_featureSettings.cbegin(); it != m_featureSettings.cend(); ++it) {
        values.insert(it.key(), readFeatureSetting(it.value()));
    }
    return values;
}

void WelcomeBackend::setFeatureSetting(const QString &id, const QVariant &value)
{
    const auto it = m_featureSettings.constFind(id);
    if (it == m_featureSettings.constEnd()) {
        qWarning("Refusing to write %s: it is not a ready setting.", qPrintable(id));
        return;
    }
    QVariant stored;
    if (it->toggle) {
        stored = value.toBool();
    } else {
        for (const QVariant &choice : it->choices) {
            if (choice.toString() == value.toString()) {
                stored = choice;
            }
        }
        if (!stored.isValid()) {
            qWarning("Refusing to write %s: %s is not one of its choices.", qPrintable(id), qPrintable(value.toString()));
            return;
        }
    }
    const KSharedConfig::Ptr config = KSharedConfig::openConfig(it->file);
    KConfigGroup group = config->group(it->group);
    group.writeEntry(it->key.toUtf8().constData(), stored, KConfig::Notify);
    config->sync();
    Q_EMIT changed();
}

// A laptop or tablet: a power supply of type Battery that is the
// computer's own (a wireless mouse or a phone is a "Device" scope).
bool WelcomeBackend::hasBattery()
{
    const QDir supplies(u"/sys/class/power_supply"_s);
    const auto entries = supplies.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &name : entries) {
        auto read = [&](const char *attribute) {
            QFile file(supplies.filePath(name) + u'/' + QLatin1StringView(attribute));
            return file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.readAll()).trimmed() : QString();
        };
        if (read("type") == u"Battery"_s && read("scope") != u"Device"_s) {
            return true;
        }
    }
    return false;
}
