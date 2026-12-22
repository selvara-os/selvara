// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Preloaded into Files (LD_PRELOAD) to time it on a large folder: when the
// folder is listed, how long a repaint takes at each of 120 scroll steps, how
// long maximising and restoring take, what a repaint costs while the view is
// drawn scaled (as when a folder grows in), and how much processor time two
// idle seconds cost. Prints one "perf:" line and
// quits. Build:
//   g++ -O2 -shared -fPIC -std=c++20 -o perf-probe.so perf-probe.cpp
//       $(pkg-config --cflags --libs Qt6Widgets Qt6Core)
#include <QApplication>
#include <QElapsedTimer>
#include <QGraphicsItem>
#include <QGraphicsView>
#include <QImage>
#include <QPainter>
#include <QPixmap>
#include <QScrollBar>
#include <QTimer>
#include <QWidget>

#include <algorithm>
#include <cstdio>
#include <ctime>
#include <vector>

namespace
{
QElapsedTimer s_clock;

double cpuMs()
{
    timespec t{};
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &t);
    return t.tv_sec * 1000.0 + t.tv_nsec / 1e6;
}

class Probe : public QObject
{
    Q_OBJECT
public Q_SLOTS:
    void find()
    {
        const auto widgets = QApplication::allWidgets();
        for (QWidget *widget : widgets) {
            if (qstrcmp(widget->metaObject()->className(), "DolphinView") == 0 && widget->isVisible()) {
                m_view = widget;
                connect(widget, SIGNAL(directoryLoadingCompleted()), this, SLOT(loaded()));
                return;
            }
        }
        QTimer::singleShot(1, this, &Probe::find);
    }
    void loaded()
    {
        if (m_loaded >= 0) {
            return;
        }
        m_loaded = s_clock.elapsed();
        QTimer::singleShot(2500, this, &Probe::scroll);
    }
    void scroll()
    {
        QScrollBar *bar = nullptr;
        const auto bars = m_view->findChildren<QScrollBar *>();
        for (QScrollBar *candidate : bars) {
            if (candidate->orientation() == Qt::Vertical && candidate->maximum() > 0) {
                bar = candidate;
            }
        }
        std::vector<double> frames;
        for (int i = 1; i <= 120; ++i) {
            QElapsedTimer one;
            one.start();
            if (bar) {
                bar->setValue(bar->maximum() * i / 400);
            }
            QCoreApplication::sendPostedEvents();
            m_view->window()->repaint();
            frames.push_back(one.nsecsElapsed() / 1e6);
        }
        std::sort(frames.begin(), frames.end());
        double sum = 0;
        for (double f : frames) {
            sum += f;
        }
        m_mean = sum / frames.size();
        m_p95 = frames[frames.size() * 95 / 100];
        QWidget *window = m_view->window();
        // A scroll step drawn into a picture, for comparison with the looks below.
        if (bar) {
            std::vector<double> steps;
            for (int i = 0; i < 21; ++i) {
                bar->setValue(bar->maximum() * (i + 150) / 400);
                QElapsedTimer one;
                one.start();
                QCoreApplication::processEvents();
                const QPixmap drawn = window->grab();
                Q_UNUSED(drawn)
                steps.push_back(one.nsecsElapsed() / 1e6);
            }
            std::sort(steps.begin(), steps.end());
            m_step = steps[steps.size() / 2];
        }
        const QSize small(1100, 680);
        std::vector<double> sizes;
        for (int i = 0; i < 16; ++i) {
            QElapsedTimer one;
            one.start();
            window->resize(i % 2 ? small : QSize(1920, 1080));
            QCoreApplication::sendPostedEvents();
            QCoreApplication::processEvents();
            window->repaint();
            sizes.push_back(one.nsecsElapsed() / 1e6);
        }
        std::sort(sizes.begin(), sizes.end());
        m_resize = sizes[sizes.size() / 2];
        window->resize(1920, 1080);
        QCoreApplication::processEvents();
        m_plain = scaled(0);
        m_scaled = scaled(1);
        m_moved = scaled(2);
        m_faded = scaled(3);
        m_both = scaled(4);
        m_cover = cover();
        window->resize(small);
        QTimer::singleShot(3000, this, [this] {
            const double before = cpuMs();
            QTimer::singleShot(2000, this, [this, before] {
                std::printf("perf: listed_ms=%lld scroll_mean_ms=%.2f scroll_p95_ms=%.2f scroll_step_grab_ms=%.2f resize_median_ms=%.2f frame_ms=%.2f scaled_frame_ms=%.2f moved_ms=%.2f faded_ms=%.2f moved_faded_ms=%.2f picture_frame_ms=%.2f idle_cpu_ms_per_2s=%.1f\n",
                            static_cast<long long>(m_loaded), m_mean, m_p95, m_step, m_resize, m_plain, m_scaled, m_moved, m_faded, m_both, m_cover, cpuMs() - before);
                std::fflush(stdout);
                qApp->quit();
            });
        });
    }

private:
    /** The median of 21 whole redraws, drawn into a picture, with every item
     *  of the views given a look: 0 plain, 1 scaled, 2 moved, 3 faded, 4 moved and faded. */
    double scaled(int look)
    {
        std::vector<double> frames;
        const auto views = m_view->findChildren<QGraphicsView *>();
        for (int i = 0; i < 21; ++i) {
            for (QGraphicsView *view : views) {
                const auto items = view->scene()->items();
                for (QGraphicsItem *item : items) {
                    if (item->parentItem()) {
                        continue;
                    }
                    QTransform transform;
                    if (look == 1) {
                        transform.scale(0.97 + i * 0.001, 0.97 + i * 0.001);
                    } else if (look == 2 || look == 4) {
                        transform.translate(12 - i / 2, 0);
                    }
                    item->setTransform(transform);
                    item->setOpacity(look == 3 || look == 4 ? 0.5 + i * 0.02 : 1.0);
                }
            }
            QElapsedTimer one;
            one.start();
            QCoreApplication::processEvents();
            const QPixmap drawn = m_view->window()->grab();
            Q_UNUSED(drawn)
            frames.push_back(one.nsecsElapsed() / 1e6);
        }
        std::sort(frames.begin(), frames.end());
        return frames[frames.size() / 2];
    }

    /** One frame of the arrival picture: the window drawn once into a picture
     *  (not counted), then that picture drawn faded and moved onto the window's size. */
    double cover()
    {
        for (QGraphicsView *view : m_view->findChildren<QGraphicsView *>()) {
            for (QGraphicsItem *item : view->scene()->items()) {
                item->setTransform(QTransform());
                item->setOpacity(1.0);
            }
        }
        QCoreApplication::processEvents();
        const QPixmap picture = m_view->window()->grab();
        QImage target(picture.size(), QImage::Format_RGB32);
        std::vector<double> frames;
        for (int i = 0; i < 21; ++i) {
            QElapsedTimer one;
            one.start();
            QPainter painter(&target);
            painter.fillRect(target.rect(), Qt::black);
            painter.setOpacity(0.4 + i * 0.03);
            painter.drawPixmap(28 - i, 0, picture);
            painter.end();
            frames.push_back(one.nsecsElapsed() / 1e6);
        }
        std::sort(frames.begin(), frames.end());
        return frames[frames.size() / 2];
    }

    double m_step = 0;
    double m_resize = 0;
    double m_plain = 0;
    double m_scaled = 0;
    double m_moved = 0;
    double m_faded = 0;
    double m_both = 0;
    double m_cover = 0;
    QWidget *m_view = nullptr;
    qint64 m_loaded = -1;
    double m_mean = 0;
    double m_p95 = 0;
};

void start()
{
    s_clock.start();
    QTimer::singleShot(0, qApp, [] {
        (new Probe)->find();
    });
}
}
Q_COREAPP_STARTUP_FUNCTION(start)
#include "perf-probe.moc"
