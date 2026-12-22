/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "assistantmarkdown.h"

#include <QColor>
#include <QRegularExpression>
#include <QTextDocument>
#include <QUrl>

using namespace Qt::StringLiterals;

static QString withoutRemoteImages(const QString &html)
{
    static const QRegularExpression imageTag(u"<img\\b([^>]*)\\/?\\s*>"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression altText(u"\\balt\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"_s, QRegularExpression::CaseInsensitiveOption);

    QString safeHtml;
    qsizetype copiedUntil = 0;
    auto matches = imageTag.globalMatch(html);
    while (matches.hasNext()) {
        const QRegularExpressionMatch match = matches.next();
        safeHtml += html.sliced(copiedUntil, match.capturedStart() - copiedUntil);
        const QRegularExpressionMatch alt = altText.match(match.captured(1));
        if (alt.hasMatch())
            safeHtml += alt.captured(1).isNull() ? alt.captured(2) : alt.captured(1);
        copiedUntil = match.capturedEnd();
    }
    safeHtml += html.sliced(copiedUntil);
    return safeHtml;
}

static QString documentBody(const QString &documentHtml)
{
    const qsizetype bodyStart = documentHtml.indexOf(u"<body"_s, 0, Qt::CaseInsensitive);
    if (bodyStart < 0)
        return documentHtml;
    const qsizetype contentStart = documentHtml.indexOf(QLatin1Char('>'), bodyStart);
    const qsizetype bodyEnd = documentHtml.indexOf(u"</body>"_s, contentStart, Qt::CaseInsensitive);
    if (contentStart < 0 || bodyEnd < 0)
        return documentHtml;
    return documentHtml.sliced(contentStart + 1, bodyEnd - contentStart - 1);
}

static QString safeLinksOnly(const QString &html)
{
    static const QRegularExpression anchor(u"<a\\b([^>]*)>(.*?)</a>"_s,
                                            QRegularExpression::CaseInsensitiveOption | QRegularExpression::DotMatchesEverythingOption);
    static const QRegularExpression href(u"\\bhref\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"_s, QRegularExpression::CaseInsensitiveOption);

    QString result;
    qsizetype copiedUntil = 0;
    auto matches = anchor.globalMatch(html);
    while (matches.hasNext()) {
        const QRegularExpressionMatch match = matches.next();
        result += html.sliced(copiedUntil, match.capturedStart() - copiedUntil);
        const QRegularExpressionMatch hrefMatch = href.match(match.captured(1));
        const QString target = hrefMatch.captured(1).isNull() ? hrefMatch.captured(2) : hrefMatch.captured(1);
        const QUrl url = QUrl::fromEncoded(target.toUtf8(), QUrl::StrictMode);
        const QString scheme = url.scheme().toLower();
        if (hrefMatch.hasMatch() && (scheme == u"http"_s || scheme == u"https"_s || scheme == u"mailto"_s))
            result += match.captured(0);
        else
            result += match.captured(2);
        copiedUntil = match.capturedEnd();
    }
    result += html.sliced(copiedUntil);
    return result;
}

QString AssistantMarkdown::safeHtml(const QString &markdown) const
{
    QTextDocument document;
    document.setMarkdown(markdown, QTextDocument::MarkdownNoHTML);
    return safeLinksOnly(withoutRemoteImages(documentBody(document.toHtml())));
}

QString AssistantMarkdown::safeHtmlStyled(const QString &markdown,
                                          const QString &textColor,
                                          const QString &mutedColor,
                                          const QString &surfaceColor,
                                          const QString &borderColor,
                                          const QString &monoFamily) const
{
    QTextDocument document;
    auto cssColor = [](const QString &value, const QString &fallback) {
        const QColor color = QColor::fromString(value);
        return color.isValid() ? color.name(QColor::HexRgb) : fallback;
    };
    QString safeMono = monoFamily;
    safeMono.remove(QRegularExpression(u"[^A-Za-z0-9 _-]"_s));
    if (safeMono.isEmpty())
        safeMono = u"monospace"_s;
    const QString foreground = cssColor(textColor, u"#202124"_s);
    const QString muted = cssColor(mutedColor, u"#667085"_s);
    const QString surface = cssColor(surfaceColor, u"#f5f6f8"_s);
    const QString border = cssColor(borderColor, u"#d0d5dd"_s);
    document.setMarkdown(markdown, QTextDocument::MarkdownNoHTML);
    QString html = documentBody(document.toHtml());
    html.replace(QRegularExpression(u"<pre\\b[^>]*>"_s, QRegularExpression::CaseInsensitiveOption),
                 u"<pre style=\"background-color:"_s + surface + u"; border:1px solid "_s + border + u"; border-radius:9px; padding:12px; font-family:'"_s + safeMono + u"';\">"_s);
    html.replace(QRegularExpression(u"<code\\b[^>]*>"_s, QRegularExpression::CaseInsensitiveOption),
                 u"<code style=\"font-family:'"_s + safeMono + u"';\">"_s);
    html.replace(QRegularExpression(u"<blockquote\\b[^>]*>"_s, QRegularExpression::CaseInsensitiveOption),
                 u"<blockquote style=\"color:"_s + muted + u"; border-left:3px solid "_s + border + u"; margin-left:0; padding-left:12px;\">"_s);
    html.replace(QRegularExpression(u"<a\\b([^>]*)>"_s, QRegularExpression::CaseInsensitiveOption),
                 u"<a\\1 style=\"color:"_s + foreground + u";\">"_s);
    return safeLinksOnly(withoutRemoteImages(html));
}

