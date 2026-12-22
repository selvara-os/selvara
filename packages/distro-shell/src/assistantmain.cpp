/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "askclient.h"
#include "assistantattachments.h"
#include "assistantconversationstore.h"
#include "assistantmarkdown.h"
#include "assistantpreferences.h"
#include "assistanttranscript.h"

#include <KLocalizedQmlContext>
#include <KLocalizedString>

#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral(APP_ID));
    QCoreApplication::setOrganizationName(QStringLiteral(APP_ID));
    QGuiApplication::setDesktopFileName(QStringLiteral(APP_ID));
    KLocalizedString::setApplicationDomain(TRANSLATION_DOMAIN);

    AskClient client;
    AssistantAttachments attachments;
    AssistantTranscript transcript;
    AssistantConversationStore history;
    AssistantMarkdown markdown;
    AssistantPreferences preferences;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    engine.rootContext()->setContextProperty(QStringLiteral("AskClient"), &client);
    engine.rootContext()->setContextProperty(QStringLiteral("AssistantAttachments"), &attachments);
    engine.rootContext()->setContextProperty(QStringLiteral("AssistantTranscript"), &transcript);
    engine.rootContext()->setContextProperty(QStringLiteral("AssistantHistory"), &history);
    engine.rootContext()->setContextProperty(QStringLiteral("AssistantMarkdown"), &markdown);
    engine.rootContext()->setContextProperty(QStringLiteral("AssistantPreferences"), &preferences);
    if (app.arguments().contains(QStringLiteral("--preview"))) {
        transcript.appendUserMessage(QStringLiteral("How can I check which graphics driver SelvaraOS is using?"));
        const int reply = transcript.appendAssistantMessage();
        transcript.updateMessage(reply,
                                 QStringLiteral("### Checking your graphics setup\n\nOpen **Settings → Hardware → Graphics** to review the detected device and driver. You can also inspect the PCI driver binding from a terminal:\n\n```bash\nlspci -nnk | grep -A3 -E 'VGA|3D|Display'\n```\n\nThis sample conversation is loaded locally for the UI preview; it is not sent to a provider."));
    }
    engine.loadFromModule("AssistantQml", "AssistantWindow");
    if (engine.rootObjects().isEmpty()) {
        return 1;
    }
    return app.exec();
}
