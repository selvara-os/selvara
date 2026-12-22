// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "spring.h"

#include <effect/effect.h>
#include <effect/effectwindow.h>
#include <scene/item.h>

#include <KConfigWatcher>
#include <KSharedConfig>

#include <QRectF>

#include <chrono>
#include <memory>
#include <unordered_map>
#include <vector>

namespace KWin
{

class GLFramebuffer;
class GLShader;
class GLTexture;

/**
 * Window motion of @DISTRO_NAME@ (docs/beta1-spec.md 7.3): a window that
 * opens grows from slightly smaller and blurred to its place and sharp; a
 * window that closes shrinks a little while it blurs and fades; a window
 * that is minimised shrinks into its icon in the dock while it blurs out,
 * and comes back the same way. Every motion follows the `window` spring
 * and continues from where it is when it changes direction.
 *
 * Scale, position and opacity go through the window's paint data, so the
 * effects further down the chain (rounded corners) and the background
 * blur of translucent windows follow them. Only while a window is blurred
 * is it drawn into a texture of its own, whose mipmaps give a cheap blur
 * of any radius in a single pass.
 */
class WindowMotionEffect : public Effect
{
    Q_OBJECT

public:
    WindowMotionEffect();
    ~WindowMotionEffect() override;

    static bool supported();

    void reconfigure(ReconfigureFlags flags) override;
    void prePaintScreen(ScreenPrePaintData &data, std::chrono::milliseconds presentTime) override;
    void prePaintWindow(EffectWindow *w, WindowPrePaintData &data, std::chrono::milliseconds presentTime) override;
    void paintWindow(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, int mask, QRegion region, WindowPaintData &data) override;
    void drawWindow(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, int mask, const QRegion &region, WindowPaintData &data) override;
    void postPaintScreen() override;
    bool isActive() const override;
    int requestedEffectChainPosition() const override;
    bool blocksDirectScanout() const override;

private:
    // The animation level of the system (@DISTRO_ID@rc [Appearance]
    // AnimationLevel), lowered further by KWin's animation speed.
    enum class Level {
        Full,
        Reduced,
        Minimal,
    };

    enum class Kind {
        Open,
        Close,
        Minimize,
        Restore,
    };

    struct Motion {
        Motion();
        ~Motion();
        Motion(Motion &&) = default;
        Motion &operator=(Motion &&) = default;

        Kind kind = Kind::Open;
        // 1 is the window in its place, 0 is the window gone (not yet
        // open, closed or in the dock).
        Spring spring;
        // With reduced motion the window only fades, over a fixed time.
        bool fade = false;
        double fadeFrom = 0;
        double fadeTo = 1;
        std::chrono::milliseconds fadeStart{0};
        bool fadeStarted = false;
        double progress = 0;
        // A motion that runs longer than it ever should (a stuck spring,
        // a value that is not a number) ends at once: the window is then
        // drawn as it is, never left invisible or halfway.
        std::chrono::milliseconds started{0};
        bool timed = false;
        bool expired = false;
        // Where the spring is heading, and whether its clock was started
        // again once the window's offscreen picture was made (advance()).
        double target = 0;
        bool rebase = false;
        bool rebased = false;

        // The dock icon the window goes to or comes from, as drawn: it
        // follows the icon KWin was told about, gliding when the dock moves
        // the icon during the motion (the name chip of the application in
        // front moves away when its last window is minimised).
        QRectF icon;
        bool hasIcon = false;
        std::chrono::milliseconds iconTime{0};

        // What is painted this frame.
        double scale = 1;
        QPointF translation;
        double opacity = 1;
        double blur = 0;
        QRectF bounds;

        // The motion asked KWin's blur to stay on behind the window while
        // it is transformed (motionFor()).
        bool forcedBlur = false;

        EffectWindowDeletedRef deletedRef;
        EffectWindowVisibleRef visibleRef;
        ItemEffect itemEffect;

        // The window drawn offscreen while it is blurred.
        std::unique_ptr<GLTexture> texture;
        std::unique_ptr<GLFramebuffer> framebuffer;
        bool dirty = true;
        // When the picture was last drawn, on the frames' clock.
        std::chrono::milliseconds drawn{0};
        QMetaObject::Connection damaged;
    };

    // Whether KWin's blur can draw behind @p w at @p scale: below a few
    // pixels it fails to make its textures and logs an error every frame.
    bool blurFits(EffectWindow *w, double scale) const;
    void updateForcedBlur(EffectWindow *w, Motion &motion);

    void windowAdded(EffectWindow *w);
    void windowClosed(EffectWindow *w);
    void windowDeleted(EffectWindow *w);
    void windowMinimizedChanged(EffectWindow *w);
    void windowDataChanged(EffectWindow *w, int role);
    void readLevel();

    bool isMotionWindow(EffectWindow *w) const;
    Motion &motionFor(EffectWindow *w, Kind kind, double from);
    void retarget(Motion &motion, double target);
    void advance(EffectWindow *w, Motion &motion, std::chrono::milliseconds presentTime);
    bool isDone(const Motion &motion) const;
    void drop(EffectWindow *w);
    void releaseBlur(EffectWindow *w, Motion &motion);

    bool ensureShader();
    bool renderOffscreen(EffectWindow *w, Motion &motion);
    bool paintOffscreen(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, const QRegion &region, const WindowPaintData &data, Motion &motion);

    // The presentation time of the frame being painted.
    std::chrono::milliseconds m_presentTime{0};
    std::unordered_map<EffectWindow *, Motion> m_motions;
    std::vector<EffectWindow *> m_finished;
    // The smallest side KWin's blur can work on, from its strength.
    int m_blurMinSide = 17;

    KSharedConfigPtr m_config;
    KConfigWatcher::Ptr m_watcher;
    Level m_systemLevel = Level::Full;
    Level m_level = Level::Full;
    double m_response = 0.32;

    std::unique_ptr<GLShader> m_shader;
    bool m_shaderTried = false;
    int m_radiusLocation = -1;
    int m_texelLocation = -1;
};

} // namespace KWin
