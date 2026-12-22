/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "assistantpreferences.h"

#include <QSettings>
#include <QStringList>

namespace
{
constexpr auto appearanceKey = "Assistant/AppearanceMode";
const QStringList appearanceModes = {QStringLiteral("System"), QStringLiteral("Light"), QStringLiteral("Dark")};
}

AssistantPreferences::AssistantPreferences(QObject *parent)
    : QObject(parent)
{
    QSettings settings;
    const QString saved = settings.value(QLatin1String(appearanceKey), QStringLiteral("System")).toString();
    if (appearanceModes.contains(saved))
        m_appearanceMode = saved;
}

QString AssistantPreferences::appearanceMode() const
{
    return m_appearanceMode;
}

void AssistantPreferences::setAppearanceMode(const QString &mode)
{
    if (!appearanceModes.contains(mode) || mode == m_appearanceMode)
        return;
    m_appearanceMode = mode;
    QSettings settings;
    settings.setValue(QLatin1String(appearanceKey), mode);
    settings.sync();
    Q_EMIT appearanceModeChanged();
}
