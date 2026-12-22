/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "displaylayout.h"

#include <KConfigGroup>
#include <KConfigWatcher>
#include <KLocalizedString>
#include <KQuickConfigModule>
#include <KPluginFactory>
#include <KSharedConfig>

#include <KScreen/Config>
#include <KScreen/ConfigMonitor>
#include <KScreen/GetConfigOperation>
#include <KScreen/Mode>
#include <KScreen/Output>
#include <KScreen/SetConfigOperation>

#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QPoint>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <algorithm>

using namespace Qt::StringLiterals;

// Settings > Displays (Nightly 3 item 13): the screens of this computer as
// our own page instead of KDE's. It reads and writes the screen
// configuration through the screen library the session itself uses
// (KScreen): the resolution and refresh rate of each display, its scale,
// its orientation, which one is the main one, and where each sits. A change
// that can leave nothing on screen (resolution, refresh rate, orientation,
// arrangement, main display) is applied at once and taken back by itself
// after 15 seconds unless the person keeps it. The brightness of a display
// and Night Light are applied at once.
class DisplaysModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool ready READ ready NOTIFY outputsChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY outputsChanged)
    Q_PROPERTY(QVariantList outputs READ outputs NOTIFY outputsChanged)
    Q_PROPERTY(QVariantList arrangement READ arrangement NOTIFY outputsChanged)
    Q_PROPERTY(QVariantMap arrangementBounds READ arrangementBounds NOTIFY outputsChanged)
    Q_PROPERTY(QVariantList scaleChoices READ scaleChoices CONSTANT)
    Q_PROPERTY(QStringList rotationNames READ rotationNames CONSTANT)
    Q_PROPERTY(bool countdownVisible READ countdownVisible NOTIFY countdownChanged)
    Q_PROPERTY(int countdownSeconds READ countdownSeconds NOTIFY countdownChanged)
    Q_PROPERTY(int countdownTotal READ countdownTotal CONSTANT)
    Q_PROPERTY(bool nightLightAvailable READ nightLightAvailable NOTIFY nightLightChanged)
    Q_PROPERTY(bool nightLightOn READ nightLightOn WRITE setNightLightOn NOTIFY nightLightChanged)
    Q_PROPERTY(int nightLightWarmth READ nightLightWarmth WRITE setNightLightWarmth NOTIFY nightLightChanged)
    Q_PROPERTY(QString nightLightTemperature READ nightLightTemperature NOTIFY nightLightChanged)
    Q_PROPERTY(bool legacyAppsScaledBySystem READ legacyAppsScaledBySystem WRITE setLegacyAppsScaledBySystem NOTIFY legacyAppsChanged)

public:
    explicit DisplaysModule(QObject *parent, const KPluginMetaData &data);
    ~DisplaysModule() override;

    bool ready() const;
    QString errorString() const;
    QVariantList outputs() const;
    QVariantList arrangement() const;
    QVariantMap arrangementBounds() const;
    QVariantList scaleChoices() const;
    QStringList rotationNames() const;
    bool countdownVisible() const;
    int countdownSeconds() const;
    int countdownTotal() const;

    bool nightLightAvailable() const;
    bool nightLightOn() const;
    void setNightLightOn(bool on);
    int nightLightWarmth() const;
    void setNightLightWarmth(int warmth);
    QString nightLightTemperature() const;

    bool legacyAppsScaledBySystem() const;
    void setLegacyAppsScaledBySystem(bool system);

    // Asked for again when the page opens.
    Q_INVOKABLE void reload();

    // A change of the screens, each applied at once with the countdown.
    Q_INVOKABLE void setResolution(int outputId, int index);
    Q_INVOKABLE void setRefreshRate(int outputId, int index);
    Q_INVOKABLE void setScale(int outputId, int percent);
    Q_INVOKABLE void setRotation(int outputId, int index);
    Q_INVOKABLE void setEnabled(int outputId, bool enabled);
    Q_INVOKABLE void setPrimary(int outputId);
    // The display was moved by dx, dy logical pixels with the arrow keys.
    Q_INVOKABLE void moveOutput(int outputId, int dx, int dy);
    // The display was dragged by dx, dy logical pixels with the pointer and
    // let go; it sticks to the edges within `tolerance` logical pixels (what
    // a few pixels of the preview are) and never stays on top of another.
    // False when it stays where it was.
    Q_INVOKABLE bool dragOutput(int outputId, int dx, int dy, int tolerance);

    // Brightness is safe: it never leaves the page unreadable, so it is
    // applied without the countdown, once the slider rests.
    Q_INVOKABLE void setBrightness(int outputId, int percent);

    Q_INVOKABLE void keep();
    Q_INVOKABLE void revert();

Q_SIGNALS:
    void outputsChanged();
    void countdownChanged();
    void nightLightChanged();
    void legacyAppsChanged();

private:
    void loadConfig(bool first);
    void reportError(const QString &error);
    void applyConfig(const KScreen::ConfigPtr &config, bool guarded);
    void startCountdown();
    void stopCountdown();
    void revertNow();
    void applyBrightness();
    void writeNightLight();
    void watchNightLight();
    KScreen::OutputPtr outputById(const KScreen::ConfigPtr &config, int id) const;
    void updateCache();

    KScreen::ConfigPtr m_config;
    // The screens as they were before this run of changes, put back when
    // the countdown ends.
    KScreen::ConfigPtr m_keptConfig;
    QVariantList m_outputs;
    QVariantList m_arrangement;
    QVariantMap m_arrangementBounds;
    QString m_error;
    bool m_ready = false;
    bool m_monitoring = false;
    bool m_applying = false;

    QTimer m_countdown;
    int m_remaining = 0;

    QTimer m_brightnessTimer;
    int m_brightnessOutput = -1;
    double m_brightnessValue = 1.0;

    bool m_nightLightOn = false;
    int m_nightLightWarmth = 0;
};

namespace
{
const int countdownLength = 15;
// A dragged display sticks to the edge of another within this many
// pixels of the arrangement (a few pixels of the drawn preview).
const int snapTolerance = 24;

QList<DisplayLayout::ModeEntry> modesOf(const KScreen::OutputPtr &output)
{
    QList<DisplayLayout::ModeEntry> modes;
    const KScreen::ModeList list = output->modes();
    for (auto it = list.constBegin(); it != list.constEnd(); ++it) {
        const KScreen::ModePtr mode = it.value();
        if (!mode) {
            continue;
        }
        modes.append({mode->id(), mode->size(), mode->refreshRate()});
    }
    std::sort(modes.begin(), modes.end(), [](const DisplayLayout::ModeEntry &a, const DisplayLayout::ModeEntry &b) {
        return a.id < b.id;
    });
    return modes;
}

// The size a display takes in the arrangement, after its rotation and its
// scale.
QRect logicalRect(const KScreen::OutputPtr &output)
{
    QSize size = output->enforcedModeSize();
    if (!output->isHorizontal()) {
        size.transpose();
    }
    const double scale = output->scale() > 0.1 ? output->scale() : 1.0;
    return QRect(output->pos(), QSize(qCeil(size.width() / scale), qCeil(size.height() / scale)));
}

QList<KScreen::OutputPtr> enabledOutputs(const KScreen::ConfigPtr &config)
{
    QList<KScreen::OutputPtr> enabled;
    const KScreen::OutputList outputs = config->outputs();
    for (auto it = outputs.constBegin(); it != outputs.constEnd(); ++it) {
        if (it.value()->isConnected() && it.value()->isEnabled()) {
            enabled.append(it.value());
        }
    }
    std::sort(enabled.begin(), enabled.end(), [](const KScreen::OutputPtr &a, const KScreen::OutputPtr &b) {
        return a->priority() < b->priority();
    });
    return enabled;
}

// Two displays may not show the same pixels. When a resolution, a scale or
// an orientation makes them overlap, they are lined up side by side again,
// in the order the session puts them.
void separateOverlapping(const KScreen::ConfigPtr &config)
{
    const QList<KScreen::OutputPtr> outputs = enabledOutputs(config);
    QList<QRect> rects;
    for (const KScreen::OutputPtr &output : outputs) {
        rects.append(logicalRect(output));
    }
    bool overlap = false;
    for (int i = 0; i < rects.size() && !overlap; ++i) {
        for (int j = i + 1; j < rects.size(); ++j) {
            if (rects.at(i).intersects(rects.at(j))) {
                overlap = true;
                break;
            }
        }
    }
    if (!overlap) {
        return;
    }
    int x = 0;
    for (const KScreen::OutputPtr &output : outputs) {
        output->setPos(QPoint(x, 0));
        x += logicalRect(output).width();
    }
}

void reconfigureKWin()
{
    QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/KWin"_s, u"org.kde.KWin"_s, u"reconfigure"_s));
}
}

DisplaysModule::DisplaysModule(QObject *parent, const KPluginMetaData &data)
    : KQuickConfigModule(parent, data)
{
    setButtons(NoAdditionalButton);

    m_countdown.setInterval(1000);
    connect(&m_countdown, &QTimer::timeout, this, [this] {
        --m_remaining;
        if (m_remaining <= 0) {
            revertNow();
        } else {
            Q_EMIT countdownChanged();
        }
    });

    m_brightnessTimer.setSingleShot(true);
    m_brightnessTimer.setInterval(120);
    connect(&m_brightnessTimer, &QTimer::timeout, this, &DisplaysModule::applyBrightness);

    watchNightLight();
    reload();
}

DisplaysModule::~DisplaysModule()
{
    // The page was closed while the countdown ran: the screens go back to
    // what they were, without leaving the person in front of a display that
    // shows nothing.
    if (m_countdown.isActive() && m_keptConfig) {
        m_countdown.stop();
        auto operation = new KScreen::SetConfigOperation(m_keptConfig, nullptr);
        operation->exec();
        delete operation;
    }
}

bool DisplaysModule::ready() const
{
    return m_ready;
}

QString DisplaysModule::errorString() const
{
    return m_error;
}

QVariantList DisplaysModule::outputs() const
{
    return m_outputs;
}

QVariantList DisplaysModule::arrangement() const
{
    return m_arrangement;
}

QVariantMap DisplaysModule::arrangementBounds() const
{
    return m_arrangementBounds;
}

QVariantList DisplaysModule::scaleChoices() const
{
    QVariantList choices;
    for (const int percent : DisplayLayout::scalePercents) {
        choices.append(percent);
    }
    return choices;
}

QStringList DisplaysModule::rotationNames() const
{
    return {i18nc("@item:inlistbox display orientation", "Landscape"),
            i18nc("@item:inlistbox display orientation", "Portrait, turned left"),
            i18nc("@item:inlistbox display orientation", "Landscape, upside down"),
            i18nc("@item:inlistbox display orientation", "Portrait, turned right")};
}

bool DisplaysModule::countdownVisible() const
{
    return m_countdown.isActive();
}

int DisplaysModule::countdownSeconds() const
{
    return qMax(0, m_remaining);
}

int DisplaysModule::countdownTotal() const
{
    return countdownLength;
}

bool DisplaysModule::nightLightAvailable() const
{
    QDBusInterface nightLight(u"org.kde.KWin"_s, u"/org/kde/KWin/NightLight"_s, u"org.kde.KWin.NightLight"_s, QDBusConnection::sessionBus());
    if (!nightLight.isValid()) {
        return false;
    }
    return nightLight.property("available").toBool();
}

bool DisplaysModule::nightLightOn() const
{
    return m_nightLightOn;
}

void DisplaysModule::setNightLightOn(bool on)
{
    if (on == m_nightLightOn) {
        return;
    }
    m_nightLightOn = on;
    // KWin keeps Night Light in kwinrc [NightColor] (verified in the source
    // of kwin 6.3.6, nightlightsettings.kcfg).
    KConfigGroup group = KSharedConfig::openConfig(u"kwinrc"_s)->group(u"NightColor"_s);
    group.writeEntry("Active", on, KConfig::Notify);
    group.sync();
    reconfigureKWin();
    Q_EMIT nightLightChanged();
}

int DisplaysModule::nightLightWarmth() const
{
    return m_nightLightWarmth;
}

void DisplaysModule::setNightLightWarmth(int warmth)
{
    const int clamped = std::clamp(warmth, 0, 100);
    if (clamped == m_nightLightWarmth) {
        return;
    }
    m_nightLightWarmth = clamped;
    KConfigGroup group = KSharedConfig::openConfig(u"kwinrc"_s)->group(u"NightColor"_s);
    group.writeEntry("NightTemperature", DisplayLayout::temperatureForWarmth(clamped), KConfig::Notify);
    group.sync();
    reconfigureKWin();
    Q_EMIT nightLightChanged();
}

QString DisplaysModule::nightLightTemperature() const
{
    return DisplayLayout::temperatureText(DisplayLayout::temperatureForWarmth(m_nightLightWarmth));
}

bool DisplaysModule::legacyAppsScaledBySystem() const
{
    return KSharedConfig::openConfig()->group(u"KScreen"_s).readEntry("XwaylandClientsScale", true);
}

void DisplaysModule::setLegacyAppsScaledBySystem(bool system)
{
    if (system == legacyAppsScaledBySystem()) {
        return;
    }
    KSharedConfig::openConfig()->group(u"KScreen"_s).writeEntry("XwaylandClientsScale", system, KConfig::Notify);
    KSharedConfig::openConfig()->sync();
    reconfigureKWin();
    Q_EMIT legacyAppsChanged();
}

void DisplaysModule::watchNightLight()
{
    auto watcher = KConfigWatcher::create(KSharedConfig::openConfig(u"kwinrc"_s));
    connect(watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() != u"NightColor"_s) {
            return;
        }
        m_nightLightOn = group.readEntry("Active", false);
        m_nightLightWarmth = DisplayLayout::warmthForTemperature(group.readEntry("NightTemperature", 4500));
        Q_EMIT nightLightChanged();
    });
    m_nightLightOn = KSharedConfig::openConfig(u"kwinrc"_s)->group(u"NightColor"_s).readEntry("Active", false);
    m_nightLightWarmth =
        DisplayLayout::warmthForTemperature(KSharedConfig::openConfig(u"kwinrc"_s)->group(u"NightColor"_s).readEntry("NightTemperature", 4500));
}

void DisplaysModule::reload()
{
    auto operation = new KScreen::GetConfigOperation(KScreen::ConfigOperation::NoEDID, this);
    connect(operation, &KScreen::ConfigOperation::finished, this, [this, operation] {
        operation->deleteLater();
        if (operation->hasError()) {
            reportError(operation->errorString());
            return;
        }
        m_config = operation->config();
        m_ready = m_config != nullptr;
        m_error.clear();
        if (!m_ready) {
            reportError(i18n("The screens of this computer cannot be read in this session."));
            return;
        }
        if (!m_monitoring) {
            m_monitoring = true;
            KScreen::ConfigMonitor::instance()->addConfig(m_config);
            connect(KScreen::ConfigMonitor::instance(), &KScreen::ConfigMonitor::configurationChanged, this, [this] {
                if (!m_applying) {
                    reload();
                }
            });
        }
        updateCache();
        Q_EMIT outputsChanged();
    });
}

void DisplaysModule::reportError(const QString &error)
{
    m_error = error;
    Q_EMIT outputsChanged();
}

KScreen::OutputPtr DisplaysModule::outputById(const KScreen::ConfigPtr &config, int id) const
{
    if (!config) {
        return nullptr;
    }
    return config->output(id);
}

void DisplaysModule::updateCache()
{
    m_outputs.clear();
    m_arrangement.clear();
    m_arrangementBounds.clear();
    if (!m_config) {
        return;
    }

    const KScreen::OutputList all = m_config->outputs();
    for (auto it = all.constBegin(); it != all.constEnd(); ++it) {
        const KScreen::OutputPtr output = it.value();
        if (!output->isConnected()) {
            continue;
        }
        const QList<DisplayLayout::ModeEntry> modes = modesOf(output);
        const QList<QSize> sizes = DisplayLayout::sizesDescending(modes);
        const KScreen::ModePtr current = output->currentMode();

        QVariantList sizeLabels;
        for (const QSize &size : sizes) {
            sizeLabels.append(DisplayLayout::resolutionText(size));
        }
        const QSize currentSize = current ? current->size() : output->enforcedModeSize();
        QVariantList refreshLabels;
        int refreshIndex = 0;
        const QList<DisplayLayout::ModeEntry> sameSize = DisplayLayout::modesOfSize(modes, currentSize);
        for (int i = 0; i < sameSize.size(); ++i) {
            refreshLabels.append(DisplayLayout::refreshText(sameSize.at(i).refresh));
            if (current && sameSize.at(i).id == current->id()) {
                refreshIndex = i;
            }
        }

        const bool brightness = output->capabilities().testFlag(KScreen::Output::Capability::BrightnessControl);
        const QString model = output->model().isEmpty() ? output->name() : output->model();

        m_outputs.append(QVariantMap{
            {u"id"_s, output->id()},
            {u"name"_s, output->name()},
            {u"model"_s, model},
            {u"enabled"_s, output->isEnabled()},
            {u"primary"_s, output->priority() == 1},
            {u"resolutions"_s, sizeLabels},
            {u"resolutionIndex"_s, sizes.isEmpty() ? 0 : DisplayLayout::indexOfSize(sizes, currentSize)},
            {u"refreshes"_s, refreshLabels},
            {u"refreshIndex"_s, refreshIndex},
            {u"scale"_s, DisplayLayout::percentForScale(output->scale() > 0.1 ? output->scale() : 1.0)},
            {u"rotation"_s, DisplayLayout::rotationIndex(static_cast<int>(output->rotation()))},
            {u"brightnessAvailable"_s, brightness},
            {u"brightness"_s, qRound((output->brightness() > 0 ? output->brightness() : 1.0) * 100)},
            {u"label"_s, model},
        });
    }

    // The arrangement shows the displays that are on.
    const QList<KScreen::OutputPtr> enabled = enabledOutputs(m_config);
    QList<QRect> rects;
    for (const KScreen::OutputPtr &output : enabled) {
        rects.append(logicalRect(output));
    }
    const QRect bounds = DisplayLayout::bounds(rects);
    m_arrangementBounds = QVariantMap{
        {u"x"_s, bounds.x()},
        {u"y"_s, bounds.y()},
        {u"width"_s, bounds.width()},
        {u"height"_s, bounds.height()},
    };
    for (const KScreen::OutputPtr &output : enabled) {
        const QRect rect = logicalRect(output);
        m_arrangement.append(QVariantMap{
            {u"id"_s, output->id()},
            {u"label"_s, output->model().isEmpty() ? output->name() : output->model()},
            {u"name"_s, output->name()},
            {u"x"_s, rect.x()},
            {u"y"_s, rect.y()},
            {u"width"_s, rect.width()},
            {u"height"_s, rect.height()},
            {u"primary"_s, output->priority() == 1},
        });
    }
}

void DisplaysModule::startCountdown()
{
    m_remaining = countdownLength;
    m_countdown.start();
    Q_EMIT countdownChanged();
}

void DisplaysModule::stopCountdown()
{
    if (!m_countdown.isActive()) {
        return;
    }
    m_countdown.stop();
    m_remaining = 0;
    Q_EMIT countdownChanged();
}

void DisplaysModule::keep()
{
    stopCountdown();
    m_keptConfig.clear();
}

void DisplaysModule::revert()
{
    revertNow();
}

void DisplaysModule::revertNow()
{
    stopCountdown();
    KScreen::ConfigPtr config = m_keptConfig;
    m_keptConfig.clear();
    if (!config) {
        return;
    }
    m_applying = true;
    auto operation = new KScreen::SetConfigOperation(config, this);
    connect(operation, &KScreen::ConfigOperation::finished, this, [this, operation] {
        operation->deleteLater();
        m_applying = false;
        if (operation->hasError()) {
            reportError(operation->errorString());
            return;
        }
        m_config = operation->config();
        updateCache();
        Q_EMIT outputsChanged();
    });
}

void DisplaysModule::applyConfig(const KScreen::ConfigPtr &config, bool guarded)
{
    if (!config) {
        return;
    }
    if (!KScreen::Config::canBeApplied(config)) {
        reportError(i18n("These display settings cannot be used. Nothing was changed."));
        return;
    }
    if (guarded && !m_countdown.isActive()) {
        m_keptConfig = m_config ? m_config->clone() : KScreen::ConfigPtr();
    }
    m_applying = true;
    auto operation = new KScreen::SetConfigOperation(config, this);
    connect(operation, &KScreen::ConfigOperation::finished, this, [this, operation, guarded] {
        operation->deleteLater();
        m_applying = false;
        if (operation->hasError()) {
            reportError(operation->errorString());
            return;
        }
        m_config = operation->config();
        m_error.clear();
        updateCache();
        Q_EMIT outputsChanged();
        if (guarded) {
            startCountdown();
        }
    });
}

void DisplaysModule::setResolution(int outputId, int index)
{
    if (!m_config) {
        return;
    }
    KScreen::ConfigPtr config = m_config->clone();
    const KScreen::OutputPtr output = outputById(config, outputId);
    if (!output) {
        return;
    }
    const QList<DisplayLayout::ModeEntry> modes = modesOf(output);
    const QList<QSize> sizes = DisplayLayout::sizesDescending(modes);
    if (index < 0 || index >= sizes.size()) {
        return;
    }
    const QList<DisplayLayout::ModeEntry> sameSize = DisplayLayout::modesOfSize(modes, sizes.at(index));
    if (sameSize.isEmpty()) {
        return;
    }
    // The refresh rate stays as close to the one in use as the new size
    // allows.
    const KScreen::ModePtr current = output->currentMode();
    const float wanted = current ? current->refreshRate() : 60;
    DisplayLayout::ModeEntry best = sameSize.first();
    float bestDistance = -1;
    for (const DisplayLayout::ModeEntry &mode : sameSize) {
        const float distance = qAbs(mode.refresh - wanted);
        if (bestDistance < 0 || distance < bestDistance) {
            best = mode;
            bestDistance = distance;
        }
    }
    output->setCurrentModeId(best.id);
    separateOverlapping(config);
    applyConfig(config, true);
}

void DisplaysModule::setRefreshRate(int outputId, int index)
{
    if (!m_config) {
        return;
    }
    KScreen::ConfigPtr config = m_config->clone();
    const KScreen::OutputPtr output = outputById(config, outputId);
    if (!output) {
        return;
    }
    const KScreen::ModePtr current = output->currentMode();
    if (!current) {
        return;
    }
    const QList<DisplayLayout::ModeEntry> sameSize = DisplayLayout::modesOfSize(modesOf(output), current->size());
    if (index < 0 || index >= sameSize.size()) {
        return;
    }
    output->setCurrentModeId(sameSize.at(index).id);
    applyConfig(config, true);
}

void DisplaysModule::setScale(int outputId, int percent)
{
    if (!m_config) {
        return;
    }
    KScreen::ConfigPtr config = m_config->clone();
    const KScreen::OutputPtr output = outputById(config, outputId);
    if (!output) {
        return;
    }
    output->setScale(DisplayLayout::scaleForPercent(percent));
    separateOverlapping(config);
    applyConfig(config, true);
}

void DisplaysModule::setRotation(int outputId, int index)
{
    if (!m_config) {
        return;
    }
    KScreen::ConfigPtr config = m_config->clone();
    const KScreen::OutputPtr output = outputById(config, outputId);
    if (!output) {
        return;
    }
    output->setRotation(static_cast<KScreen::Output::Rotation>(DisplayLayout::rotationFlag(index)));
    separateOverlapping(config);
    applyConfig(config, true);
}

void DisplaysModule::setEnabled(int outputId, bool enabled)
{
    if (!m_config) {
        return;
    }
    KScreen::ConfigPtr config = m_config->clone();
    const KScreen::OutputPtr output = outputById(config, outputId);
    if (!output) {
        return;
    }
    if (!enabled) {
        int on = 0;
        const KScreen::OutputList all = config->outputs();
        for (auto it = all.constBegin(); it != all.constEnd(); ++it) {
            if (it.value()->isConnected() && it.value()->isEnabled() && it.value()->id() != outputId) {
                ++on;
            }
        }
        if (on == 0) {
            reportError(i18n("At least one display has to stay on."));
            return;
        }
        output->setEnabled(false);
    } else {
        output->setEnabled(true);
        output->setPos(QPoint(logicalRect(output).x(), 0));
        separateOverlapping(config);
    }
    applyConfig(config, true);
}

void DisplaysModule::setPrimary(int outputId)
{
    if (!m_config) {
        return;
    }
    KScreen::ConfigPtr config = m_config->clone();
    const KScreen::OutputPtr output = outputById(config, outputId);
    if (!output) {
        return;
    }
    config->setPrimaryOutput(output);
    applyConfig(config, false);
}

void DisplaysModule::moveOutput(int outputId, int dx, int dy)
{
    if (!m_config || (dx == 0 && dy == 0)) {
        return;
    }
    KScreen::ConfigPtr config = m_config->clone();
    const KScreen::OutputPtr output = outputById(config, outputId);
    if (!output) {
        return;
    }
    const QRect current = logicalRect(output);
    QList<QRect> others;
    const QList<KScreen::OutputPtr> enabled = enabledOutputs(config);
    for (const KScreen::OutputPtr &other : enabled) {
        if (other->id() != outputId) {
            others.append(logicalRect(other));
        }
    }
    QRect wanted = current;
    wanted.moveTo(DisplayLayout::steppedPosition(current, dx, dy, others, snapTolerance));
    if (DisplayLayout::overlaps(wanted, others)) {
        // Displays may not show the same pixels: the move is ignored.
        return;
    }
    output->setPos(wanted.topLeft());
    applyConfig(config, true);
}

bool DisplaysModule::dragOutput(int outputId, int dx, int dy, int tolerance)
{
    if (!m_config || (dx == 0 && dy == 0)) {
        return false;
    }
    KScreen::ConfigPtr config = m_config->clone();
    const KScreen::OutputPtr output = outputById(config, outputId);
    if (!output) {
        return false;
    }
    const QRect current = logicalRect(output);
    QList<QRect> others;
    const QList<KScreen::OutputPtr> enabled = enabledOutputs(config);
    for (const KScreen::OutputPtr &other : enabled) {
        if (other->id() != outputId) {
            others.append(logicalRect(other));
        }
    }
    QRect wanted = current.translated(dx, dy);
    wanted.moveTo(DisplayLayout::placedPosition(wanted, others, std::max(snapTolerance, tolerance)));
    if (wanted.topLeft() == current.topLeft() || DisplayLayout::overlaps(wanted, others)) {
        // Nowhere to go: the preview puts the tile back where it was.
        return false;
    }
    output->setPos(wanted.topLeft());
    applyConfig(config, true);
    return true;
}

void DisplaysModule::setBrightness(int outputId, int percent)
{
    m_brightnessOutput = outputId;
    m_brightnessValue = std::clamp(percent, 1, 100) / 100.0;
    m_brightnessTimer.start();
}

void DisplaysModule::applyBrightness()
{
    if (!m_config || m_brightnessOutput < 0) {
        return;
    }
    KScreen::ConfigPtr config = m_config->clone();
    const KScreen::OutputPtr output = outputById(config, m_brightnessOutput);
    if (!output) {
        return;
    }
    output->setBrightness(m_brightnessValue);
    applyConfig(config, false);
}

K_PLUGIN_CLASS_WITH_JSON(DisplaysModule, "kcm_@DISTRO_ID@_displays.json")

#include "displaysmodule.moc"
