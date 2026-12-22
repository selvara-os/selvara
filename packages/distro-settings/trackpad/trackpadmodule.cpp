// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <KPluginFactory>
#include <KQuickConfigModule>

#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusReply>
#include <QDBusVariant>

using namespace Qt::StringLiterals;

namespace
{
const QString kwin = u"org.kde.KWin"_s;
const QString devicesPath = u"/org/kde/KWin/InputDevice"_s;
const QString deviceInterface = u"org.kde.KWin.InputDevice"_s;
}

// Settings > Trackpad (ADR-0169). KWin owns the trackpad's settings: its
// org.kde.KWin.InputDevice object per device applies a property at once
// and saves it in kcminputrc itself (kwin 6.3.6 backends/libinput). The
// page writes a property, then reads it back, since KWin ignores values
// the device does not support. The first trackpad is the one shown.
class TrackpadModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool present READ present NOTIFY changed)
    Q_PROPERTY(QString deviceName READ deviceName NOTIFY changed)
    Q_PROPERTY(bool tapAvailable READ tapAvailable NOTIFY changed)
    Q_PROPERTY(bool tapToClick READ tapToClick WRITE setTapToClick NOTIFY changed)
    Q_PROPERTY(bool tapAndDrag READ tapAndDrag WRITE setTapAndDrag NOTIFY changed)
    Q_PROPERTY(bool twoFingerClickAvailable READ twoFingerClickAvailable NOTIFY changed)
    Q_PROPERTY(bool twoFingerClick READ twoFingerClick WRITE setTwoFingerClick NOTIFY changed)
    Q_PROPERTY(bool naturalScroll READ naturalScroll WRITE setNaturalScroll NOTIFY changed)
    Q_PROPERTY(bool disableWhileTyping READ disableWhileTyping WRITE setDisableWhileTyping NOTIFY changed)
    // -1 (slow) to 1 (fast).
    Q_PROPERTY(double speed READ speed WRITE setSpeed NOTIFY changed)
    // KWin multiplies scrolling by this; 1 is the device's own speed.
    Q_PROPERTY(double scrollFactor READ scrollFactor WRITE setScrollFactor NOTIFY changed)

public:
    TrackpadModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
    {
        setButtons(NoAdditionalButton);
        findTrackpad();
    }

    bool present() const
    {
        return m_device && m_device->isValid();
    }
    QString deviceName() const
    {
        return value("name").toString();
    }
    bool tapAvailable() const
    {
        return value("tapFingerCount").toInt() > 0;
    }
    bool tapToClick() const
    {
        return value("tapToClick").toBool();
    }
    void setTapToClick(bool on)
    {
        set("tapToClick", on);
    }
    bool tapAndDrag() const
    {
        return value("tapAndDrag").toBool();
    }
    void setTapAndDrag(bool on)
    {
        set("tapAndDrag", on);
    }
    bool twoFingerClickAvailable() const
    {
        return value("supportsClickMethodClickfinger").toBool();
    }
    bool twoFingerClick() const
    {
        return value("clickMethodClickfinger").toBool();
    }
    void setTwoFingerClick(bool on)
    {
        // The two click methods exclude each other in KWin.
        set(on ? "clickMethodClickfinger" : "clickMethodAreas", true);
    }
    bool naturalScroll() const
    {
        return value("naturalScroll").toBool();
    }
    void setNaturalScroll(bool on)
    {
        set("naturalScroll", on);
    }
    bool disableWhileTyping() const
    {
        return value("disableWhileTyping").toBool();
    }
    void setDisableWhileTyping(bool on)
    {
        set("disableWhileTyping", on);
    }
    double speed() const
    {
        return value("pointerAcceleration").toDouble();
    }
    void setSpeed(double speed)
    {
        set("pointerAcceleration", std::clamp(speed, -1.0, 1.0));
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

Q_SIGNALS:
    void changed();

private:
    void findTrackpad()
    {
        QDBusInterface manager(kwin, devicesPath, u"org.kde.KWin.InputDeviceManager"_s, QDBusConnection::sessionBus());
        const QStringList devices = manager.property("devicesSysNames").toStringList();
        for (const QString &sysName : devices) {
            auto device = std::make_unique<QDBusInterface>(kwin, devicesPath + u'/' + sysName, deviceInterface, QDBusConnection::sessionBus());
            if (device->isValid() && device->property("touchpad").toBool()) {
                m_device = std::move(device);
                break;
            }
        }
    }

    QVariant value(const char *name) const
    {
        return m_device ? m_device->property(name) : QVariant();
    }

    void set(const char *name, const QVariant &value)
    {
        if (!m_device) {
            return;
        }
        m_device->setProperty(name, value);
        // Read back: KWin keeps the old value when the device refuses.
        Q_EMIT changed();
    }

    std::unique_ptr<QDBusInterface> m_device;
};

K_PLUGIN_CLASS_WITH_JSON(TrackpadModule, "kcm_@DISTRO_ID@_trackpad.json")

#include "trackpadmodule.moc"
