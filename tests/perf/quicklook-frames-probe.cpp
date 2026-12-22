// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Frame probe for Quick Look (tests/perf/quicklook-frames.sh): a Qt generic
// plugin loaded into the program that shows the panel, in a throw-away
// session. It presses the keys through the window system path and writes one
// line for every frame the panel's window draws: when, how long since the
// frame before (wall clock), how much processor time the main thread spent
// since the frame before, and the values of the panel's animated properties.
//
// QLF_MODE=program : the Quick Look program of the desktop, started on a file
//                    with the files to move through on standard input.
// QLF_MODE=files   : Quick Look inside the window of Files (QLF_DIR is the
//                    folder Files shows).
// QLF_OUT          : folder for frames.tsv and the pictures.
// QLF_SHOTS=1      : also save a picture of each frame of the first look, its
//                    first step and its closing (slows the run down: for
//                    looking at the motion, not for numbers).
// QLF_STEPS        : arrow presses of the burst (default 12).

#include <QApplication>
#include <QClipboard>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QGenericPlugin>
#include <QQuickItem>
#include <QQuickWidget>
#include <QQuickWindow>
#include <QTest>
#include <QTimer>
#include <QWidget>
#include <QWindow>

#include <algorithm>
#include <cstdio>
#include <ctime>
#include <vector>

namespace
{
double threadCpuMs()
{
    timespec ts;
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec / 1e6;
}

struct Frame {
    double t = 0;
    double wall = 0;
    double cpu = 0;
    double work = -1;
    QString phase;
    QVariantList values;
};

QObject *findByClass(QObject *from, const char *className)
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
        if (QObject *found = findByClass(child, className)) {
            return found;
        }
    }
    return nullptr;
}

class Probe : public QObject
{
public:
    Probe()
    {
        m_clock.start();
        m_program = qEnvironmentVariable("QLF_MODE") == QLatin1String("program");
        m_out = qEnvironmentVariable("QLF_OUT");
        m_shots = qEnvironmentVariable("QLF_SHOTS") == QLatin1String("1");
        m_steps = qEnvironmentVariable("QLF_STEPS", QStringLiteral("12")).toInt();
        // The window is found as soon as it exists, so that the very first
        // frames of the first look are recorded.
        m_poll.setInterval(1);
        connect(&m_poll, &QTimer::timeout, this, [this] { attach(); });
        m_poll.start();
        if (m_program) {
            QTimer::singleShot(0, this, [this] { programScript(); });
        } else {
            QTimer::singleShot(5000, this, [this] { filesScript(); });
        }
        connect(qApp, &QCoreApplication::aboutToQuit, this, [this] { finish(); });
    }

private:
    QElapsedTimer m_clock;
    QTimer m_poll;
    bool m_program = false;
    bool m_shots = false;
    int m_steps = 12;
    QString m_out;
    QString m_phase = QStringLiteral("start");
    QPointer<QQuickWindow> m_window;
    QPointer<QWidget> m_host;
    std::vector<Frame> m_frames;
    double m_lastWall = 0;
    double m_lastCpu = 0;
    double m_animationAt = -1;
    double m_renderedAt = -1;
    int m_shotCount = 0;
    bool m_finished = false;

    // The animated values read at each frame, if the panel has them.
    static const QStringList &watched()
    {
        static const QStringList names{QStringLiteral("grow"), QStringLiteral("progress"), QStringLiteral("reshape"), QStringLiteral("reveal"),
                                       QStringLiteral("slide"), QStringLiteral("travel")};
        return names;
    }

    QObject *panel() const
    {
        return m_window ? findByClass(m_window->contentItem(), "LookPanel") : nullptr;
    }

    void say(const QString &text)
    {
        std::fprintf(stderr, "qlf: %s\n", qPrintable(text));
    }

    void attach()
    {
        if (m_window) {
            m_poll.stop();
            return;
        }
        QQuickWindow *found = nullptr;
        if (m_program) {
            const auto windows = QGuiApplication::allWindows();
            for (QWindow *w : windows) {
                if (auto *q = qobject_cast<QQuickWindow *>(w)) {
                    found = q;
                }
            }
        } else {
            const auto widgets = QApplication::topLevelWidgets();
            for (QWidget *w : widgets) {
                if (w->inherits("DolphinMainWindow")) {
                    m_host = w;
                }
            }
            if (m_host) {
                if (auto *view = m_host->findChild<QQuickWidget *>(QStringLiteral("quickLookView"))) {
                    found = view->quickWindow();
                }
            }
        }
        if (!found) {
            return;
        }
        m_window = found;
        m_lastWall = m_clock.nsecsElapsed() / 1e6;
        m_lastCpu = threadCpuMs();
        if (m_program) {
            connect(found, &QQuickWindow::afterAnimating, this, [this] { m_animationAt = threadCpuMs(); }, Qt::DirectConnection);
            connect(found, &QQuickWindow::afterRendering, this, [this] { m_renderedAt = threadCpuMs(); }, Qt::DirectConnection);
            connect(found, &QQuickWindow::frameSwapped, this, [this] { frame(); }, Qt::DirectConnection);
        } else {
            // A view inside a widget window presents no frames of its own:
            // each render of the view is one frame of the panel.
            connect(found, &QQuickWindow::afterAnimating, this, [this] { m_animationAt = threadCpuMs(); }, Qt::DirectConnection);
            connect(found, &QQuickWindow::afterRendering, this, [this] {
                m_renderedAt = threadCpuMs();
                frame();
            }, Qt::DirectConnection);
        }
        say(QStringLiteral("window found at %1 ms").arg(m_clock.elapsed()));
        m_poll.stop();
    }

    void frame()
    {
        const double now = m_clock.nsecsElapsed() / 1e6;
        const double cpu = threadCpuMs();
        Frame f;
        f.t = now;
        f.wall = now - m_lastWall;
        f.cpu = cpu - m_lastCpu;
        if (m_animationAt >= 0 && m_renderedAt >= m_animationAt) {
            f.work = m_renderedAt - m_animationAt;
        }
        f.phase = m_phase;
        if (QObject *p = panel()) {
            for (const QString &name : watched()) {
                const QVariant v = p->property(name.toUtf8().constData());
                f.values << (v.isValid() ? v.toDouble() : -1.0);
            }
        }
        m_lastWall = now;
        m_lastCpu = threadCpuMs();
        m_frames.push_back(f);
        if (m_shots && m_shotCount < 400 && (m_phase == QLatin1String("open") || m_phase == QLatin1String("step-1") || m_phase == QLatin1String("close"))) {
            shot(QStringLiteral("%1-%2").arg(m_phase).arg(m_shotCount++, 3, 10, QLatin1Char('0')), f.values);
            m_lastCpu = threadCpuMs();
        }
    }

    void shot(const QString &name, const QVariantList &values)
    {
        QImage image;
        if (m_program && m_window) {
            image = m_window->grabWindow();
        } else if (m_host) {
            image = m_host->grab().toImage();
        }
        image.save(m_out + QLatin1Char('/') + name + QStringLiteral(".png"));
        QStringList v;
        for (const QVariant &x : values) {
            v << QString::number(x.toDouble(), 'f', 3);
        }
        say(QStringLiteral("shot %1 values %2").arg(name, v.join(QLatin1Char(' '))));
    }

    void key(Qt::Key k, int wait)
    {
        QWindow *target = m_program ? static_cast<QWindow *>(m_window) : (m_host ? m_host->windowHandle() : nullptr);
        if (target) {
            QTest::keyClick(target, k);
        }
        QTest::qWait(wait);
    }

    void phase(const char *name)
    {
        m_phase = QString::fromLatin1(name);
        say(QStringLiteral("phase %1 at %2 ms").arg(m_phase).arg(m_clock.elapsed()));
    }

    void programScript()
    {
        // The program shows the panel as soon as it starts: the first look
        // is the "open" phase.
        phase("open");
        QTest::qWait(1800);
        for (int i = 1; i <= 4; ++i) {
            const QByteArray name = QByteArray("step-") + QByteArray::number(i);
            phase(name.constData());
            key(i < 4 ? Qt::Key_Right : Qt::Key_Left, 1100);
        }
        phase("burst");
        for (int i = 0; i < m_steps; ++i) {
            key(Qt::Key_Right, 90);
        }
        QTest::qWait(1200);
        phase("close");
        key(Qt::Key_Escape, 1500);
        // The program ends by itself when the panel has gone.
        qApp->quit();
    }

    void filesScript()
    {
        const auto widgets = QApplication::topLevelWidgets();
        for (QWidget *w : widgets) {
            if (w->inherits("DolphinMainWindow") && w->isVisible()) {
                m_host = w;
            }
        }
        if (!m_host) {
            say(QStringLiteral("no window of Files"));
            qApp->exit(1);
            return;
        }
        m_host->activateWindow();
        QTest::qWait(500);
        key(Qt::Key_Home, 200);
        key(Qt::Key_Right, 200);
        key(Qt::Key_Left, 600);
        phase("open-cold");
        key(Qt::Key_Space, 1800);
        phase("close-1");
        key(Qt::Key_Space, 1200);
        phase("open");
        key(Qt::Key_Space, 1800);
        for (int i = 1; i <= 4; ++i) {
            const QByteArray name = QByteArray("step-") + QByteArray::number(i);
            phase(name.constData());
            key(i < 4 ? Qt::Key_Right : Qt::Key_Left, 1100);
        }
        phase("burst");
        for (int i = 0; i < m_steps; ++i) {
            key(Qt::Key_Right, 90);
        }
        QTest::qWait(1200);
        phase("close");
        key(Qt::Key_Escape, 1500);
        QTimer::singleShot(0, m_host, &QWidget::close);
    }

    static double percentile(std::vector<double> v, double q)
    {
        if (v.empty()) {
            return 0;
        }
        std::sort(v.begin(), v.end());
        return v[std::min(v.size() - 1, size_t(q * v.size()))];
    }

    void finish()
    {
        if (m_finished) {
            return;
        }
        m_finished = true;
        QFile out(m_out + QStringLiteral("/frames.tsv"));
        if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            out.write("t_ms\tphase\twall_ms\tcpu_ms\twork_ms\tvalues\n");
            for (const Frame &f : m_frames) {
                QStringList v;
                for (const QVariant &x : f.values) {
                    v << QString::number(x.toDouble(), 'f', 4);
                }
                out.write(QStringLiteral("%1\t%2\t%3\t%4\t%5\t%6\n")
                              .arg(f.t, 0, 'f', 2).arg(f.phase).arg(f.wall, 0, 'f', 2).arg(f.cpu, 0, 'f', 2).arg(f.work, 0, 'f', 2).arg(v.join(QLatin1Char(' '))).toUtf8());
            }
        }
        QStringList phases;
        for (const Frame &f : m_frames) {
            if (!phases.contains(f.phase)) {
                phases << f.phase;
            }
        }
        for (const QString &name : std::as_const(phases)) {
            std::vector<double> wall, cpu, work;
            int steps = 0;
            QVariantList last;
            for (const Frame &f : m_frames) {
                if (f.phase != name) {
                    continue;
                }
                wall.push_back(f.wall);
                cpu.push_back(f.cpu);
                if (f.work >= 0) {
                    work.push_back(f.work);
                }
                if (f.values != last) {
                    ++steps;
                    last = f.values;
                }
            }
            std::fprintf(stderr, "qlf: summary %s frames %zu changed %d wall p50 %.1f p95 %.1f max %.1f cpu p50 %.2f p95 %.2f max %.2f work p95 %.2f max %.2f\n",
                         qPrintable(name), wall.size(), steps, percentile(wall, 0.5), percentile(wall, 0.95), percentile(wall, 1.0), percentile(cpu, 0.5),
                         percentile(cpu, 0.95), percentile(cpu, 1.0), percentile(work, 0.95), percentile(work, 1.0));
        }
    }
};

}

class QuickLookFramesPlugin : public QGenericPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QGenericPluginFactoryInterface_iid FILE "quicklook-frames-probe.json")

public:
    QObject *create(const QString &, const QString &) override
    {
        return new Probe;
    }
};

#include "quicklook-frames-probe.moc"
