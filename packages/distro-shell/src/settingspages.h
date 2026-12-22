/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QByteArray>
#include <QList>
#include <QString>
#include <QStringList>

// A page of @DISTRO_NAME@ Settings, as Search finds it (ADR-0437).
struct SettingsPage {
    // The module's id, "kcm_...": what the Settings application opens.
    QString id;
    // The name in the user's language and the English one.
    QString name;
    QString englishName;
    // The monochrome symbol of the sidebar.
    QString symbol;
    // Words that find the page besides its name (the module's keywords,
    // its description).
    QStringList keywords;
    bool hidden = false;
};

namespace SettingsPages
{
// The table Settings installs (pages.tsv, one "id TAB name TAB symbol TAB
// hidden" a line); names are the English ones.
QList<SettingsPage> parse(const QByteArray &table);

// How well a page answers what was typed: 0 for not at all, up to 1 for
// its name typed in full. A name that starts with it, a word of the name,
// a part of the name, then the keywords, in that order.
qreal score(const SettingsPage &page, const QString &typed);
}
