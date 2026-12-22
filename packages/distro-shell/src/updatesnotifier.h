/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QTimer>

class UpdatesStatus;

// What the session tells about updates, through its notification server
// (the shell's own, which keeps notifications back during Do Not Disturb):
// - when an update becomes available, one quiet notification that says its
//   kind ("Nightly 3 available", "Security Update available"), once for
//   each update (ADR-0303); none while it is dismissed or chosen for
//   tonight; its Show action opens Settings > Software Update;
// - after login, the outcome of an update installed at the last restart
//   (ADR-0382): "<name> was updated to <version>", or that it could not be
//   installed, from /var/lib/@DISTRO_ID@/update-result, once per update;
// - "Update Tonight" (ADR-0383): while the user chose it and an update is
//   waiting for a restart, the session restarts between 2 and 5 at night
//   if the computer is plugged in and the screen is locked, through the
//   normal logout, so apps with unsaved documents still ask first.
class UpdatesNotifier : public QObject
{
    Q_OBJECT

public:
    explicit UpdatesNotifier(UpdatesStatus *status, QObject *parent = nullptr);

    // Whether a restart at this time may install a waiting update tonight.
    static bool isNight(int hour);
    // The notification texts for an update-result file: title and body,
    // empty when there is nothing to tell.
    static QStringList resultTexts(const QString &result, const QString &name, const QString &version, const QString &reason = {});

private Q_SLOTS:
    void onActionInvoked(uint id, const QString &action);

private:
    void updateAppeared();
    void reportLastUpdate();
    void checkTonight();
    void notify(const QString &title, const QString &body, bool withShow, uint *id);

    UpdatesStatus *m_status;
    uint m_notification = 0;
    uint m_resultNotification = 0;
    QTimer m_night;
};
