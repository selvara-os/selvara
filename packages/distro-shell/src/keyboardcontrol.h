/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>

// The Control Center's tile for the on-screen keyboard, which is its own
// program (distro-keyboard): started when first wanted, asked over D-Bus
// while it runs.
class KeyboardControl : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(bool shown READ shown NOTIFY shownChanged)

public:
    explicit KeyboardControl(QObject *parent = nullptr);

    bool available() const;
    bool shown() const;
    Q_INVOKABLE void toggle();

Q_SIGNALS:
    void shownChanged();

private Q_SLOTS:
    void setShown(bool shown);

private:
    bool m_shown = false;
};
