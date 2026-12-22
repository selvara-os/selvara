/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "assistantconversationstore.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSettings>
#include <QTemporaryDir>
#include <QTest>

class AssistantConversationStoreTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_dir.isValid());
        QCoreApplication::setApplicationName(QStringLiteral("assistant-conversation-store-test"));
        QCoreApplication::setOrganizationName(QStringLiteral("assistant-conversation-store-test"));
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, m_dir.filePath(QStringLiteral("config")));
        QDir().mkpath(m_dir.filePath(QStringLiteral("config")));
    }

    void init()
    {
        QSettings settings;
        settings.clear();
        settings.sync();
    }

    void historyIsOffByDefault()
    {
        const QString path = m_dir.filePath(QStringLiteral("history-default.json"));
        AssistantConversationStore history(path);
        QVERIFY(!history.enabled());
        QVERIFY(!QFileInfo::exists(path));
        QVERIFY(!history.saveConversation(QStringLiteral("id"), messages()));
        QVERIFY(!QFileInfo::exists(path));
    }

    void optInStoresPrivateHistoryAndReloadsIt()
    {
        const QString path = m_dir.filePath(QStringLiteral("history-opt-in.json"));
        QString id;
        {
            AssistantConversationStore history(path);
            history.setEnabled(true);
            id = history.newConversationId();
            QVERIFY(history.saveConversation(id, messages()));
            QCOMPARE(history.rowCount(), 1);
            QVERIFY(QFileInfo::exists(path));
            const QFile::Permissions permissions = QFileInfo(path).permissions();
            QVERIFY(permissions.testFlag(QFileDevice::ReadOwner));
            QVERIFY(permissions.testFlag(QFileDevice::WriteOwner));
            QVERIFY(!permissions.testFlag(QFileDevice::ReadGroup));
            QVERIFY(!permissions.testFlag(QFileDevice::ReadOther));
        }
        {
            AssistantConversationStore history(path);
            history.setEnabled(true);
            QCOMPARE(history.rowCount(), 1);
            QCOMPARE(history.data(history.index(0), AssistantConversationStore::TitleRole).toString(), QStringLiteral("How do updates work?"));
            QCOMPARE(history.conversationId(0), id);
            const QVariantList restored = history.loadConversation(0);
            QCOMPARE(restored.size(), 2);
            QCOMPARE(restored.at(0).toMap().value(QStringLiteral("text")).toString(), QStringLiteral("How do updates work?"));
            QCOMPARE(restored.at(1).toMap().value(QStringLiteral("text")).toString(), QStringLiteral("Use Settings."));
        }
    }

    void disablingHistoryDeletesSavedChats()
    {
        const QString path = m_dir.filePath(QStringLiteral("history-disable.json"));
        AssistantConversationStore history(path);
        history.setEnabled(true);
        QVERIFY(history.saveConversation(history.newConversationId(), messages()));
        QVERIFY(QFileInfo::exists(path));

        history.setEnabled(false);

        QVERIFY(!history.enabled());
        QCOMPARE(history.rowCount(), 0);
        QVERIFY(!QFileInfo::exists(path));
    }

    void temporaryChatIsNotPersisted()
    {
        const QString path = m_dir.filePath(QStringLiteral("history-temporary.json"));
        AssistantConversationStore history(path);
        history.setEnabled(true);
        const QString id = history.newConversationId();
        QVERIFY(!history.saveConversation(id, messages(), true));
        QCOMPARE(history.rowCount(), 0);
        QVERIFY(!QFileInfo::exists(path));

        QVERIFY(history.saveConversation(id, messages()));
        QVERIFY(!history.saveConversation(id, messages(), true));
        QCOMPARE(history.rowCount(), 0);
        QVERIFY(QFileInfo::exists(path));
        AssistantConversationStore reloaded(path);
        reloaded.setEnabled(true);
        QCOMPARE(reloaded.rowCount(), 0);
    }

    void deletingOneChatLeavesTheOthers()
    {
        const QString path = m_dir.filePath(QStringLiteral("history-delete-one.json"));
        AssistantConversationStore history(path);
        history.setEnabled(true);
        QVERIFY(history.saveConversation(history.newConversationId(), messages()));
        QVariantList second = messages();
        second[0] = QVariantMap{{QStringLiteral("author"), QStringLiteral("user")}, {QStringLiteral("text"), QStringLiteral("How do drivers work?")}};
        QVERIFY(history.saveConversation(history.newConversationId(), second));
        QCOMPARE(history.rowCount(), 2);

        history.removeConversation(0);

        QCOMPARE(history.rowCount(), 1);
        QCOMPARE(history.data(history.index(0), AssistantConversationStore::TitleRole).toString(), QStringLiteral("How do updates work?"));
        AssistantConversationStore reloaded(path);
        reloaded.setEnabled(true);
        QCOMPARE(reloaded.rowCount(), 1);
    }

    void clearRemovesEverySavedChat()
    {
        const QString path = m_dir.filePath(QStringLiteral("history-clear-all.json"));
        AssistantConversationStore history(path);
        history.setEnabled(true);
        QVERIFY(history.saveConversation(history.newConversationId(), messages()));
        QVERIFY(history.saveConversation(history.newConversationId(), messages()));
        QCOMPARE(history.rowCount(), 2);

        history.clear();

        QCOMPARE(history.rowCount(), 0);
        AssistantConversationStore reloaded(path);
        reloaded.setEnabled(true);
        QCOMPARE(reloaded.rowCount(), 0);
    }

    void malformedHistoryIsNotOverwritten()
    {
        const QString path = m_dir.filePath(QStringLiteral("history-malformed.json"));
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("not-json");
        file.close();
        AssistantConversationStore history(path);
        history.setEnabled(true);
        QVERIFY(!history.saveConversation(history.newConversationId(), messages()));
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(file.readAll(), QByteArray("not-json"));
    }

private:
    QVariantList messages() const
    {
        return {QVariantMap{{QStringLiteral("author"), QStringLiteral("user")}, {QStringLiteral("text"), QStringLiteral("How do updates work?")}},
                QVariantMap{{QStringLiteral("author"), QStringLiteral("assistant")}, {QStringLiteral("text"), QStringLiteral("Use Settings.")}}};
    }

    QTemporaryDir m_dir;
};

QTEST_GUILESS_MAIN(AssistantConversationStoreTest)
#include "assistantconversationstoretest.moc"
