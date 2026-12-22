// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later

#include "updateclassifier.h"

#include <QFile>
#include <QLocale>
#include <QTextStream>

#include <algorithm>

namespace UpdateClassify
{

namespace
{
QRegularExpression glob(const QString &pattern)
{
    return QRegularExpression(QRegularExpression::wildcardToRegularExpression(pattern, QRegularExpression::UnanchoredWildcardConversion).prepend(u"^").append(u"$"));
}

bool anyMatches(const QStringList &patterns, const QString &name)
{
    return std::any_of(patterns.begin(), patterns.end(), [&](const QString &p) {
        return glob(p).match(name).hasMatch();
    });
}

// Nvidia: the proprietary driver, its libraries and kernel parts.
const QStringList s_nvidiaNames = {
    QStringLiteral("nvidia-*"), QStringLiteral("libnvidia-*"), QStringLiteral("*-nvidia-*"), QStringLiteral("libcuda*"),
    QStringLiteral("libnvcuvid*"), QStringLiteral("libnvoptix*"), QStringLiteral("firmware-nvidia-*"), QStringLiteral("egl-wayland*"),
};
// Kernel, Mesa, firmware and the DRM library: what Intel and AMD graphics run on.
const QStringList s_hardwareNames = {
    QStringLiteral("linux-image-*"), QStringLiteral("linux-headers-*"), QStringLiteral("linux-kbuild-*"), QStringLiteral("linux-image-amd64"),
    QStringLiteral("linux-image-arm64"), QStringLiteral("linux-firmware"), QStringLiteral("firmware-*"), QStringLiteral("mesa-*"),
    QStringLiteral("libgl1-mesa-*"), QStringLiteral("libegl-mesa0"), QStringLiteral("libglx-mesa0"), QStringLiteral("libgbm1"),
    QStringLiteral("libgl1-amber-dri"), QStringLiteral("libglapi-mesa"), QStringLiteral("libdrm*"), QStringLiteral("libxatracker2"),
};
const QStringList s_hardwareSources = {QStringLiteral("linux"), QStringLiteral("linux-signed-*"), QStringLiteral("firmware-*"), QStringLiteral("mesa"), QStringLiteral("libdrm")};
const QStringList s_nvidiaSources = {QStringLiteral("nvidia-graphics-drivers*"), QStringLiteral("nvidia-settings*"), QStringLiteral("nvidia-modprobe"), QStringLiteral("nvidia-persistenced"), QStringLiteral("egl-wayland*")};

// The package that carries os-release, the release notes and the held-stack
// preferences: it moves with every release.
const QString s_releasePackage = QStringLiteral("selvara-base");

bool ownPrefix(const QString &name)
{
    return name == s_releasePackage || name.startsWith(QLatin1String("selvara-"));
}
} // namespace

ReleaseId parseReleaseLabel(const QString &label)
{
    static const QRegularExpression re(QStringLiteral("^(.*?)\\s+Nightly\\s+(\\d+(?:\\.\\d+)*)\\s*$"));
    ReleaseId id;
    const QString text = label.trimmed();
    const auto match = re.match(text);
    if (match.hasMatch()) {
        id.line = match.captured(1).trimmed();
        const auto parts = match.captured(2).split(u'.');
        for (const QString &part : parts) {
            id.number.append(part.toInt());
        }
    } else {
        id.line = text; // a numbered release without nightlies: "Canopy 1.0"
    }
    return id;
}

int compareReleases(const ReleaseId &a, const ReleaseId &b)
{
    if (a.line != b.line) {
        return a.line < b.line ? -1 : 1; // only a stable order; isNewer() uses Context::lineOrder
    }
    const int n = std::max(a.number.size(), b.number.size());
    for (int i = 0; i < n; ++i) {
        const int x = i < a.number.size() ? a.number.at(i) : 0;
        const int y = i < b.number.size() ? b.number.at(i) : 0;
        if (x != y) {
            return x < y ? -1 : 1;
        }
    }
    return 0;
}

HeldStack::HeldStack(const QStringList &patterns)
{
    for (const QString &p : patterns) {
        m_patterns.append(glob(p));
    }
}

HeldStack HeldStack::fromText(const QString &text)
{
    QStringList patterns;
    const auto lines = text.split(u'\n');
    for (QString line : lines) {
        line = line.section(u'#', 0, 0).trimmed();
        if (!line.isEmpty()) {
            patterns.append(line);
        }
    }
    return HeldStack(patterns);
}

HeldStack HeldStack::fromFile(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    return fromText(QString::fromUtf8(file.readAll()));
}

HeldStack HeldStack::fromPref(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    return fromPrefText(QString::fromUtf8(file.readAll()));
}

HeldStack HeldStack::fromPrefText(const QString &text)
{
    static const QRegularExpression stanza(QStringLiteral("^Package:\\s*src:(\\S+?):any\\s*$"));
    QStringList names;
    for (const QString &line : text.split(QLatin1Char('\n'))) {
        const auto match = stanza.match(line);
        if (match.hasMatch()) {
            names.append(match.captured(1));
        }
    }
    return fromText(names.join(QLatin1Char('\n')));
}

bool HeldStack::matches(const Entry &entry) const
{
    // The source name decides; a binary name only when the source is unknown
    // (the same rule held-stack.py uses: sources, never binaries).
    const QString &key = entry.source.isEmpty() ? entry.name : entry.source;
    return std::any_of(m_patterns.begin(), m_patterns.end(), [&](const QRegularExpression &re) {
        return re.match(key).hasMatch();
    });
}

Driver driverOf(const Entry &entry)
{
    if (!entry.source.isEmpty()) {
        if (anyMatches(s_nvidiaSources, entry.source)) {
            return Driver::Graphics;
        }
        if (anyMatches(s_hardwareSources, entry.source)) {
            return Driver::HardwareSupport;
        }
        return Driver::None;
    }
    if (anyMatches(s_nvidiaNames, entry.name)) {
        return Driver::Graphics;
    }
    if (anyMatches(s_hardwareNames, entry.name)) {
        return Driver::HardwareSupport;
    }
    return Driver::None;
}

QString kindName(Kind kind)
{
    switch (kind) {
    case Kind::SelvaraUpdate:
        return QStringLiteral("Selvara Update");
    case Kind::QuickFix:
        return QStringLiteral("Selvara Quick Fix");
    case Kind::SecurityUpdate:
        return QStringLiteral("Security Update");
    case Kind::ThirdParty:
        return QStringLiteral("Other updates");
    }
    return {};
}

namespace
{
void add(Item &item, const Entry &entry)
{
    item.entries.append(entry);
    item.size += entry.size;
}

bool isNewer(const Context &c)
{
    if (c.candidateLabel.trimmed().isEmpty()) {
        return false;
    }
    const ReleaseId have = parseReleaseLabel(c.installedLabel);
    const ReleaseId want = parseReleaseLabel(c.candidateLabel);
    if (have.line != want.line) {
        const int a = c.lineOrder.indexOf(have.line);
        const int b = c.lineOrder.indexOf(want.line);
        // An unknown candidate line counts as newer.
        return b < 0 || b > a;
    }
    return compareReleases(want, have) > 0;
}
} // namespace

Result classify(const QList<Entry> &entries, const Context &context)
{
    Result result;
    Item own;
    Item security;
    Item third;
    const bool release = isNewer(context);

    // Debian updates of the held stack (a point release of KWin, say) move
    // only together with ours, in the same item and so in one transaction:
    // the KWin plugins built for that KWin come with it (ADR-0722). Without
    // any of ours moving they are not offered.
    QList<Entry> heldMoves;
    for (const Entry &e : entries) {
        switch (e.origin) {
        case Origin::Selvara:
            add(own, e);
            break;
        case Origin::Debian:
        case Origin::DebianSecurity:
            if (context.held.matches(e)) {
                heldMoves.append(e);
            } else {
                add(security, e);
            }
            break;
        case Origin::Other:
            if (ownPrefix(e.name)) {
                result.notes.append(QStringLiteral("%1 comes from another repository").arg(e.name));
            }
            add(third, e);
            break;
        }
    }

    if (own.entries.isEmpty()) {
        result.heldBack = heldMoves;
    } else {
        for (const Entry &e : std::as_const(heldMoves)) {
            add(own, e);
        }
    }

    if (!own.entries.isEmpty() || release) {
        own.releaseLabel = release ? context.candidateLabel.trimmed() : QString();
        // A driver item: every package besides the release package is a driver
        // package of one kind.
        Driver driver = Driver::None;
        bool uniform = true;
        for (const Entry &e : std::as_const(own.entries)) {
            if (e.name == s_releasePackage) {
                continue;
            }
            const Driver d = driverOf(e);
            if (d == Driver::None || (driver != Driver::None && d != driver)) {
                uniform = false;
                break;
            }
            driver = d;
        }
        if (release) {
            const ReleaseId id = parseReleaseLabel(own.releaseLabel);
            own.kind = id.isPointRelease() ? Kind::QuickFix : Kind::SelvaraUpdate;
        } else {
            own.kind = Kind::QuickFix;
        }
        if (own.kind == Kind::QuickFix && uniform) {
            own.driver = driver;
        }
        if (own.driver == Driver::Graphics) {
            own.title = QStringLiteral("Graphics Driver Update");
        } else if (own.driver == Driver::HardwareSupport) {
            own.title = QStringLiteral("Graphics and hardware support update");
        } else if (own.releaseLabel.isEmpty()) {
            own.title = kindName(own.kind);
        } else {
            own.title = QStringLiteral("SelvaraOS %1").arg(own.releaseLabel);
        }
        result.items.append(own);
    }

    if (!security.entries.isEmpty()) {
        security.kind = Kind::SecurityUpdate;
        const QDate day = context.today.isValid() ? context.today : QDate::currentDate();
        security.title = QStringLiteral("Security Update %1").arg(QLocale::c().toString(day, QStringLiteral("d MMM")));
        result.items.append(security);
    }
    if (!third.entries.isEmpty()) {
        third.kind = Kind::ThirdParty;
        third.title = kindName(Kind::ThirdParty);
        third.createsRing = true;
        result.items.append(third);
    }
    return result;
}

bool needsRestart(const QList<Entry> &entries, const QStringList &names, const HeldStack &held, const QStringList &ownRestartNames, QString *why)
{
    const auto reason = [why](const QString &text) {
        if (why) {
            *why = text;
        }
        return true;
    };
    for (const Entry &entry : entries) {
        if (held.matches(entry)) {
            return reason(entry.source.isEmpty() ? entry.name : entry.source);
        }
    }
    for (const QString &key : names) {
        const QString name = key.section(QLatin1Char(':'), 0, 0);
        if (name.startsWith(QStringLiteral("linux-image-")) || ownRestartNames.contains(name)) {
            return reason(name);
        }
    }
    return false;
}

} // namespace UpdateClassify
