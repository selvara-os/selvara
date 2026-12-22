/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QUrl>

// How light the strip of a picture is that a surface shows behind it (the
// top bar over the wallpaper), measured on Qt's thread pool so the main
// thread never reads the file (ADR-0172). The picture is blurred as the
// surface shows it; darkest and brightest are the 5th and 95th percentile
// of the strip's relative luminance (0 to 1), so a busy picture counts by
// its extremes, not by its average.
class BackdropBand : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QUrl source READ source WRITE setSource NOTIFY inputChanged)
    Q_PROPERTY(int radius READ radius WRITE setRadius NOTIFY inputChanged)
    // The strip: from the top of the picture, this fraction of its height.
    Q_PROPERTY(qreal band READ band WRITE setBand NOTIFY inputChanged)
    Q_PROPERTY(qreal darkest READ darkest NOTIFY measured)
    Q_PROPERTY(qreal brightest READ brightest NOTIFY measured)
    Q_PROPERTY(bool ready READ ready NOTIFY measured)

public:
    using QObject::QObject;

    QUrl source() const;
    void setSource(const QUrl &source);
    int radius() const;
    void setRadius(int radius);
    qreal band() const;
    void setBand(qreal band);
    qreal darkest() const;
    qreal brightest() const;
    bool ready() const;

Q_SIGNALS:
    void inputChanged();
    void measured();

private:
    void measure();

    QUrl m_source;
    int m_radius = 0;
    qreal m_band = 0.03;
    qreal m_darkest = 0;
    qreal m_brightest = 0;
    bool m_ready = false;
    int m_generation = 0;
};
