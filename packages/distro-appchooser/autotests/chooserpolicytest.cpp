// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "chooserpolicy.h"

#include <QFile>
#include <QTemporaryDir>
#include <QtTest>

using namespace ChooserPolicy;

class ChooserPolicyTest : public QObject
{
    Q_OBJECT

    static void write(const QString &path, const QByteArray &text)
    {
        QDir().mkpath(QFileInfo(path).path());
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(text);
    }

private Q_SLOTS:
    void plasmaSessionSelectsTheSelvaraAppChooser()
    {
        QFile config(QStringLiteral(TARGET_PORTAL_CONFIG));
        QVERIFY(config.open(QIODevice::ReadOnly));
        const QByteArray contents = config.readAll();
        QVERIFY(contents.contains(QByteArrayLiteral("default=kde")));
        QVERIFY(contents.contains(QByteArrayLiteral("org.freedesktop.impl.portal.AppChooser=@DISTRO_ID@")));
        QVERIFY(contents.contains(QByteArrayLiteral("org.freedesktop.impl.portal.Settings=kde;gtk;")));
        QVERIFY(contents.contains(QByteArrayLiteral("org.freedesktop.impl.portal.Secret=kwallet")));
    }

    void idsLoseTheirSuffix()
    {
        QCOMPARE(plainId(QStringLiteral("org.kde.kate.desktop")), QStringLiteral("org.kde.kate"));
        QCOMPARE(plainId(QStringLiteral("org.kde.kate")), QStringLiteral("org.kde.kate"));
    }

    void listsAreReadInTheOrderOfTheSpec()
    {
        const QStringList files = listFiles(QStringLiteral("/h/.config"), {QStringLiteral("/etc/xdg"), QStringLiteral("/b")}, QStringLiteral("/h/.local/share"), {QStringLiteral("/usr/share")});
        QCOMPARE(files.size(), 10);
        QCOMPARE(files.at(0), QStringLiteral("/h/.config/kde-mimeapps.list"));
        QCOMPARE(files.at(1), QStringLiteral("/h/.config/mimeapps.list"));
        QCOMPARE(files.at(2), QStringLiteral("/etc/xdg/kde-mimeapps.list"));
        QCOMPARE(files.at(6), QStringLiteral("/h/.local/share/applications/kde-mimeapps.list"));
        QCOMPARE(files.at(9), QStringLiteral("/usr/share/applications/mimeapps.list"));
    }

    void theDefaultComesFromTheFirstListThatNamesAnInstalledApp()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString mine = dir.filePath(QStringLiteral("a/mimeapps.list"));
        const QString system = dir.filePath(QStringLiteral("b/kde-mimeapps.list"));
        write(mine, "[Added Associations]\nx-scheme-handler/appstream=other.desktop;\n\n[Default Applications]\napplication/pdf=gone.desktop;org.kde.okular.desktop;\n");
        write(system, "[Default Applications]\nx-scheme-handler/appstream=selvara-store.desktop\napplication/x-msi=selvara-windows-app.desktop;\napplication/pdf=selvara-preview.desktop\n");
        const auto installed = [](const QString &id) {
            return id != QStringLiteral("gone");
        };
        const QStringList files{mine, system, dir.filePath(QStringLiteral("none/mimeapps.list"))};
        // Only [Default Applications] counts, not [Added Associations].
        QCOMPARE(defaultFor(files, QStringLiteral("x-scheme-handler/appstream"), installed), QStringLiteral("selvara-store"));
        QCOMPARE(defaultFor(files, QStringLiteral("application/x-msi"), installed), QStringLiteral("selvara-windows-app"));
        // The first list wins, and an application that is not installed is passed over.
        QCOMPARE(defaultFor(files, QStringLiteral("application/pdf"), installed), QStringLiteral("org.kde.okular"));
        QCOMPARE(defaultFor(files, QStringLiteral("text/unknown"), installed), QString());
        QCOMPARE(defaultFor(files, QString(), installed), QString());
    }

    void ownApplicationsAreChosenAtOnce()
    {
        const QStringList choices{QStringLiteral("org.kde.kate"), QStringLiteral("selvara-windows-app"), QStringLiteral("wine")};
        QCOMPARE(immediateChoice(choices, QStringLiteral("selvara-windows-app"), QStringLiteral("selvara-")), QStringLiteral("selvara-windows-app"));
        // The id with its suffix, as a list writes it.
        QCOMPARE(immediateChoice(choices, QStringLiteral("selvara-windows-app.desktop"), QStringLiteral("selvara-")), QStringLiteral("selvara-windows-app"));
    }

    void otherDefaultsAreAsked()
    {
        const QStringList choices{QStringLiteral("org.kde.kate"), QStringLiteral("selvara-windows-app")};
        // A default that is not ours is not chosen for the user.
        QCOMPARE(immediateChoice(choices, QStringLiteral("org.kde.kate"), QStringLiteral("selvara-")), QString());
        QCOMPARE(immediateChoice(choices, QString(), QStringLiteral("selvara-")), QString());
        QCOMPARE(immediateChoice(choices, QStringLiteral("kate.desktop"), QStringLiteral("selvara-")), QString());
    }

    void theListOfThePortalMayBeEmpty()
    {
        // The portal found no handler (its environment has no menu files):
        // the default of ours is chosen all the same.
        QCOMPARE(immediateChoice({}, QStringLiteral("selvara-store"), QStringLiteral("selvara-")), QStringLiteral("selvara-store"));
        QCOMPARE(immediateChoice({QStringLiteral("org.kde.kate")}, QStringLiteral("selvara-store.desktop"), QStringLiteral("selvara-")), QStringLiteral("selvara-store"));
    }

    void toolsAreNotOfferedForFiles()
    {
        QVERIFY(isInternalTool(QStringLiteral("btop.desktop")));
        QVERIFY(isInternalTool(QStringLiteral("btrfs-assistant")));
        QVERIFY(isInternalTool(QStringLiteral("org.kde.drkonqi.coredump.gui.desktop")));
        QVERIFY(!isInternalTool(QStringLiteral("org.kde.kate")));
        QVERIFY(!isInternalTool(QStringLiteral("selvara-store")));
    }

    void linksHaveASchemeContentType()
    {
        QCOMPARE(contentTypeOfUri(QString(), QStringLiteral("appstream://org.kde.kate")), QStringLiteral("x-scheme-handler/appstream"));
        QCOMPARE(contentTypeOfUri(QStringLiteral("application/x-msi"), QStringLiteral("file:///a.msi")), QStringLiteral("application/x-msi"));
        QCOMPARE(contentTypeOfUri(QString(), QStringLiteral("file:///a.msi")), QString());
        QCOMPARE(contentTypeOfUri(QString(), QString()), QString());
    }
};

QTEST_APPLESS_MAIN(ChooserPolicyTest)
#include "chooserpolicytest.moc"
