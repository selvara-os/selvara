// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Drives Quick Look inside the window of Files in a throw-away session
// (tests/files/test-quicklook-inwindow.sh): a Qt generic plugin loaded into
// Files that presses keys through the window system path, reads the state of
// the view and saves pictures of the window. DISTRO_ID is set at build time.
//
// Environment: QLPROBE_DIR is the folder Files shows (a-folder, b-picture.png,
// c-document.pdf, d-video.mp4, e-song.ogg, f-code.py); QLPROBE_OUT the folder
// for the pictures; QLPROBE_MODE is "full" or "missing" (Quick Look's module
// is not installed).

#include <QAction>
#include <QApplication>
#include <QClipboard>
#include <QFile>
#include <QGenericPlugin>
#include <QMimeData>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWidget>
#include <QQuickWindow>
#include <QTest>
#include <QTimer>
#include <QUrl>
#include <QWidget>
#include <QWindow>

#include <cstdio>

namespace
{
class Probe : public QObject
{
public:
    Probe()
    {
        QTimer::singleShot(4000, this, [this] {
            run();
        });
    }

    bool eventFilter(QObject *watched, QEvent *event) override
    {
        if ((watched == m_window && (event->type() == QEvent::WinIdChange || event->type() == QEvent::Hide))
            || (watched == m_handle && event->type() == QEvent::PlatformSurface)) {
            std::fprintf(stderr, "probe: window event %d\n", int(event->type()));
            ++m_surfaceChanges;
        }
        return false;
    }

private:
    QWidget *m_window = nullptr;
    QWindow *m_handle = nullptr;
    int m_surfaceChanges = 0;
    int m_failures = 0;
    const QString m_dir = qEnvironmentVariable("QLPROBE_DIR");
    const QString m_out = qEnvironmentVariable("QLPROBE_OUT");

    void check(const char *name, bool ok, const QString &detail = {})
    {
        std::fprintf(stderr, "probe: %s %s %s\n", ok ? "PASS" : "FAIL", name, qPrintable(detail));
        m_failures += ok ? 0 : 1;
    }
    QString file(const char *name) const
    {
        return m_dir + QLatin1Char('/') + QLatin1String(name);
    }
    void key(Qt::Key k, Qt::KeyboardModifiers modifiers = Qt::NoModifier, int wait = 150)
    {
        QTest::keyClick(m_window->windowHandle(), k, modifiers);
        QTest::qWait(wait);
    }
    QQuickWidget *overlay() const
    {
        return m_window->findChild<QQuickWidget *>(QStringLiteral("quickLookView"));
    }
    QObject *view() const
    {
        return overlay() ? overlay()->rootObject() : nullptr;
    }
    bool flag(const char *name) const
    {
        return view() && view()->property(name).toBool();
    }
    bool open() const
    {
        return flag("active") && !flag("closing") && overlay()->isVisible();
    }
    bool gone() const
    {
        return !flag("active") && (!overlay() || !overlay()->isVisible());
    }
    QObject *backend() const
    {
        return overlay() ? overlay()->engine()->rootContext()->contextProperty(QStringLiteral("quickLookBackend")).value<QObject *>() : nullptr;
    }
    QString shownPath() const
    {
        return backend() ? backend()->property("path").toString() : QString();
    }
    static QObject *find(QObject *from, const char *className)
    {
        if (!from) {
            return nullptr;
        }
        if (QByteArray(from->metaObject()->className()).startsWith(className)) {
            return from;
        }
        QObjectList children = from->children();
        if (auto *item = qobject_cast<QQuickItem *>(from)) {
            const auto items = item->childItems();
            for (QQuickItem *child : items) {
                if (child->parent() != from) {
                    children << child;
                }
            }
        }
        for (QObject *child : std::as_const(children)) {
            if (QObject *found = find(child, className)) {
                return found;
            }
        }
        return nullptr;
    }
    QObject *panel() const
    {
        return find(view(), "LookPanel");
    }
    QObject *player() const
    {
        return find(view(), "QQuickMediaPlayer") ? find(view(), "QQuickMediaPlayer") : find(view(), "QMediaPlayer");
    }
    static void memory(const char *when)
    {
        QFile status(QStringLiteral("/proc/self/status"));
        if (status.open(QIODevice::ReadOnly)) {
            const auto lines = status.readAll().split('\n');
            for (const QByteArray &line : lines) {
                if (line.startsWith("VmRSS:")) {
                    std::fprintf(stderr, "probe: memory %s %s\n", when, line.mid(6).simplified().constData());
                }
            }
        }
    }
    // The first item of the view, selected with the keys.
    void selectFirst()
    {
        key(Qt::Key_Home);
        key(Qt::Key_Right);
        key(Qt::Key_Left, Qt::NoModifier, 400);
    }
    // The file selected in the view, read through the view's own Copy.
    QString selection()
    {
        QApplication::clipboard()->clear();
        key(Qt::Key_C, Qt::ControlModifier, 300);
        const QMimeData *data = QApplication::clipboard()->mimeData();
        const QList<QUrl> urls = data ? data->urls() : QList<QUrl>();
        return urls.size() == 1 ? urls.first().toLocalFile() : QStringLiteral("(%1 files)").arg(urls.size());
    }
    void picture(const char *name)
    {
        const bool saved = m_window->grab().save(m_out + QLatin1Char('/') + QLatin1String(name) + QStringLiteral(".png"));
        check("picture saved", saved, QString::fromLatin1(name));
    }
    static bool moduleMapped()
    {
        QFile maps(QStringLiteral("/proc/self/maps"));
        return maps.open(QIODevice::ReadOnly) && maps.readAll().contains(DISTRO_ID "quicklookview");
    }
    void finish()
    {
        std::fprintf(stderr, "probe: done, failures %d\n", m_failures);
    }

    void run()
    {
        const auto widgets = QApplication::topLevelWidgets();
        for (QWidget *widget : widgets) {
            if (widget->inherits("DolphinMainWindow") && widget->isVisible()) {
                m_window = widget;
            }
        }
        if (!m_window) {
            check("the window of Files is there", false);
            finish();
            qApp->exit(1);
            return;
        }
        m_handle = m_window->windowHandle();
        m_window->installEventFilter(this);
        m_handle->installEventFilter(this);
        m_window->activateWindow();
        QTest::qWait(500);
        memory("after Files opened");
        std::fprintf(stderr, "probe: window active %d, keyboard in %s\n", int(QApplication::activeWindow() == m_window),
                     QApplication::focusWidget() ? QApplication::focusWidget()->metaObject()->className() : "nothing");
        if (qEnvironmentVariable("QLPROBE_MODE") == QLatin1String("missing")) {
            missing();
        } else {
            full();
        }
        finish();
        QTimer::singleShot(0, m_window, &QWidget::close);
    }

    void missing()
    {
        selectFirst();
        key(Qt::Key_Space, Qt::NoModifier, 1500);
        check("no view without the module", overlay() == nullptr);
        bool offered = false;
        const auto widgets = m_window->findChildren<QWidget *>();
        for (QWidget *widget : widgets) {
            if (widget->inherits("KMessageWidget") && widget->isVisible()) {
                const auto actions = widget->actions();
                for (QAction *action : actions) {
                    std::fprintf(stderr, "probe: message \"%s\" button \"%s\"\n", qPrintable(widget->property("text").toString()), qPrintable(action->text()));
                    offered = true;
                }
            }
        }
        check("the install offer is shown", offered);
        picture("missing");
    }

    void full()
    {
        check("nothing of Quick Look loaded before the first look", view() == nullptr && !moduleMapped() && (!overlay() || !overlay()->isVisible()));
        picture("00-files");
        selectFirst();
        const QString first = selection();
        check("first item selected", first == file("a-folder"), first);
        QWidget *focusBefore = QApplication::focusWidget();
        m_surfaceChanges = 0;
        const WId id = m_window->winId();
        std::fprintf(stderr, "probe: graphics %d\n", int(QQuickWindow::graphicsApi()));

        key(Qt::Key_Space, Qt::NoModifier, 1500);
        check("space opens it inside the window", open());
        if (!overlay()) {
            return;
        }
        check("the window was not made again", m_surfaceChanges == 0 && id == m_window->winId(), QString::number(m_surfaceChanges));
        check("it covers the window", overlay()->parentWidget() == m_window && overlay()->geometry() == m_window->rect());
        check("the keyboard is in it", QApplication::focusWidget() == overlay());
        check("it shows the folder", shownPath() == file("a-folder"), shownPath());
        picture("01-folder");
        key(Qt::Key_Right, Qt::NoModifier, 900);
        check("right: the picture", shownPath() == file("b-picture.png"), shownPath());
        picture("02-picture");
        key(Qt::Key_Right, Qt::NoModifier, 900);
        check("right: the document", shownPath() == file("c-document.pdf"), shownPath());
        picture("03-document");
        key(Qt::Key_Right, Qt::NoModifier, 2500);
        check("right: the video", shownPath() == file("d-video.mp4"), shownPath());
        check("the video plays", player() && player()->property("playbackState").toInt() == 1,
              player() ? player()->property("playbackState").toString() : QStringLiteral("no player"));
        picture("04-video");
        key(Qt::Key_Right, Qt::NoModifier, 1500);
        check("right: the song", shownPath() == file("e-song.ogg"), shownPath());
        picture("05-song");
        key(Qt::Key_Right, Qt::NoModifier, 900);
        check("right: the code", shownPath() == file("f-code.py"), shownPath());
        picture("06-code");
        key(Qt::Key_Left, Qt::NoModifier, 1500);
        check("left: back to the song", shownPath() == file("e-song.ogg"), shownPath());
        key(Qt::Key_Delete, Qt::NoModifier, 500);
        check("Delete does not reach the files underneath", QFile::exists(file("e-song.ogg")) && open());

        key(Qt::Key_Escape, Qt::NoModifier, 1000);
        check("Escape closes it", gone());
        check("no player is left", player() == nullptr && panel() == nullptr);
        check("nothing is held after closing", shownPath().isEmpty());
        check("the keyboard is back in the view", QApplication::focusWidget() == focusBefore,
              QApplication::focusWidget() ? QString::fromLatin1(QApplication::focusWidget()->metaObject()->className()) : QStringLiteral("none"));
        const QString selected = selection();
        check("Files selected the file shown last", selected == file("e-song.ogg"), selected);

        key(Qt::Key_Space, Qt::NoModifier, 1500);
        check("space opens it again on that file", open() && shownPath() == file("e-song.ogg"), shownPath());
        key(Qt::Key_Space, Qt::NoModifier, 1000);
        check("space closes it", gone() && player() == nullptr);
        memory("after looks closed");

        int good = 0;
        for (int i = 0; i < 10; ++i) {
            key(Qt::Key_Space, Qt::NoModifier, 500);
            const bool opened = open();
            key(Qt::Key_Space, Qt::NoModifier, 600);
            good += opened && gone() ? 1 : 0;
        }
        check("ten looks in a row", good == 10, QString::number(good));
        memory("after ten more looks");
        key(Qt::Key_Space, Qt::NoModifier, 60);
        key(Qt::Key_Space, Qt::NoModifier, 60);
        key(Qt::Key_Space, Qt::NoModifier, 1000);
        check("space while closing opens it again", open());
        QTest::qWait(1200);
        check("and a song opened again plays", player() && player()->property("playbackState").toInt() == 1, shownPath());

        const QSize size = m_window->size();
        m_window->resize(820, 520);
        QTest::qWait(900);
        const auto centred = [this] {
            const QObject *p = panel();
            if (!p) {
                return false;
            }
            const QRectF rest = p->property("restRect").toRectF();
            const QRectF now(p->property("panelX").toReal(), p->property("panelY").toReal(), p->property("panelW").toReal(), p->property("panelH").toReal());
            return overlay()->geometry() == m_window->rect() && now == rest && QRectF(m_window->rect()).contains(now)
                && qAbs(now.center().x() - m_window->width() / 2.0) <= 1.5;
        };
        check("a smaller window places it again", m_window->size() != size && centred(),
              QStringLiteral("%1x%2").arg(m_window->width()).arg(m_window->height()));
        picture("07-small-window");
        m_window->resize(size);
        QTest::qWait(900);
        check("a larger window places it again", centred());
        key(Qt::Key_F11, Qt::NoModifier, 700);
        check("F11 fills the window", panel() && panel()->property("panelW").toInt() == m_window->width() && panel()->property("panelH").toInt() == m_window->height());
        picture("08-filled");
        key(Qt::Key_Escape, Qt::NoModifier, 700);
        check("Escape leaves the filled size first", open() && !panel()->property("fullscreen").toBool());
        QTest::mouseClick(m_window->windowHandle(), Qt::LeftButton, Qt::NoModifier, QPoint(4, 4));
        QTest::qWait(900);
        check("a click beside the panel closes it", gone());

        key(Qt::Key_3, Qt::ControlModifier, 900);
        selectFirst();
        key(Qt::Key_Space, Qt::NoModifier, 1200);
        key(Qt::Key_Down, Qt::NoModifier, 900);
        check("details view: down moves", shownPath() == file("b-picture.png"), shownPath());
        picture("09-details");
        key(Qt::Key_Up, Qt::NoModifier, 900);
        check("details view: up moves", shownPath() == file("a-folder"), shownPath());
        key(Qt::Key_Down, Qt::NoModifier, 900);
        key(Qt::Key_Escape, Qt::NoModifier, 900);
        check("details view: the selection followed", gone() && selection() == file("b-picture.png"));
        key(Qt::Key_1, Qt::ControlModifier, 900);

        key(Qt::Key_Space, Qt::NoModifier, 1200);
        if (auto *up = m_window->findChild<QAction *>(QStringLiteral("go_up"))) {
            up->trigger();
            QTest::qWait(900);
            check("another folder ends the look", gone());
        } else {
            // The action belongs to the action collection, not the window.
            key(Qt::Key_Up, Qt::AltModifier, 900);
            check("another folder ends the look", gone());
        }
        key(Qt::Key_Left, Qt::AltModifier, 1200);

        selectFirst();
        key(Qt::Key_Space, Qt::NoModifier, 1200);
        for (int i = 0; i < 3; ++i) {
            key(Qt::Key_Right, Qt::NoModifier, 700);
        }
        QTest::qWait(1500);
        check("a video plays before the window closes", open() && player() && player()->property("playbackState").toInt() == 1, shownPath());
        picture("10-before-closing");
        memory("at the end");
    }
};

}

class QuickLookProbePlugin : public QGenericPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QGenericPluginFactoryInterface_iid FILE "quicklook-inwindow-probe.json")

public:
    QObject *create(const QString &, const QString &) override
    {
        return new Probe;
    }
};

#include "quicklook-inwindow-probe.moc"
