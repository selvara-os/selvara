/*
    SPDX-FileCopyrightText: 2026 Davide
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// The registry against the real session bus and the real shortcut daemon
// (kglobalacceld): Meta+A is registered under the component of the menu,
// a change made over D-Bus reaches the daemon, and what a feature said
// over D-Bus goes when the feature's connection does. Skipped where no
// daemon runs (the package build); run by tests/actions/run.sh.
#include "actionregistry.h"

#include <KGlobalAccel>
#include <KLocalizedString>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusReply>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

namespace
{
const QString component = QStringLiteral(DISTRO_ID "-actions");
const QString interfaceName = QStringLiteral("org." DISTRO_ID ".Actions");
}

class ActionServiceTest : public QObject
{
    Q_OBJECT

    QTemporaryDir m_dir;

    void write(const QString &id, const QString &body)
    {
        QDir().mkpath(m_dir.path() + u"/catalogue"_s);
        QFile file(m_dir.path() + u"/catalogue/"_s + id + u".action"_s);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("[Action]\n" + body.toUtf8());
    }

private Q_SLOTS:
    void initTestCase()
    {
        KLocalizedString::setApplicationDomain(DISTRO_ID "-shell");
        QDBusConnectionInterface *bus = QDBusConnection::sessionBus().interface();
        if (!bus || !bus->isServiceRegistered(u"org.kde.kglobalaccel"_s)) {
            QSKIP("no shortcut daemon on the session bus");
        }
    }

    void metaAIsRegisteredWithTheDaemon()
    {
        write(u"shot"_s, u"Name=Screenshot\nIcon=x\nExec=sh\nDefaultShortcut=Meta+Shift+8\n"_s);
        KSharedConfig::Ptr config = KSharedConfig::openConfig(m_dir.path() + u"/rc"_s);
        ActionRegistry registry({m_dir.path() + u"/catalogue"_s}, config);
        const QKeySequence metaA(Qt::META | Qt::Key_A);

        // The daemon has the shortcut under the menu's component, and the
        // key belongs to it.
        QTRY_COMPARE(KGlobalAccel::self()->globalShortcut(component, u"open-menu"_s), (QList<QKeySequence>{metaA}));
        const auto owners = KGlobalAccel::globalShortcutsByKey(metaA);
        QCOMPARE(owners.size(), 1);
        QCOMPARE(owners.at(0).componentUniqueName(), component);
        QCOMPARE(owners.at(0).uniqueName(), u"open-menu"_s);
        // The action's own shortcut is there too, under its own name.
        QTRY_COMPARE(KGlobalAccel::self()->globalShortcut(component, u"shot"_s), (QList<QKeySequence>{QKeySequence(Qt::META | Qt::SHIFT | Qt::Key_8)}));

        // A change over D-Bus (what Settings does) reaches the daemon.
        registry.exportOnBus();
        {
            QDBusConnection caller = QDBusConnection::connectToBus(QDBusConnection::SessionBus, u"caller"_s);
            QDBusInterface iface(QDBusConnection::sessionBus().baseService(), u"/Actions"_s, interfaceName, caller);
            QVERIFY(iface.isValid());
            iface.call(QDBus::BlockWithGui, u"setShortcut"_s, u"open-menu"_s, u"Meta+Shift+A"_s);
            QTRY_COMPARE(KGlobalAccel::self()->globalShortcut(component, u"open-menu"_s), (QList<QKeySequence>{QKeySequence(Qt::META | Qt::SHIFT | Qt::Key_A)}));
            QCOMPARE(registry.menuShortcut(), QKeySequence(Qt::META | Qt::SHIFT | Qt::Key_A).toString(QKeySequence::NativeText));
            // And back, which is also how Settings resets it.
            iface.call(QDBus::BlockWithGui, u"setShortcut"_s, u"open-menu"_s, u"Meta+A"_s);
            QTRY_COMPARE(KGlobalAccel::self()->globalShortcut(component, u"open-menu"_s), (QList<QKeySequence>{metaA}));
        }
        QDBusConnection::disconnectFromBus(u"caller"_s);
    }

    void aShortcutTheUserChoseSurvivesARestart()
    {
        write(u"shot2"_s, u"Name=Screenshot\nIcon=x\nExec=sh\n"_s);
        const KSharedConfig::Ptr config = KSharedConfig::openConfig(m_dir.path() + u"/rc3"_s);
        const QKeySequence chosen(Qt::META | Qt::ALT | Qt::Key_J);
        {
            ActionRegistry first({m_dir.path() + u"/catalogue"_s}, config);
            first.setShortcut(u"open-menu"_s, chosen.toString(QKeySequence::PortableText));
            QTRY_COMPARE(KGlobalAccel::self()->globalShortcut(component, u"open-menu"_s), (QList<QKeySequence>{chosen}));
        }
        // The shell starts again: the registry registers its default and the
        // daemon keeps what the user chose.
        ActionRegistry second({m_dir.path() + u"/catalogue"_s}, config);
        QTRY_COMPARE(KGlobalAccel::self()->globalShortcut(component, u"open-menu"_s), (QList<QKeySequence>{chosen}));
        QCOMPARE(KGlobalAccel::self()->defaultShortcut(second.menuAction()), (QList<QKeySequence>{QKeySequence(Qt::META | Qt::Key_A)}));
        second.setShortcut(u"open-menu"_s, u"Meta+A"_s);
        QTRY_COMPARE(KGlobalAccel::self()->globalShortcut(component, u"open-menu"_s), (QList<QKeySequence>{QKeySequence(Qt::META | Qt::Key_A)}));
    }

    void aFeaturesWordsGoWhenItsConnectionGoes()
    {
        QDir(m_dir.path() + u"/catalogue"_s).removeRecursively();
        write(u"leaf"_s, u"Name=Add Leaf\nTargetName=Add Leaf to %1\nIcon=x\nTargets=file\nTargetRequired=true\nExec=sh\n"_s);
        write(u"undo"_s, u"Name=Undo\nIcon=x\nExec=sh\n"_s);
        ActionRegistry registry({m_dir.path() + u"/catalogue"_s}, KSharedConfig::openConfig(m_dir.path() + u"/rc2"_s));
        registry.exportOnBus();
        QCOMPARE(registry.shownIds(), QStringList{u"undo"_s});

        {
            // A feature, on a connection of its own.
            QDBusConnection feature = QDBusConnection::connectToBus(QDBusConnection::SessionBus, u"feature"_s);
            QDBusInterface iface(QDBusConnection::sessionBus().baseService(), u"/Actions"_s, interfaceName, feature);
            QVERIFY(iface.isValid());
            iface.call(QDBus::BlockWithGui, u"setState"_s, u"undo"_s, true, u"Undo Rename"_s);
            iface.call(QDBus::BlockWithGui, u"setFileSelection"_s, QStringList{u"file:///home/test/report.pdf"_s});
            QCOMPARE(registry.shownIds(), (QStringList{u"leaf"_s, u"undo"_s}));
            QCOMPARE(registry.index(0).data(ActionRegistry::TextRole).toString(), u"Add Leaf to report.pdf"_s);
            QCOMPARE(registry.index(1).data(ActionRegistry::TextRole).toString(), u"Undo Rename"_s);

            const QDBusReply<QString> known = iface.call(QDBus::BlockWithGui, u"known"_s);
            QVERIFY(known.isValid());
            const QJsonObject all = QJsonDocument::fromJson(known.value().toUtf8()).object();
            QCOMPARE(all.value(u"actions"_s).toArray().size(), 2);
            QCOMPARE(all.value(u"defaultMenuShortcut"_s).toString(), u"Meta+A"_s);
        }
        // The feature is gone: its label and the selection with it.
        QDBusConnection::disconnectFromBus(u"feature"_s);
        QTRY_COMPARE_WITH_TIMEOUT(registry.shownIds(), QStringList{u"undo"_s}, 5000);
        QCOMPARE(registry.index(0).data(ActionRegistry::TextRole).toString(), u"Undo"_s);
    }
};

QTEST_MAIN(ActionServiceTest)
#include "actionservicetest.moc"
