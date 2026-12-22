// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "glrefs.h"

#include <QHash>
#include <QRegularExpression>

using namespace Qt::StringLiterals;

namespace
{
const QString glBase = u"org.freedesktop.Platform.GL"_s;
const QString gl32Base = u"org.freedesktop.Platform.GL32"_s;
}

namespace GlRefs
{
QString nvidiaExtensionSuffix(const QString &moduleVersion)
{
    const QString version = moduleVersion.trimmed();
    static const QRegularExpression valid(u"^[0-9]+(\\.[0-9]+)+$"_s);
    if (!valid.match(version).hasMatch()) {
        return {};
    }
    QString dashed = version;
    dashed.replace(u'.', u'-');
    return u"nvidia-"_s + dashed;
}

QString refName(const QString &ref)
{
    const QStringList parts = ref.split(u'/');
    return parts.size() == 4 ? parts.at(1) : QString();
}

QString refBranch(const QString &ref)
{
    const QStringList parts = ref.split(u'/');
    return parts.size() == 4 ? parts.at(3) : QString();
}

QString runtimeOfMetadata(const QByteArray &metadata)
{
    bool inGroup = false;
    const QList<QByteArray> lines = metadata.split('\n');
    for (const QByteArray &raw : lines) {
        const QString line = QString::fromUtf8(raw).trimmed();
        if (line.startsWith(u'[')) {
            inGroup = line == u"[Application]"_s;
        } else if (inGroup && line.startsWith(u"runtime="_s)) {
            return line.mid(8).trimmed();
        }
    }
    return {};
}

bool wantsGl32(const QByteArray &metadata)
{
    const QString text = QString::fromUtf8(metadata);
    return text.contains(gl32Base) || text.contains(u"Compat.i386"_s) || text.contains(u"multiarch"_s);
}

QStringList refsToAdd(const QList<Candidate> &candidates, const QString &runtimeBranch, bool wants32, const QString &nvidiaSuffix, const QSet<QString> &installed)
{
    // name -> chosen candidate
    QStringList order;
    QHash<QString, Candidate> chosen;
    for (const Candidate &candidate : candidates) {
        const QString name = refName(candidate.ref);
        if (name.isEmpty() || !(name.startsWith(glBase + u'.') || name.startsWith(gl32Base + u'.')) || installed.contains(candidate.ref)) {
            continue;
        }
        const bool is32 = name.startsWith(gl32Base + u'.');
        const QString tail = name.mid((is32 ? gl32Base : glBase).size() + 1);
        bool wanted = false;
        if (tail.startsWith(u"nvidia-"_s)) {
            wanted = !nvidiaSuffix.isEmpty() && tail == nvidiaSuffix && (!is32 || wants32);
        } else if (is32) {
            wanted = wants32 && (tail == u"default"_s || candidate.shouldDownload);
        } else {
            wanted = candidate.shouldDownload;
        }
        if (!wanted) {
            continue;
        }
        if (!chosen.contains(name)) {
            order.append(name);
            chosen.insert(name, candidate);
        } else if (refBranch(candidate.ref) == runtimeBranch && refBranch(chosen.value(name).ref) != runtimeBranch) {
            chosen.insert(name, candidate);
        }
    }
    QStringList result;
    for (const QString &name : std::as_const(order)) {
        result.append(chosen.value(name).ref);
    }
    return result;
}

QStringList nvidiaRefs(const QString &arch, const QString &nvidiaSuffix, bool wants32)
{
    if (nvidiaSuffix.isEmpty()) {
        return {};
    }
    QStringList refs = {u"runtime/%1.%2/%3/1.4"_s.arg(glBase, nvidiaSuffix, arch)};
    // The 32-bit build exists for 64-bit x86 only.
    if (wants32 && arch == u"x86_64"_s) {
        refs.append(u"runtime/%1.%2/%3/1.4"_s.arg(gl32Base, nvidiaSuffix, arch));
    }
    return refs;
}
}
