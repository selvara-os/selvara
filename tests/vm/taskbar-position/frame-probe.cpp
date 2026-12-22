// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// A generic Qt plugin for the taskbar position tests, loaded into the shell
// (QT_QPA_GENERIC_PLUGINS=taskbarframes). For the window titled "Taskbar" it
// keeps one record every 8 ms while the window is on screen: the time, the window's size,
// the bounding box of what is drawn (any pixel that is not transparent) and a
// half-size picture. While the file $FRAME_PROBE/on exists the records are
// kept; when it goes they are written to $FRAME_PROBE as f<number>-<ms>.png
// and a list frames.txt (number, time, window size, picture size, bounding
// box, picture hash), then a file named done. The picture is what the scene looks like at the moment
// after the swap, taken by Qt Quick (the compositor's blur is not in it).
#include <QElapsedTimer>
#include <QFile>
#include <QGenericPlugin>
#include <QGuiApplication>
#include <QImage>
#include <QPointer>
#include <QQuickWindow>
#include <QTextStream>
#include <QTimer>

struct Frame {
    qint64 time;
    QSize window;
    QImage image;
};

class Probe : public QObject
{
public:
    Probe()
    {
        m_clock.start();
        auto timer = new QTimer(this);
        connect(timer, &QTimer::timeout, this, [this] {
            tick();
        });
        timer->start(5);
    }

private:
    void tick()
    {
        const QString dir = qEnvironmentVariable("FRAME_PROBE");
        if (dir.isEmpty()) {
            return;
        }
        const bool on = QFile::exists(dir + QStringLiteral("/on"));
        if (!m_window) {
            const auto windows = QGuiApplication::topLevelWindows();
            for (QWindow *window : windows) {
                auto quick = qobject_cast<QQuickWindow *>(window);
                if (quick && quick->title() == QLatin1String("Taskbar")) {
                    m_window = quick;
                    break;
                }
            }
        }
        if (on && !m_recording) {
            m_recording = true;
            m_clock.restart();
        }
        // Every 8 ms while the window is on screen, not only when a swap was
        // seen: a swap signal was not always seen after the window came back.
        if (m_recording && m_window && m_window->isVisible() && m_clock.elapsed() - m_last >= 8) {
            m_last = m_clock.elapsed();
            QImage full = m_window->grabWindow();
            if (!full.isNull()) {
                m_frames.append({m_clock.elapsed(), m_window->size(), full.scaled(full.size() / 2, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)});
            }
        }
        if (!on && m_recording) {
            m_recording = false;
            QFile list(dir + QStringLiteral("/frames.txt"));
            list.open(QIODevice::WriteOnly | QIODevice::Truncate);
            QTextStream out(&list);
            for (int i = 0; i < m_frames.size(); ++i) {
                const Frame &frame = m_frames[i];
                int left = frame.image.width(), top = frame.image.height(), right = -1, bottom = -1;
                quint64 hash = 1469598103934665603ULL;
                for (int y = 0; y < frame.image.height(); ++y) {
                    const QRgb *line = reinterpret_cast<const QRgb *>(frame.image.constScanLine(y));
                    for (int x = 0; x < frame.image.width(); ++x) {
                        if (qAlpha(line[x]) > 16) {
                            left = qMin(left, x);
                            right = qMax(right, x);
                            top = qMin(top, y);
                            bottom = qMax(bottom, y);
                        }
                        hash = (hash ^ line[x]) * 1099511628211ULL;
                    }
                }
                const QString name = QStringLiteral("f%1-%2.png").arg(i, 4, 10, QLatin1Char('0')).arg(frame.time);
                frame.image.save(dir + QLatin1Char('/') + name);
                out << i << ' ' << frame.time << ' ' << frame.window.width() << 'x' << frame.window.height() << ' ' << frame.image.width() << 'x'
                    << frame.image.height() << ' ' << left * 2 << ',' << top * 2 << ',' << (right + 1) * 2 << ',' << (bottom + 1) * 2 << ' '
                    << QString::number(hash, 16) << '\n';
            }
            m_frames.clear();
            list.close();
            QFile(dir + QStringLiteral("/done")).open(QIODevice::WriteOnly);
        }
    }
    QElapsedTimer m_clock;
    QPointer<QQuickWindow> m_window;
    QList<Frame> m_frames;
    bool m_recording = false;
    qint64 m_last = -100;
};

class ProbePlugin : public QGenericPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QGenericPluginFactoryInterface_iid FILE "frame-probe.json")
public:
    QObject *create(const QString &, const QString &) override
    {
        return new Probe;
    }
};

#include "frame-probe.moc"
