// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Saves the windows of an application (Qt Quick or widgets) as pictures,
// for the tests:
// preloaded into the application (LD_PRELOAD), usually with
// QT_QPA_PLATFORM=offscreen, so it works with no screen at all.
//
//   GRAB_WINDOWS=/tmp/name-   where to save: name-0.png, name-1.png, ...
//   GRAB_DELAY_MS=3000        when, after the application starts
//   GRAB_QUIT=1               quit the application after saving
//   GRAB_SIZE=1024x640        resize the windows first (logical pixels)
//   GRAB_COUNT=5              take that many rounds of pictures, named
//                             name-<round>-<window>.png
//   GRAB_INTERVAL_MS=1000     the time between two rounds
//   GRAB_TITLES=1             also list the title of every visible widget
//                             window and the application's display name
//                             (Qt adds the display name to a title)
//   GRAB_KEYS=Down,Right      press these keys in the focused widget just
//                             before the pictures (Qt key names)
//   GRAB_KEYS_TARGET=Class    where the keys go when no widget has the focus
//   GRAB_DUMP=QToolButton     also list every visible widget of these
//                             classes (comma separated, exact class name)
//                             with its place and tool button mode
//   GRAB_HOLD=Back            press the left mouse button on the tool button
//                             with this text (mnemonic marks ignored), hold
//                             it for a second and list the pop-up menus
//                             that opened (a long press), before the pictures
//                             ("*" lists every widget)
//   GRAB_DUMP_HIDDEN=1        list the hidden widgets of those classes too
//   GRAB_TRUNCATED=1          also list every visible Qt Quick text that
//                             is cut short (its "truncated" property: elided
//                             or past its maximum lines), with its place
//   GRAB_ITEMS=name,name      also list the place (in the window) of every
//                             visible Qt Quick item with that objectName
//   GRAB_TABS=1               also list the tab texts of every tab bar and
//                             the texts of every label of the windows with
//                             widgets (QTabBar, QLabel), one line each
//   GRAB_WIDGETS=Class,Class  also list the place and size of the widgets of
//                             those classes (by class name), in their window
//   GRAB_TEXTS=1              also list every visible Qt Quick Text (its
//                             text), and the title of each window next to the
//                             application's display name, which Qt adds to
//                             the title on Wayland
//
// The pictures show what Qt Quick draws; what the compositor adds (the
// blur behind glass, shadows, the title bar) is not in them.

#include <QApplication>
#include <QCoreApplication>
#include <QEventLoop>
#include <QGuiApplication>
#include <QImage>
#include <QKeyEvent>
#include <QKeySequence>
#include <QLabel>
#include <QMenu>
#include <QMouseEvent>
#include <QTabBar>
#include <QToolButton>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QWidget>

#include <algorithm>
#include <memory>

namespace
{
// Texts drawn cut short, for the clipping check.
void listTruncated(QQuickItem *item, const QString &window)
{
    if (!item || !item->isVisible() || item->opacity() <= 0.01) {
        return;
    }
    const QVariant truncated = item->property("truncated");
    if (truncated.isValid() && truncated.toBool()) {
        const QRectF place = item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
        qInfo("grab-windows: TRUNCATED %s \"%s\" at %.0f,%.0f %.0fx%.0f", qPrintable(window),
              qPrintable(item->property("text").toString().left(80)), place.x(), place.y(), place.width(), place.height());
    }
    const auto children = item->childItems();
    for (QQuickItem *child : children) {
        listTruncated(child, window);
    }
}

// Every visible Text, for the checks of what an interface says.
void listTexts(QQuickItem *item)
{
    if (!item || !item->isVisible() || item->opacity() <= 0.01) {
        return;
    }
    if (item->inherits("QQuickText")) {
        const QString text = item->property("text").toString();
        if (!text.isEmpty()) {
            qInfo("grab-windows: TEXT %s", qPrintable(text.left(200).replace(u'\n', u' ')));
        }
    }
    const auto children = item->childItems();
    for (QQuickItem *child : children) {
        listTexts(child);
    }
}

// Places of the items asked for by objectName, for the layout checks.
void listItems(QQuickItem *item, const QStringList &names)
{
    if (!item || !item->isVisible()) {
        return;
    }
    if (!item->objectName().isEmpty() && names.contains(item->objectName())) {
        const QRectF place = item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
        qInfo("grab-windows: ITEM %s %.0f,%.0f %.0fx%.0f", qPrintable(item->objectName()), place.x(), place.y(), place.width(), place.height());
    }
    const auto children = item->childItems();
    for (QQuickItem *child : children) {
        listItems(child, names);
    }
}

// Visible widgets of the classes in GRAB_DUMP.
void dumpWidgets()
{
    const QStringList classes = qEnvironmentVariable("GRAB_DUMP").split(u',', Qt::SkipEmptyParts);
    if (classes.isEmpty() || !qobject_cast<QApplication *>(QCoreApplication::instance())) {
        return;
    }
    const auto widgets = QApplication::allWidgets();
    for (QWidget *widget : widgets) {
        if ((!widget->isVisible() && qEnvironmentVariable("GRAB_DUMP_HIDDEN").isEmpty()) || (!classes.contains(QString::fromLatin1(widget->metaObject()->className())) && !classes.contains(QStringLiteral("*")))) {
            continue;
        }
        const QPoint place = widget->mapToGlobal(QPoint(0, 0));
        QString extra;
        if (auto button = qobject_cast<QToolButton *>(widget)) {
            extra = QStringLiteral(" popupMode=%1 hasMenu=%2 text=\"%3\"").arg(int(button->popupMode())).arg(button->menu() != nullptr).arg(button->text());
        }
        if (auto label = qobject_cast<QLabel *>(widget)) {
            extra = QStringLiteral(" text=\"%1\"").arg(label->text());
        }
        qInfo("grab-windows: WIDGET %s%s \"%s\" at %d,%d %dx%d%s", widget->metaObject()->className(), widget->isVisible() ? "" : " (hidden)", qPrintable(widget->objectName()), place.x(), place.y(),
              widget->width(), widget->height(), qPrintable(extra));
    }
}

// The titles of the widget windows, as the application set them.
void listTitles()
{
    if (!qobject_cast<QApplication *>(QCoreApplication::instance())) {
        return;
    }
    qInfo("grab-windows: DISPLAYNAME \"%s\"", qPrintable(QGuiApplication::applicationDisplayName()));
    const auto widgets = QApplication::topLevelWidgets();
    for (QWidget *widget : widgets) {
        if (widget->isVisible() && widget->isWindow()) {
            qInfo("grab-windows: TITLE \"%s\"", qPrintable(widget->windowTitle()));
        }
    }
}

// Keys pressed in the focused widget, as a user at the keyboard would.
void pressKeys()
{
    const QStringList keys = qEnvironmentVariable("GRAB_KEYS").split(u',', Qt::SkipEmptyParts);
    for (const QString &name : keys) {
        QWidget *target = QApplication::focusWidget();
        // A window that was never activated (no screen) has no focus: the
        // keys go to the first visible widget of this class instead.
        const QString targetClass = qEnvironmentVariable("GRAB_KEYS_TARGET");
        if (!target && !targetClass.isEmpty()) {
            const auto widgets = QApplication::allWidgets();
            for (QWidget *candidate : widgets) {
                if (candidate->isVisible() && targetClass == QLatin1String(candidate->metaObject()->className())) {
                    target = candidate;
                    break;
                }
            }
        }
        const QKeyCombination combination = QKeySequence::fromString(name)[0];
        if (target && !target->window()->isActiveWindow()) {
            // Graphics views only give their items the focus in an active window.
            QApplication::setActiveWindow(target->window());
            QFocusEvent focusIn(QEvent::FocusIn, Qt::TabFocusReason);
            QCoreApplication::sendEvent(target, &focusIn);
            QCoreApplication::processEvents();
        }
        if (!target) {
            qInfo("grab-windows: KEY %s has no focused widget", qPrintable(name));
            continue;
        }
        QKeyEvent press(QEvent::KeyPress, combination.key(), combination.keyboardModifiers());
        QKeyEvent release(QEvent::KeyRelease, combination.key(), combination.keyboardModifiers());
        QCoreApplication::sendEvent(target, &press);
        QCoreApplication::sendEvent(target, &release);
        QCoreApplication::processEvents();
    }
}

// A long press on a tool button, then the pop-up menus that are open.
void holdButton()
{
    const QString wanted = qEnvironmentVariable("GRAB_HOLD");
    if (wanted.isEmpty() || !qobject_cast<QApplication *>(QCoreApplication::instance())) {
        return;
    }
    const auto buttons = QApplication::allWidgets();
    for (QWidget *widget : buttons) {
        auto button = qobject_cast<QToolButton *>(widget);
        if (!button || !button->isVisible() || QString(button->text()).remove(u'&') != wanted) {
            continue;
        }
        const QPointF local(button->width() / 2.0, button->height() / 2.0);
        const QPointF global = button->mapToGlobal(local);
        // A menu opens in a loop of its own, inside the press (one click
        // menu) or inside the button's timer (a long press), so the count is
        // taken, and the menus closed, from a timer of ours that runs in
        // whichever loop that is.
        auto done = std::make_shared<bool>(false);
        QTimer::singleShot(1200, qApp, [done, wanted] {
            int open = 0;
            const auto widgets = QApplication::allWidgets();
            for (QWidget *candidate : widgets) {
                if (qobject_cast<QMenu *>(candidate) && candidate->isVisible() && candidate->isWindow()) {
                    ++open;
                }
            }
            qInfo("grab-windows: HOLD \"%s\" opened %d menus", qPrintable(wanted), open);
            while (QWidget *popup = QApplication::activePopupWidget()) {
                popup->close();
            }
            *done = true;
        });
        QMouseEvent press(QEvent::MouseButtonPress, local, global, Qt::LeftButton, Qt::LeftButton, Qt::NoModifier);
        QCoreApplication::sendEvent(button, &press);
        while (!*done) {
            QCoreApplication::processEvents(QEventLoop::AllEvents, 50);
        }
        QMouseEvent release(QEvent::MouseButtonRelease, local, global, Qt::LeftButton, Qt::NoButton, Qt::NoModifier);
        QCoreApplication::sendEvent(button, &release);
        return;
    }
    qInfo("grab-windows: HOLD \"%s\" found no button", qPrintable(wanted));
}

// The tabs, the labels and the widgets of some classes in a window with
// widgets, for the layout checks.
void listWidgets(QWidget *window)
{
    if (qEnvironmentVariableIsSet("GRAB_TABS")) {
        const auto bars = window->findChildren<QTabBar *>();
        for (QTabBar *bar : bars) {
            QStringList texts;
            for (int i = 0; i < bar->count(); ++i) {
                texts.append(bar->tabText(i));
            }
            qInfo("grab-windows: TABS %d %s", int(bar->count()), qPrintable(texts.join(u'|')));
        }
        const auto labels = window->findChildren<QLabel *>();
        for (QLabel *label : labels) {
            if (label->isVisibleTo(window) && !label->text().isEmpty()) {
                qInfo("grab-windows: LABEL %s", qPrintable(label->text()));
            }
        }
    }
    if (qEnvironmentVariableIsSet("GRAB_WIDGETS")) {
        const QStringList classes = qEnvironmentVariable("GRAB_WIDGETS").split(u',');
        const auto widgets = window->findChildren<QWidget *>();
        for (QWidget *widget : widgets) {
            if (classes.contains(QString::fromLatin1(widget->metaObject()->className()))) {
                const QRect place(widget->mapTo(window, QPoint(0, 0)), widget->size());
                qInfo("grab-windows: WIDGET %s %s %d,%d %dx%d", widget->metaObject()->className(), widget->isVisibleTo(window) ? "visible" : "hidden",
                      place.x(), place.y(), place.width(), place.height());
            }
        }
    }
}

void grabAll(const QString &prefix)
{
    if (qEnvironmentVariableIsSet("GRAB_TITLES")) {
        listTitles();
    }
    dumpWidgets();
    holdButton();
    pressKeys();
    QCoreApplication::processEvents();

    int index = 0;
    const auto windows = QGuiApplication::topLevelWindows();
    for (QWindow *window : windows) {
        auto quick = qobject_cast<QQuickWindow *>(window);
        if (!quick || !quick->isVisible()) {
            continue;
        }
        const QString path = prefix + QString::number(index++) + QStringLiteral(".png");
        const bool saved = quick->grabWindow().save(path);
        qInfo("grab-windows: %s %s", qPrintable(path), saved ? "saved" : "failed");
        if (qEnvironmentVariableIsSet("GRAB_TRUNCATED")) {
            listTruncated(quick->contentItem(), path);
        }
        if (qEnvironmentVariableIsSet("GRAB_ITEMS")) {
            listItems(quick->contentItem(), qEnvironmentVariable("GRAB_ITEMS").split(u','));
        }
        if (qEnvironmentVariableIsSet("GRAB_TEXTS")) {
            qInfo("grab-windows: WINDOW title=\"%s\" display-name=\"%s\"", qPrintable(quick->title()), qPrintable(QGuiApplication::applicationDisplayName()));
            listTexts(quick->contentItem());
        }
    }
    // Widget windows, in an application with widgets.
    if (qobject_cast<QApplication *>(QCoreApplication::instance())) {
        const auto widgets = QApplication::topLevelWidgets();
        for (QWidget *widget : widgets) {
            if (!widget->isVisible() || !widget->isWindow()) {
                continue;
            }
            const QString path = prefix + QString::number(index++) + QStringLiteral(".png");
            const bool saved = widget->grab().save(path);
            qInfo("grab-windows: %s %s", qPrintable(path), saved ? "saved" : "failed");
            listWidgets(widget);
            if (qEnvironmentVariableIsSet("GRAB_TEXTS")) {
                qInfo("grab-windows: WINDOW title=\"%s\" display-name=\"%s\"", qPrintable(widget->windowTitle()), qPrintable(QGuiApplication::applicationDisplayName()));
            }
        }
    }
}

void grabLater()
{
    const QString prefix = qEnvironmentVariable("GRAB_WINDOWS");
    if (prefix.isEmpty()) {
        return;
    }
    const int delay = qEnvironmentVariableIsSet("GRAB_DELAY_MS") ? qEnvironmentVariableIntValue("GRAB_DELAY_MS") : 3000;
    const QStringList size = qEnvironmentVariable("GRAB_SIZE").split(u'x');
    if (size.size() == 2) {
        QTimer::singleShot(delay / 2, qApp, [size] {
            const auto windows = QGuiApplication::topLevelWindows();
            for (QWindow *window : windows) {
                if (window->isVisible()) {
                    window->resize(size.at(0).toInt(), size.at(1).toInt());
                }
            }
        });
    }
    const int count = qEnvironmentVariableIsSet("GRAB_COUNT") ? qEnvironmentVariableIntValue("GRAB_COUNT") : 0;
    const int interval = qEnvironmentVariableIsSet("GRAB_INTERVAL_MS") ? qEnvironmentVariableIntValue("GRAB_INTERVAL_MS") : 1000;
    for (int round = 0; round < std::max(count, 1); ++round) {
        const QString roundPrefix = count > 0 ? prefix + QString::number(round) + u'-' : prefix;
        const bool last = round == std::max(count, 1) - 1;
        QTimer::singleShot(delay + round * interval, qApp, [roundPrefix, last] {
            grabAll(roundPrefix);
            if (last && qEnvironmentVariableIsSet("GRAB_QUIT")) {
                QCoreApplication::exit(0);
            }
        });
    }
}
}

Q_COREAPP_STARTUP_FUNCTION(grabLater)
