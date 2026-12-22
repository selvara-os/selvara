/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "settingsbackend.h"

#include "hardwarepresence.h"

#include <KCMultiDialog>
#include <KLazyLocalizedString>
#include <KLocalizedString>
#include <KQuickConfigModule>
#include <KQuickConfigModuleLoader>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonObject>
#include <QLocale>
#include <QQmlEngine>

#include <optional>

using namespace Qt::StringLiterals;

namespace
{
struct Page {
    const char *id;
    KLazyLocalizedString name;
    // Opened from another page or by its id, not listed in the sidebar.
    bool hidden = false;
};

struct Section {
    // Sentence case (ADR-0450); a section without a title has no header.
    std::optional<KLazyLocalizedString> title;
    QList<Page> pages;
};

// The sections and their pages. Names are ours (ADR-0154); a page that is
// not installed is left out.
QList<Section> layout()
{
    // The categories approved for the reconstruction (ADR-0896); each page
    // has one place.
    return {
        {std::nullopt,
         {
          {"kcm_landingpage", kli18nc("@title settings page", "General")},
         }},
        {kli18nc("@title:group settings section", "Network & devices"),
         {
          {"kcm_networkmanagement", kli18nc("@title settings page", "Wi-Fi & Internet")},
          {"kcm_bluetooth", kli18nc("@title settings page", "Bluetooth")},
         }},
        {kli18nc("@title:group settings section", "Display & sound"),
         {
          {"kcm_@DISTRO_ID@_displays", kli18nc("@title settings page", "Displays")},
          {"kcm_nightlight", kli18nc("@title settings page", "Night Light")},
          {"kcm_pulseaudio", kli18nc("@title settings page", "Sound")},
          {"kcm_@DISTRO_ID@_graphics", kli18nc("@title settings page", "Graphics")},
          {"kcm_@DISTRO_ID@_drivers", kli18nc("@title settings page", "System Drivers")},
         }},
        {kli18nc("@title:group settings section", "Appearance"),
         {
          {"kcm_@DISTRO_ID@_appearance", kli18nc("@title settings page", "Appearance")},
          {"kcm_@DISTRO_ID@_wallpaper", kli18nc("@title settings page", "Wallpaper")},
          {"kcm_@DISTRO_ID@_cursors", kli18nc("@title settings page", "Pointer Style")},
         }},
        {kli18nc("@title:group settings section", "Desktop"),
         {
          {"kcm_@DISTRO_ID@_personalisation", kli18nc("@title settings page", "Personalisation")},
          {"kcm_@DISTRO_ID@_taskbar", kli18nc("@title settings page", "Taskbar")},
          {"kcm_kwin_virtualdesktops", kli18nc("@title settings page", "Desktops")},
         }},
        {kli18nc("@title:group settings section", "Notifications & focus"),
         {
          {"kcm_@DISTRO_ID@_notifications", kli18nc("@title settings page", "Notifications")},
          {"kcm_notifications", kli18nc("@title settings page", "Notification Details"), true},
          {"kcm_screenlocker", kli18nc("@title settings page", "Lock Screen")},
         }},
        {kli18nc("@title:group settings section", "Keyboard, mouse & gestures"),
         {
          {"kcm_keyboard", kli18nc("@title settings page", "Keyboard")},
          {"kcm_@DISTRO_ID@_shortcuts", kli18nc("@title settings page", "Keyboard Shortcuts")},
          {"kcm_mouse", kli18nc("@title settings page", "Mouse")},
          {"kcm_@DISTRO_ID@_trackpad", kli18nc("@title settings page", "Trackpad")},
         }},
        {kli18nc("@title:group settings section", "Search & productivity"),
         {
#ifdef BUILD_ASSISTANT
          {"kcm_@DISTRO_ID@_spotlight", kli18nc("@title settings page", "Search")},
#endif
          {"kcm_@DISTRO_ID@_clipboard", kli18nc("@title settings page", "Clipboard")},
          {"kcm_baloofile", kli18nc("@title settings page", "File Search")},
         }},
        {kli18nc("@title:group settings section", "Privacy & security"),
         {
          {"kcm_@DISTRO_ID@_privacy", kli18nc("@title settings page", "Privacy")},
          {"kcm_@DISTRO_ID@_users", kli18nc("@title settings page", "Users")},
         }},
        {kli18nc("@title:group settings section", "Energy"),
         {
          {"kcm_@DISTRO_ID@_battery", kli18nc("@title settings page", "Battery")},
          {"kcm_powerdevilprofilesconfig", kli18nc("@title settings page", "Power")},
         }},
        {kli18nc("@title:group settings section", "System"),
         {
          {"kcm_@DISTRO_ID@_updates", kli18nc("@title settings page", "Software Update")},
          {"kcm_@DISTRO_ID@_rings", kli18nc("@title settings page", "Rings")},
          {"kcm_@DISTRO_ID@_storage", kli18nc("@title settings page", "Storage")},
          {"kcm_clock", kli18nc("@title settings page", "Date & Time")},
          {"kcm_regionandlang", kli18nc("@title settings page", "Language & Region")},
          {"kcm_componentchooser", kli18nc("@title settings page", "Default Applications")},
          {"kcm_autostart", kli18nc("@title settings page", "Login Items")},
          {"kcm_@DISTRO_ID@_accessibility", kli18nc("@title settings page", "Accessibility")},
          {"kcm_@DISTRO_ID@_about", kli18nc("@title settings page", "About")},
          {"kcm_@DISTRO_ID@_x11", kli18nc("@title settings page", "Compatibility Mode"), true},
         }},
    };
}

// The sidebar's symbol of each page: monochrome, thin-line, one set for
// all (docs/beta1-spec.md 9.3), instead of the pages' own coloured icons.
QString symbolFor(const QString &id)
{
    static const QHash<QString, QString> symbols = {
        {u"kcm_landingpage"_s, u"preferences-system"_s},
        {u"kcm_@DISTRO_ID@_personalisation"_s, u"preferences-color"_s},
        {u"kcm_@DISTRO_ID@_appearance"_s, u"preferences-desktop-appearance"_s},
        {u"kcm_@DISTRO_ID@_wallpaper"_s, u"preferences-desktop-wallpaper"_s},
        {u"kcm_@DISTRO_ID@_taskbar"_s, u"view-split-top-bottom"_s},
        {u"kcm_@DISTRO_ID@_spotlight"_s, u"edit-find"_s},
        {u"kcm_@DISTRO_ID@_clipboard"_s, u"edit-paste"_s},
        {u"kcm_@DISTRO_ID@_privacy"_s, u"preferences-system-privacy"_s},
        {u"kcm_networkmanagement"_s, u"network-wireless"_s},
        {u"kcm_bluetooth"_s, u"bluetooth"_s},
        {u"kcm_@DISTRO_ID@_notifications"_s, u"preferences-system-notifications"_s},
        {u"kcm_notifications"_s, u"preferences-system-notifications"_s},
        {u"kcm_pulseaudio"_s, u"audio-volume-high"_s},
        {u"kcm_@DISTRO_ID@_displays"_s, u"video-display"_s},
        {u"kcm_@DISTRO_ID@_graphics"_s, u"cpu"_s},
        {u"kcm_nightlight"_s, u"night-light"_s},
        {u"kcm_@DISTRO_ID@_battery"_s, u"battery-good"_s},
        {u"kcm_powerdevilprofilesconfig"_s, u"system-shutdown"_s},
        {u"kcm_screenlocker"_s, u"system-lock-screen"_s},
        {u"kcm_keyboard"_s, u"input-keyboard"_s},
        {u"kcm_@DISTRO_ID@_shortcuts"_s, u"preferences-desktop-keyboard"_s},
        {u"kcm_mouse"_s, u"input-mouse"_s},
        {u"kcm_@DISTRO_ID@_trackpad"_s, u"input-touchpad"_s},
        {u"kcm_@DISTRO_ID@_cursors"_s, u"input-mouse"_s},
        {u"kcm_@DISTRO_ID@_accessibility"_s, u"preferences-desktop-accessibility"_s},
        {u"kcm_@DISTRO_ID@_updates"_s, u"system-software-update"_s},
        {u"kcm_@DISTRO_ID@_rings"_s, u"document-revert"_s},
        {u"kcm_@DISTRO_ID@_storage"_s, u"drive-harddisk"_s},
        {u"kcm_@DISTRO_ID@_users"_s, u"system-users"_s},
        {u"kcm_clock"_s, u"preferences-system-time"_s},
        {u"kcm_regionandlang"_s, u"preferences-desktop-locale"_s},
        {u"kcm_componentchooser"_s, u"preferences-desktop-default-applications"_s},
        {u"kcm_autostart"_s, u"system-run"_s},
        {u"kcm_kwin_virtualdesktops"_s, u"view-grid"_s},
        {u"kcm_baloofile"_s, u"folder-saved-search"_s},
        {u"kcm_@DISTRO_ID@_drivers"_s, u"cpu"_s},
        {u"kcm_@DISTRO_ID@_about"_s, u"help-about"_s},
        {u"kcm_@DISTRO_ID@_x11"_s, u"video-display"_s},
    };
    const QString name = symbols.value(id);
    return name.isEmpty() ? QString() : name + u"-symbolic"_s;
}

// Graphics is for computers with two cards: the display controllers on
// the PCI bus (class 0x03).
bool twoGraphicsCards()
{
    int count = 0;
    const QDir devices(u"/sys/bus/pci/devices"_s);
    for (const QString &device : devices.entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::System)) {
        QFile classFile(devices.filePath(device) + u"/class"_s);
        if (classFile.open(QIODevice::ReadOnly) && classFile.readAll().startsWith("0x03")) {
            ++count;
        }
    }
    return count > 1;
}

// Where Qt Quick pages and widget pages are installed.
const QStringList quickNamespaces = {u"plasma/kcms/systemsettings/"_s, u"plasma/kcms/"_s};
const QString widgetNamespace = u"plasma/kcms/systemsettings_qwidgets/"_s;

QString keywords(const KPluginMetaData &data)
{
    const QJsonObject raw = data.rawData();
    QString words = raw.value(u"X-KDE-Keywords"_s).toString();
    const QString language = QLocale().name().section(u'_', 0, 0);
    const QString local = raw.value(u"X-KDE-Keywords[%1]"_s.arg(language)).toString();
    if (!local.isEmpty()) {
        words += u',' + local;
    }
    return words;
}
}

SettingsBackend::SettingsBackend(std::shared_ptr<QQmlEngine> engine, QObject *parent)
    : QObject(parent)
    , m_engine(std::move(engine))
    , m_hardware(new HardwarePresence(this))
{
    // Devices come and go: the sidebar and its search follow.
    connect(m_hardware, &HardwarePresence::changed, this, [this] {
        buildSections();
        Q_EMIT sectionsChanged();
    });
    buildSections();
    m_startPage = u"kcm_landingpage"_s;
}

void SettingsBackend::buildSections()
{
    m_sections.clear();
    for (const Section &section : layout()) {
        QVariantList pages;
        for (const Page &page : section.pages) {
            const QString id = QString::fromLatin1(page.id);
            bool widgets = false;
            KPluginMetaData data;
            for (const QString &ns : quickNamespaces) {
                data = KPluginMetaData(ns + id);
                if (data.isValid()) {
                    break;
                }
            }
            if (!data.isValid()) {
                data = KPluginMetaData(widgetNamespace + id);
                widgets = data.isValid();
            }
            if (!data.isValid()) {
                continue;
            }
            m_metaData.insert(id, data);
            pages.append(QVariantMap{{u"id"_s, id},
                                     {u"name"_s, page.name.toString()},
                                     {u"icon"_s, data.iconName()},
                                     {u"symbol"_s, symbolFor(id)},
                                     {u"keywords"_s, QString(keywords(data) + u',' + data.name() + u',' + data.description())},
                                     {u"widgets"_s, widgets},
                                     {u"hidden"_s, page.hidden || !m_hardware->pageAvailable(id)
                                          || (id == u"kcm_@DISTRO_ID@_graphics"_s && !twoGraphicsCards())}});
        }
        if (!pages.isEmpty()) {
            m_sections.append(QVariantMap{{u"title"_s, section.title ? section.title->toString() : QString()}, {u"pages"_s, pages}});
        }
    }
}

QVariantList SettingsBackend::sections() const
{
    return m_sections;
}

QString SettingsBackend::startPage() const
{
    return m_startPage;
}

void SettingsBackend::requestPage(const QString &requested)
{
    // KDE's own Users page, with the stock avatars, never opens: whoever
    // asks for it (an old link, a command line) gets ours.
    QString id = requested == u"kcm_users"_s ? u"kcm_@DISTRO_ID@_users"_s : requested;
    // A page for hardware this computer does not have: what applies instead.
    if (!m_hardware->pageAvailable(id)) {
        id = id == u"kcm_@DISTRO_ID@_battery"_s ? u"kcm_powerdevilprofilesconfig"_s : u"kcm_mouse"_s;
    }
    if (!m_metaData.contains(id)) {
        // A KDE page that is not in the sidebar (a Search result, say)
        // opens in its own window.
        for (const QString &ns : quickNamespaces + QStringList{widgetNamespace}) {
            const KPluginMetaData data(ns + id);
            if (data.isValid()) {
                auto dialog = new KCMultiDialog;
                dialog->setAttribute(Qt::WA_DeleteOnClose);
                dialog->addModule(data);
                dialog->setWindowTitle(data.name());
                m_pageDialog = dialog;
                dialog->show();
                return;
            }
        }
        return;
    }
    if (m_startPage != id) {
        m_startPage = id;
        Q_EMIT startPageChanged();
    }
    Q_EMIT pageRequested(id);
}

KPluginMetaData SettingsBackend::metaData(const QString &id) const
{
    return m_metaData.value(id);
}

QObject *SettingsBackend::module(const QString &id)
{
    if (auto existing = m_modules.value(id)) {
        return existing;
    }
    const KPluginMetaData data = metaData(id);
    if (!data.isValid() || data.fileName().contains(widgetNamespace)) {
        return nullptr;
    }
    const auto result = KQuickConfigModuleLoader::loadModule(data, this, {}, m_engine);
    if (!result.plugin) {
        qWarning("Cannot load %s: %s", qPrintable(id), qPrintable(result.errorString));
        return nullptr;
    }
    // The page's user interface first: a module may use its QML engine
    // from load() (Language & Region adds an image provider there), and the
    // engine only exists once the main interface has been created. Calling
    // load() before it crashed in KQuickConfigModule::engine().
    result.plugin->mainUi();
    result.plugin->load();
    m_modules.insert(id, result.plugin);
    return result.plugin;
}

void SettingsBackend::openWidgetPage(const QString &id)
{
    const KPluginMetaData data = metaData(id);
    if (!data.isValid()) {
        return;
    }
    auto dialog = new KCMultiDialog;
    dialog->setAttribute(Qt::WA_DeleteOnClose);
    dialog->addModule(data);
    dialog->setWindowTitle(data.name());
    dialog->show();
}

void SettingsBackend::apply(const QString &id)
{
    if (auto module = m_modules.value(id)) {
        module->save();
    }
}

void SettingsBackend::reset(const QString &id)
{
    if (auto module = m_modules.value(id)) {
        module->load();
    }
}

void SettingsBackend::restoreDefaults(const QString &id)
{
    if (auto module = m_modules.value(id)) {
        module->defaults();
    }
}
