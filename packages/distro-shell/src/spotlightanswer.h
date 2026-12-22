/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QList>
#include <QString>

// One instant answer of Search.
struct SpotlightAnswer {
    struct Alternative {
        QString text;
        QString copy;
        bool operator==(const Alternative &) const = default;
    };
    // The big line, and what goes to the clipboard.
    QString result;
    QString copy;
    // The kind of answer and how the text was read.
    QString title;
    QString detail;
    QList<Alternative> alternatives;

    bool isValid() const
    {
        return !result.isEmpty();
    }
};
