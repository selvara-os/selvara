/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "assistantmarkdown.h"

#include <QTest>

using namespace Qt::StringLiterals;

class AssistantMarkdownTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void rendersMarkdownAndCodeBlocks()
    {
        AssistantMarkdown markdown;
        const QString html = markdown.safeHtml(u"## Status\n\n**Ready**\n\n```cpp\nint answer = 42;\n```"_s);

        QVERIFY(html.contains(u"Status"_s));
        QVERIFY(html.contains(u"Ready"_s));
        QVERIFY(html.contains(u"int answer = 42;"_s));
        QVERIFY(!html.contains(u"<!DOCTYPE"_s, Qt::CaseInsensitive));
        QVERIFY(!html.contains(u"<html"_s, Qt::CaseInsensitive));
        QVERIFY(!html.contains(u"<head"_s, Qt::CaseInsensitive));
        QVERIFY(!html.contains(u"<body"_s, Qt::CaseInsensitive));
    }

    void removesRemoteMarkdownImagesAndKeepsAltText()
    {
        AssistantMarkdown markdown;
        const QString html = markdown.safeHtml(u"![graph](https://example.invalid/graph.png)"_s);

        QVERIFY(!html.contains(u"<img"_s, Qt::CaseInsensitive));
        QVERIFY(!html.contains(u"example.invalid"_s));
        QVERIFY(html.contains(u"graph"_s));
    }

    void removesRawHtmlAndDoesNotInterpretIt()
    {
        AssistantMarkdown markdown;
        const QString html = markdown.safeHtml(u"<img src=\"https://example.invalid/pixel.png\" alt=\"pixel\">\n\n<script>alert(1)</script>"_s);

        QVERIFY(!html.contains(u"<img"_s, Qt::CaseInsensitive));
        QVERIFY(!html.contains(u"<script"_s, Qt::CaseInsensitive));
        QVERIFY(html.contains(u"&lt;img"_s, Qt::CaseInsensitive));
        QVERIFY(html.contains(u"&lt;script"_s, Qt::CaseInsensitive));
    }

    void appliesReadableCodeBlockThemeWithoutAllowingRemoteImages()
    {
        AssistantMarkdown markdown;
        const QString html = markdown.safeHtmlStyled(u"Inline `sample` text.\n\n```cpp\nint answer = 42;\n```\n\n![diagram](https://example.invalid/diagram.png)"_s,
                                                      u"#202124"_s,
                                                      u"#667085"_s,
                                                      u"#f5f6f8"_s,
                                                      u"#d0d5dd"_s,
                                                      u"Geist Mono"_s);

        QVERIFY(html.contains(u"int answer = 42;"_s));
        QVERIFY(html.contains(u"font-family:'Geist Mono'"_s));
        QVERIFY(html.contains(u"#f5f6f8"_s));
        QVERIFY(!html.contains(u"<!DOCTYPE"_s, Qt::CaseInsensitive));
        QVERIFY(!html.contains(u"<html"_s, Qt::CaseInsensitive));
        QVERIFY(!html.contains(u"<img"_s, Qt::CaseInsensitive));
        QVERIFY(!html.contains(u"example.invalid"_s));
    }

    void keepsSafeLinksAndRemovesUnsafeLinkTargets()
    {
        AssistantMarkdown markdown;
        const QString html = markdown.safeHtml(u"[project](https://example.invalid/docs) and [unsafe](javascript:alert(1))"_s);

        QVERIFY(html.contains(u"href=\"https://example.invalid/docs\""_s));
        QVERIFY(html.contains(u"unsafe"_s));
        QVERIFY(!html.contains(u"javascript:"_s, Qt::CaseInsensitive));
    }
};

QTEST_GUILESS_MAIN(AssistantMarkdownTest)
#include "assistantmarkdowntest.moc"
