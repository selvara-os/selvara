// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Checks of the two helpers Files adds (patches distro-0009 and distro-0013):
// how a file name wraps onto lines and how sizes are written. Built and run
// by test-helpers.sh. With -DOLD it runs the same checks against what Dolphin
// did before (KStringHandler::preProcessWrap and KFormat), which must fail.
#include <QApplication>
#include <QFontMetricsF>
#include <QTextLayout>

#include <KFormat>
#include <KStringHandler>

#ifdef OLD
static QString wrapped(const QString &name)
{
    return KStringHandler::preProcessWrap(name);
}
static QString sized(quint64 size)
{
    return KFormat().formatByteSize(size);
}
#else
#include "filenamewrap.h"
#include "sizeformat.h"
static QString wrapped(const QString &name)
{
    return SelvaraFiles::preProcessFileNameWrap(name);
}
static QString sized(quint64 size)
{
    return SelvaraFiles::formatSize(size);
}
#endif

static int failures = 0;

static void expect(const QString &what, const QStringList &got, const QStringList &want)
{
    const bool ok = got == want;
    failures += !ok;
    printf("%s: %s (%s)\n", ok ? "PASS" : "FAIL", qPrintable(what), qPrintable(got.join(QStringLiteral(" | "))));
}

// The lines the name takes at the given width, as the icon view lays it out.
static QStringList lines(const QString &name, qreal width)
{
    QTextOption option(Qt::AlignHCenter);
    option.setWrapMode(QTextOption::WrapAtWordBoundaryOrAnywhere);
    const QString text = wrapped(name);
    QTextLayout layout(text, QApplication::font());
    layout.setTextOption(option);
    layout.beginLayout();
    QStringList result;
    for (QTextLine line = layout.createLine(); line.isValid(); line = layout.createLine()) {
        line.setLineWidth(width);
        result << text.mid(line.textStart(), line.textLength()).remove(QChar(0x200b)).trimmed();
    }
    layout.endLayout();
    return result;
}

// A width where the name up to and including its last dot just fits.
static qreal widthUpToDot(const QString &name)
{
    const QFontMetricsF metrics(QApplication::font());
    return metrics.horizontalAdvance(name.left(name.lastIndexOf(QLatin1Char('.')) + 1)) + 1;
}

int main(int argc, char **argv)
{
    qputenv("QT_QPA_PLATFORM", "offscreen");
    QApplication app(argc, argv);

    for (const QString name : {QStringLiteral("Mountain stream.jpg"), QStringLiteral("Budget 2026.csv"), QStringLiteral("Meeting notes.txt")}) {
        const int space = name.indexOf(QLatin1Char(' '));
        expect(QStringLiteral("%1 wraps at the space, not at the dot").arg(name),
               lines(name, widthUpToDot(name)),
               {name.left(space), name.mid(space + 1)});
    }

    expect(QStringLiteral("0 bytes"), {sized(0)}, {QStringLiteral("0 bytes")});
    expect(QStringLiteral("1 byte"), {sized(1)}, {QStringLiteral("1 byte")});
    expect(QStringLiteral("219 bytes"), {sized(219)}, {QStringLiteral("219 bytes")});
    expect(QStringLiteral("1.5 KB"), {sized(1536)}, {QStringLiteral("1.5 KB")});
    expect(QStringLiteral("10.2 MB"), {sized(10695475)}, {QStringLiteral("10.2 MB")});
    expect(QStringLiteral("3.0 GB"), {sized(3221225472ull)}, {QStringLiteral("3.0 GB")});

    printf("%d failures\n", failures);
    return failures ? 1 : 0;
}
