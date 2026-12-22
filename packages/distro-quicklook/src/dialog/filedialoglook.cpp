// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Quick Look in open and save dialogs, second half (ADR-0925). The space bar
// on a selected file in the dialog's file view asks the Quick Look program
// (org.@DISTRO_ID@.QuickLook) to show it above the dialog. Only that view is
// filtered: the name and filter fields, the places list and every other
// widget get their keys as before. A space typed while the view is searching
// by typed letters stays part of the search.
//
// A save dialog puts the focus in the name field when a file is first
// clicked, to type a new name. Until something is typed or clicked there, a
// space still belongs to the clicked file and opens the look (owner, 5
// December); from then on the name field gets every key.
//
// Quick Look's window normally takes the keyboard and reports the file it
// moves to (Selected), which the dialog then selects. Should the keyboard stay
// with the dialog, the arrows move the selection there and the look follows,
// and Space or Escape close the look without reaching the dialog.

#include <KDirModel>
#include <KDirOperator>
#include <KFileItem>
#include <KFileWidget>
#include <KUrlComboBox>

#include <QAbstractItemView>
#include <QApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QElapsedTimer>
#include <QItemSelectionModel>
#include <QKeyEvent>
#include <QLineEdit>
#include <QLoggingCategory>
#include <QPointer>
#include <QTimer>

#include <algorithm>

Q_LOGGING_CATEGORY(DIALOG_LOOK, "org.@DISTRO_ID@.quicklook.dialog", QtWarningMsg)

namespace
{
const QString s_service = QStringLiteral("org.@DISTRO_ID@.QuickLook");
const QString s_path = QStringLiteral("/QuickLook");

QString localPathAt(const QModelIndex &index)
{
    const auto item = index.data(KDirModel::FileItemRole).value<KFileItem>();
    if (item.isNull()) {
        return {};
    }
    const QUrl url = item.mostLocalUrl();
    return url.isLocalFile() ? url.toLocalFile() : QString();
}
}

class FileDialogLook : public QObject
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID "org.@DISTRO_ID@.QuickLook.FileDialog")

public:
    FileDialogLook()
    {
        // The selection settles (a key moves the current item and then
        // selects it) before the look follows it.
        m_follow.setSingleShot(true);
        m_follow.setInterval(0);
        connect(&m_follow, &QTimer::timeout, this, &FileDialogLook::followSelection);
    }

    // The focus is on a widget inside a file dialog.
    Q_INVOKABLE void attach(QObject *focus)
    {
        auto *view = qobject_cast<QAbstractItemView *>(focus);
        // Only the file view, which belongs to the dialog's KDirOperator.
        if (view && operatorOf(view)) {
            // Installing again moves the filter in front of any other.
            view->installEventFilter(this);
            view->viewport()->installEventFilter(this);
            return;
        }
        auto *widget = qobject_cast<QWidget *>(focus);
        if (widget && m_clicked && widget->window() == m_clicked->window() && isNameField(widget)) {
            // The focus a click on a file moved to the name field.
            KUrlComboBox *name = fileWidgetOf(widget)->locationEdit();
            m_name = name;
            name->installEventFilter(this);
            if (name->lineEdit()) {
                name->lineEdit()->installEventFilter(this);
            }
        } else {
            m_clicked = nullptr;
        }
    }

    bool eventFilter(QObject *watched, QEvent *event) override
    {
        if (watched == m_window && event->type() == QEvent::Hide) {
            // The dialog was accepted, cancelled or closed.
            close();
            return false;
        }
        if (m_name && (watched == m_name || watched == m_name->lineEdit())) {
            return nameFieldEvent(event);
        }
        if (event->type() == QEvent::MouseButtonPress) {
            if (auto *clicked = qobject_cast<QAbstractItemView *>(watched->parent()); clicked && watched == clicked->viewport()) {
                m_clicked = static_cast<QMouseEvent *>(event)->button() == Qt::LeftButton ? clicked : nullptr;
            }
            return false;
        }
        if (event->type() != QEvent::KeyPress && event->type() != QEvent::ShortcutOverride) {
            return false;
        }
        auto *view = qobject_cast<QAbstractItemView *>(watched);
        if (!view) {
            return false;
        }
        auto *key = static_cast<QKeyEvent *>(event);
        const bool plain = !(key->modifiers() & ~Qt::KeypadModifier);
        const bool mine = m_open && view == m_view;
        const bool space = plain && key->key() == Qt::Key_Space;
        const bool escape = mine && plain && key->key() == Qt::Key_Escape;
        if (event->type() == QEvent::ShortcutOverride) {
            // Ours as a key press, not as somebody's shortcut.
            if (escape || (space && (mine || canOpen(view)))) {
                event->accept();
                return true;
            }
            return false;
        }
        if (escape || (space && mine)) {
            if (!key->isAutoRepeat()) {
                close();
            }
            return true;
        }
        if (space && canOpen(view)) {
            if (!key->isAutoRepeat()) {
                open(view);
            }
            return true;
        }
        // A key in the view, also the one that goes to the name field.
        m_clicked = nullptr;
        if (!key->text().isEmpty() && key->text().at(0).isPrint() && !(key->modifiers() & (Qt::ControlModifier | Qt::AltModifier | Qt::MetaModifier))) {
            m_typed.start();
        }
        return false;
    }

private Q_SLOTS:
    // Quick Look moved to another file: the dialog selects it.
    void lookSelected(const QString &path)
    {
        if (!m_open || !m_view || path == m_shown || !m_files.contains(path)) {
            return;
        }
        QAbstractItemModel *model = m_view->model();
        for (int row = 0; row < model->rowCount(m_root); ++row) {
            const QModelIndex index = model->index(row, 0, m_root);
            if (localPathAt(index) == path) {
                m_shown = path;
                // With several files chosen the choice stays; only the
                // current one moves.
                m_view->selectionModel()->setCurrentIndex(
                    index, m_several ? QItemSelectionModel::NoUpdate : QItemSelectionModel::ClearAndSelect | QItemSelectionModel::Rows);
                m_view->scrollTo(index);
                keepKeysInView();
                qCInfo(DIALOG_LOOK) << "selected" << path;
                return;
            }
        }
    }

    void lookClosed()
    {
        // A look that closed before a newer request reached it is not this one.
        if (m_pending == 0) {
            forget();
        }
    }

private:
    static KDirOperator *operatorOf(QWidget *widget)
    {
        for (QWidget *parent = widget->parentWidget(); parent; parent = parent->parentWidget()) {
            if (auto *dirOperator = qobject_cast<KDirOperator *>(parent)) {
                return dirOperator;
            }
        }
        return nullptr;
    }

    static KFileWidget *fileWidgetOf(QWidget *widget)
    {
        for (QWidget *parent = widget; parent; parent = parent->parentWidget()) {
            if (auto *fileWidget = qobject_cast<KFileWidget *>(parent)) {
                return fileWidget;
            }
        }
        return nullptr;
    }

    static bool isNameField(QWidget *widget)
    {
        KFileWidget *fileWidget = fileWidgetOf(widget);
        KUrlComboBox *name = fileWidget ? fileWidget->locationEdit() : nullptr;
        return name && (widget == name || name->isAncestorOf(widget));
    }

    // The name field right after a click on a file: a space is still the
    // file's. Anything else typed or clicked there makes the field the
    // person's, until the next click on a file.
    bool nameFieldEvent(QEvent *event)
    {
        if (event->type() == QEvent::MouseButtonPress || event->type() == QEvent::InputMethod) {
            m_clicked = nullptr;
            return false;
        }
        if (!m_clicked || (event->type() != QEvent::KeyPress && event->type() != QEvent::ShortcutOverride)) {
            return false;
        }
        auto *key = static_cast<QKeyEvent *>(event);
        const bool space = key->key() == Qt::Key_Space && !(key->modifiers() & ~Qt::KeypadModifier);
        if (space && canOpen(m_clicked)) {
            if (event->type() == QEvent::ShortcutOverride) {
                event->accept();
            } else if (!key->isAutoRepeat()) {
                QAbstractItemView *view = m_clicked;
                m_clicked = nullptr;
                open(view);
                keepKeysInView();
            }
            return true;
        }
        const bool modifier = key->key() == Qt::Key_Shift || key->key() == Qt::Key_Control || key->key() == Qt::Key_Alt || key->key() == Qt::Key_Meta;
        if (event->type() == QEvent::KeyPress && !modifier) {
            m_clicked = nullptr;
        }
        return false;
    }

    static QModelIndex chosenIndex(QAbstractItemView *view)
    {
        const QItemSelectionModel *selection = view->selectionModel();
        if (!selection) {
            return {};
        }
        const QModelIndex current = view->currentIndex();
        if (current.isValid() && selection->isSelected(current)) {
            return current.siblingAtColumn(0);
        }
        const QModelIndexList selected = selection->selectedIndexes();
        return selected.isEmpty() ? QModelIndex() : selected.constFirst().siblingAtColumn(0);
    }

    bool canOpen(QAbstractItemView *view) const
    {
        // A space inside a search by typed letters belongs to the search.
        if (m_typed.isValid() && m_typed.elapsed() < QApplication::keyboardInputInterval()) {
            return false;
        }
        return !localPathAt(chosenIndex(view)).isEmpty();
    }

    void open(QAbstractItemView *view)
    {
        listen();
        m_view = view;
        m_open = true;
        m_window = view->window();
        m_window->installEventFilter(this);
        const QModelIndex index = chosenIndex(view);
        m_root = index.parent();
        // Several chosen files: the look moves through those. One: through
        // the folder, in the order of the view.
        QList<int> rows;
        const QModelIndexList selected = view->selectionModel()->selectedIndexes();
        for (const QModelIndex &chosen : selected) {
            if (chosen.column() == 0 && chosen.parent() == index.parent()) {
                rows.append(chosen.row());
            }
        }
        m_several = rows.size() > 1;
        if (!m_several) {
            rows.clear();
            for (int row = 0; row < view->model()->rowCount(m_root); ++row) {
                rows.append(row);
            }
        }
        std::sort(rows.begin(), rows.end());
        m_files.clear();
        for (const int row : std::as_const(rows)) {
            const QString path = localPathAt(view->model()->index(row, 0, m_root));
            if (!path.isEmpty()) {
                m_files.append(path);
            }
        }
        m_viewConnections = {
            connect(view->selectionModel(), &QItemSelectionModel::currentChanged, this, [this] {
                m_follow.start();
            }),
            connect(view, &QObject::destroyed, this, &FileDialogLook::close),
            connect(operatorOf(view), &KDirOperator::urlEntered, this, &FileDialogLook::close),
        };
        show(index);
    }

    void followSelection()
    {
        if (!m_open || !m_view) {
            return;
        }
        keepKeysInView();
        const QModelIndex index = m_view->currentIndex().siblingAtColumn(0);
        const QString path = localPathAt(index);
        if (!path.isEmpty() && path != m_shown && m_files.contains(path)) {
            show(index);
        }
    }

    // A save dialog moves the focus to the name field whenever a file is
    // selected. While a look walks through the files the keys stay with the
    // view, where they were when it opened: the next space is for the look.
    void keepKeysInView()
    {
        QTimer::singleShot(0, this, [view = m_view] {
            if (view) {
                view->setFocus(Qt::OtherFocusReason);
            }
        });
    }

    void show(const QModelIndex &index)
    {
        m_shown = localPathAt(index);
        const QRect item = m_view->visualRect(index);
        const QRect origin(m_view->viewport()->mapTo(m_window.data(), item.topLeft()), item.size());
        auto call = QDBusMessage::createMethodCall(s_service, s_path, s_service, QStringLiteral("Show"));
        // The up and down keys move too, in both kinds of view.
        call << m_files << m_shown << origin.x() << origin.y() << origin.width() << origin.height() << true << m_window->width() << m_window->height();
        ++m_pending;
        auto *pending = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call), this);
        connect(pending, &QDBusPendingCallWatcher::finished, this, [this, pending] {
            pending->deleteLater();
            --m_pending;
            if (pending->isError()) {
                qCWarning(DIALOG_LOOK) << "Quick Look did not answer:" << pending->error().message();
                forget();
            }
        });
        qCInfo(DIALOG_LOOK) << "show" << m_shown;
    }

    void close()
    {
        if (!m_open) {
            return;
        }
        forget();
        QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(s_service, s_path, s_service, QStringLiteral("Close")));
    }

    void forget()
    {
        if (!m_open) {
            return;
        }
        m_open = false;
        m_follow.stop();
        for (const auto &connection : std::as_const(m_viewConnections)) {
            disconnect(connection);
        }
        m_viewConnections.clear();
        if (m_window) {
            m_window->removeEventFilter(this);
        }
        m_window = nullptr;
        m_files.clear();
        m_shown.clear();
        qCInfo(DIALOG_LOOK) << "closed";
    }

    void listen()
    {
        if (m_listening) {
            return;
        }
        m_listening = true;
        QDBusConnection bus = QDBusConnection::sessionBus();
        bus.connect(s_service, s_path, s_service, QStringLiteral("Selected"), this, SLOT(lookSelected(QString)));
        bus.connect(s_service, s_path, s_service, QStringLiteral("Closed"), this, SLOT(lookClosed()));
        auto *watcher = new QDBusServiceWatcher(s_service, bus, QDBusServiceWatcher::WatchForUnregistration, this);
        connect(watcher, &QDBusServiceWatcher::serviceUnregistered, this, &FileDialogLook::forget);
    }

    QPointer<QAbstractItemView> m_view;
    // The view a file was last clicked in, while nothing else happened.
    QPointer<QAbstractItemView> m_clicked;
    QPointer<KUrlComboBox> m_name;
    QPointer<QWidget> m_window;
    QPersistentModelIndex m_root;
    QList<QMetaObject::Connection> m_viewConnections;
    QStringList m_files;
    QString m_shown;
    QElapsedTimer m_typed;
    QTimer m_follow;
    int m_pending = 0;
    bool m_open = false;
    bool m_several = false;
    bool m_listening = false;
};

#include "filedialoglook.moc"
