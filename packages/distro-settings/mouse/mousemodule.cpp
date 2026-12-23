// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "mouseconfig.h"

#include <KPluginFactory>
#include <KQuickConfigModule>

#include <QDBusConnection>
#include <QDBusInterface>
#include <QProcess>

#include <algorithm>
#include <memory>

using namespace Qt::StringLiterals;

namespace
{
const QString kwin = u"org.kde.KWin"_s;
const QString devicesPath = u"/org/kde/KWin/InputDevice"_s;
const QString managerInterface = u"org.kde.KWin.InputDeviceManager"_s;
const QString deviceInterface = u"org.kde.KWin.InputDevice"_s;
}

// Settings > Mouse. As with the trackpad (ADR-0169), KWin owns each mouse's
// settings: its org.kde.KWin.InputDevice object applies a property at once
// and saves it in kcminputrc itself, the same KDE's page reads. The page
// writes a property and reads it back. Trackpads have their own page.
class MouseModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(QStringList devices READ devices NOTIFY devicesChanged)
    Q_PROPERTY(int current READ current WRITE setCurrent NOTIFY changed)
    Q_PROPERTY(bool present READ present NOTIFY changed)
    // What the chosen mouse supports.
    Q_PROPERTY(bool speedAvailable READ speedAvailable NOTIFY changed)
    Q_PROPERTY(bool accelerationAvailable READ accelerationAvailable NOTIFY changed)
    Q_PROPERTY(bool naturalScrollAvailable READ naturalScrollAvailable NOTIFY changed)
    Q_PROPERTY(bool leftHandedAvailable READ leftHandedAvailable NOTIFY changed)
    Q_PROPERTY(bool middleClickAvailable READ middleClickAvailable NOTIFY changed)
    // -1 (slow) to 1 (fast).
    Q_PROPERTY(double speed READ speed WRITE setSpeed NOTIFY changed)
    // True: the pointer goes farther when the mouse moves faster.
    Q_PROPERTY(bool acceleration READ acceleration WRITE setAcceleration NOTIFY changed)
    Q_PROPERTY(bool naturalScroll READ naturalScroll WRITE setNaturalScroll NOTIFY changed)
    Q_PROPERTY(double scrollFactor READ scrollFactor WRITE setScrollFactor NOTIFY changed)
    Q_PROPERTY(bool leftHanded READ leftHanded WRITE setLeftHanded NOTIFY changed)
    Q_PROPERTY(bool middleClick READ middleClick WRITE setMiddleClick NOTIFY changed)
    // Milliseconds.
    Q_PROPERTY(int doubleClick READ doubleClick WRITE setDoubleClick NOTIFY changed)

public:
    MouseModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_globals(KSharedConfig::openConfig(u"kdeglobals"_s))
    {
        setButtons(NoAdditionalButton);
        QDBusConnection bus = QDBusConnection::sessionBus();
        bus.connect(kwin, devicesPath, managerInterface, u"deviceAdded"_s, this, SLOT(findMice()));
        bus.connect(kwin, devicesPath, managerInterface, u"deviceRemoved"_s, this, SLOT(findMice()));
        findMice();
    }

    QStringList devices() const
    {
        return m_names;
    }
    int current() const
    {
        return m_current;
    }
    void setCurrent(int index)
    {
        if (index >= 0 && index < m_names.size() && index != m_current) {
            m_current = index;
            Q_EMIT changed();
        }
    }
    bool present() const
    {
        return !m_mice.empty();
    }
    bool speedAvailable() const
    {
        return value("supportsPointerAcceleration").toBool();
    }
    bool accelerationAvailable() const
    {
        return value("supportsPointerAccelerationProfileFlat").toBool() && value("supportsPointerAccelerationProfileAdaptive").toBool();
    }
    bool naturalScrollAvailable() const
    {
        return value("supportsNaturalScroll").toBool();
    }
    bool leftHandedAvailable() const
    {
        return value("supportsLeftHanded").toBool();
    }
    bool middleClickAvailable() const
    {
        return value("supportsMiddleEmulation").toBool();
    }
    double speed() const
    {
        return value("pointerAcceleration").toDouble();
    }
    void setSpeed(double speed)
    {
        set("pointerAcceleration", std::clamp(speed, -1.0, 1.0));
    }
    bool acceleration() const
    {
        return value("pointerAccelerationProfileAdaptive").toBool();
    }
    void setAcceleration(bool on)
    {
        // The two profiles exclude each other in KWin.
        set(on ? "pointerAccelerationProfileAdaptive" : "pointerAccelerationProfileFlat", true);
    }
    bool naturalScroll() const
    {
        return value("naturalScroll").toBool();
    }
    void setNaturalScroll(bool on)
    {
        set("naturalScroll", on);
    }
    double scrollFactor() const
    {
        const double factor = value("scrollFactor").toDouble();
        return factor > 0 ? factor : 1.0;
    }
    void setScrollFactor(double factor)
    {
        set("scrollFactor", std::clamp(factor, 0.1, 20.0));
    }
    bool leftHanded() const
    {
        return value("leftHanded").toBool();
    }
    void setLeftHanded(bool on)
    {
        set("leftHanded", on);
    }
    bool middleClick() const
    {
        return value("middleEmulation").toBool();
    }
    void setMiddleClick(bool on)
    {
        set("middleEmulation", on);
    }
    int doubleClick() const
    {
        return MouseConfig::doubleClickInterval(m_globals);
    }
    void setDoubleClick(int milliseconds)
    {
        MouseConfig::setDoubleClickInterval(m_globals, milliseconds);
        Q_EMIT changed();
    }

    // The chosen mouse as it came, and the double-click time.
    Q_INVOKABLE void restoreDefaults()
    {
        if (present()) {
            if (speedAvailable()) {
                set("pointerAcceleration", value("defaultPointerAcceleration"));
            }
            if (accelerationAvailable()) {
                setAcceleration(!value("defaultPointerAccelerationProfileFlat").toBool());
            }
            if (naturalScrollAvailable()) {
                set("naturalScroll", value("naturalScrollEnabledByDefault"));
            }
            if (leftHandedAvailable()) {
                set("leftHanded", value("leftHandedEnabledByDefault"));
            }
            if (middleClickAvailable()) {
                set("middleEmulation", value("middleEmulationEnabledByDefault"));
            }
            setScrollFactor(1.0);
        }
        MouseConfig::resetDoubleClickInterval(m_globals);
        Q_EMIT changed();
    }

    // Another page of Settings.
    Q_INVOKABLE void openPage(const QString &id) const
    {
        QProcess::startDetached(u"@DISTRO_ID@-settings"_s, {id});
    }

Q_SIGNALS:
    void changed();
    void devicesChanged();

private Q_SLOTS:
    void findMice()
    {
        const QString chosen = m_current < int(m_mice.size()) ? m_mice[m_current]->path() : QString();
        m_mice.clear();
        m_names.clear();
        m_current = 0;
        QDBusInterface manager(kwin, devicesPath, managerInterface, QDBusConnection::sessionBus());
        const QStringList sysNames = manager.property("devicesSysNames").toStringList();
        for (const QString &sysName : sysNames) {
            auto device = std::make_unique<QDBusInterface>(kwin, devicesPath + u'/' + sysName, deviceInterface, QDBusConnection::sessionBus());
            if (!device->isValid() || !device->property("pointer").toBool() || device->property("touchpad").toBool()) {
                continue;
            }
            if (device->path() == chosen) {
                m_current = int(m_mice.size());
            }
            m_names.append(device->property("name").toString());
            m_mice.push_back(std::move(device));
        }
        Q_EMIT devicesChanged();
        Q_EMIT changed();
    }

private:
    QVariant value(const char *name) const
    {
        return present() ? m_mice[m_current]->property(name) : QVariant();
    }

    void set(const char *name, const QVariant &value)
    {
        if (!present()) {
            return;
        }
        m_mice[m_current]->setProperty(name, value);
        // Read back: KWin keeps the old value when the device refuses.
        Q_EMIT changed();
    }

    KSharedConfig::Ptr m_globals;
    std::vector<std::unique_ptr<QDBusInterface>> m_mice;
    QStringList m_names;
    int m_current = 0;
};

K_PLUGIN_CLASS_WITH_JSON(MouseModule, "kcm_@DISTRO_ID@_mouse.json")

#include "mousemodule.moc"
