// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

class QQmlEngine;
class QTimer;
class QWindow;

// The desktop portal's application chooser backend
// (org.freedesktop.impl.portal.AppChooser, version 2) and the question it
// shows. See chooserpolicy.h for when it answers without a window.
class AppChooser : public QObject
{
    Q_OBJECT
    // What the question is about: a file name or a link.
    Q_PROPERTY(QString subject READ subject NOTIFY changed)
    // "Always open ... with this app", with the name of the kind of file.
    Q_PROPERTY(QString alwaysLabel READ alwaysLabel NOTIFY changed)
    // The applications to choose from: maps with id, name, icon and group
    // ("recommended" or "other"), the recommended ones first.
    Q_PROPERTY(QVariantList apps READ apps NOTIFY changed)
    // The one to select first: the last choice or the default.
    Q_PROPERTY(QString preselected READ preselected NOTIFY changed)

public:
    explicit AppChooser(QQmlEngine *engine, QObject *parent = nullptr);

    QString subject() const;
    QString alwaysLabel() const;
    QVariantList apps() const;
    QString preselected() const;

    // The two methods of the interface. The answer to the first goes to
    // `message` when the user has chosen (or at once).
    void chooseApplication(const QDBusObjectPath &handle, const QString &appId, const QStringList &choices, const QVariantMap &options, const QDBusMessage &message);
    void updateChoices(const QDBusObjectPath &handle, const QStringList &choices);
    // The portal withdrew the question (org.freedesktop.impl.portal.Request.Close).
    void close(const QDBusObjectPath &handle);

    // From the window.
    Q_INVOKABLE void choose(const QString &id, bool always);
    Q_INVOKABLE void cancel();

Q_SIGNALS:
    void changed();

private:
    void finish(uint response, const QVariantMap &results);
    void build(const QStringList &choices);
    void idleLater();

    QQmlEngine *m_engine;
    QPointer<QWindow> m_window;
    QTimer *m_idle;
    QDBusMessage m_message;
    QDBusObjectPath m_handle;
    QString m_contentType;
    QString m_uri;
    QString m_lastChoice;
    QStringList m_choices;
    QVariantList m_apps;
    bool m_asking = false;
};
