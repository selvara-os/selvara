// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <KPluginFactory>
#include <KQuickConfigModule>

#include <QFile>
#include <QGuiApplication>

using namespace Qt::StringLiterals;

// Settings > About > Compatibility Mode (ADR-0244): whether the session runs
// on X11, why, and what that changes. The reason comes from the driver
// installer of @DISTRO_ID@-base, /etc/@DISTRO_ID@/x11-reason, as
// "key=value" lines: gpu=<the card's name>, kind=driver. The page builds
// its sentences from the fields, so they are in the user's language.
class X11Module : public KQuickConfigModule
{
    Q_OBJECT
    // True on an X11 session.
    Q_PROPERTY(bool x11 READ x11 CONSTANT)
    // "driver" (the graphics card needs it), "login" (the emergency
    // fallback after Wayland could not start) or "" on Wayland.
    Q_PROPERTY(QString reason READ reason CONSTANT)
    // The card's name from the reason file, possibly empty.
    Q_PROPERTY(QString graphicsCard READ graphicsCard CONSTANT)

public:
    X11Module(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
    {
        setButtons(NoAdditionalButton);
        const QString type = qEnvironmentVariable("XDG_SESSION_TYPE");
        m_x11 = type == u"x11"_s || (type.isEmpty() && QGuiApplication::platformName() == u"xcb"_s);

        // On Wayland nothing is limited, whatever an older file says.
        QFile file(u"/etc/@DISTRO_ID@/x11-reason"_s);
        if (m_x11 && file.open(QIODevice::ReadOnly | QIODevice::Text)) {
            QString kind;
            const QStringList lines = QString::fromUtf8(file.readAll()).split(u'\n', Qt::SkipEmptyParts);
            for (const QString &line : lines) {
                const QString key = line.section(u'=', 0, 0).trimmed();
                const QString value = line.section(u'=', 1).trimmed();
                if (key == u"gpu"_s) {
                    m_graphicsCard = value;
                } else if (key == u"kind"_s) {
                    kind = value;
                }
            }
            // Any reason the installer wrote is about the graphics.
            if (!kind.isEmpty() || !m_graphicsCard.isEmpty()) {
                m_reason = u"driver"_s;
            }
        }
        if (m_reason.isEmpty() && m_x11) {
            m_reason = u"login"_s;
        }
    }

    bool x11() const
    {
        return m_x11;
    }

    QString reason() const
    {
        return m_reason;
    }

    QString graphicsCard() const
    {
        return m_graphicsCard;
    }

private:
    bool m_x11 = false;
    QString m_reason;
    QString m_graphicsCard;
};

K_PLUGIN_CLASS_WITH_JSON(X11Module, "kcm_@DISTRO_ID@_x11.json")

#include "x11module.moc"
