/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QElapsedTimer>
#include <QMetaObject>
#include <QObject>
#include <QTimer>
#include <QVariantList>

#include "mixerrows.h"

class AppAudio;

// The applications of the Control Center's app volume page (ADR-0935): the
// rows of MixerRows over the streams AppAudio knows. It reads AppAudio, and
// keeps a timer, only while active (the page is on screen); otherwise it
// holds nothing and does nothing.
class AppMixer : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    // Maps with "appId", "name", "icon" and "available" (false while the row stays
    // after its sound has gone).
    Q_PROPERTY(QVariantList rows READ rows NOTIFY rowsChanged)

public:
    explicit AppMixer(AppAudio *audio, QObject *parent = nullptr);

    bool active() const
    {
        return m_active;
    }
    void setActive(bool active);
    QVariantList rows() const
    {
        return m_rows;
    }

Q_SIGNALS:
    void activeChanged();
    void rowsChanged();

private:
    void refresh();

    AppAudio *m_audio;
    MixerRows m_policy;
    QVariantList m_rows;
    QElapsedTimer m_clock;
    QTimer m_wake;
    QMetaObject::Connection m_connection;
    bool m_active = false;
};
