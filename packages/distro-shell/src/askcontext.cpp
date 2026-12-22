/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "askcontext.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QLocale>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QSysInfo>
#include <QSet>
#include <QStringList>

using namespace Qt::StringLiterals;

namespace
{
bool mentionsAny(const QString &question, const QStringList &terms)
{
    for (const QString &term : terms) {
        if (question.contains(term, Qt::CaseInsensitive)) {
            return true;
        }
    }
    return false;
}

QString readValue(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    return QString::fromUtf8(file.readLine()).trimmed();
}

QString pciVendorName(QString id)
{
    id = id.toLower();
    if (id.startsWith(u"0x"_s)) {
        id.remove(0, 2);
    }
    if (id == u"10de"_s) {
        return u"NVIDIA"_s;
    }
    if (id == u"1002"_s) {
        return u"AMD"_s;
    }
    if (id == u"8086"_s) {
        return u"Intel"_s;
    }
    return id.isEmpty() ? u"Unknown vendor"_s : u"PCI vendor %1"_s.arg(id);
}

QString driverVersion(const QString &driver, const AskContext::Paths &paths)
{
    const QString moduleVersion = readValue(QDir(paths.moduleRoot).filePath(driver + u"/version"_s));
    if (!moduleVersion.isEmpty()) {
        return moduleVersion;
    }
    if (driver == u"nvidia"_s) {
        const QString versionText = readValue(paths.nvidiaVersion);
        static const QRegularExpression versionPattern(u"\\b(\\d+\\.\\d+(?:\\.\\d+)?)\\b"_s);
        const auto match = versionPattern.match(versionText);
        if (match.hasMatch()) {
            return match.captured(1);
        }
    }
    return {};
}

QStringList graphicsDetails(const AskContext::Paths &paths)
{
    QStringList result;
    QSet<QString> seen;
    const QDir drm(paths.drmClass);
    const QStringList cards = drm.entryList({u"card[0-9]*"_s}, QDir::Dirs | QDir::System | QDir::NoDotAndDotDot, QDir::Name);
    static const QRegularExpression cardName(u"^card[0-9]+$"_s);
    for (const QString &card : cards) {
        if (!cardName.match(card).hasMatch()) {
            continue;
        }
        const QString devicePath = drm.filePath(card + u"/device"_s);
        const QString vendorId = readValue(devicePath + u"/vendor"_s).toLower();
        const QString deviceId = readValue(devicePath + u"/device"_s).toLower();
        if (vendorId.isEmpty() && deviceId.isEmpty()) {
            continue;
        }

        QString driver;
        const QFileInfo driverLink(devicePath + u"/driver"_s);
        if (driverLink.isSymLink()) {
            driver = QFileInfo(driverLink.symLinkTarget()).fileName();
        }
        const QString identity = vendorId + u":"_s + deviceId + u":"_s + driver;
        if (seen.contains(identity)) {
            continue;
        }
        seen.insert(identity);

        QString detail = u"Graphics adapter: %1 (PCI ID %2:%3)"_s.arg(pciVendorName(vendorId), vendorId, deviceId);
        if (!driver.isEmpty()) {
            detail += u", driver %1"_s.arg(driver);
            const QString version = driverVersion(driver, paths);
            if (!version.isEmpty()) {
                detail += u" %1"_s.arg(version);
            }
        }
        result.append(detail);
        if (result.size() >= 4) {
            break;
        }
    }
    return result;
}
}

QString AskContext::contextForQuestion(const QString &question, bool consentGranted, const Paths &paths)
{
    if (!consentGranted) {
        return {};
    }

    QStringList details;
    const bool systemTroubleshooting = mentionsAny(question, {u"hardware"_s,
                                                              u"driver"_s,
                                                              u"gpu"_s,
                                                              u"graphics"_s,
                                                              u"kernel"_s,
                                                              u"wayland"_s,
                                                              u"x11"_s,
                                                              u"display"_s,
                                                              u"session"_s,
                                                              u"crash"_s,
                                                              u"freeze"_s,
                                                              u"lag"_s,
                                                              u"slow"_s,
                                                              u"performance"_s,
                                                              u"troubleshoot"_s,
                                                              u"compatibility"_s,
                                                              u"gpu"_s,
                                                              u"scheda video"_s,
                                                              u"prestazioni"_s,
                                                              u"schermo"_s,
                                                              u"blocco"_s,
                                                              u"problema"_s,
                                                              u"compatibilità"_s,
                                                              u"lento"_s,
                                                              u"pilote"_s,
                                                              u"carte graphique"_s,
                                                              u"écran"_s,
                                                              u"plantage"_s,
                                                              u"lent"_s,
                                                              u"treiber"_s,
                                                              u"leistung"_s,
                                                              u"bildschirm"_s,
                                                              u"absturz"_s,
                                                              u"langsam"_s,
                                                              u"controlador"_s,
                                                              u"tarjeta gráfica"_s,
                                                              u"pantalla"_s,
                                                              u"bloqueo"_s,
                                                              u"rendimiento"_s,
                                                              u"stuurprogramma"_s,
                                                              u"grafische kaart"_s,
                                                              u"scherm"_s,
                                                              u"prestatie"_s,
                                                              u"traag"_s});
    const bool graphicsQuestion = mentionsAny(question, {u"gpu"_s,
                                                         u"graphics"_s,
                                                         u"graphics card"_s,
                                                         u"video card"_s,
                                                         u"nvidia"_s,
                                                         u"amd"_s,
                                                         u"intel"_s,
                                                         u"scheda video"_s,
                                                         u"scheda grafica"_s,
                                                         u"carte graphique"_s,
                                                         u"carte vidéo"_s,
                                                         u"grafikkarte"_s,
                                                         u"tarjeta gráfica"_s,
                                                         u"tarjeta de video"_s,
                                                         u"grafische kaart"_s});
    const bool languageQuestion = mentionsAny(question, {u"language"_s,
                                                          u"locale"_s,
                                                          u"translation"_s,
                                                          u"translated"_s,
                                                          u"lingua"_s,
                                                          u"traduzione"_s,
                                                          u"langue"_s,
                                                          u"traduction"_s,
                                                          u"sprache"_s,
                                                          u"übersetzung"_s,
                                                          u"idioma"_s,
                                                          u"traducción"_s,
                                                          u"taal"_s,
                                                          u"vertaling"_s});

    if (systemTroubleshooting) {
        const QString product = QSysInfo::prettyProductName().trimmed();
        if (!product.isEmpty()) {
            details.append(u"OS: %1"_s.arg(product));
        }
        const QString kernel = QSysInfo::kernelVersion().trimmed();
        if (!kernel.isEmpty()) {
            details.append(u"Kernel: %1"_s.arg(kernel));
        }
        const QString architecture = QSysInfo::currentCpuArchitecture().trimmed();
        if (!architecture.isEmpty()) {
            details.append(u"CPU architecture: %1"_s.arg(architecture));
        }

        // Read only this allowlisted enum-like variable. Never serialize the
        // process environment or include paths, names, or credentials.
        const QString session = QProcessEnvironment::systemEnvironment().value(u"XDG_SESSION_TYPE"_s).toLower();
        if (session == u"wayland"_s || session == u"x11"_s) {
            details.append(u"Session: %1"_s.arg(session));
        }
    }

    if (graphicsQuestion) {
        details.append(graphicsDetails(paths));
    }

    if (languageQuestion) {
        details.append(u"System language: %1"_s.arg(QLocale::system().name()));
    }

    if (details.isEmpty()) {
        return {};
    }
    return u"Consent-based system context:\n"_s + details.join(u"\n"_s);
}
