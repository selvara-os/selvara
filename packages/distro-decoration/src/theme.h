// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KConfigWatcher>
#include <KSharedConfig>

#include <QColor>
#include <QHash>
#include <QImage>
#include <QList>
#include <QObject>
#include <QString>

#include <memory>

namespace Selvara
{

/**
 * The colours of one variant of the decoration (theme.conf, written by
 * tools/dot-buttons.py).
 */
struct Colors {
    QColor header;
    QColor headerInactive;
    QColor outline;
    QColor outlineInactive;
    QColor shadow;
    QColor shadowInactive;
    QColor text;
    QColor textInactive;
    QColor close;
    QColor minimize;
    QColor maximize;
};

/**
 * What every decoration of the process shares: the colours and sizes of
 * theme.conf, the symbol masks rendered from the dot-matrix SVGs, the
 * shadow pictures and the animation level of the system. Created with the
 * first decoration and destroyed with the last one.
 */
class Theme : public QObject
{
    Q_OBJECT
public:
    enum class Symbol {
        Close,
        Minimize,
        Maximize,
        Restore,
    };

    /**
     * The look of the three window buttons (Settings > Appearance, key
     * WindowButtonStyle): the dot symbols of the brand, coloured circles
     * or plain icons.
     */
    enum class ButtonStyle {
        Dots,
        Circles,
        Classic,
    };

    static std::shared_ptr<Theme> get();
    ~Theme() override;

    const Colors &colors(bool dark) const;

    qreal titleHeight() const;
    qreal radius() const;
    qreal border() const;
    qreal buttonWidth() const;
    qreal edgeMargin() const;
    qreal titleSpacer() const;
    qreal resizeMargin() const;
    /** The colour spring: response in seconds and damping ratio. */
    qreal springResponse() const;
    qreal springDamping() const;
    /** The cross-fade at the Minimal animation level, in milliseconds. */
    int fadeDuration() const;
    QMarginsF shadowPadding() const;

    /**
     * The symbol as a white mask in device pixels for @p scale, with that
     * device pixel ratio: drawn at a whole device pixel it lands on whole
     * pixels. Uses the generated scale nearest to @p scale.
     */
    QImage mask(Symbol symbol, qreal scale);

    /**
     * The shadow picture for a variant and state, and the rectangle of
     * the window inside it.
     */
    QImage shadow(bool dark, bool active);
    QRectF shadowInnerRect() const;

    /** The animation level is Minimal: colour changes cross-fade. */
    bool reducedMotion() const;

    /** Reduce transparency is on (Settings > Accessibility): no glass. */
    bool reduceTransparency() const;

    ButtonStyle buttonStyle() const;

Q_SIGNALS:
    void reducedMotionChanged();
    void reduceTransparencyChanged();
    void buttonStyleChanged();

private:
    Theme();
    void readLevel();
    QString dataFile(const QString &name) const;
    qreal nearestScale(qreal scale) const;

    Colors m_dark;
    Colors m_light;
    qreal m_titleHeight = 28;
    qreal m_radius = 12;
    qreal m_border = 1;
    qreal m_buttonWidth = 22;
    qreal m_edgeMargin = 8;
    qreal m_titleSpacer = 10;
    qreal m_resizeMargin = 4;
    qreal m_springResponse = 0.18;
    qreal m_springDamping = 0.80;
    int m_fadeDuration = 150;
    qreal m_shadowSide = 24;
    qreal m_shadowTop = 16;
    qreal m_shadowBottom = 32;
    QList<qreal> m_scales;
    QHash<QString, QImage> m_masks;
    QHash<int, QImage> m_shadows;
    qreal m_shadowCenter = 1;
    bool m_reducedMotion = false;
    bool m_reduceTransparency = false;
    ButtonStyle m_buttonStyle = ButtonStyle::Dots;
    KSharedConfig::Ptr m_config;
    KConfigWatcher::Ptr m_watcher;
};

} // namespace Selvara
