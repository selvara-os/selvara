// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "windowmotion.h"

#include "wayland/blur.h"
#include "wayland/surface.h"

#include <KDecoration3/Decoration>
#include <core/output.h>
#include <core/pixelgrid.h>
#include <core/rendertarget.h>
#include <core/renderviewport.h>
#include <effect/effecthandler.h>
#include <opengl/glframebuffer.h>
#include <opengl/glshader.h>
#include <opengl/glshadermanager.h>
#include <opengl/gltexture.h>
#include <opengl/glvertexbuffer.h>
#include <opengl/openglcontext.h>
#include <scene/windowitem.h>

#include <KConfigGroup>

#include <QLoggingCategory>
#include <QMatrix4x4>
#include <QSet>

#include <algorithm>
#include <cmath>

using namespace std::chrono_literals;

namespace KWin
{

namespace
{
// Off unless asked for (QT_LOGGING_RULES): what tests/vm/test-minimize-blur.sh
// reads.
Q_LOGGING_CATEGORY(lcBlur, "@DISTRO_ID@.windowmotion.blur", QtWarningMsg)

// The `window` spring of the design (docs/beta1-spec.md 7.2).
constexpr double s_windowResponse = 0.32;
constexpr double s_windowDamping = 0.88;

// Opening: from 0.92 of the size and slightly blurred; the window is
// opaque once 60% of the way. Closing: to 0.94, blurring and fading.
constexpr double s_openScale = 0.92;
constexpr double s_openBlur = 10;
constexpr double s_openOpaqueAt = 0.6;
constexpr double s_closeScale = 0.94;
constexpr double s_closeBlur = 12;
// The spring nears its end slowly: the closing window is gone by the
// last 15% of the way instead of lingering faintly.
constexpr double s_closeGoneAt = 0.15;
// Minimising: blurred out at the dock icon; the window fades over the
// last 45% of the way.
constexpr double s_minimizeBlur = 16;
constexpr double s_minimizeFadeFrom = 0.45;
// Without an icon to go to (no dock), a minimised window goes to the
// bottom middle of its screen, into a square this large.
constexpr double s_fallbackIconSize = 48;

// A dock icon that moves during a motion is followed with this time
// constant, so the window glides to its new place instead of jumping.
constexpr std::chrono::milliseconds s_iconGlide = 50ms;

// Reduced motion: a cross-fade of this length, no scale, no blur
// (docs/beta1-spec.md 6.9).
constexpr std::chrono::milliseconds s_fadeDuration = 150ms;

// The window spring settles in about 0.5 s; a motion still running after
// this long (times KWin's animation speed) is stuck and ends at once.
constexpr std::chrono::milliseconds s_maxDuration = 1500ms;
// KWin's slowest animation speed that still slows the spring down.
constexpr double s_maxTimeFactor = 4;

// Below this blur radius, in logical pixels, the window is drawn directly.
constexpr double s_sharp = 0.25;
// A window going to the dock or coming back is blurred beyond reading its
// newest content, and drawing its picture and mipmaps again for every frame
// of a video or a busy application cost frames of the motion: above this
// blur the picture is drawn again at most this often.
constexpr double s_stillBlur = 2;
constexpr std::chrono::milliseconds s_pictureInterval = 100ms;
// Only a first picture slower than this has taken enough of the motion for
// the clock to start again (advance()); restarting it for a quick one was
// itself a visible hesitation.
constexpr std::chrono::microseconds s_slowPicture = 12ms;
// Mip levels of the offscreen texture: enough for a blur of about
// 2^(levels) pixels.
constexpr int s_maxMipLevels = 7;

const QSet<QString> s_excludedClasses{
    QStringLiteral("ksmserver ksmserver"),
    QStringLiteral("ksmserver-logout-greeter ksmserver-logout-greeter"),
    QStringLiteral("ksplashqml ksplashqml"),
    // Spectacle stays out of its own screenshots.
    QStringLiteral("spectacle spectacle"),
    QStringLiteral("spectacle org.kde.spectacle"),
};

double smoothstep(double edge0, double edge1, double x)
{
    const double t = std::clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0);
    return t * t * (3 - 2 * t);
}
}

WindowMotionEffect::Motion::Motion()
    : spring(s_windowResponse, s_windowDamping)
{
}

WindowMotionEffect::Motion::~Motion()
{
    QObject::disconnect(damaged);
}

WindowMotionEffect::WindowMotionEffect()
    : m_config(KSharedConfig::openConfig(QStringLiteral(DISTRO_ID "rc")))
    , m_watcher(KConfigWatcher::create(m_config))
{
    reconfigure(ReconfigureAll);

    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == QLatin1String("Appearance")) {
            readLevel();
        }
    });
    connect(effects, &EffectsHandler::windowAdded, this, &WindowMotionEffect::windowAdded);
    connect(effects, &EffectsHandler::windowClosed, this, &WindowMotionEffect::windowClosed);
    connect(effects, &EffectsHandler::windowDeleted, this, &WindowMotionEffect::windowDeleted);
    connect(effects, &EffectsHandler::windowDataChanged, this, &WindowMotionEffect::windowDataChanged);

    const auto windows = effects->stackingOrder();
    for (EffectWindow *window : windows) {
        connect(window, &EffectWindow::minimizedChanged, this, &WindowMotionEffect::windowMinimizedChanged);
    }
    m_finished.reserve(8);
}

WindowMotionEffect::~WindowMotionEffect()
{
    if (!m_motions.empty() || m_shader) {
        effects->makeOpenGLContextCurrent();
    }
    // Moved out first: letting go of a closed window deletes it, which
    // comes back through windowDeleted() while the motions are destroyed.
    auto motions = std::move(m_motions);
    m_motions.clear();
    for (auto &[window, motion] : motions) {
        releaseBlur(window, motion);
    }
    motions.clear();
    m_shader.reset();
}

bool WindowMotionEffect::supported()
{
    return effects->isOpenGLCompositing() && effects->animationsSupported();
}

void WindowMotionEffect::reconfigure(ReconfigureFlags)
{
    readLevel();
    // The number of halvings of KWin's blur at each strength, 1 to 15
    // (initBlurStrengthValues, KWin 6.3.6).
    const int strength = std::clamp(effects->config()->group(QStringLiteral("Effect-blur")).readEntry("BlurStrength", 15), 1, 15);
    const int halvings = strength <= 2 ? 1 : strength <= 4 ? 2 : strength <= 9 ? 3 : 4;
    // One more for the rounding of the scaled region.
    m_blurMinSide = (1 << halvings) + 1;
}

// The level of the system, lowered by KWin's own animation speed: KWin
// turns its animations off at 0 (Minimal) and @DISTRO_NAME@ sets 0.5 for
// Reduced (kdeglobals [KDE] AnimationDurationFactor, ADR-0137). A factor
// above 1, slower animations, slows the spring down by as much.
void WindowMotionEffect::readLevel()
{
    const KConfigGroup group = m_config->group(QStringLiteral("Appearance"));
    const QString name = group.readEntry("AnimationLevel", QStringLiteral("Full"));
    if (name.compare(QLatin1String("Minimal"), Qt::CaseInsensitive) == 0) {
        m_systemLevel = Level::Minimal;
    } else if (name.compare(QLatin1String("Reduced"), Qt::CaseInsensitive) == 0) {
        m_systemLevel = Level::Reduced;
    } else {
        m_systemLevel = Level::Full;
    }

    const double factor = effects->animationTimeFactor();
    Level speedLevel = Level::Full;
    if (factor <= 0) {
        speedLevel = Level::Minimal;
    } else if (factor < 1) {
        speedLevel = Level::Reduced;
    }
    m_level = std::max(m_systemLevel, speedLevel);
    m_response = s_windowResponse * std::clamp(factor, 1.0, s_maxTimeFactor);
}

bool WindowMotionEffect::isMotionWindow(EffectWindow *w) const
{
    if (!w || !w->windowItem()) {
        return false;
    }
    if (s_excludedClasses.contains(w->windowClass())) {
        return false;
    }
    // The shell's own surfaces (top bar, dock, panels, notifications,
    // OSDs) have their own motion.
    if (w->windowClass().contains(QLatin1String(DISTRO_ID "-shell"))) {
        return false;
    }
    if (w->isPopupWindow() || w->isLockScreen() || w->isOutline()) {
        return false;
    }
    if (w->isX11Client() && !w->isManaged()) {
        return false;
    }
    return w->isNormalWindow() || w->isDialog();
}

WindowMotionEffect::Motion &WindowMotionEffect::motionFor(EffectWindow *w, Kind kind, double from)
{
    auto [it, inserted] = m_motions.try_emplace(w);
    Motion &motion = it->second;
    if (inserted) {
        motion.progress = from;
        motion.spring.start(from, 0, from);
        motion.itemEffect = ItemEffect(w->windowItem());
        motion.damaged = connect(w, &EffectWindow::windowDamaged, this, [this](EffectWindow *window) {
            if (const auto found = m_motions.find(window); found != m_motions.end()) {
                found->second.dirty = true;
            }
        });
    }
    motion.kind = kind;
    motion.fade = m_level == Level::Reduced;
    return motion;
}

// Sends the motion towards @p target from where it is now, keeping its
// velocity: a window minimised while it is still coming back from the
// dock turns around without a jump.
void WindowMotionEffect::retarget(Motion &motion, double target)
{
    // A new direction gets its own time before it counts as stuck.
    motion.timed = false;
    if (motion.fade) {
        motion.fadeFrom = motion.progress;
        motion.fadeTo = target;
        motion.fadeStarted = false;
        return;
    }
    motion.target = target;
    motion.spring.setResponse(m_response);
    motion.spring.start(motion.progress, motion.spring.velocity(), target);
}

void WindowMotionEffect::windowAdded(EffectWindow *w)
{
    connect(w, &EffectWindow::minimizedChanged, this, &WindowMotionEffect::windowMinimizedChanged);

    if (m_level == Level::Minimal || effects->activeFullScreenEffect() || !isMotionWindow(w) || !w->isVisible()) {
        return;
    }
    const void *grab = w->data(WindowAddedGrabRole).value<void *>();
    if (grab && grab != this) {
        return;
    }
    w->setData(WindowAddedGrabRole, QVariant::fromValue(static_cast<void *>(this)));

    Motion &motion = motionFor(w, Kind::Open, 0);
    retarget(motion, 1);
    effects->addRepaint(w->expandedGeometry());
}

void WindowMotionEffect::windowClosed(EffectWindow *w)
{
    const void *grab = w->data(WindowClosedGrabRole).value<void *>();
    if ((grab && grab != this) || m_level == Level::Minimal || effects->activeFullScreenEffect()
        || !isMotionWindow(w) || !w->isVisible() || w->skipsCloseAnimation()) {
        drop(w);
        return;
    }
    w->setData(WindowClosedGrabRole, QVariant::fromValue(static_cast<void *>(this)));

    Motion &motion = motionFor(w, Kind::Close, 1);
    motion.deletedRef = EffectWindowDeletedRef(w);
    retarget(motion, 0);
    effects->addRepaint(w->expandedGeometry());
}

void WindowMotionEffect::windowMinimizedChanged(EffectWindow *w)
{
    if (m_level == Level::Minimal || effects->activeFullScreenEffect() || !isMotionWindow(w) || w->isDeleted()) {
        drop(w);
        return;
    }
    const bool minimized = w->isMinimized();
    Motion &motion = motionFor(w, minimized ? Kind::Minimize : Kind::Restore, minimized ? 1 : 0);
    motion.visibleRef = EffectWindowVisibleRef(w, EffectWindow::PAINT_DISABLED_BY_MINIMIZE);
    retarget(motion, minimized ? 0 : 1);
    effects->addRepaint(w->expandedGeometry());
}

void WindowMotionEffect::windowDeleted(EffectWindow *w)
{
    drop(w);
}

// Ends the motion of @p w: the window is drawn as it is from the next
// frame on. The motion is taken out of the map before it is destroyed,
// because letting go of a closed window deletes it, which comes back here
// through windowDeleted().
void WindowMotionEffect::drop(EffectWindow *w)
{
    if (const auto it = m_motions.find(w); it != m_motions.end()) {
        releaseBlur(w, it->second);
    }
    auto node = m_motions.extract(w);
    if (node.empty()) {
        return;
    }
    effects->addRepaint(node.mapped().bounds);
    effects->makeOpenGLContextCurrent();
}

// Gives the blur behind @p w back to KWin's own rule once its motion ends.
void WindowMotionEffect::releaseBlur(EffectWindow *w, Motion &motion)
{
    if (motion.forcedBlur) {
        motion.forcedBlur = false;
        w->setData(WindowForceBlurRole, QVariant());
    }
}

bool WindowMotionEffect::blurFits(EffectWindow *w, double scale) const
{
    // The area KWin blurs (BlurEffect::blurRegion): what the surface asks
    // for, an empty region meaning all of its content, and the part of the
    // decoration that asks for it.
    QRect area;
    if (const auto surface = w->surface(); surface && surface->blur()) {
        const QRect content = w->contentsRect().toRect();
        const QRegion asked = surface->blur()->region();
        area = asked.isEmpty() ? content : (asked.translated(content.topLeft()) & content).boundingRect();
    }
    if (const auto decoration = w->decoration(); decoration && !decoration->blurRegion().isNull()) {
        const QRegion frame = QRegion(decoration->rect().toAlignedRect()) - w->contentsRect().toRect();
        area |= (frame & decoration->blurRegion()).boundingRect();
    }
    if (area.isEmpty()) {
        // Nothing known to blur (or an X11 window): nothing to guard but
        // the size of the window itself.
        area = w->frameGeometry().toRect();
    }
    const bool fits = std::min(area.width(), area.height()) * scale >= m_blurMinSide;
    if (!fits) {
        qCDebug(lcBlur) << "blur withheld: area" << area.size() << "at scale" << scale;
    }
    return fits;
}

// KWin's blur leaves out every window that is scaled or moved by an effect
// unless asked (BlurEffect::shouldBlur, KWin 6.3.6): without this the
// glass of a window that opens, closes, minimises or comes back showed
// unblurred for the whole motion. The blur follows the window's scale,
// position and opacity, so the glass fades in and out with the window and
// is never clear. It is not asked for while the scaled area is too small
// for KWin to blur at all (a title bar on its way into the taskbar).
void WindowMotionEffect::updateForcedBlur(EffectWindow *w, Motion &motion)
{
    if (!blurFits(w, motion.scale)) {
        releaseBlur(w, motion);
    } else if (!motion.forcedBlur && !w->data(WindowForceBlurRole).toBool()) {
        w->setData(WindowForceBlurRole, QVariant(true));
        motion.forcedBlur = true;
    }
}

// Another effect took over the window's opening or closing.
void WindowMotionEffect::windowDataChanged(EffectWindow *w, int role)
{
    if (role != WindowAddedGrabRole && role != WindowClosedGrabRole) {
        return;
    }
    if (w->data(role).value<void *>() == this) {
        return;
    }
    const auto it = m_motions.find(w);
    if (it == m_motions.end()) {
        return;
    }
    const Kind kind = it->second.kind;
    if ((role == WindowAddedGrabRole && kind == Kind::Open) || (role == WindowClosedGrabRole && kind == Kind::Close)) {
        drop(w);
    }
}

void WindowMotionEffect::advance(EffectWindow *w, Motion &motion, std::chrono::milliseconds presentTime)
{
    if (!motion.timed) {
        motion.timed = true;
        motion.started = presentTime;
    }
    // The first blurred frame of a big window builds its offscreen picture
    // and its mipmaps, which can take longer than the motion itself on a
    // slow graphics card: the whole motion went by in that one frame and
    // the window just vanished. The clock starts again from where the
    // motion is, once, when that picture is ready.
    if (motion.rebase && !motion.fade) {
        motion.rebase = false;
        motion.rebased = true;
        motion.started = presentTime;
        motion.spring.setResponse(m_response);
        motion.spring.start(motion.progress, motion.spring.velocity(), motion.target);
    }
    const double factor = std::clamp(effects->animationTimeFactor(), 1.0, s_maxTimeFactor);
    if (presentTime - motion.started > std::chrono::milliseconds(qRound64(s_maxDuration.count() * factor))) {
        motion.expired = true;
    }

    if (motion.fade) {
        if (!motion.fadeStarted) {
            motion.fadeStarted = true;
            motion.fadeStart = presentTime;
        }
        const double length = std::abs(motion.fadeTo - motion.fadeFrom) * s_fadeDuration.count();
        const double t = length > 0 ? std::clamp((presentTime - motion.fadeStart).count() / length, 0.0, 1.0) : 1.0;
        motion.progress = interpolate(motion.fadeFrom, motion.fadeTo, smoothstep(0, 1, t));
        motion.scale = 1;
        motion.translation = QPointF();
        motion.blur = 0;
        motion.opacity = std::clamp(motion.progress, 0.0, 1.0);
        motion.bounds = w->expandedGeometry();
        if (!std::isfinite(motion.progress)) {
            motion.expired = true;
            motion.opacity = 1;
        }
        updateForcedBlur(w, motion);
        return;
    }

    motion.progress = motion.spring.update(presentTime);
    const double p = std::max(0.0, motion.progress);
    const QRectF frame = w->frameGeometry();
    QRectF bounds = w->expandedGeometry();

    switch (motion.kind) {
    case Kind::Open:
        motion.scale = interpolate(s_openScale, 1, p);
        motion.translation = QPointF();
        motion.blur = (1 - std::min(p, 1.0)) * s_openBlur;
        motion.opacity = std::clamp(p / s_openOpaqueAt, 0.0, 1.0);
        break;
    case Kind::Close:
        motion.scale = interpolate(s_closeScale, 1, p);
        motion.translation = QPointF();
        motion.blur = (1 - std::min(p, 1.0)) * s_closeBlur;
        motion.opacity = std::clamp((p - s_closeGoneAt) / (1 - s_closeGoneAt), 0.0, 1.0);
        break;
    case Kind::Minimize:
    case Kind::Restore: {
        QRectF target = w->iconGeometry();
        if (!target.isValid() || target.isEmpty()) {
            const QRectF screen = w->screen() ? w->screen()->geometry() : frame;
            target = QRectF(screen.center().x() - s_fallbackIconSize / 2, screen.bottom() - s_fallbackIconSize,
                            s_fallbackIconSize, s_fallbackIconSize);
        }
        if (!motion.hasIcon) {
            motion.icon = target;
            motion.hasIcon = true;
        } else if (motion.icon != target) {
            const double elapsed = std::max<double>(0, (presentTime - motion.iconTime).count());
            const double a = 1 - std::exp(-elapsed / s_iconGlide.count());
            motion.icon = QRectF(interpolate(motion.icon.x(), target.x(), a), interpolate(motion.icon.y(), target.y(), a),
                                 interpolate(motion.icon.width(), target.width(), a), interpolate(motion.icon.height(), target.height(), a));
        }
        motion.iconTime = presentTime;
        const QRectF icon = motion.icon;
        const double iconScale = std::min(icon.width() / std::max(1.0, frame.width()), icon.height() / std::max(1.0, frame.height()));
        const double t = std::min(p, 1.0);
        motion.scale = interpolate(iconScale, 1, t);
        motion.translation = (icon.center() - frame.center()) * (1 - t);
        motion.blur = (1 - t) * s_minimizeBlur;
        motion.opacity = smoothstep(0, s_minimizeFadeFrom, t);
        bounds |= icon;
        break;
    }
    }

    // Room for the overshoot of the spring around the window.
    const double margin = std::max(8.0, bounds.width() * 0.02);
    motion.bounds = bounds.adjusted(-margin, -margin, margin, margin);

    if (!std::isfinite(motion.progress) || !std::isfinite(motion.scale) || !std::isfinite(motion.opacity)
        || !std::isfinite(motion.blur) || !std::isfinite(motion.translation.x()) || !std::isfinite(motion.translation.y())
        || motion.scale <= 0) {
        // Never paint a broken frame: the window shows as it is.
        motion.expired = true;
        motion.scale = 1;
        motion.translation = QPointF();
        motion.opacity = 1;
        motion.blur = 0;
    }
    updateForcedBlur(w, motion);
}

bool WindowMotionEffect::isDone(const Motion &motion) const
{
    if (motion.expired) {
        return true;
    }
    if (motion.fade) {
        return motion.fadeStarted && motion.progress == motion.fadeTo;
    }
    if (motion.spring.isSettled()) {
        return true;
    }
    // A closing or minimising window is gone once it is transparent.
    return (motion.kind == Kind::Close || motion.kind == Kind::Minimize) && motion.opacity <= 0.004;
}

void WindowMotionEffect::prePaintScreen(ScreenPrePaintData &data, std::chrono::milliseconds presentTime)
{
    m_presentTime = presentTime;
    for (auto &[window, motion] : m_motions) {
        advance(window, motion, presentTime);
    }
    effects->prePaintScreen(data, presentTime);
}

void WindowMotionEffect::prePaintWindow(EffectWindow *w, WindowPrePaintData &data, std::chrono::milliseconds presentTime)
{
    if (const auto it = m_motions.find(w); it != m_motions.end()) {
        data.setTransformed();
        if (it->second.opacity < 1) {
            data.setTranslucent();
        }
    }
    effects->prePaintWindow(w, data, presentTime);
}

void WindowMotionEffect::paintWindow(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, int mask, QRegion region, WindowPaintData &data)
{
    if (const auto it = m_motions.find(w); it != m_motions.end()) {
        const Motion &motion = it->second;
        // The paint data scales around the window's top left corner: move
        // it so the window scales around its centre.
        const QRectF frame = w->frameGeometry();
        const QPointF centre(frame.width() / 2, frame.height() / 2);
        const QPointF offset = centre * (1 - motion.scale) + motion.translation;
        data.setScale(QVector3D(data.xScale() * motion.scale, data.yScale() * motion.scale, 1));
        data.translate(offset.x(), offset.y());
        data.multiplyOpacity(motion.opacity);
    }
    effects->paintWindow(renderTarget, viewport, w, mask, region, data);
}

void WindowMotionEffect::drawWindow(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, int mask, const QRegion &region, WindowPaintData &data)
{
    const auto it = m_motions.find(w);
    // A window about to leave is still sharp in its first frames: its
    // picture is made there, while nothing has moved yet, and not in the
    // middle of the motion when the blur first shows.
    const bool leaving = it != m_motions.end() && !it->second.fade
        && (it->second.kind == Kind::Minimize || it->second.kind == Kind::Close) && it->second.progress > 0.97;
    if (leaving && it->second.blur < s_sharp && !it->second.texture && ensureShader()) {
        renderOffscreen(w, it->second);
    }
    if (it == m_motions.end() || it->second.blur < s_sharp || !ensureShader() || !renderOffscreen(w, it->second)) {
        if (it != m_motions.end() && it->second.texture && it->second.blur < s_sharp && !leaving) {
            // Sharp again: the offscreen copy is no longer needed.
            it->second.framebuffer.reset();
            it->second.texture.reset();
        }
        effects->drawWindow(renderTarget, viewport, w, mask, region, data);
        return;
    }
    if (!paintOffscreen(renderTarget, viewport, w, region, data, it->second)) {
        effects->drawWindow(renderTarget, viewport, w, mask, region, data);
    }
}

bool WindowMotionEffect::ensureShader()
{
    if (m_shaderTried) {
        return m_shader != nullptr;
    }
    m_shaderTried = true;

    // The blur samples mipmaps of a texture of any size, which OpenGL ES 2
    // does not have: there the windows only scale and fade.
    const OpenGlContext *context = OpenGlContext::currentContext();
    if (!context || (context->isOpenGLES() && context->glslVersion() < Version(3, 0))) {
        return false;
    }
    m_shader = ShaderManager::instance()->generateShaderFromFile(ShaderTrait::MapTexture | ShaderTrait::Modulate | ShaderTrait::TransformColorspace,
                                                                 QString(),
                                                                 QStringLiteral(":/effects/" DISTRO_ID "-window-motion/motion.frag"));
    if (!m_shader || !m_shader->isValid()) {
        m_shader.reset();
        return false;
    }
    m_radiusLocation = m_shader->uniformLocation("radius");
    m_texelLocation = m_shader->uniformLocation("texelSize");
    return true;
}

// Draws the window, as the effects after this one paint it (rounded
// corners), into the motion's texture when its content changed, and
// builds the texture's mipmaps for the blur.
bool WindowMotionEffect::renderOffscreen(EffectWindow *w, Motion &motion)
{
    const double scale = w->screen() ? w->screen()->scale() : 1.0;
    const QRectF logical = snapToPixels(w->expandedGeometry(), scale);
    const QSize size = (logical.size() * scale).toSize();
    if (size.isEmpty()) {
        return false;
    }
    const auto begun = std::chrono::steady_clock::now();
    bool first = false;
    if (!motion.texture || motion.texture->size() != size) {
        const int levels = std::min(s_maxMipLevels, 1 + int(std::floor(std::log2(std::max(size.width(), size.height())))));
        motion.framebuffer.reset();
        motion.texture = GLTexture::allocate(GL_RGBA8, size, levels);
        if (!motion.texture) {
            return false;
        }
        motion.texture->setFilter(GL_LINEAR_MIPMAP_LINEAR);
        motion.texture->setWrapMode(GL_CLAMP_TO_EDGE);
        motion.framebuffer = std::make_unique<GLFramebuffer>(motion.texture.get());
        if (!motion.framebuffer->valid()) {
            motion.framebuffer.reset();
            motion.texture.reset();
            return false;
        }
        motion.dirty = true;
        first = true;
    }
    if (!motion.dirty) {
        return true;
    }
    const bool travelling = motion.kind == Kind::Minimize || motion.kind == Kind::Restore;
    if (!first && travelling && motion.blur >= s_stillBlur && m_presentTime - motion.drawn < s_pictureInterval) {
        return true;
    }

    RenderTarget target(motion.framebuffer.get());
    RenderViewport viewport(logical, scale, target);
    GLFramebuffer::pushFramebuffer(motion.framebuffer.get());
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    WindowPaintData data;
    data.setOpacity(1);
    effects->drawWindow(target, viewport, w, PAINT_WINDOW_TRANSFORMED | PAINT_WINDOW_TRANSLUCENT, infiniteRegion(), data);
    GLFramebuffer::popFramebuffer();

    motion.texture->bind();
    motion.texture->generateMipmaps();
    motion.texture->unbind();
    motion.dirty = false;
    motion.drawn = m_presentTime;
    if (first && std::chrono::steady_clock::now() - begun > s_slowPicture) {
        motion.rebase = !motion.rebased;
    }
    return true;
}

bool WindowMotionEffect::paintOffscreen(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, const QRegion &region, const WindowPaintData &data, Motion &motion)
{
    const double scale = viewport.scale();
    const double textureScale = w->screen() ? w->screen()->scale() : 1.0;
    const QRectF expanded = snapToPixels(w->expandedGeometry(), scale);
    const QRectF frame = snapToPixels(w->frameGeometry(), scale);
    // The texture's rectangle relative to the window, in device pixels.
    const QRectF rect(QPointF(expanded.x() - frame.x(), expanded.y() - frame.y()) * scale, expanded.size() * scale);

    GLVertexBuffer *vbo = GLVertexBuffer::streamingBuffer();
    vbo->reset();
    vbo->setAttribLayout(std::span(GLVertexBuffer::GLVertex2DLayout), sizeof(GLVertex2D));
    const auto map = vbo->map<GLVertex2D>(6);
    if (!map) {
        return false;
    }
    const QMatrix4x4 textureMatrix = motion.texture->matrix(NormalizedCoordinates);
    const auto vertex = [&textureMatrix](double x, double y, double u, double v) {
        const QPointF texcoord = textureMatrix.map(QPointF(u, v));
        return GLVertex2D{QVector2D(x, y), QVector2D(texcoord.x(), texcoord.y())};
    };
    const GLVertex2D topLeft = vertex(rect.left(), rect.top(), 0, 0);
    const GLVertex2D topRight = vertex(rect.right(), rect.top(), 1, 0);
    const GLVertex2D bottomRight = vertex(rect.right(), rect.bottom(), 1, 1);
    const GLVertex2D bottomLeft = vertex(rect.left(), rect.bottom(), 0, 1);
    (*map)[0] = topLeft;
    (*map)[1] = bottomLeft;
    (*map)[2] = topRight;
    (*map)[3] = topRight;
    (*map)[4] = bottomLeft;
    (*map)[5] = bottomRight;
    vbo->unmap();
    vbo->bindArrays();

    ShaderBinder binder(m_shader.get());
    QMatrix4x4 mvp = viewport.projectionMatrix();
    mvp.translate(std::round(w->x() * scale), std::round(w->y() * scale));
    const double rgb = data.brightness() * data.opacity();
    m_shader->setUniform(GLShader::Mat4Uniform::ModelViewProjectionMatrix, mvp * data.toMatrix(scale));
    m_shader->setUniform(GLShader::Vec4Uniform::ModulationConstant, QVector4D(rgb, rgb, rgb, data.opacity()));
    m_shader->setColorspaceUniforms(ColorDescription::sRGB, renderTarget.colorDescription(), RenderingIntent::Perceptual);
    m_shader->setUniform(m_radiusLocation, float(motion.blur * textureScale));
    m_shader->setUniform(m_texelLocation, QVector2D(1.0 / motion.texture->width(), 1.0 / motion.texture->height()));

    const bool clipping = region != infiniteRegion();
    const QRegion clipRegion = clipping ? viewport.mapToRenderTarget(region) : infiniteRegion();
    if (clipping) {
        glEnable(GL_SCISSOR_TEST);
    }
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);

    motion.texture->bind();
    vbo->draw(clipRegion, GL_TRIANGLES, 0, 6, clipping);
    motion.texture->unbind();

    glDisable(GL_BLEND);
    if (clipping) {
        glDisable(GL_SCISSOR_TEST);
    }
    vbo->unbindArrays();
    return true;
}

void WindowMotionEffect::postPaintScreen()
{
    m_finished.clear();
    for (auto &[window, motion] : m_motions) {
        effects->addRepaint(motion.bounds);
        if (isDone(motion)) {
            m_finished.push_back(window);
        }
    }
    if (!m_finished.empty()) {
        effects->makeOpenGLContextCurrent();
        for (EffectWindow *window : m_finished) {
            // Taken out of the map first: letting go of a closed window
            // deletes it, which comes back here through windowDeleted().
            if (const auto it = m_motions.find(window); it != m_motions.end()) {
                releaseBlur(window, it->second);
            }
            auto node = m_motions.extract(window);
            if (!node.empty()) {
                effects->addRepaint(node.mapped().bounds);
            }
        }
        m_finished.clear();
    }
    effects->postPaintScreen();
}

bool WindowMotionEffect::isActive() const
{
    return !m_motions.empty();
}

int WindowMotionEffect::requestedEffectChainPosition() const
{
    // Where KWin's own open, close and minimise effects sit: after the
    // background blur (20), so it follows the window's motion, and before
    // the rounded corners (99), so they are part of the blurred picture.
    return 50;
}

bool WindowMotionEffect::blocksDirectScanout() const
{
    return false;
}

} // namespace KWin

#include "moc_windowmotion.cpp"
