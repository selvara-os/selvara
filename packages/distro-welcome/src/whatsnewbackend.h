// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QVariantList>

// The data of the "What's new" screen: the release notes the base package
// ships, in the system's language, and the record of the version the user
// has already seen.
class WhatsNewBackend : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString title READ title CONSTANT)
    Q_PROPERTY(QString date READ date CONSTANT)
    Q_PROPERTY(QString summary READ summary CONSTANT)
    // [{icon, title, text}]
    Q_PROPERTY(QVariantList cards READ cards CONSTANT)
    // [{group, items}]
    Q_PROPERTY(QVariantList fixed READ fixed CONSTANT)
    Q_PROPERTY(bool valid READ valid CONSTANT)

public:
    // The release notes file; a different one only for the tests.
    explicit WhatsNewBackend(const QString &notesFile, QObject *parent = nullptr);

    static QString defaultNotesFile();
    // The version of the installed system (os-release VERSION_ID).
    static QString installedVersion();

    // Whether the screen is due at this login. A fresh installation never
    // sees it (the Welcome app owns that first login): the version is
    // recorded and nothing is shown. When it is due, the version is
    // recorded at once, so the screen appears once for a version even if
    // the session ends before the user closes it.
    static bool dueAtLogin(const QString &notesFile);

    QString title() const;
    QString date() const;
    QString summary() const;
    QVariantList cards() const;
    QVariantList fixed() const;
    bool valid() const;

private:
    QString m_title;
    QString m_date;
    QString m_summary;
    QVariantList m_cards;
    QVariantList m_fixed;
    bool m_valid = false;
};
