/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include <QFile>
#include <QImage>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTemporaryDir>
#include <QTest>
#include <QTimer>

#include <functional>

// Calls a function from a signal that has no public C++ type.
class Watcher : public QObject
{
    Q_OBJECT

public:
    explicit Watcher(std::function<void()> call)
        : m_call(std::move(call))
    {
    }

public Q_SLOTS:
    void changed()
    {
        m_call();
    }

private:
    std::function<void()> m_call;
};

// The desktop picture (CrossFadeImage.qml) is on screen at the end, whatever
// happens while it loads: at sign-in the screen tells its scale late, and the
// picture is read a second time while the first fade is running.
class CrossFadeImageTest : public QObject
{
    Q_OBJECT

    QTemporaryDir m_dir;
    QQmlEngine m_engine;
    QByteArray m_qml;

    QUrl picture(const QString &name, Qt::GlobalColor color, const QSize &size)
    {
        const QString file = m_dir.filePath(name);
        QImage image(size, QImage::Format_RGB32);
        image.fill(color);
        image.save(file);
        return QUrl::fromLocalFile(file);
    }

    std::unique_ptr<QQuickItem> create(QQuickWindow *window)
    {
        QQmlComponent component(&m_engine);
        component.setData(m_qml, QUrl(QStringLiteral("file:///CrossFadeImage.qml")));
        std::unique_ptr<QQuickItem> item(qobject_cast<QQuickItem *>(component.create()));
        if (item) {
            item->setParentItem(window->contentItem());
            item->setSize(QSizeF(200, 100));
        } else {
            qWarning() << component.errorString();
        }
        return item;
    }

    // One of the two images shows the picture.
    static bool shows(const QQuickItem *item, const QUrl &url)
    {
        for (const QQuickItem *image : item->childItems()) {
            if (image->property("source").toUrl() == url && image->property("status").toInt() == 1 && image->opacity() == 1) {
                return true;
            }
        }
        return false;
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_dir.isValid());
        QFile file(QStringLiteral(CROSSFADE_QML));
        QVERIFY(file.open(QIODevice::ReadOnly));
        m_qml = file.readAll();
        // The design module is not needed here: only the time of the fade.
        m_qml.replace("import org.@DISTRO_ID@.design\n", "");
        m_qml.replace("Tokens.motion.slow", "40");
        m_qml.replace("Tokens.motion.easing", "Easing.OutCubic");
        QVERIFY(!m_qml.contains("Tokens"));
    }

    void sizeChangesWhileFading_data()
    {
        QTest::addColumn<int>("delay");
        for (int delay = 0; delay <= 60; delay += 10) {
            QTest::addRow("%d ms", delay) << delay;
        }
    }
    void sizeChangesWhileFading()
    {
        QFETCH(int, delay);
        const QUrl url = picture(QStringLiteral("large-%1.png").arg(delay), Qt::darkGreen, QSize(5000, 3000));
        QQuickWindow window;
        window.resize(200, 100);
        window.show();
        const auto item = create(&window);
        QVERIFY(item);
        item->setProperty("sourceSize", QSize(1000 + delay, 600));
        // The size changes a moment after the picture is there: from the
        // signal, because a slow first frame can take longer than the fade.
        QQuickItem *incoming = item->childItems().at(1);
        QObject context;
        bool changed = false;
        const auto changeSize = [&] {
            if (!changed && incoming->property("status").toInt() == 1) {
                changed = true;
                QTimer::singleShot(delay, &context, [&] {
                    item->setProperty("sourceSize", QSize(2000 + delay, 1200));
                });
            }
        };
        Watcher watcher(changeSize);
        QObject::connect(incoming, SIGNAL(statusChanged(QQuickImageBase::Status)), &watcher, SLOT(changed()));
        item->setProperty("source", url);
        QTRY_VERIFY(changed);
        QTest::qWait(delay + 50);
        QTRY_VERIFY(shows(item.get(), url));
        // It must stay: the fault came at the end of a second fade.
        QTest::qWait(400);
        QTRY_COMPARE(item->property("shown").toUrl(), url);
        QTest::qWait(100);
        QVERIFY(shows(item.get(), url));
    }

    // Back to a picture that is still in memory: it is ready at once, with
    // no change of status to start the fade.
    void returnsToACachedPicture()
    {
        const QUrl first = picture(QStringLiteral("first.png"), Qt::red, QSize(400, 200));
        const QUrl second = picture(QStringLiteral("second.png"), Qt::blue, QSize(400, 200));
        QQuickWindow window;
        window.resize(200, 100);
        window.show();
        const auto item = create(&window);
        QVERIFY(item);
        item->setProperty("source", first);
        QTRY_VERIFY(shows(item.get(), first));
        QTRY_COMPARE(item->property("shown").toUrl(), first);
        item->setProperty("source", second);
        QTRY_VERIFY(item->childItems().at(1)->property("status").toInt() == 1 || item->property("shown").toUrl() == second);
        item->setProperty("source", first);
        QTRY_COMPARE(item->property("shown").toUrl(), first);
        QVERIFY(shows(item.get(), first));
        item->setProperty("source", second);
        QTRY_COMPARE(item->property("shown").toUrl(), second);
        QTRY_VERIFY(shows(item.get(), second));
    }
};

QTEST_MAIN(CrossFadeImageTest)

#include "crossfadeimagetest.moc"
