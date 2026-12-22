/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QString>

class AssistantPreferences final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString appearanceMode READ appearanceMode WRITE setAppearanceMode NOTIFY appearanceModeChanged)

public:
    explicit AssistantPreferences(QObject *parent = nullptr);

    QString appearanceMode() const;
    void setAppearanceMode(const QString &mode);

Q_SIGNALS:
    void appearanceModeChanged();

private:
    QString m_appearanceMode = QStringLiteral("System");
};
