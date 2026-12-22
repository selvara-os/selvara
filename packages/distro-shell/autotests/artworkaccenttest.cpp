/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "artworkaccent.h"

#include <QPainter>
#include <QtTest>

class ArtworkAccentTest : public QObject
{
    Q_OBJECT

    static QImage cover(const QColor &ground, const QColor &subject = QColor())
    {
        QImage image(48, 48, QImage::Format_ARGB32);
        image.fill(ground);
        if (subject.isValid()) {
            QPainter painter(&image);
            painter.fillRect(16, 16, 16, 16, subject);
        }
        return image;
    }

private Q_SLOTS:
    void aDarkCoverKeepsItsHue()
    {
        const auto color = ArtworkAccent::dominantColor(cover(QColor(70, 10, 20)));
        QVERIFY(color.has_value());
        QVERIFY(ArtworkAccent::usable(*color));
        QVERIFY(color->hsvHue() > 330 || color->hsvHue() < 20);
    }

    void aBrightSubjectBeatsAMurkyGround()
    {
        const auto color = ArtworkAccent::dominantColor(cover(QColor(80, 75, 55), QColor(20, 150, 240)));
        QVERIFY(color.has_value());
        QVERIFY(color->hsvHue() > 190 && color->hsvHue() < 230);
    }

    void aGreyCoverHasNone()
    {
        QVERIFY(!ArtworkAccent::dominantColor(cover(QColor(120, 120, 122))).has_value());
        QVERIFY(!ArtworkAccent::dominantColor(cover(Qt::black)).has_value());
        QVERIFY(!ArtworkAccent::dominantColor(QImage()).has_value());
    }
};

QTEST_MAIN(ArtworkAccentTest)
#include "artworkaccenttest.moc"
