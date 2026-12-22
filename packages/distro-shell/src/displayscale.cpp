/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "displayscale.h"

#include <KConfigGroup>
#include <KScreen/Config>
#include <KScreen/ConfigMonitor>
#include <KScreen/GetConfigOperation>
#include <KScreen/Mode>
#include <KScreen/Output>
#include <KScreen/SetConfigOperation>
#include <KSharedConfig>
#include <QDebug>

#include <algorithm>
#include <array>
#include <cmath>

using namespace Qt::StringLiterals;

namespace
{
KConfigGroup displayGroup()
{
    return KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s)->group(u"Display"_s);
}
}

DisplayScale::DisplayScale(QObject *parent)
    : QObject(parent)
{
    auto *operation = new KScreen::GetConfigOperation(KScreen::GetConfigOperation::NoOptions, this);
    connect(operation, &KScreen::ConfigOperation::finished, this, [this](KScreen::ConfigOperation *op) {
        if (op->hasError()) {
            qWarning() << "display scale: no screen configuration:" << op->errorString();
            return;
        }
        m_config = op->config();
        KScreen::ConfigMonitor::instance()->addConfig(m_config);
        connect(m_config.data(), &KScreen::Config::outputAdded, this, &DisplayScale::apply);
        apply();
    });
}

// The density rule of KWin 6.3 (OutputConfigurationStore::chooseScale):
// 96 DPI is 100% on a monitor, 125 DPI on a laptop panel, and at least 800
// logical pixels stay in each direction. The result is rounded to the
// nearest step of the Settings page, the smaller one on a tie.
qreal DisplayScale::defaultScale(const QSize &pixelSize, const QSize &physicalSizeMm, bool internal)
{
    // A display under 3 mm reports a wrong size.
    if (physicalSizeMm.width() < 3 || physicalSizeMm.height() < 3 || pixelSize.isEmpty()) {
        return 1.0;
    }
    const qreal targetDpi = internal ? 125.0 : 96.0;
    const qreal minLogical = 800.0;
    const auto axis = [&](int pixels, int millimetres) {
        const qreal dpi = pixels / (millimetres / 25.4);
        const qreal maxScale = std::clamp(pixels / minLogical, 1.0, 3.0);
        return std::pair{std::clamp(dpi / targetDpi, 1.0, maxScale), maxScale};
    };
    const auto [scaleX, maxX] = axis(pixelSize.width(), physicalSizeMm.width());
    const auto [scaleY, maxY] = axis(pixelSize.height(), physicalSizeMm.height());
    const qreal scale = std::min(scaleX, scaleY);
    const qreal maxScale = std::min(maxX, maxY);

    static constexpr std::array steps{1.0, 1.25, 1.5, 2.0};
    qreal best = 1.0;
    for (const qreal step : steps) {
        if (step <= maxScale + 0.001 && std::abs(step - scale) < std::abs(best - scale) - 0.001) {
            best = step;
        }
    }
    return best;
}

void DisplayScale::apply()
{
    if (!m_config) {
        return;
    }
    KConfigGroup group = displayGroup();
    QStringList done = group.readEntry("ScaledOutputs", QStringList());
    bool changed = false;
    for (const KScreen::OutputPtr &output : m_config->outputs()) {
        if (!output->isConnected() || !output->isEnabled() || !output->currentMode()) {
            continue;
        }
        // The EDID hash names the display itself, whichever port it uses.
        const QString id = output->hashMd5();
        if (done.contains(id)) {
            continue;
        }
        done.append(id);
        const qreal scale = defaultScale(output->currentMode()->size(), output->sizeMm(), output->type() == KScreen::Output::Panel);
        qInfo() << "display scale:" << output->name() << output->currentMode()->size() << output->sizeMm() << "mm ->" << scale;
        if (!qFuzzyCompare(output->scale(), scale)) {
            output->setScale(scale);
            changed = true;
        }
    }
    group.writeEntry("ScaledOutputs", done);
    group.sync();
    if (changed) {
        new KScreen::SetConfigOperation(m_config, this);
    }
}
