// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "flatpakapplication.h"

#include <QFileInfo>
#include <QRegularExpression>
#include <QStringList>

using namespace Qt::StringLiterals;

namespace
{
const QStringList environmentAllowlist{
    u"QT_QPA_PLATFORM"_s,
    u"QT_QUICK_CONTROLS_STYLE"_s,
    u"QT_QUICK_BACKEND"_s,
    u"QSG_RHI_BACKEND"_s,
    u"LIBGL_ALWAYS_SOFTWARE"_s,
    u"__GLX_VENDOR_LIBRARY_NAME"_s,
    u"__NV_PRIME_RENDER_OFFLOAD"_s,
    u"DRI_PRIME"_s,
    u"VK_ICD_FILENAMES"_s,
    u"GDK_BACKEND"_s,
    u"XDG_SESSION_TYPE"_s,
    u"DISPLAY"_s,
    u"WAYLAND_DISPLAY"_s,
};
const QString flatpakIdEnvironment = u"FLATPAK_ID"_s;

bool validAppId(const QString &id)
{
    static const QRegularExpression pattern(u"^[A-Za-z0-9_.-]+$"_s);
    return !id.isEmpty() && pattern.match(id).hasMatch();
}

QString idFromCgroup(const QString &cgroup, const QString &installedApps)
{
    const QStringList lines = installedApps.split(u'\n', Qt::SkipEmptyParts);
    QString match;
    for (const QString &line : lines) {
        const QString id = line.section(u'\t', 0, 0).trimmed();
        if (!validAppId(id)) {
            continue;
        }
        const QString marker = u"app-flatpak-"_s + id + u'-';
        const qsizetype markerAt = cgroup.lastIndexOf(marker);
        if (markerAt < 0) {
            continue;
        }
        const QString suffix = cgroup.mid(markerAt + marker.size());
        static const QRegularExpression instance(u"^[0-9]+\\.scope(?:/|$)"_s);
        if (instance.match(suffix).hasMatch() && id.size() > match.size()) {
            match = id;
        }
    }
    return match;
}

QString graphicsSummary(const QVariantMap &environment)
{
    QStringList values;
    for (const QString &name : environmentAllowlist) {
        const QString value = environment.value(name).toString();
        if (!value.isEmpty()) {
            values.append(name + u"="_s + value);
        }
    }
    return values.join(u", "_s);
}
}

QVariantMap FlatpakApplication::selectedEnvironment(const QByteArray &environment)
{
    QVariantMap selected;
    const QByteArray decoded = environment.startsWith("base64:") ? QByteArray::fromBase64(environment.sliced(7)) : environment;
    const QList<QByteArray> entries = decoded.split('\0');
    for (const QByteArray &entry : entries) {
        const qsizetype separator = entry.indexOf('=');
        if (separator <= 0) {
            continue;
        }
        const QString name = QString::fromLatin1(entry.first(separator));
        if (!environmentAllowlist.contains(name) && name != flatpakIdEnvironment) {
            continue;
        }
        const QString value = QString::fromUtf8(entry.sliced(separator + 1)).trimmed().left(256);
        if (!value.contains(QChar::Null) && !value.contains(u'\n') && !value.contains(u'\r')) {
            selected.insert(name, value);
        }
    }
    return selected;
}

FlatpakApplication::Details FlatpakApplication::fromCoredump(const QString &executable,
                                                            const QString &cgroup,
                                                            const QByteArray &environment,
                                                            const QString &installedApps)
{
    const QVariantMap safeEnvironment = selectedEnvironment(environment);
    QString appId = safeEnvironment.value(u"FLATPAK_ID"_s).toString();
    if (!validAppId(appId)) {
        appId.clear();
    }
    if (appId.isEmpty()) {
        appId = idFromCgroup(cgroup, installedApps);
    }
    if (appId.isEmpty() && executable.startsWith(u"/app/"_s)) {
        // Keep the Flatpak distinction even if this ID was removed before
        // review or the host journal omitted its cgroup metadata.
        Details result;
        result.isFlatpak = true;
        result.name = QFileInfo(executable).fileName();
        result.graphicsEnvironment = graphicsSummary(safeEnvironment);
        return result;
    }
    return fromFlatpakList(appId, installedApps, safeEnvironment);
}

FlatpakApplication::Details FlatpakApplication::fromFlatpakList(const QString &appId,
                                                                const QString &installedApps,
                                                                const QVariantMap &safeEnvironment)
{
    Details result;
    if (!validAppId(appId)) {
        return result;
    }
    result.isFlatpak = true;
    result.id = appId;
    result.name = appId.section(u'.', -1);
    for (const QString &line : installedApps.split(u'\n', Qt::SkipEmptyParts)) {
        const QStringList columns = line.split(u'\t');
        if (columns.size() < 7 || columns.at(0).trimmed() != appId) {
            continue;
        }
        if (!columns.at(1).trimmed().isEmpty()) {
            result.name = columns.at(1).trimmed();
        }
        result.version = columns.at(2).trimmed();
        result.runtime = columns.at(3).trimmed();
        result.architecture = columns.at(4).trimmed();
        result.branch = columns.at(5).trimmed();
        result.installation = columns.at(6).trimmed();
        break;
    }
    result.graphicsEnvironment = graphicsSummary(safeEnvironment);
    return result;
}
