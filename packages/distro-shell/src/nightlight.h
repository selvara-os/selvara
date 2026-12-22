/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigWatcher>

#include <QObject>

// KWin's Night Light for the Control Center (docs/beta1-spec.md 8.2):
// on or off, as the Night Light page of Settings sets it (kwinrc
// [NightColor] Active). Off by default (ADR-0243); its schedule follows
// the sun at the time zone's coordinates (ADR-0365).
class NightLight : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool on READ isOn WRITE setOn NOTIFY onChanged)

public:
    explicit NightLight(QObject *parent = nullptr);

    bool isOn() const;
    void setOn(bool on);

Q_SIGNALS:
    void onChanged();

private:
    KConfigWatcher::Ptr m_watcher;
};
