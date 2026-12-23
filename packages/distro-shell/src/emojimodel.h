/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QAbstractListModel>
#include <QHash>
#include <QList>
#include <QStringList>

// The emoji of the emoji panel, from the dictionaries Plasma ships (names and
// keywords in the user's language and in English). They are read the first
// time the panel opens. An emoji that comes in several skin tones is listed
// once, in the tone the user chose.
class EmojiModel : public QAbstractListModel
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.@DISTRO_ID@.Emoji")
    // Words to look for; while there are any, every category is searched.
    Q_PROPERTY(QString query READ query WRITE setQuery NOTIFY filterChanged)
    // 0 for the ones used last, otherwise a category of the dictionary.
    Q_PROPERTY(int category READ category WRITE setCategory NOTIFY filterChanged)
    // 0 for the standard colour, then 1 (light) to 5 (dark).
    Q_PROPERTY(int tone READ tone WRITE setTone NOTIFY toneChanged)
    Q_PROPERTY(bool hasRecent READ hasRecent NOTIFY recentChanged)

public:
    enum Roles {
        TextRole = Qt::UserRole + 1,
        NameRole,
    };

    struct Emoji {
        QString text;
        QString name;
        QString words;
        int category = 0;
        QStringList tones; // five entries, or none
    };

    explicit EmojiModel(QObject *parent = nullptr, const QString &folder = QStringLiteral("/usr/share/plasma/emoji"));

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString query() const { return m_query; }
    void setQuery(const QString &query);
    int category() const { return m_category; }
    void setCategory(int category);
    int tone() const { return m_tone; }
    void setTone(int tone);
    bool hasRecent() const { return !m_recent.isEmpty(); }

    // Reads the dictionaries, once.
    Q_INVOKABLE void load();
    // Puts the emoji of ROW on the clipboard and among the ones used last.
    Q_INVOKABLE void copy(int row);

    // Opens or closes the panel; called by the emoji shortcut.
    Q_INVOKABLE Q_SCRIPTABLE void toggle() { Q_EMIT toggleRequested(); }

    // The entries of a dictionary, empty when it cannot be read.
    static QList<Emoji> readDictionary(const QString &file);
    // TEXT without skin tones and presentation marks, and the tone it has:
    // 0 for none, -1 for two people in different tones.
    static QString plain(const QString &text, int *tone);

Q_SIGNALS:
    void filterChanged();
    void toneChanged();
    void recentChanged();
    void toggleRequested();

private:
    void refilter();
    QString shown(const Emoji &emoji) const;

    QString m_folder;
    bool m_loaded = false;
    QList<Emoji> m_all;
    QHash<QString, int> m_byPlain;
    QList<int> m_visible;
    QStringList m_recent;
    QString m_query;
    int m_category = 1;
    int m_tone = 0;
};
