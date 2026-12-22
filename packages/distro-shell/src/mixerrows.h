/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QList>
#include <QString>

#include <utility>

// Which applications the Control Center's app volume page lists, and when
// (ADR-0935). It is a rule on a clock the caller gives, so it needs no sound
// server and is tested without one.
//
// An application is listed once it plays (AppAudio::playing, which already
// ignores a short notification sound) or has had a stream to control for
// settleMs without a break (a player that is paused). A short event stream
// never gets that far, so no row flashes. A listed application whose sound
// has gone stays for lingerMs, so that the rows do not jump while a track
// changes or a call is joined again.
class MixerRows
{
public:
    static constexpr qint64 settleMs = 2000;
    static constexpr qint64 lingerMs = 5000;

    // An application that has sound to control now.
    struct App {
        QString appId;
        QString name;
        bool playing = false;
    };
    struct Row {
        QString appId;
        QString name;
        // Its sound has gone and it stays for a moment: nothing can be
        // changed.
        bool leaving = false;
        bool operator==(const Row &other) const = default;
    };

    // The applications that have sound to control at time now (ms, any
    // steady clock). Returns whether the rows changed.
    bool update(qint64 now, const QList<App> &apps);
    // In the order of their names.
    QList<Row> rows() const;
    // Milliseconds from now until the rows change by the passing of time
    // alone, or -1 when nothing is waiting.
    qint64 nextChange(qint64 now) const;
    void clear();

private:
    struct Entry {
        QString name;
        // Since when the sound has been there without a break; -1 when not.
        qint64 since = -1;
        // When its sound was found to have gone.
        qint64 last = 0;
        bool shown = false;
        bool touched = false;
    };
    QList<std::pair<QString, Entry>> m_entries;
    Entry *find(const QString &appId);
};
