/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>

// Ctrl+Backspace and Ctrl+Delete with text selected delete the selection, as
// on every other system. Qt 6.8's one line fields move the cursor by a word
// first, which gives up the selection, and then delete nothing: after
// Ctrl+A the text stayed and the cursor went to its start.
class WordDelete : public QObject
{
    Q_OBJECT

public:
    // One for the application, however many windows and engines it has.
    static void install();

    bool eventFilter(QObject *object, QEvent *event) override;

private:
    using QObject::QObject;
};
