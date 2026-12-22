// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// A generic Qt plugin for tests: while the file $WINDOW_GRAB/on exists, takes
// a picture of the window titled $WINDOW_GRAB_TITLE every 25 ms, and writes
// them (with their time) when the file goes. For compositors that cannot be
// asked for a screenshot, such as a virtual KWin on a NVIDIA card.
#include <QElapsedTimer>
#include <QFile>
#include <QGenericPlugin>
#include <QGuiApplication>
#include <QImage>
#include <QQuickWindow>
#include <QTimer>

class Grab : public QObject
{
public:
    Grab()
    {
        m_clock.start();
        auto timer = new QTimer(this);
        connect(timer, &QTimer::timeout, this, [this] {
            tick();
        });
        timer->start(25);
    }

private:
    void tick()
    {
        const QString dir = qEnvironmentVariable("WINDOW_GRAB");
        if (QFile::exists(dir + QStringLiteral("/on"))) {
            const auto windows = QGuiApplication::topLevelWindows();
            for (QWindow *window : windows) {
                auto quick = qobject_cast<QQuickWindow *>(window);
                if (quick && quick->isVisible() && quick->title() == qEnvironmentVariable("WINDOW_GRAB_TITLE")) {
                    m_frames.append({m_clock.elapsed(), quick->grabWindow()});
                    break;
                }
            }
        } else if (!m_frames.isEmpty()) {
            for (int i = 0; i < m_frames.size(); ++i) {
                m_frames[i].second.save(QStringLiteral("%1/g%2-%3.png").arg(dir).arg(i, 4, 10, QLatin1Char('0')).arg(m_frames[i].first));
            }
            m_frames.clear();
        }
    }
    QElapsedTimer m_clock;
    QList<std::pair<qint64, QImage>> m_frames;
};

class GrabPlugin : public QGenericPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QGenericPluginFactoryInterface_iid FILE "window-grab-probe.json")
public:
    QObject *create(const QString &, const QString &) override
    {
        return new Grab;
    }
};

#include "window-grab-probe.moc"
