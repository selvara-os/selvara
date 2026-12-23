/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "compositor.h"
#include "keylogic.h"

#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <QRectF>
#include <QWindow>

// What the keyboard's window shows and does, and what other programs can
// ask of it on D-Bus. What is typed is never stored, logged or sent.
class Controller : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.@DISTRO_ID@.Keyboard")
    Q_PROPERTY(bool shown READ shown NOTIFY shownChanged)
    Q_PROPERTY(bool canType READ canType CONSTANT)
    // Rows of keys: {code, width, modifier (-1 for none)}.
    Q_PROPERTY(QVariantList rows READ rows NOTIFY rowsChanged)
    // Grows when labels or modifier states change.
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

public:
    explicit Controller(QObject *parent = nullptr);

    bool shown() const;
    bool canType() const;
    QVariantList rows() const;
    int revision() const;

    Q_INVOKABLE QString label(int code) const;
    // The shifted symbol shown small on a key that is not a letter.
    Q_INVOKABLE QString hint(int code) const;
    Q_INVOKABLE QString name(int code) const;
    // 0 off, 1 for the next key, 2 locked.
    Q_INVOKABLE int modifierState(int modifier) const;
    Q_INVOKABLE void tapModifier(int modifier);
    Q_INVOKABLE void press(int code);
    Q_INVOKABLE void release(int code);
    // Where the window takes the pointer.
    Q_INVOKABLE void setInputArea(QWindow *window, const QRectF &area);

public Q_SLOTS:
    Q_SCRIPTABLE void Show();
    Q_SCRIPTABLE void Hide();
    Q_SCRIPTABLE void Toggle();
    Q_SCRIPTABLE bool Visible() const;

Q_SIGNALS:
    Q_SCRIPTABLE void VisibleChanged(bool visible);
    void shownChanged();
    void rowsChanged();
    void revisionChanged();

private Q_SLOTS:
    void setGroup(uint group);

private:
    void setShown(bool shown);
    void rebuild();
    void touch();
    void repeat();

    Compositor m_compositor;
    KeyLogic::Modifiers m_modifiers;
    QList<KeyLogic::Event> m_stroke;
    QVariantList m_rows;
    QTimer m_repeat;
    QTimer m_quit;
    int m_repeating = 0;
    int m_delay = 600;
    int m_interval = 40;
    int m_group = 0;
    int m_revision = 0;
    bool m_shown = false;
    bool m_shortcutsLikeMac = false;
};
