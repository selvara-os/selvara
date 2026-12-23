/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "worddelete.h"

#include <QCoreApplication>
#include <QKeyEvent>
#include <QVariant>

void WordDelete::install()
{
    static bool installed = false;
    if (installed || !QCoreApplication::instance()) {
        return;
    }
    installed = true;
    QCoreApplication::instance()->installEventFilter(new WordDelete(QCoreApplication::instance()));
}

bool WordDelete::eventFilter(QObject *object, QEvent *event)
{
    if (event->type() != QEvent::KeyPress) {
        return false;
    }
    const auto key = static_cast<QKeyEvent *>(event);
    if (!key->matches(QKeySequence::DeleteStartOfWord) && !key->matches(QKeySequence::DeleteEndOfWord)) {
        return false;
    }
    // Any text field, of Qt Quick or of widgets: both have these properties.
    // A password field gives its dots as the selected text.
    if (object->property("selectedText").toString().isEmpty() || object->property("readOnly").toBool()) {
        return false;
    }
    QKeyEvent remove(QEvent::KeyPress, Qt::Key_Backspace, Qt::NoModifier, QString(), key->isAutoRepeat());
    QCoreApplication::sendEvent(object, &remove);
    event->setAccepted(remove.isAccepted());
    return true;
}
