/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QString>

class AssistantMarkdown final : public QObject
{
    Q_OBJECT

public:
    using QObject::QObject;

    Q_INVOKABLE QString safeHtml(const QString &markdown) const;
    Q_INVOKABLE QString safeHtmlStyled(const QString &markdown,
                                       const QString &textColor,
                                       const QString &mutedColor,
                                       const QString &surfaceColor,
                                       const QString &borderColor,
                                       const QString &monoFamily) const;
};
