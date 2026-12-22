// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "ringscore.h"

#include <KPluginFactory>
#include <KQuickConfigModule>

#include <QProcess>

using namespace Qt::StringLiterals;

// Settings > Rings (ADR-0464), the system part: automatic rings, when to
// ask about space, the rings and the free space, the way to the boot menu.
// Every change goes through the rings helper at once (no Apply button).
class RingsModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(QObject *core READ core CONSTANT)

public:
    RingsModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_core(new RingsCore(this))
    {
        setButtons(NoAdditionalButton);
    }

    QObject *core() const
    {
        return m_core;
    }

    Q_INVOKABLE void openRings() const
    {
        QProcess::startDetached(u"@DISTRO_ID@-rings"_s, {});
    }

private:
    RingsCore *m_core;
};

K_PLUGIN_CLASS_WITH_JSON(RingsModule, "kcm_@DISTRO_ID@_rings.json")

#include "ringsmodule.moc"
