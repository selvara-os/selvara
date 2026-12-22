// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KConfigWatcher>
#include <KQuickConfigModule>
#include <KSharedConfig>

#include <QUrl>

// Settings > Glass & Motion: Selvara Glass (tint, reduce transparency) and
// the animation level (ADR-0134). The page writes through the Appearance
// singleton of org.@DISTRO_ID@.design, so every change applies at once;
// this class provides the preview picture and the notice shown when motion
// and glass were reduced on their own for weak graphics (ADR-0234).
class AppearanceModule : public KQuickConfigModule
{
    Q_OBJECT
    // The current wallpaper, small, for the live preview.
    // @DISTRO_ID@rc [Graphics] AutoReduced and Reason.
    Q_PROPERTY(bool autoReduced READ autoReduced NOTIFY graphicsChanged)
    Q_PROPERTY(QString autoReducedReason READ autoReducedReason NOTIFY graphicsChanged)
    // The top bar floats inset from the edges (the default) or is attached
    // along the top edge: @DISTRO_ID@rc [TopBar] Floating, which the shell
    // watches and applies at once (ADR-0496, ADR-0501).
    Q_PROPERTY(bool topBarFloating READ topBarFloating WRITE setTopBarFloating NOTIFY topBarChanged)

public:
    AppearanceModule(QObject *parent, const KPluginMetaData &data);

    // The current wallpaper, small, as the light or the dark theme shows
    // it: the preview follows the theme while the page is open.
    Q_INVOKABLE QUrl previewImage(bool dark) const;
    bool autoReduced() const;
    QString autoReducedReason() const;
    // The user chose full effects: the reduction is not applied again.
    Q_INVOKABLE void keepFullEffects();
    bool topBarFloating() const;
    void setTopBarFloating(bool floating);

Q_SIGNALS:
    void graphicsChanged();
    void topBarChanged();

private:
    KSharedConfig::Ptr m_shared;
    KConfigWatcher::Ptr m_watcher;
};
