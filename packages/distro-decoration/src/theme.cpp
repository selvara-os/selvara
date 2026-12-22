// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "theme.h"

#include <KConfig>
#include <KConfigGroup>

#include <QPainter>
#include <QStandardPaths>
#include <QSvgRenderer>

#include <cmath>

namespace Selvara
{

namespace
{
std::weak_ptr<Theme> s_theme;

QString symbolName(Theme::Symbol symbol)
{
    switch (symbol) {
    case Theme::Symbol::Close:
        return QStringLiteral("close");
    case Theme::Symbol::Minimize:
        return QStringLiteral("minimize");
    case Theme::Symbol::Maximize:
        return QStringLiteral("maximize");
    case Theme::Symbol::Restore:
        return QStringLiteral("restore");
    }
    return QString();
}

Colors readColors(const KConfigGroup &group)
{
    Colors c;
    c.header = group.readEntry("Header", QColor());
    c.headerInactive = group.readEntry("HeaderInactive", QColor());
    c.outline = group.readEntry("Outline", QColor());
    c.outlineInactive = group.readEntry("OutlineInactive", QColor());
    c.shadow = group.readEntry("Shadow", QColor());
    c.shadowInactive = group.readEntry("ShadowInactive", QColor());
    c.text = group.readEntry("Text", QColor());
    c.textInactive = group.readEntry("TextInactive", QColor());
    c.close = group.readEntry("Close", QColor());
    c.minimize = group.readEntry("Minimize", QColor());
    c.maximize = group.readEntry("Maximize", QColor());
    return c;
}
}

std::shared_ptr<Theme> Theme::get()
{
    std::shared_ptr<Theme> theme = s_theme.lock();
    if (!theme) {
        theme.reset(new Theme());
        s_theme = theme;
    }
    return theme;
}

Theme::Theme()
    : m_config(KSharedConfig::openConfig(QStringLiteral(DISTRO_ID "rc")))
    , m_watcher(KConfigWatcher::create(m_config))
{
    const KConfig file(dataFile(QStringLiteral("theme.conf")), KConfig::SimpleConfig);
    const KConfigGroup geometry(&file, QStringLiteral("Geometry"));
    m_titleHeight = geometry.readEntry("TitleHeight", m_titleHeight);
    m_radius = geometry.readEntry("Radius", m_radius);
    m_border = geometry.readEntry("Border", m_border);
    m_buttonWidth = geometry.readEntry("ButtonWidth", m_buttonWidth);
    m_edgeMargin = geometry.readEntry("EdgeMargin", m_edgeMargin);
    m_titleSpacer = geometry.readEntry("TitleSpacer", m_titleSpacer);
    m_shadowSide = geometry.readEntry("ShadowSide", m_shadowSide);
    m_shadowTop = geometry.readEntry("ShadowTop", m_shadowTop);
    m_shadowBottom = geometry.readEntry("ShadowBottom", m_shadowBottom);
    m_resizeMargin = geometry.readEntry("ResizeMargin", m_resizeMargin);
    const KConfigGroup motion(&file, QStringLiteral("Motion"));
    m_springResponse = motion.readEntry("Response", m_springResponse);
    m_springDamping = motion.readEntry("Damping", m_springDamping);
    m_fadeDuration = motion.readEntry("Fade", m_fadeDuration);
    for (const QString &scale : geometry.readEntry("Scales", QStringList())) {
        bool ok = false;
        const qreal value = scale.toDouble(&ok);
        if (ok && value > 0) {
            m_scales.append(value);
        }
    }
    if (m_scales.isEmpty()) {
        m_scales.append(1.0);
    }
    m_dark = readColors(KConfigGroup(&file, QStringLiteral("Dark")));
    m_light = readColors(KConfigGroup(&file, QStringLiteral("Light")));

    readLevel();
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == QLatin1String("Appearance")) {
            readLevel();
        }
    });
}

Theme::~Theme() = default;

// The animation level of the system (Welcome, Settings, Low Power mode;
// docs/beta1-spec.md 6.9): at Minimal the colour cross-fades instead of
// moving on the spring.
void Theme::readLevel()
{
    const KConfigGroup appearance = m_config->group(QStringLiteral("Appearance"));
    const QString level = appearance.readEntry("AnimationLevel", QStringLiteral("Full"));
    const bool reduced = level.compare(QLatin1String("Minimal"), Qt::CaseInsensitive) == 0;
    if (reduced != m_reducedMotion) {
        m_reducedMotion = reduced;
        Q_EMIT reducedMotionChanged();
    }
    // The key the design reads (packages/distro-design, Appearance).
    const bool opaque = appearance.readEntry("ReduceTransparency", false);
    if (opaque != m_reduceTransparency) {
        m_reduceTransparency = opaque;
        Q_EMIT reduceTransparencyChanged();
    }
    const QString name = appearance.readEntry("WindowButtonStyle", QStringLiteral("selvara"));
    ButtonStyle style = ButtonStyle::Dots;
    if (name.compare(QLatin1String("circles"), Qt::CaseInsensitive) == 0) {
        style = ButtonStyle::Circles;
    } else if (name.compare(QLatin1String("classic"), Qt::CaseInsensitive) == 0) {
        style = ButtonStyle::Classic;
    }
    if (style != m_buttonStyle) {
        m_buttonStyle = style;
        Q_EMIT buttonStyleChanged();
    }
}

Theme::ButtonStyle Theme::buttonStyle() const
{
    return m_buttonStyle;
}

bool Theme::reducedMotion() const
{
    return m_reducedMotion;
}

bool Theme::reduceTransparency() const
{
    return m_reduceTransparency;
}

QString Theme::dataFile(const QString &name) const
{
    return QStandardPaths::locate(QStandardPaths::GenericDataLocation, QStringLiteral(DISTRO_ID "/decoration/") + name);
}

const Colors &Theme::colors(bool dark) const
{
    return dark ? m_dark : m_light;
}

qreal Theme::titleHeight() const
{
    return m_titleHeight;
}

qreal Theme::radius() const
{
    return m_radius;
}

qreal Theme::border() const
{
    return m_border;
}

qreal Theme::buttonWidth() const
{
    return m_buttonWidth;
}

qreal Theme::edgeMargin() const
{
    return m_edgeMargin;
}

qreal Theme::titleSpacer() const
{
    return m_titleSpacer;
}

qreal Theme::resizeMargin() const
{
    return m_resizeMargin;
}

qreal Theme::springResponse() const
{
    return m_springResponse;
}

qreal Theme::springDamping() const
{
    return m_springDamping;
}

int Theme::fadeDuration() const
{
    return m_fadeDuration;
}

QMarginsF Theme::shadowPadding() const
{
    return QMarginsF(m_shadowSide, m_shadowTop, m_shadowSide, m_shadowBottom);
}

QRectF Theme::shadowInnerRect() const
{
    return QRectF(m_shadowSide + m_radius, m_shadowTop + m_radius, m_shadowCenter, m_shadowCenter);
}

qreal Theme::nearestScale(qreal scale) const
{
    qreal best = m_scales.first();
    for (qreal candidate : m_scales) {
        if (std::abs(candidate - scale) < std::abs(best - scale)) {
            best = candidate;
        }
    }
    return best;
}

QImage Theme::mask(Symbol symbol, qreal scale)
{
    const qreal generated = nearestScale(scale);
    const QString file = QStringLiteral("%1@%2.svg").arg(symbolName(symbol), QString::number(generated, 'f', 2));
    const QString key = file + QLatin1Char('/') + QString::number(scale, 'f', 3);
    auto it = m_masks.find(key);
    if (it != m_masks.end()) {
        return it.value();
    }

    // The SVG is drawn in the device pixels of its scale: rendered at its
    // own size it needs no scaling, so the dots keep their whole pixels.
    QSvgRenderer renderer(dataFile(QStringLiteral("buttons/") + file));
    const QSize size = renderer.isValid() ? renderer.defaultSize() : QSize();
    QImage image(size.isEmpty() ? QSize(1, 1) : size, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    if (!size.isEmpty()) {
        QPainter painter(&image);
        renderer.render(&painter, QRectF(QPointF(0, 0), size));
    }
    // With the scale of the window as its pixel ratio, one pixel of the
    // mask is one pixel of the screen, also at a scale between two
    // generated ones.
    image.setDevicePixelRatio(scale);
    return m_masks.insert(key, image).value();
}

QImage Theme::shadow(bool dark, bool active)
{
    const int key = (dark ? 2 : 0) + (active ? 1 : 0);
    auto it = m_shadows.find(key);
    if (it != m_shadows.end()) {
        return it.value();
    }
    const QString name = QStringLiteral("shadow-%1-%2.png").arg(dark ? QStringLiteral("dark") : QStringLiteral("light"),
                                                               active ? QStringLiteral("active") : QStringLiteral("inactive"));
    QImage image(dataFile(name));
    if (image.isNull()) {
        image = QImage(1, 1, QImage::Format_ARGB32_Premultiplied);
        image.fill(Qt::transparent);
    }
    return m_shadows.insert(key, image.convertToFormat(QImage::Format_ARGB32_Premultiplied)).value();
}

} // namespace Selvara
