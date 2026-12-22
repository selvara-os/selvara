/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "actionregistry.h"

#include <KConfigGroup>
#include <KGlobalAccel>
#include <KLocalizedString>
#include <KSharedConfig>

#include <QAction>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

// The actions menu's registry (ADR-0461): what the features declare, what
// the user keeps, and what each row says.
class ActionRegistryTest : public QObject
{
    Q_OBJECT

    // One file of a catalogue directory.
    static void writeAction(const QString &directory, const QString &id, const QString &body)
    {
        QDir().mkpath(directory);
        QFile file(directory + u'/' + id + u".action"_s);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("[Action]\n" + body.toUtf8());
    }

    static QString basic(const QString &name, int order, const QString &extra = QString())
    {
        return u"Name=%1\nIcon=test-symbolic\nFeature=test\nExec=sh -c true\nOrder=%2\n%3"_s.arg(name).arg(order).arg(extra);
    }

    static void writeList(const QString &configPath, const QStringList &order, const QStringList &hidden)
    {
        KConfigGroup group(KSharedConfig::openConfig(configPath), u"Actions"_s);
        group.writeEntry("Order", order);
        group.writeEntry("Hidden", hidden);
        group.sync();
    }

    QTemporaryDir m_dir;
    int m_run = 0;

    QString catalogue() const
    {
        return m_dir.path() + u"/catalogue%1"_s.arg(m_run);
    }
    QString configPath() const
    {
        return m_dir.path() + u"/rc%1"_s.arg(m_run);
    }

private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        KLocalizedString::setApplicationDomain("@DISTRO_ID@-shell");
        KLocalizedString::setLanguages({u"en_US"_s});
    }
    void init()
    {
        ++m_run;
    }

    void declaredActionsAreListedInTheirDefaultOrder()
    {
        writeAction(catalogue(), u"c-third"_s, basic(u"Third"_s, 30));
        writeAction(catalogue(), u"a-first"_s, basic(u"First"_s, 10));
        writeAction(catalogue(), u"b-second"_s, basic(u"Second"_s, 20));
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        QCOMPARE(registry.shownIds(), (QStringList{u"a-first"_s, u"b-second"_s, u"c-third"_s}));
        QCOMPARE(registry.count(), 3);
        QCOMPARE(registry.index(1).data(ActionRegistry::TextRole).toString(), u"Second"_s);
        QCOMPARE(registry.index(1).data(ActionRegistry::IconRole).toString(), u"test-symbolic"_s);
    }

    void anIncompleteFileIsIgnored()
    {
        writeAction(catalogue(), u"good"_s, basic(u"Good"_s, 1));
        // No name, no symbol, two handlers, no handler, a target text
        // without the item's place, and the name of the menu itself.
        writeAction(catalogue(), u"noname"_s, u"Icon=x\nExec=sh\n"_s);
        writeAction(catalogue(), u"noicon"_s, u"Name=X\nExec=sh\n"_s);
        writeAction(catalogue(), u"two"_s, basic(u"Two"_s, 2, u"Service=org.test.Two\nPath=/Two\n"_s));
        writeAction(catalogue(), u"none"_s, u"Name=None\nIcon=x\n"_s);
        writeAction(catalogue(), u"badtarget"_s, basic(u"Bad"_s, 3, u"TargetName=Add to nothing\n"_s));
        writeAction(catalogue(), u"open-menu"_s, basic(u"Menu"_s, 4));
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(u"noname"_s));
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(u"noicon"_s));
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(u"two"_s));
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(u"none"_s));
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(u"badtarget"_s));
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(u"open-menu"_s));
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        QCOMPARE(registry.shownIds(), QStringList{u"good"_s});
    }

    void aFeatureWhoseProgramIsMissingHasNoAction()
    {
        writeAction(catalogue(), u"here"_s, basic(u"Here"_s, 1));
        writeAction(catalogue(), u"gone"_s, u"Name=Gone\nIcon=x\nExec=no-such-program-here --flag\n"_s);
        writeAction(catalogue(), u"gone-try"_s, u"Name=Gone\nIcon=x\nExec=sh\nTryExec=no-such-program-here\n"_s);
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        QCOMPARE(registry.shownIds(), QStringList{u"here"_s});
    }

    void anActionOfAServiceNeedsNoProgram()
    {
        writeAction(catalogue(), u"svc"_s, u"Name=Svc\nIcon=x\nService=org.test.Svc\nPath=/Svc\n"_s);
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        QCOMPARE(registry.shownIds(), QStringList{u"svc"_s});
    }

    void theNameFollowsTheLanguage()
    {
        writeAction(catalogue(), u"shot"_s, basic(u"Screenshot"_s, 1, u"Name[de]=Bildschirmfoto\nName[it]=Istantanea\n"_s));
        KLocalizedString::setLanguages({u"de"_s, u"en_US"_s});
        {
            ActionRegistry german({catalogue()}, KSharedConfig::openConfig(configPath()));
            QCOMPARE(german.index(0).data(ActionRegistry::TextRole).toString(), u"Bildschirmfoto"_s);
        }
        KLocalizedString::setLanguages({u"fr"_s, u"en_US"_s});
        {
            // No French name: the English one.
            ActionRegistry french({catalogue()}, KSharedConfig::openConfig(configPath()));
            QCOMPARE(french.index(0).data(ActionRegistry::TextRole).toString(), u"Screenshot"_s);
        }
        KLocalizedString::setLanguages({u"en_US"_s});
    }

    void theUsersOrderAndRemovalsAreKept()
    {
        writeAction(catalogue(), u"a"_s, basic(u"A"_s, 10));
        writeAction(catalogue(), u"b"_s, basic(u"B"_s, 20));
        writeAction(catalogue(), u"c"_s, basic(u"C"_s, 30));
        writeAction(catalogue(), u"d"_s, basic(u"D"_s, 40));
        writeList(configPath(), {u"c"_s, u"a"_s, u"gone-feature"_s}, {u"b"_s});
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        // The user's order first (an id nobody provides any more is
        // skipped), then what the user has not seen yet, and what was
        // removed stays out.
        QCOMPARE(registry.shownIds(), (QStringList{u"c"_s, u"a"_s, u"d"_s}));
    }

    void theListIsReadFromTheFileOnDisk()
    {
        writeAction(catalogue(), u"a"_s, basic(u"A"_s, 10));
        writeAction(catalogue(), u"b"_s, basic(u"B"_s, 20));
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        QCOMPARE(registry.shownIds(), (QStringList{u"a"_s, u"b"_s}));
        // What Settings writes while the shell runs.
        writeList(configPath(), {u"b"_s, u"a"_s}, {});
        registry.reloadList();
        QCOMPARE(registry.shownIds(), (QStringList{u"b"_s, u"a"_s}));
        writeList(configPath(), {u"b"_s, u"a"_s}, {u"b"_s});
        registry.reloadList();
        QCOMPARE(registry.shownIds(), QStringList{u"a"_s});
        // A new run of the shell reads the same list.
        ActionRegistry again({catalogue()}, KSharedConfig::openConfig(configPath()));
        QCOMPARE(again.shownIds(), QStringList{u"a"_s});
    }

    void aNewFeatureAppearsByItselfAndARemovedOneDoesNot()
    {
        writeAction(catalogue(), u"a"_s, basic(u"A"_s, 10));
        writeAction(catalogue(), u"b"_s, basic(u"B"_s, 20));
        writeList(configPath(), {u"b"_s, u"a"_s}, {u"a"_s});
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        QCOMPARE(registry.shownIds(), QStringList{u"b"_s});
        writeAction(catalogue(), u"z-new"_s, basic(u"New"_s, 5));
        QSignalSpy counted(&registry, &ActionRegistry::countChanged);
        QTRY_COMPARE_WITH_TIMEOUT(registry.shownIds(), (QStringList{u"b"_s, u"z-new"_s}), 5000);
        QVERIFY(!counted.isEmpty());
    }

    void aFeatureCanSayItIsNotAvailableAndChangeTheLabel()
    {
        writeAction(catalogue(), u"undo"_s, basic(u"Undo"_s, 10));
        writeAction(catalogue(), u"other"_s, basic(u"Other"_s, 20));
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        QCOMPARE(registry.shownIds(), (QStringList{u"undo"_s, u"other"_s}));
        registry.setStateFrom(u"undo"_s, false, QString());
        QCOMPARE(registry.shownIds(), QStringList{u"other"_s});
        registry.setStateFrom(u"undo"_s, true, u"Undo Rename"_s);
        QCOMPARE(registry.shownIds(), (QStringList{u"undo"_s, u"other"_s}));
        QCOMPARE(registry.index(0).data(ActionRegistry::TextRole).toString(), u"Undo Rename"_s);
        // Back to the plain name.
        registry.setStateFrom(u"undo"_s, true, QString());
        QCOMPARE(registry.index(0).data(ActionRegistry::TextRole).toString(), u"Undo"_s);
    }

    void whatAFeatureSaidGoesWhenItGoes()
    {
        writeAction(catalogue(), u"undo"_s, basic(u"Undo"_s, 10));
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        registry.setStateFrom(u"undo"_s, true, u"Undo Rename"_s, u":1.42"_s);
        QCOMPARE(registry.index(0).data(ActionRegistry::TextRole).toString(), u"Undo Rename"_s);
        registry.forgetOwner(u":1.42"_s);
        QCOMPARE(registry.index(0).data(ActionRegistry::TextRole).toString(), u"Undo"_s);
        registry.setStateFrom(u"undo"_s, false, QString(), u":1.43"_s);
        QCOMPARE(registry.count(), 0);
        registry.forgetOwner(u":1.43"_s);
        QCOMPARE(registry.count(), 1);
    }

    void theLabelSaysWhatTheActionActsOn()
    {
        writeAction(catalogue(), u"leaf"_s,
                    basic(u"Add Leaf"_s, 10, u"TargetName=Add Leaf to %1\nTargets=file,window\nTargetRequired=true\n"_s));
        writeAction(catalogue(), u"shot"_s, basic(u"Screenshot"_s, 20));
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        // A target is required and there is none: not shown.
        QCOMPARE(registry.shownIds(), QStringList{u"shot"_s});

        registry.setWindowTarget(u"Notes - Text Editor"_s, u"Text Editor"_s, u"org.test.editor"_s);
        QCOMPARE(registry.shownIds(), (QStringList{u"leaf"_s, u"shot"_s}));
        QCOMPARE(registry.index(0).data(ActionRegistry::TextRole).toString(), u"Add Leaf to Notes - Text Editor"_s);
        // An action without a target text keeps its name.
        QCOMPARE(registry.index(1).data(ActionRegistry::TextRole).toString(), u"Screenshot"_s);

        // A file selected in Files comes before the window.
        registry.setSelection({QUrl::fromLocalFile(u"/home/test/report.pdf"_s)});
        QCOMPARE(registry.index(0).data(ActionRegistry::TextRole).toString(), u"Add Leaf to report.pdf"_s);
        registry.setSelection({QUrl::fromLocalFile(u"/home/test/a.txt"_s), QUrl::fromLocalFile(u"/home/test/b.txt"_s), QUrl::fromLocalFile(u"/home/test/c.txt"_s)});
        QCOMPARE(registry.index(0).data(ActionRegistry::TextRole).toString(), u"Add Leaf to 3 files"_s);
        // Nothing selected any more: the window again.
        registry.setSelection({});
        QCOMPARE(registry.index(0).data(ActionRegistry::TextRole).toString(), u"Add Leaf to Notes - Text Editor"_s);
        // No window in front (the desktop): not shown again.
        registry.setWindowTarget(QString(), QString(), QString());
        QCOMPARE(registry.shownIds(), QStringList{u"shot"_s});
    }

    void theApplicationIsATargetOfItsOwn()
    {
        writeAction(catalogue(), u"shelf"_s, basic(u"Add to Shelf"_s, 10, u"TargetName=Add %1 to the Shelf\nTargets=app\n"_s));
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        QCOMPARE(registry.index(0).data(ActionRegistry::TextRole).toString(), u"Add to Shelf"_s);
        registry.setWindowTarget(u"Notes - Text Editor"_s, u"Text Editor"_s, u"org.test.editor"_s);
        QCOMPARE(registry.index(0).data(ActionRegistry::TextRole).toString(), u"Add Text Editor to the Shelf"_s);
    }

    void aCommandGetsTheTargetsUrls()
    {
        writeAction(catalogue(), u"one"_s, basic(u"One"_s, 1, u"Targets=file\n"_s).replace(u"Exec=sh -c true"_s, u"Exec=sh -c \"echo $0\" %u"_s));
        writeAction(catalogue(), u"all"_s, basic(u"All"_s, 2, u"Targets=file\n"_s).replace(u"Exec=sh -c true"_s, u"Exec=sh %U"_s));
        writeAction(catalogue(), u"plain"_s, basic(u"Plain"_s, 3));
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        QList<QStringList> runs;
        registry.setHandlers(
            [&runs](const QString &program, const QStringList &arguments) {
                runs << (QStringList{program} + arguments);
            },
            [](const ActionDefinition &, const ActionTarget &) {
                QFAIL("no service here");
            });

        registry.trigger(u"plain"_s);
        QCOMPARE(runs.takeLast(), (QStringList{u"sh"_s, u"-c"_s, u"true"_s}));

        // Without a file the placeholders vanish.
        registry.trigger(u"one"_s);
        QCOMPARE(runs.takeLast(), (QStringList{u"sh"_s, u"-c"_s, u"echo $0"_s}));
        registry.trigger(u"all"_s);
        QCOMPARE(runs.takeLast(), QStringList{u"sh"_s});

        registry.setSelection({QUrl::fromLocalFile(u"/tmp/a b.txt"_s), QUrl::fromLocalFile(u"/tmp/c.txt"_s)});
        registry.trigger(u"one"_s);
        QCOMPARE(runs.takeLast(), (QStringList{u"sh"_s, u"-c"_s, u"echo $0"_s, u"file:///tmp/a%20b.txt"_s}));
        registry.trigger(u"all"_s);
        QCOMPARE(runs.takeLast(), (QStringList{u"sh"_s, u"file:///tmp/a%20b.txt"_s, u"file:///tmp/c.txt"_s}));
        QVERIFY(runs.isEmpty());
    }

    void aServiceGetsTheKindAndTheTarget()
    {
        writeAction(catalogue(), u"leaf"_s, u"Name=Add Leaf\nTargetName=Add Leaf to %1\nIcon=x\nTargets=file,window\nTargetRequired=true\nService=org.test.Leaves\nPath=/Leaves\n"_s);
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        QList<ActionTarget> calls;
        QStringList services;
        registry.setHandlers(
            [](const QString &, const QStringList &) {
                QFAIL("no command here");
            },
            [&](const ActionDefinition &definition, const ActionTarget &target) {
                services << definition.service + definition.path;
                calls << target;
            });
        // Nothing to act on: nothing happens, however it is asked.
        registry.trigger(u"leaf"_s);
        QVERIFY(calls.isEmpty());

        registry.setWindowTarget(u"Notes"_s, u"Text Editor"_s, u"org.test.editor"_s);
        registry.trigger(u"leaf"_s);
        QCOMPARE(calls.size(), 1);
        QCOMPARE(calls.at(0).kind, u"window"_s);
        QCOMPARE(calls.at(0).name, u"Notes"_s);
        QCOMPARE(calls.at(0).appId, u"org.test.editor"_s);
        QCOMPARE(services.at(0), u"org.test.Leaves/Leaves"_s);

        registry.setSelection({QUrl::fromLocalFile(u"/home/test/report.pdf"_s)});
        registry.trigger(u"leaf"_s);
        QCOMPARE(calls.size(), 2);
        QCOMPARE(calls.at(1).kind, u"file"_s);
        QCOMPARE(calls.at(1).urls, (QList<QUrl>{QUrl::fromLocalFile(u"/home/test/report.pdf"_s)}));
    }

    void anUnavailableActionDoesNotRun()
    {
        writeAction(catalogue(), u"undo"_s, basic(u"Undo"_s, 1));
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        int runs = 0;
        registry.setHandlers([&runs](const QString &, const QStringList &) { ++runs; }, [](const ActionDefinition &, const ActionTarget &) {});
        registry.setStateFrom(u"undo"_s, false, QString());
        registry.trigger(u"undo"_s);
        QCOMPARE(runs, 0);
        registry.setStateFrom(u"undo"_s, true, QString());
        registry.trigger(u"undo"_s);
        QCOMPARE(runs, 1);
        // An id nobody knows is no action.
        registry.trigger(u"nothing"_s);
        QCOMPARE(runs, 1);
    }

    void theMenuHasItsOwnShortcutWhichIsMetaA()
    {
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        QAction *menu = registry.menuAction();
        QCOMPARE(menu->objectName(), u"open-menu"_s);
        QCOMPARE(menu->property("componentName").toString(), u"@DISTRO_ID@-actions"_s);
        QCOMPARE(KGlobalAccel::self()->defaultShortcut(menu), (QList<QKeySequence>{QKeySequence(Qt::META | Qt::Key_A)}));
        QCOMPARE(registry.actionFor(u"open-menu"_s), menu);

        // Pressing it asks what is in front, then opens the menu.
        QStringList order;
        connect(&registry, &ActionRegistry::targetNeeded, this, [&order] { order << u"target"_s; });
        connect(&registry, &ActionRegistry::menuRequested, this, [&order] { order << u"menu"_s; });
        menu->trigger();
        QCOMPARE(order, (QStringList{u"target"_s, u"menu"_s}));
    }

    void aShortcutOfAnActionAsksForTheTargetThenRuns()
    {
        writeAction(catalogue(), u"shot"_s, basic(u"Screenshot"_s, 1, u"DefaultShortcut=Meta+Shift+9\n"_s));
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        QAction *action = registry.actionFor(u"shot"_s);
        QVERIFY(action);
        QCOMPARE(KGlobalAccel::self()->defaultShortcut(action), (QList<QKeySequence>{QKeySequence(Qt::META | Qt::SHIFT | Qt::Key_9)}));
        QStringList order;
        connect(&registry, &ActionRegistry::targetNeeded, this, [&order] { order << u"target"_s; });
        registry.setHandlers([&order](const QString &, const QStringList &) { order << u"run"_s; }, [](const ActionDefinition &, const ActionTarget &) {});
        action->trigger();
        QCOMPARE(order, (QStringList{u"target"_s, u"run"_s}));
    }

    void theKnownActionsAreAJsonListForSettings()
    {
        writeAction(catalogue(), u"a"_s, basic(u"A"_s, 10, u"Feature=alpha\n"_s));
        writeAction(catalogue(), u"b"_s, basic(u"B"_s, 20));
        writeAction(catalogue(), u"c"_s, basic(u"C"_s, 30));
        writeList(configPath(), {}, {u"b"_s});
        ActionRegistry registry({catalogue()}, KSharedConfig::openConfig(configPath()));
        registry.setStateFrom(u"c"_s, false, QString());
        const QJsonObject all = QJsonDocument::fromJson(registry.known().toUtf8()).object();
        QCOMPARE(all.value(u"defaultMenuShortcut"_s).toString(), u"Meta+A"_s);
        const QJsonArray actions = all.value(u"actions"_s).toArray();
        // The one that is not available is not offered; the removed one is
        // offered, to be added again.
        QCOMPARE(actions.size(), 2);
        QCOMPARE(actions.at(0).toObject().value(u"id"_s).toString(), u"a"_s);
        QCOMPARE(actions.at(0).toObject().value(u"name"_s).toString(), u"A"_s);
        QCOMPARE(actions.at(0).toObject().value(u"feature"_s).toString(), u"alpha"_s);
        QVERIFY(actions.at(0).toObject().value(u"shown"_s).toBool());
        QCOMPARE(actions.at(1).toObject().value(u"id"_s).toString(), u"b"_s);
        QVERIFY(!actions.at(1).toObject().value(u"shown"_s).toBool());
    }
};

QTEST_MAIN(ActionRegistryTest)
#include "actionregistrytest.moc"
