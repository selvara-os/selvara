// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "systeminfo.h"

#include "hardware.h"

#include <KFormat>
#include <KLocalizedString>

#include <QFile>
#include <QGuiApplication>
#include <QOffscreenSurface>
#include <QOpenGLContext>
#include <QOpenGLFunctions>
#include <QRegularExpression>
#include <QSysInfo>
#include <QThread>

#include <sys/sysinfo.h>

using namespace Qt::StringLiterals;

namespace SystemInfo
{

QString processor()
{
    QFile cpuinfo(u"/proc/cpuinfo"_s);
    QString model;
    if (cpuinfo.open(QIODevice::ReadOnly | QIODevice::Text)) {
        // x86 lists "model name"; arm64 kernels usually do not name the
        // core, so the architecture stands in for it below.
        const QStringList lines = QString::fromUtf8(cpuinfo.readAll()).split(u'\n');
        for (const QString &line : lines) {
            if (line.startsWith(u"model name"_s)) {
                model = line.section(u':', 1).simplified();
                break;
            }
        }
    }
    // "Intel(R) Core(TM) i7-10700F CPU @ 2.90GHz" reads "Intel Core
    // i7-10700F"; "AMD Ryzen 5 3600 6-Core Processor" reads "AMD Ryzen 5
    // 3600": no trademark signs, clock speed or generic words.
    static const QRegularExpression noise(u"\\((R|TM|tm|r)\\)|\\s+@\\s*[\\d.]+\\s*[GM]Hz|\\b(CPU|\\d+-Core Processor|Processor)\\b"_s);
    model.remove(noise);
    model = model.simplified();
    if (model.isEmpty()) {
        model = QSysInfo::currentCpuArchitecture();
    }
    const int threads = QThread::idealThreadCount();
    return i18ncp("@info processor model and its thread count", "%2 (%1 thread)", "%2 (%1 threads)", threads, model);
}

// One style for sizes in About (ADR-0451): the figure with a space and
// the unit "GB", as memory is sold; a card's name from the database
// carries its memory the same way ("RTX 3050 6GB" shows "6 GB").
static QString spacedUnits(const QString &name)
{
    QString spaced = name;
    spaced.replace(QRegularExpression(u"(\\d)\\s*(GB|MB|TB)\\b"_s), u"\\1 \\2"_s);
    return spaced;
}

QString memory()
{
    struct sysinfo info;
    if (sysinfo(&info) != 0) {
        return i18nc("@info value not available", "Unknown");
    }
    const double total = double(info.totalram) * info.mem_unit;
    return KFormat().formatByteSize(total, 1, KFormat::JEDECBinaryDialect, KFormat::UnitGigaByte);
}

QString graphics()
{
    // The names of the cards from the hardware database ("NVIDIA Quadro
    // K4100M"), one per line; the driver's own name only when the database
    // knows none (a virtual machine's display, say).
    QStringList names;
    const auto cards = Hardware::graphicsCards();
    for (const auto &card : cards) {
        if (!card.product.isEmpty()) {
            names.append(spacedUnits(card.displayName()));
        }
    }
    if (!names.isEmpty()) {
        return names.join(u'\n');
    }

    QOffscreenSurface surface;
    surface.create();
    QOpenGLContext context;
    if (!context.create() || !context.makeCurrent(&surface)) {
        return i18nc("@info value not available", "Unknown");
    }
    const auto renderer = reinterpret_cast<const char *>(context.functions()->glGetString(GL_RENDERER));
    QString name = renderer ? QString::fromUtf8(renderer) : QString();
    context.doneCurrent();
    // Mesa appends driver details in parentheses, e.g. "(LLVM 19.1.7, 256 bits)".
    name.remove(QRegularExpression(u"\\s*\\(.*\\)$"_s));
    name = spacedUnits(name);
    return name.isEmpty() ? i18nc("@info value not available", "Unknown") : name;
}

QString environment()
{
    // The session type as people know it, on our shell (ADR-0238).
    const QString type = qEnvironmentVariable("XDG_SESSION_TYPE");
    QString session;
    if (type == u"wayland"_s) {
        session = u"Wayland"_s;
    } else if (type == u"x11"_s) {
        session = u"X11"_s;
    } else {
        session = QGuiApplication::platformName().startsWith(u"wayland"_s) ? u"Wayland"_s : u"X11"_s;
    }
    return i18nc("@info session type, e.g. Wayland, on the shell's name", "%1 on %2", session, u"@DISTRO_BRAND@ Shell"_s);
}

QString kernel()
{
    return i18nc("@info kernel name, version and architecture", "Linux %1 (%2)", QSysInfo::kernelVersion(), QSysInfo::currentCpuArchitecture());
}

}
