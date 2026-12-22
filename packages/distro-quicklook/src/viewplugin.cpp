// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "quicklookbackend.h"

#include <KLocalizedContext>

#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlEngineExtensionPlugin>

void qml_register_types_org_@DISTRO_ID@_quicklook();

// The QML module org.@DISTRO_ID@.quicklook: the Quick Look panel, and the
// view another program hosts inside its own window (InWindowView). Files
// loads it at run time and talks to the view through its functions and
// signals, so neither program is built against the other.
class QuickLookViewPlugin : public QQmlEngineExtensionPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlEngineExtensionInterface_iid)

public:
    explicit QuickLookViewPlugin(QObject *parent = nullptr)
        : QQmlEngineExtensionPlugin(parent)
    {
        volatile auto registration = &qml_register_types_org_@DISTRO_ID@_quicklook;
        Q_UNUSED(registration);
    }

    void initializeEngine(QQmlEngine *engine, const char *uri) override
    {
        Q_UNUSED(uri)
        // The Quick Look program sets up its own engine before loading.
        if (engine->imageProvider(QStringLiteral("quicklook"))) {
            return;
        }
        // The host's strings stay in its own catalogue: the panel's are in ours.
        auto *strings = new KLocalizedContext(engine);
        strings->setTranslationDomain(QStringLiteral(TRANSLATION_DOMAIN));
        engine->rootContext()->setContextObject(strings);
        auto *backend = new QuickLookBackend(engine);
        engine->rootContext()->setContextProperty(QStringLiteral("quickLookBackend"), backend);
        engine->addImageProvider(QStringLiteral("quicklook"), new QuickLookImageProvider(backend));
    }
};

#include "viewplugin.moc"
