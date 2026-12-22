/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "spotlightanswer.h"

#include <QDateTime>
#include <QLocale>
#include <QObject>
#include <QStringList>

// The instant answer to what is typed in Search: sums, conversions, dates
// and clocks, worked out on this computer. Nothing here opens a connection.
class SpotlightAnswers : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString query READ query WRITE setQuery NOTIFY queryChanged)
    Q_PROPERTY(bool valid READ valid NOTIFY answerChanged)
    // The last answer stays readable while the card leaves.
    Q_PROPERTY(QString result READ result NOTIFY answerChanged)
    Q_PROPERTY(QString title READ title NOTIFY answerChanged)
    Q_PROPERTY(QString detail READ detail NOTIFY answerChanged)
    Q_PROPERTY(QStringList alternatives READ alternatives NOTIFY answerChanged)

public:
    explicit SpotlightAnswers(QObject *parent = nullptr);

    static SpotlightAnswer evaluate(const QString &query, const QLocale &locale, const QDateTime &now);

    QString query() const;
    void setQuery(const QString &query);
    bool valid() const;
    QString result() const;
    QString title() const;
    QString detail() const;
    QStringList alternatives() const;

    // Puts the result (-1) or one of the alternatives on the clipboard.
    Q_INVOKABLE bool copy(int alternative = -1);

Q_SIGNALS:
    void queryChanged();
    void answerChanged();

private:
    QString m_query;
    SpotlightAnswer m_answer;
    bool m_valid = false;
};
