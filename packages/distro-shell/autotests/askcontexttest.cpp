/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "askcontext.h"

#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

class AskContextTest : public QObject
{
    Q_OBJECT

    static bool writeFile(const QString &path, const QByteArray &content)
    {
        QFile file(path);
        return file.open(QIODevice::WriteOnly | QIODevice::Text) && file.write(content) == content.size();
    }

private Q_SLOTS:
    void contextRequiresExplicitConsent()
    {
        QVERIFY(AskContext::contextForQuestion(u"Help diagnose my GPU crash"_s, false).isEmpty());
    }

    void contextIsAddedOnlyForRelevantQuestions()
    {
        QVERIFY(AskContext::contextForQuestion(u"How do I make pasta?"_s, true).isEmpty());

        const QString context = AskContext::contextForQuestion(u"Help troubleshoot this Wayland GPU crash"_s, true);
        QVERIFY(context.contains(u"Consent-based system context:"_s));
        QVERIFY(context.contains(u"Kernel:"_s));
        QVERIFY(context.contains(u"CPU architecture:"_s));
        QVERIFY(!context.contains(u"System language:"_s));
    }

    void languageContextIsNarrowlyScoped()
    {
        const QString context = AskContext::contextForQuestion(u"Which system language is configured?"_s, true);
        QVERIFY(context.contains(u"System language:"_s));
        QVERIFY(!context.contains(u"Kernel:"_s));
        QVERIFY(!context.contains(u"CPU architecture:"_s));
    }

    void localizedQuestionsCanRequestRelevantContext()
    {
        const QString italianLanguage = AskContext::contextForQuestion(u"Quale lingua di sistema è configurata?"_s, true);
        QVERIFY(italianLanguage.contains(u"System language:"_s));
        QVERIFY(!italianLanguage.contains(u"Kernel:"_s));

        const QString italianTroubleshooting = AskContext::contextForQuestion(u"Il driver video ha problemi di prestazioni"_s, true);
        QVERIFY(italianTroubleshooting.contains(u"Kernel:"_s));
        QVERIFY(italianTroubleshooting.contains(u"CPU architecture:"_s));
    }

    void graphicsDetailsAreOptInAndOnlyForGraphicsQuestions()
    {
        QTemporaryDir root;
        QVERIFY(root.isValid());
        const QString device = root.filePath(u"drm/card0/device"_s);
        const QString driver = root.filePath(u"drivers/nvidia"_s);
        QVERIFY(QDir().mkpath(device));
        QVERIFY(QDir().mkpath(driver));
        QVERIFY(QDir().mkpath(root.filePath(u"modules/nvidia"_s)));
        QVERIFY(QDir().mkpath(root.filePath(u"proc"_s)));
        QVERIFY(writeFile(device + u"/vendor"_s, "0x10de\n"));
        QVERIFY(writeFile(device + u"/device"_s, "0x1234\n"));
        QVERIFY(QFile::link(driver, device + u"/driver"_s));
        QVERIFY(writeFile(root.filePath(u"modules/nvidia/version"_s), "595.112.13\n"));

        AskContext::Paths paths;
        paths.drmClass = root.filePath(u"drm"_s);
        paths.moduleRoot = root.filePath(u"modules"_s);
        paths.nvidiaVersion = root.filePath(u"proc/nvidia-version"_s);

        const QString unrelated = AskContext::contextForQuestion(u"Help troubleshoot my session"_s, true, paths);
        QVERIFY(!unrelated.contains(u"Graphics adapter:"_s));
        QVERIFY(AskContext::contextForQuestion(u"Which GPU driver is active?"_s, false, paths).isEmpty());

        const QString graphics = AskContext::contextForQuestion(u"Help diagnose a GPU crash"_s, true, paths);
        QVERIFY(graphics.contains(u"Graphics adapter: NVIDIA"_s));
        QVERIFY(graphics.contains(u"PCI ID 0x10de:0x1234"_s));
        QVERIFY(graphics.contains(u"driver nvidia 595.112.13"_s));
    }

    void ignoresUnrecognizedSessionValues()
    {
        const QByteArray oldSession = qgetenv("XDG_SESSION_TYPE");
        const bool hadSession = qEnvironmentVariableIsSet("XDG_SESSION_TYPE");
        qputenv("XDG_SESSION_TYPE", "private-user-value");
        const QString context = AskContext::contextForQuestion(u"Help troubleshoot my session"_s, true);
        QVERIFY(!context.contains(u"private-user-value"_s));
        if (hadSession) {
            qputenv("XDG_SESSION_TYPE", oldSession);
        } else {
            qunsetenv("XDG_SESSION_TYPE");
        }
    }
};

QTEST_GUILESS_MAIN(AskContextTest)
#include "askcontexttest.moc"
