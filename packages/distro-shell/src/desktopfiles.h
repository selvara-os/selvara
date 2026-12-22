/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QHash>
#include <QList>
#include <QObject>
#include <QPair>
#include <QPointF>
#include <QStringList>
#include <QUrl>
#include <QVariantList>

// What the desktop does with files: a drop on one of its icons (the Trash, a
// folder or a disk, or an application that opens that kind of file) or on the
// desktop itself, dragging its icons, renaming and emptying the Trash. Moving
// to the Trash, moving, copying and renaming can be taken back (Ctrl+Z on the
// desktop, and the Undo button of the notification that follows a move to the
// Trash), so a mistaken drop never loses anything.
class KJob;
class QQuickItem;

class DesktopFiles : public QObject
{
    Q_OBJECT
    // True while the last trash, move or copy can be taken back.
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY undoChanged)
    // What "Undo" would take back, e.g. "Move to Trash".
    Q_PROPERTY(QString undoText READ undoText NOTIFY undoChanged)
    // The desktop icons being dragged right now, by their ids, and the
    // addresses of those among them that are files; empty otherwise. A drop
    // of these on the desktop itself only puts the icons in another place.
    Q_PROPERTY(QStringList draggedIds READ draggedIds NOTIFY draggedChanged)
    Q_PROPERTY(QStringList draggedPaths READ draggedPaths NOTIFY draggedChanged)

public:
    explicit DesktopFiles(QObject *parent = nullptr);

    bool canUndo() const;
    QString undoText() const;
    QStringList draggedIds() const;
    QStringList draggedPaths() const;

    // What letting the files go on this icon would do: "trash", "move",
    // "copy", "link", "open" or "" when the icon does not take them. The
    // action follows the keys the way Files does (Shift moves, Ctrl copies,
    // Ctrl+Shift or Alt makes a link); without a key a file moves within
    // its disk and is copied onto another one.
    Q_INVOKABLE QString dropAction(const QString &kind, const QString &entryUrl, const QStringList &paths, int modifiers) const;
    // The sentence shown while the files are held over the icon; name is
    // what the icon is called and entryUrl the desktop entry, for an
    // application.
    Q_INVOKABLE QString dropLabel(const QString &kind, const QString &name, const QString &entryUrl, const QStringList &paths, int modifiers) const;

    // Moves the files to the Trash and says so, with Undo.
    Q_INVOKABLE void trash(const QStringList &paths);
    // Moves (Shift) or copies (Ctrl) the files into a folder.
    Q_INVOKABLE void transfer(const QStringList &paths, const QString &directory, bool copy);
    // Makes a link to each file in a folder.
    Q_INVOKABLE void link(const QStringList &paths, const QString &directory);
    // Carries out a "move", "copy" or "link" from dropAction.
    Q_INVOKABLE void carry(const QString &action, const QStringList &paths, const QString &directory);
    // Starts dragging desktop icons, with the picture of the one under the
    // pointer (iconSize logical pixels, held at hotSpot). Their files can be
    // let go in any window (Files, the dock, a folder on the desktop); the
    // system places (paths holds only files) can only change place. False
    // when no drag can start.
    Q_INVOKABLE bool startDrag(QQuickItem *source,
                               const QStringList &ids,
                               const QStringList &paths,
                               const QString &iconName,
                               const QPointF &hotSpot,
                               int iconSize);
    // Gives a file another name in the same folder, the way Files does, and
    // can be taken back. False, with the reason told in plain words, when the
    // name cannot be used; false too, silently, when nothing would change.
    Q_INVOKABLE bool rename(const QUrl &url, const QString &newName);
    // What is wrong with a new name for a file, in plain words, or "".
    Q_INVOKABLE static QString nameProblem(const QString &name);
    // Deletes what is in the Trash for good. The desktop asks first.
    Q_INVOKABLE void emptyTrash();
    // Tells the user that something did not work, in plain words.
    Q_INVOKABLE void reportFailure(const QString &title, const QString &message);
    // Opens the files with the application of a desktop entry.
    Q_INVOKABLE void openWith(const QString &desktopEntry, const QStringList &paths);
    // Takes back the last trash, move or copy.
    Q_INVOKABLE void undo();

Q_SIGNALS:
    void undoChanged();
    void draggedChanged();
    // A file of this folder is about to be given another name (a rename or
    // its undo): its icon keeps its place.
    void renaming(const QUrl &from, const QUrl &to);
    // The drag started by startDrag ended with this Qt::DropAction
    // (Qt::IgnoreAction when nothing took it).
    void dragFinished(int action);
    // A file was moved (to the Trash, into a folder, or back): the desktop
    // has to read its folders again, or an icon keeps the look it had.
    void changed();
    // Something that could not be done, with the reason in plain words.
    void failed(const QString &message);

private Q_SLOTS:
    // The Undo button of the notification that followed a drop.
    void onActionInvoked(uint id, const QString &action);

private:
    struct Undo {
        enum Kind {
            None,
            Trash,
            Move,
            Copy,
            Link,
            Rename,
        };
        Kind kind = None;
        // Trash: the item in the Trash and where it came from. Move, copy
        // and rename: the file that was made and where it came from.
        QList<QPair<QUrl, QUrl>> items;
    };

    void recorded(const Undo &undo);
    void forget();
    void notify(const QString &title, const QString &body, bool withUndo, const QString &iconName = QString());
    void sayFailed(const QString &message);
    // Why a job failed, in plain words.
    static QString whatWentWrong(KJob *job);
    void renameTo(const QUrl &from, const QUrl &to, bool isUndo);

    Undo m_undo;
    QStringList m_draggedIds;
    QStringList m_dragged;
    uint m_notification = 0;
};
