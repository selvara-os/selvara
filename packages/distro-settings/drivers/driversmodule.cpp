// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "driversmodule.h"

#include "hardware.h"
#include "updateclassifier.h"

#include <KLocalizedString>
#include <KPluginFactory>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QLocale>
#include <QDateTime>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QSet>
#include <QSysInfo>
#include <QStandardPaths>
#include <QtConcurrent>

using namespace Qt::StringLiterals;

K_PLUGIN_CLASS_WITH_JSON(DriversModule, "kcm_@DISTRO_ID@_drivers.json")

namespace
{
const QString modinfo = u"/usr/sbin/modinfo"_s;
const QString dpkgQuery = u"/usr/bin/dpkg-query"_s;
const QString aptCache = u"/usr/bin/apt-cache"_s;
// Debian's NVIDIA 470 driver for Kepler cards: installed from the
// installation medium on Kepler computers (ADR-0310), offered when a
// package source carries it.
const QString nvidia470 = u"nvidia-tesla-470-kernel-dkms"_s;
const QString nvidiaOpen = u"nvidia-kernel-open-dkms"_s;
// EFI global variable holding the Secure Boot state in its last byte.
const QString secureBootVariable = u"/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c"_s;

constexpr quint16 nvidiaVendor = 0x10de;
constexpr quint16 broadcomVendor = 0x14e4;

// Runs a local tool and returns what it printed; empty on failure.
QString run(const QString &program, const QStringList &arguments, int *exitCode = nullptr)
{
    QProcess process;
    process.start(program, arguments, QIODevice::ReadOnly);
    if (!process.waitForFinished(10000)) {
        process.kill();
        process.waitForFinished();
        if (exitCode) {
            *exitCode = -1;
        }
        return {};
    }
    if (exitCode) {
        *exitCode = process.exitStatus() == QProcess::NormalExit ? process.exitCode() : -1;
    }
    return QString::fromUtf8(process.readAllStandardOutput()).trimmed();
}

// The helper's data for the session; RINGS_RUN_DIR is the test sessions'
// sample folder (read only data).
QString ringsRunDir()
{
    const QString test = qEnvironmentVariable("RINGS_RUN_DIR");
    return test.isEmpty() ? u"/run/@DISTRO_ID@/rings"_s : test;
}

QString readFile(const QString &path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.readAll()).trimmed() : QString();
}

// The Debian packages that own these files, and their archive sections.
QHash<QString, QString> owners(const QStringList &paths, QStringList *packages)
{
    QHash<QString, QString> sections;
    if (paths.isEmpty()) {
        return sections;
    }
    const QString output = run(dpkgQuery, QStringList{u"-S"_s} + paths);
    QSet<QString> seen;
    for (const QString &line : output.split(u'\n', Qt::SkipEmptyParts)) {
        const QString names = line.section(u':', 0, 0);
        for (QString name : names.split(u',', Qt::SkipEmptyParts)) {
            name = name.trimmed();
            if (!name.isEmpty() && !seen.contains(name)) {
                seen.insert(name);
                packages->append(name);
            }
        }
    }
    if (!packages->isEmpty()) {
        const QString info = run(dpkgQuery, QStringList{u"-W"_s, u"-f=${Package} ${Section}\n"_s} + *packages);
        for (const QString &line : info.split(u'\n', Qt::SkipEmptyParts)) {
            sections.insert(line.section(u' ', 0, 0), line.section(u' ', 1));
        }
    }
    return sections;
}

// The package of the source a DKMS driver was built from on this computer:
// /var/lib/dkms/<name>/<version>/... holds the built file, /usr/src/<name>-
// <version> the source its package installed.
QString dkmsOwner(QDirIterator &it)
{
    while (it.hasNext()) {
        const QStringList parts = it.next().mid(QStringLiteral("/var/lib/dkms/").size()).split(u'/');
        if (parts.size() < 2) {
            continue;
        }
        QStringList packages;
        owners({u"/usr/src/%1-%2"_s.arg(parts.at(0), parts.at(1))}, &packages);
        return packages.isEmpty() ? parts.at(0) : packages.constFirst();
    }
    return {};
}

QString dkmsSource(const QString &stem)
{
    // The built file is named with hyphens where the module has
    // underscores (nvidia-drm.ko for nvidia_drm), or by the package's own
    // name (Debian's nvidia-current-drm.ko): the caller passes the stem of
    // the installed file's name; both spellings are tried (Nightly 4, item
    // 31: "Comes from: Unknown").
    for (const QString &name : {stem, QString(stem).replace(u'_', u'-')}) {
        QDirIterator it(u"/var/lib/dkms"_s, {name + u".ko*"_s}, QDir::Files, QDirIterator::Subdirectories);
        const QString found = dkmsOwner(it);
        if (!found.isEmpty()) {
            return found;
        }
    }
    return {};
}

// The installed file of a loaded module. modinfo finds a module by its name
// only when the file is named after it or modules.alias knows it: Debian
// installs NVIDIA's driver as nvidia-current.ko, and "nvidia" leads to it
// through a modprobe.d "install" line, which modinfo does not read. The file
// DKMS installed that declares the module's name is the one then.
QString moduleFile(const QString &module)
{
    const QString found = run(modinfo, {u"-n"_s, module});
    if (!found.isEmpty()) {
        return found;
    }
    const QString wanted = QString(module).replace(u'-', u'_');
    QDirIterator it(u"/usr/lib/modules/%1/updates/dkms"_s.arg(QSysInfo::kernelVersion()), {u"*.ko*"_s}, QDir::Files);
    while (it.hasNext()) {
        const QString path = it.next();
        if (run(modinfo, {u"-F"_s, u"name"_s, path}).replace(u'-', u'_') == wanted) {
            return path;
        }
    }
    return {};
}

bool closedSection(const QString &section)
{
    return section.startsWith(u"non-free"_s);
}

enum class Generation {
    Unknown,
    // Fermi and older: no NVIDIA driver supports them any more.
    Legacy,
    Kepler,
    // Maxwell to Ada: the 550 series in Debian 13.
    Modern,
    // Blackwell: newer than the driver in Debian 13.
    TooNew,
};

bool listed(const QString &file, quint16 device)
{
    const QString id = u"10DE%1"_s.arg(device, 4, 16, QLatin1Char('0')).toUpper();
    const QString list = readFile(u"/usr/share/nvidia/"_s + file);
    return !list.isEmpty() && list.contains(id, Qt::CaseInsensitive);
}

// Cards Debian's 550 driver does not support (Blackwell and a few
// others), for NVIDIA's own newer driver (distro-base, ADR-0265): four
// hexadecimal digits per line, "#" starts a comment.
const QString newerList = u"/usr/share/@DISTRO_ID@/nvidia-newer.ids"_s;

// Kepler cards, the ones NVIDIA's 470 driver lists and its 550 driver does
// not (distro-base, ADR-0310), in the same format.
const QString keplerList = u"/usr/share/@DISTRO_ID@/nvidia-470.ids"_s;

bool inIdList(const QString &file, quint16 device)
{
    const QString id = u"%1"_s.arg(device, 4, 16, QLatin1Char('0')).toUpper();
    const auto lines = readFile(file).split(u'\n');
    for (const QString &line : lines) {
        if (line.section(u'#', 0, 0).trimmed().toUpper() == id) {
            return true;
        }
    }
    return false;
}

bool needsNewerDriver(quint16 device)
{
    return inIdList(newerList, device);
}

// NVIDIA's open kernel modules support Turing and later. Unknown chip
// names deliberately do not qualify for the 595 migration action.
bool supportsOpenModules(const Hardware::Device &card)
{
    static const QRegularExpression supported(u"^(TU|GA|AD|GH|GB)\\d"_s);
    return supported.match(card.chip.trimmed().toUpper()).hasMatch();
}

bool installed(const QString &package)
{
    return run(dpkgQuery, {u"-W"_s, u"-f=${db:Status-Abbrev}"_s, package}).startsWith(u"ii"_s);
}

Generation nvidiaGeneration(const Hardware::Device &card)
{
    if (needsNewerDriver(card.deviceId)) {
        return Generation::TooNew;
    }
    if (inIdList(keplerList, card.deviceId)) {
        return Generation::Kepler;
    }
    // nvidia-detect's lists, when installed, are the exact answer.
    if (QFileInfo::exists(u"/usr/share/nvidia/nvidia.ids"_s)) {
        if (listed(u"nvidia.ids"_s, card.deviceId)) {
            return Generation::Modern;
        }
        if (listed(u"nvidia-tesla-470.ids"_s, card.deviceId)) {
            return Generation::Kepler;
        }
    }
    // Otherwise the chip's code name from the hardware database.
    const QString chip = card.chip.toUpper();
    static const QRegularExpression modern(u"^(GM|GP|GV|TU|GA|AD|GH)\\d"_s);
    static const QRegularExpression kepler(u"^GK\\d"_s);
    static const QRegularExpression legacy(u"^(GF|GT|G\\d|NV|MCP|C\\d)"_s);
    static const QRegularExpression tooNew(u"^GB\\d"_s);
    if (modern.match(chip).hasMatch()) {
        return Generation::Modern;
    }
    if (kepler.match(chip).hasMatch()) {
        return Generation::Kepler;
    }
    if (tooNew.match(chip).hasMatch()) {
        return Generation::TooNew;
    }
    if (legacy.match(chip).hasMatch()) {
        return Generation::Legacy;
    }
    return Generation::Unknown;
}


// The tested versions (ADR-0711): the held stack pins Mesa, the kernel and
// the Nvidia driver to the version an update of ours was tested with, so a
// newer one is offered only when our own repository carries it, never a raw
// newer Debian version.
struct PolicyInfo {
    QString installed;
    QString candidate;
    // The candidate comes from our repository.
    bool candidateIsOurs = false;
};

// "file:///x/" and "file:/x" name the same place; apt-cache prints the second.
QString normalizedUri(QString uri)
{
    uri = uri.trimmed();
    if (uri.startsWith(u"file://"_s)) {
        uri.remove(5, 2);
    }
    while (uri.endsWith(u'/')) {
        uri.chop(1);
    }
    return uri;
}

QStringList ownRepositoryUris()
{
    QStringList uris;
    const QStringList lines = readFile(QStringLiteral(OWN_APT_SOURCE)).split(u'\n');
    for (const QString &line : lines) {
        if (line.startsWith(u"URIs:"_s)) {
            const auto parts = line.mid(5).split(u' ', Qt::SkipEmptyParts);
            for (const QString &part : parts) {
                uris.append(normalizedUri(part));
            }
        }
    }
    return uris;
}

PolicyInfo policyOf(const QString &package)
{
    PolicyInfo info;
    QProcess process;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(u"LC_ALL"_s, u"C"_s);
    process.setProcessEnvironment(env);
    process.start(aptCache, {u"policy"_s, package}, QIODevice::ReadOnly);
    if (!process.waitForFinished(10000)) {
        process.kill();
        process.waitForFinished();
        return info;
    }
    const QStringList lines = QString::fromUtf8(process.readAllStandardOutput()).split(u'\n');
    static const QRegularExpression versionLine(u"^ (?:\\*\\*\\* |    )(\\S+) \\d+$"_s);
    const QStringList ours = ownRepositoryUris();
    QString current;
    for (const QString &line : lines) {
        const QString trimmed = line.trimmed();
        if (trimmed.startsWith(u"Installed:"_s)) {
            info.installed = trimmed.mid(10).trimmed();
        } else if (trimmed.startsWith(u"Candidate:"_s)) {
            info.candidate = trimmed.mid(10).trimmed();
        } else if (const auto match = versionLine.match(line); match.hasMatch()) {
            current = match.captured(1);
        } else if (current == info.candidate && !current.isEmpty()) {
            // "        500 <uri> <suite>/<component> <arch> Packages"
            const QString uri = normalizedUri(trimmed.section(u' ', 1, 1));
            for (const QString &own : ours) {
                if (!own.isEmpty() && uri.startsWith(own)) {
                    info.candidateIsOurs = true;
                }
            }
        }
    }
    if (info.installed == u"(none)"_s) {
        info.installed.clear();
    }
    if (info.candidate == u"(none)"_s) {
        info.candidate.clear();
    }
    return info;
}

bool newerThan(const QString &candidate, const QString &installed)
{
    int code = 1;
    run(u"/usr/bin/dpkg"_s, {u"--compare-versions"_s, candidate, u"gt"_s, installed}, &code);
    return code == 0;
}

// The upstream part of a Debian version: "25.0.7-2+b1" -> "25.0.7".
QString upstreamVersion(const QString &version)
{
    QString v = version;
    const int colon = v.indexOf(u':');
    if (colon >= 0) {
        v = v.mid(colon + 1);
    }
    const int dash = v.lastIndexOf(u'-');
    return dash > 0 ? v.left(dash) : v;
}

// The package whose version is "the driver version" of a graphics card.
QString versionPackage(const Hardware::Device &device, const QString &source)
{
    if (device.driver == u"nvidia"_s) {
        if (source == nvidiaOpen || installed(nvidiaOpen)) {
            return nvidiaOpen;
        }
        return installed(nvidia470) ? nvidia470 : u"nvidia-kernel-dkms"_s;
    }
    // Every other graphics driver draws with Mesa.
    return u"libgl1-mesa-dri"_s;
}

struct Recommendation {
    QString text;
    // What the Install button installs: "nvidia", "nvidia-newer",
    // "nvidia-595", "nvidia-470" or "wl".
    QString action;
};

bool driverIncomplete();

// What the installation did about the graphics driver (graphics-driver),
// in plain words; empty when it did nothing.
QString setupNote(bool usesNvidia)
{
    const QString record = readFile(u"/var/lib/@DISTRO_ID@/graphics-install"_s);
    const QStringList lines = record.split(u'\n', Qt::SkipEmptyParts);
    if (usesNvidia && lines.contains(u"result=installed"_s)) {
        return lines.contains(u"source=NVIDIA"_s)
            ? i18nc("@info", "Setup installed this driver, downloaded from NVIDIA. Its licence is NVIDIA's own: it is closed source.")
            : i18nc("@info", "Setup installed this driver, downloaded from Debian. Its licence is NVIDIA's own: it is closed source.");
    }
    if (usesNvidia) {
        return {};
    }
    if (lines.contains(u"result=offline"_s)) {
        return i18nc("@info", "Setup kept the free driver because there was no internet connection.");
    }
    if (lines.contains(u"result=secure-boot"_s)) {
        return i18nc("@info", "Setup kept the free driver because Secure Boot is on. If you install NVIDIA's driver here, approve this computer's driver key at the next restart.");
    }
    if (lines.contains(u"result=failed"_s)) {
        return i18nc("@info", "Setup could not install NVIDIA's driver, so the free driver stayed.");
    }
    return {};
}

Recommendation recommendOpen595(const QString &source, bool usesNvidia)
{
    // A card without NVIDIA's driver gets the newest one; one already on
    // NVIDIA's newer open driver keeps it.
    const QString version = readFile(u"/sys/module/nvidia/version"_s);
    if (usesNvidia && source == nvidiaOpen && version.section(u'.', 0, 0).toInt() > 595 && !driverIncomplete()) {
        return {i18nc("@info", "The NVIDIA driver is in use: the best one for this card."), {}};
    }
    if (!usesNvidia && QFileInfo::exists(newerList)) {
        return {i18nc("@info", "Recommended: NVIDIA's newest driver for this card, downloaded from NVIDIA. It is closed source."),
                u"nvidia-newer"_s};
    }
    const bool running595Open = usesNvidia && source == nvidiaOpen
        && readFile(u"/sys/module/nvidia/version"_s).startsWith(u"595."_s);
    if (running595Open && driverIncomplete()) {
        return {i18nc("@info", "Part of the NVIDIA driver is missing, so the desktop is drawn without the graphics card and everything is slow. Install it to finish the driver."),
                u"complete"_s};
    }
    if (running595Open) {
        return {i18nc("@info", "The NVIDIA 595 Open driver is in use: the recommended open driver for this card."), {}};
    }
    if (usesNvidia && (source.isEmpty() || !source.startsWith(u"nvidia"_s))) {
        return {i18nc("@info", "The NVIDIA driver source could not be identified. No automatic driver change is offered."), {}};
    }
    return {i18nc("@info", "Recommended: NVIDIA's open 595 driver for this Turing-or-newer card. It saves a system Ring before installation."),
            u"nvidia-595"_s};
}

// Parts of NVIDIA's current driver the desktop needs and that are not
// installed (driver-install missing, ADR-0209): without them the desktop
// draws without the graphics card.
bool driverIncomplete()
{
    int exitCode = 0;
    const QString missing = run(QStringLiteral(DRIVER_INSTALL_HELPER), {u"missing"_s}, &exitCode);
    return !missing.isEmpty() || exitCode == 1;
}

Recommendation recommendDriver(const Hardware::Device &device, const QString &source)
{
    const bool usesNvidia = device.driver == u"nvidia"_s;
    if (device.kind == Hardware::Device::Graphics && device.vendorId == nvidiaVendor) {
        switch (nvidiaGeneration(device)) {
        case Generation::Modern:
            if (supportsOpenModules(device) || device.deviceId >= 0x1e00) {
                return recommendOpen595(source, usesNvidia);
            }
            if (usesNvidia && driverIncomplete()) {
                return {i18nc("@info", "Part of the NVIDIA driver is missing, so the desktop is drawn without the graphics card and everything is slow. Install it to finish the driver."),
                        u"complete"_s};
            }
            if (usesNvidia) {
                return {i18nc("@info", "The NVIDIA driver is in use: the best one for this card."), {}};
            }
            return {i18nc("@info", "Recommended: the NVIDIA driver from Debian 13 (550 series), for faster graphics and smooth effects. It is closed source."),
                    u"nvidia"_s};
        case Generation::Kepler: {
            if (usesNvidia) {
                return {i18nc("@info", "The NVIDIA 470 driver is in use: the last one made for this card."), {}};
            }
            // Installed by the installer or from here, not running yet
            // (ADR-0310).
            if (installed(nvidia470)) {
                return {i18nc("@info", "The NVIDIA 470 driver is installed and starts after a restart. With Secure Boot on, approve this computer's driver key when asked."),
                        {}};
            }
            int found = 1;
            run(aptCache, {u"show"_s, nvidia470}, &found);
            if (found == 0) {
                // Not recommended (Nightly 3, Block 2 item 13): the 470
                // driver cannot run the full desktop (no GBM, ADR-0311),
                // so the open driver stays the default and 470 is a choice.
                return {i18nc("@info", "The open driver in use runs the full desktop. You can install NVIDIA's 470 driver instead, the last one made for this card: it is closed source, and with it the computer uses the compatibility mode, which has a simpler desktop."),
                        u"nvidia-470"_s};
            }
            return {i18nc("@info", "Debian 13 has no NVIDIA driver for this card: the last one made for it (470) is not part of it. The open driver in use is the right one and runs the full desktop."),
                    {}};
        }
        case Generation::Legacy:
            return {i18nc("@info", "NVIDIA no longer makes drivers for this card. The open driver in use is the right one and runs the full desktop."),
                    {}};
        case Generation::TooNew:
            if (supportsOpenModules(device)) {
                return recommendOpen595(source, usesNvidia);
            }
            if (usesNvidia && driverIncomplete()) {
                return {i18nc("@info", "Part of the NVIDIA driver is missing, so the desktop is drawn without the graphics card and everything is slow. Install it to finish the driver."),
                        u"complete"_s};
            }
            if (usesNvidia) {
                return {i18nc("@info", "The NVIDIA driver is in use: the best one for this card."), {}};
            }
            if (QFileInfo::exists(newerList)) {
                return {i18nc("@info", "Recommended: NVIDIA's own driver (620, downloaded from NVIDIA), because the one in Debian 13 is too old for this card. It is closed source."),
                        u"nvidia-newer"_s};
            }
            return {i18nc("@info", "This card is newer than the NVIDIA driver in Debian 13. The open driver gives basic graphics until a newer driver arrives with an update."),
                    {}};
        case Generation::Unknown:
            break;
        }
        return {};
    }
    if (device.kind == Hardware::Device::Wireless && device.vendorId == broadcomVendor && device.driver.isEmpty()) {
        return {i18nc("@info", "Recommended: the Broadcom wireless driver (broadcom-sta), so this adapter can connect. It is closed source."), u"wl"_s};
    }
    return {};
}

Recommendation recommend(const Hardware::Device &device, const QString &source)
{
    Recommendation recommendation = recommendDriver(device, source);
    if (device.kind == Hardware::Device::Graphics && device.vendorId == nvidiaVendor) {
        const QString note = setupNote(device.driver == u"nvidia"_s);
        if (!note.isEmpty()) {
            recommendation.text = recommendation.text.isEmpty() ? note : note + u' ' + recommendation.text;
        }
    }
    return recommendation;
}

// Everything about one device that needs modinfo or dpkg-query.
QVariantMap describe(const Hardware::Device &device, bool secureBootOn)
{
    QVariantMap entry;
    entry.insert(u"name"_s, device.displayName());
    entry.insert(u"kind"_s, device.kind == Hardware::Device::Graphics ? u"graphics"_s : u"wireless"_s);
    entry.insert(u"driver"_s, device.driver);

    QString module = device.module;
    const bool builtIn = !device.driver.isEmpty() && module.isEmpty();
    entry.insert(u"builtIn"_s, builtIn);

    QString source;
    bool openSource = true;
    QString signature;
    QStringList firmwareFiles;
    if (!module.isEmpty()) {
        // Where the driver file comes from: Debian's Linux, or built on this
        // computer from a source package (DKMS).
        QString path = moduleFile(module);
        // What the other questions below are asked about: the file when it
        // is known, since modinfo may not find the module by its name.
        const QString asked = path.isEmpty() ? module : path;
        // dpkg knows the files by their merged /usr path.
        if (path.startsWith(u"/lib/"_s)) {
            path.prepend(u"/usr"_s);
        }
        if (!path.isEmpty()) {
            QStringList packages;
            owners({path}, &packages);
            if (!packages.isEmpty()) {
                source = packages.constFirst();
            } else if (path.contains(u"/updates/dkms/"_s)) {
                const QString file = QFileInfo(path).fileName();
                source = dkmsSource(file.left(file.indexOf(u".ko"_s)));
                if (source.isEmpty()) {
                    source = dkmsSource(module);
                }
            }
        }
        const QString license = run(modinfo, {u"-F"_s, u"license"_s, asked});
        static const QRegularExpression open(u"GPL|MIT|BSD"_s);
        openSource = license.isEmpty() || open.match(license).hasMatch();

        // A loaded module that is not signed taints the system with "E".
        const QString taint = readFile(u"/sys/module/"_s + module + u"/taint"_s);
        // Never assumed: a module that taints the kernel as proprietary
        // ("P") is closed, and so is NVIDIA's own driver whose package is
        // not the open kernel modules (Nightly 4, item 31).
        if (taint.contains(u'P') || (source.startsWith(u"nvidia"_s) && !source.contains(u"open"_s))) {
            openSource = false;
        }
        if (QFileInfo::exists(u"/sys/module/"_s + module + u"/taint"_s)) {
            signature = taint.contains(u'E') ? u"unsigned"_s : u"signed"_s;
        } else {
            signature = run(modinfo, {u"-F"_s, u"signer"_s, asked}).isEmpty() ? u"unsigned"_s : u"signed"_s;
        }
        firmwareFiles = run(modinfo, {u"-F"_s, u"firmware"_s, asked}).split(u'\n', Qt::SkipEmptyParts);
    } else if (builtIn) {
        signature = u"builtin"_s;
    }
    entry.insert(u"source"_s, source);
    entry.insert(u"openSource"_s, openSource);
    entry.insert(u"signature"_s, signature);
    entry.insert(u"blocked"_s, secureBootOn && signature == u"unsigned"_s);

    // The device software (firmware) files the driver asks for that are on
    // this computer, and the packages that ship them.
    QStringList present;
    for (const QString &file : std::as_const(firmwareFiles)) {
        for (const QString &suffix : {QString(), u".xz"_s, u".zst"_s}) {
            const QString path = u"/usr/lib/firmware/"_s + file + suffix;
            if (QFileInfo::exists(path)) {
                present.append(path);
                break;
            }
        }
    }
    QStringList firmwarePackages;
    const auto sections = owners(present, &firmwarePackages);
    QVariantList firmware;
    for (const QString &name : std::as_const(firmwarePackages)) {
        firmware.append(QVariantMap{{u"name"_s, name}, {u"closed"_s, closedSection(sections.value(name))}});
    }
    entry.insert(u"firmware"_s, firmware);

    if (device.kind == Hardware::Device::Graphics) {
        const QString package = versionPackage(device, source);
        const PolicyInfo policy = policyOf(package);
        const QString runningVersion = device.driver == u"nvidia"_s ? readFile(u"/sys/module/nvidia/version"_s) : QString();
        entry.insert(u"driverVersion"_s, runningVersion.isEmpty() ? upstreamVersion(policy.installed) : runningVersion);
        entry.insert(u"driverPackage"_s, package);
        const bool newer = policy.candidateIsOurs && !policy.installed.isEmpty() && newerThan(policy.candidate, policy.installed);
        // The upstream number, with the packaging revision when only that differs.
        const QString testedVersion = upstreamVersion(policy.candidate) == upstreamVersion(policy.installed) ? policy.candidate : upstreamVersion(policy.candidate);
        entry.insert(u"testedVersion"_s, newer ? testedVersion : QString());
        // The family the update is titled by in Software Update, from the
        // same library (docs/update-classification.md).
        UpdateClassify::Entry probe;
        probe.name = package;
        const auto family = UpdateClassify::driverOf(probe);
        entry.insert(u"updateTitle"_s,
                     family == UpdateClassify::Driver::Graphics ? i18nc("@title update name", "Graphics Driver Update")
                                                                : i18nc("@title update name", "Graphics and hardware support update"));
    }

    const Recommendation recommendation = recommend(device, source);
    entry.insert(u"recommendation"_s, recommendation.text);
    entry.insert(u"action"_s, recommendation.action);
    return entry;
}
}

DriversModule::DriversModule(QObject *parent, const KPluginMetaData &data)
    : KQuickConfigModule(parent, data)
{
    setButtons(NoAdditionalButton);
    if (!QFileInfo::exists(u"/sys/firmware/efi"_s)) {
        m_secureBoot = u"unavailable"_s;
    } else {
        QFile variable(secureBootVariable);
        QByteArray value;
        if (variable.open(QIODevice::ReadOnly)) {
            value = variable.readAll();
        }
        // Four bytes of attributes, then the value.
        m_secureBoot = value.size() >= 5 && value.at(4) == 1 ? u"on"_s : u"off"_s;
    }
}

void DriversModule::load()
{
    KQuickConfigModule::load();
    refresh();
    readRings();
}

// The session's view of the rings, written by the helper (rings index).
void DriversModule::readRings()
{
    const QString dir = ringsRunDir();
    const QStringList status = readFile(dir + u"/status"_s).split(u'\n');
    m_ringsAvailable = status.contains(u"supported=1"_s);
    m_pendingRing.clear();
    m_pendingTime.clear();
    m_offerRing.clear();
    for (const QString &line : status) {
        if (line.startsWith(u"pending="_s)) {
            m_pendingRing = line.mid(8);
        } else if (line.startsWith(u"offer="_s)) {
            m_offerRing = line.mid(6);
        }
    }
    m_rollback.clear();
    const QStringList lines = readFile(dir + u"/list"_s).split(u'\n', Qt::SkipEmptyParts);
    // Oldest first: the last "driver" ring is the newest.
    for (const QString &line : lines) {
        const QStringList fields = line.split(u'\t');
        if (fields.size() >= 2 && fields.at(0) == m_pendingRing) {
            m_pendingTime = QLocale().toString(QDateTime::fromSecsSinceEpoch(fields.at(1).toLongLong()), QLocale::ShortFormat);
        }
        if (fields.size() >= 7 && fields.at(2) == u"driver"_s) {
            m_rollback = QVariantMap{{u"name"_s, fields.at(0)},
                                     {u"time"_s, QLocale().toString(QDateTime::fromSecsSinceEpoch(fields.at(1).toLongLong()), QLocale::ShortFormat)},
                                     {u"note"_s, fields.mid(6).join(u' ')}};
        }
    }
    Q_EMIT ringsChanged();
}

void DriversModule::runRingsHelper(const QStringList &arguments, const QString &okMessage)
{
    if (m_ringsProcess) {
        return;
    }
    const QString helper = u"/usr/libexec/@DISTRO_ID@/rings"_s;
    if (!QFileInfo(helper).isExecutable() || QStandardPaths::findExecutable(u"pkexec"_s).isEmpty()) {
        m_rollbackMessage = i18nc("@info", "Going back is not possible on this computer.");
        m_rollbackFailed = true;
        Q_EMIT ringsChanged();
        return;
    }
    m_rollbackMessage.clear();
    m_rollbackFailed = false;
    m_ringsProcess = new QProcess(this);
    connect(m_ringsProcess, &QProcess::finished, this, [this, okMessage](int exitCode, QProcess::ExitStatus status) {
        const bool ok = status == QProcess::NormalExit && exitCode == 0;
        if (ok) {
            m_rollbackMessage = okMessage;
        } else if (status == QProcess::NormalExit && (exitCode == 126 || exitCode == 127)) {
            m_rollbackMessage = i18nc("@info", "Nothing was changed: the administrator password was not given.");
        } else if (exitCode == 5) {
            m_rollbackMessage = i18nc("@info", "That saved copy of the system is no longer there. Nothing was changed.");
        } else {
            m_rollbackMessage = i18nc("@info", "Going back did not work, and nothing was changed. Open Rings to see the saved copies of the system.");
        }
        m_rollbackFailed = !ok;
        m_ringsProcess->deleteLater();
        m_ringsProcess = nullptr;
        readRings();
    });
    m_ringsProcess->start(u"pkexec"_s, QStringList{helper} + arguments);
    Q_EMIT ringsChanged();
}

bool DriversModule::ringsAvailable() const
{
    return m_ringsAvailable;
}

QVariantMap DriversModule::rollback() const
{
    return m_rollback;
}

QString DriversModule::pendingRing() const
{
    return m_pendingRing;
}

bool DriversModule::rollingBack() const
{
    return m_ringsProcess != nullptr;
}

QString DriversModule::rollbackMessage() const
{
    return m_rollbackMessage;
}

bool DriversModule::rollbackFailed() const
{
    return m_rollbackFailed;
}

QString DriversModule::offerRing() const
{
    return m_offerRing;
}

QString DriversModule::pendingTime() const
{
    return m_pendingTime;
}

QVariantMap DriversModule::rollbackSummary() const
{
    const QString name = m_rollback.value(u"name"_s).toString();
    if (name.isEmpty()) {
        return {};
    }
    const QString dir = ringsRunDir();
    const QStringList lines = readFile(dir + u"/list"_s).split(u'\n', Qt::SkipEmptyParts);
    QStringList apps;
    QSet<QString> settings;
    int updates = 0;
    int added = 0;
    int removed = 0;
    bool from = false;
    for (const QString &line : lines) {
        const QString ring = line.section(u'\t', 0, 0);
        from = from || ring == name;
        if (!from || ring.contains(u'/')) {
            continue;
        }
        const QStringList changes = readFile(dir + u"/changes/"_s + ring).split(u'\n', Qt::SkipEmptyParts);
        for (const QString &change : changes) {
            const QStringList f = change.split(u'\t');
            const QString &kind = f.first();
            if (kind == u"updated"_s) {
                ++updates;
            } else if (kind == u"added"_s) {
                ++added;
            } else if (kind == u"removed"_s) {
                ++removed;
            } else if (kind.startsWith(u"setting-"_s) && f.size() >= 2) {
                settings.insert(f.at(1));
            } else if ((kind == u"app-added"_s || kind == u"flatpak-added"_s) && f.size() >= 4 && f.at(2).isEmpty() && !apps.contains(f.at(3))) {
                apps.append(f.at(3));
            }
        }
    }
    apps.sort(Qt::CaseInsensitive);
    return QVariantMap{{u"updates"_s, updates}, {u"apps"_s, apps}, {u"added"_s, added}, {u"removed"_s, removed}, {u"settings"_s, int(settings.size())}};
}

void DriversModule::goBack()
{
    const QString name = m_rollback.value(u"name"_s).toString();
    if (name.isEmpty()) {
        return;
    }
    // The ring a failed change offered is asked for as "driver-failure",
    // after the question like any other; all else as "drivers".
    runRingsHelper({u"schedule"_s, name, name == m_offerRing ? u"driver-failure"_s : u"drivers"_s},
                   i18nc("@info", "The system will go back when you shut down the computer. Until then nothing changes. You can cancel it below."));
}

void DriversModule::cancelGoBack()
{
    runRingsHelper({u"cancel"_s}, i18nc("@info", "Going back is cancelled."));
}

void DriversModule::restartNow()
{
    QDBusConnection::sessionBus().asyncCall(
        QDBusMessage::createMethodCall(u"org.kde.Shutdown"_s, u"/Shutdown"_s, u"org.kde.Shutdown"_s, u"logoutAndReboot"_s));
}

void DriversModule::refresh()
{
    if (m_loading) {
        return;
    }
    // The names first, at once; the details when the tools have answered.
    QVariantList quick;
    QList<Hardware::Device> all = Hardware::graphicsCards() + Hardware::wirelessAdapters();
    for (const auto &device : std::as_const(all)) {
        quick.append(QVariantMap{{u"name"_s, device.displayName()},
                                 {u"kind"_s, device.kind == Hardware::Device::Graphics ? u"graphics"_s : u"wireless"_s},
                                 {u"driver"_s, device.driver}});
    }
    m_devices = quick;
    m_loading = true;
    Q_EMIT devicesChanged();
    checkKey();

    const bool secureBootOn = m_secureBoot == u"on"_s;
    auto watcher = new QFutureWatcher<QVariantList>(this);
    connect(watcher, &QFutureWatcher<QVariantList>::finished, this, [this, watcher] {
        m_devices = watcher->result();
        m_loading = false;
        watcher->deleteLater();
        Q_EMIT devicesChanged();
    });
    watcher->setFuture(QtConcurrent::run([all, secureBootOn] {
        QVariantList devices;
        for (const auto &device : all) {
            devices.append(describe(device, secureBootOn));
        }
        return devices;
    }));
}

QVariantList DriversModule::devices() const
{
    return m_devices;
}

QString DriversModule::secureBoot() const
{
    return m_secureBoot;
}

bool DriversModule::loading() const
{
    return m_loading;
}

bool DriversModule::canInstall() const
{
    return QFileInfo(QStringLiteral(DRIVER_INSTALL_HELPER)).isExecutable() && !QStandardPaths::findExecutable(u"pkexec"_s).isEmpty();
}

bool DriversModule::installing() const
{
    return m_install != nullptr;
}

QString DriversModule::installMessage() const
{
    return m_installMessage;
}

bool DriversModule::installFailed() const
{
    return m_installFailed;
}

void DriversModule::install(const QString &driver)
{
    static const QStringList known{u"nvidia"_s, u"nvidia-newer"_s, u"nvidia-595"_s, u"nvidia-470"_s, u"wl"_s, u"complete"_s};
    if (m_install || !known.contains(driver) || !canInstall()) {
        return;
    }
    m_installMessage.clear();
    m_installFailed = false;
    m_install = new QProcess(this);
    connect(m_install, &QProcess::finished, this, [this, driver](int exitCode, QProcess::ExitStatus status) {
        const bool ok = status == QProcess::NormalExit && exitCode == 0;
        // pkexec exits with 126 when the password dialog is dismissed.
        if (ok) {
            if (driver == u"wl"_s) {
                m_installMessage = i18nc("@info", "The driver is installed. Restart the computer to start using it.");
            } else if (driver == u"complete"_s) {
                m_installMessage = i18nc("@info", "Restart to finish installing the graphics driver.");
            } else {
                // driver-install blocks sleep until the restart (P0-2).
                m_installMessage = i18nc("@info", "Restart to finish installing the graphics driver. Until then the computer does not go to sleep.");
            }
        } else if (status == QProcess::NormalExit && (exitCode == 126 || exitCode == 127)) {
            m_installMessage = i18nc("@info", "Nothing was installed: the administrator password was not given.");
        } else if (status == QProcess::NormalExit && exitCode == 6) {
            m_installMessage = i18nc("@info", "Nothing was installed: a saved copy of the system could not be made first, so you could not go back. Free some disk space, then try again.");
        } else if (status == QProcess::NormalExit && exitCode == 10) {
            m_installMessage = i18nc("@info", "The driver could not be installed. Your computer is as it was.");
        } else if (status == QProcess::NormalExit && exitCode == 11) {
            m_installMessage = i18nc("@info", "The driver could not be installed, and the computer could not be put back as it was. You can go back to the saved copy below. Nothing happens unless you confirm.");
        } else if (status == QProcess::NormalExit && exitCode == 9) {
            m_installMessage = i18nc("@info", "A return to a saved system is already scheduled. Finish or cancel it before changing drivers.");
        } else {
            m_installMessage = i18nc("@info", "The driver could not be installed. Check that the computer is connected to the internet, then try again.");
        }
        m_installFailed = !ok;
        m_install->deleteLater();
        m_install = nullptr;
        Q_EMIT installingChanged();
        refresh();
        readRings();
    });
    m_install->start(u"pkexec"_s, {QStringLiteral(DRIVER_INSTALL_HELPER), driver});
    Q_EMIT installingChanged();
}

bool DriversModule::keyWaiting() const
{
    return m_keyWaiting;
}

QString DriversModule::keyCode() const
{
    return m_keyCode;
}

QString DriversModule::keyMessage() const
{
    return m_keyMessage;
}

void DriversModule::checkKey()
{
    const QString helper = QStringLiteral(DRIVER_KEY_HELPER);
    if (!QFileInfo(helper).isExecutable() || m_keyCheck) {
        return;
    }
    // driver-key check exits 0 when a driver built on this computer waits
    // for its key to be approved at the next start (ADR-0208).
    m_keyCheck = new QProcess(this);
    connect(m_keyCheck, &QProcess::finished, this, [this](int exitCode, QProcess::ExitStatus status) {
        const bool waiting = status == QProcess::NormalExit && exitCode == 0;
        m_keyCheck->deleteLater();
        m_keyCheck = nullptr;
        if (waiting != m_keyWaiting) {
            m_keyWaiting = waiting;
            Q_EMIT keyChanged();
        }
    });
    m_keyCheck->start(helper, {u"check"_s});
}

void DriversModule::approveKey()
{
    const QString helper = QStringLiteral(DRIVER_KEY_HELPER);
    if (m_keyApprove || !QFileInfo(helper).isExecutable()) {
        return;
    }
    m_keyMessage.clear();
    m_keyApprove = new QProcess(this);
    connect(m_keyApprove, &QProcess::finished, this, [this](int exitCode, QProcess::ExitStatus status) {
        const QString code = QString::fromUtf8(m_keyApprove->readAllStandardOutput()).trimmed();
        if (status == QProcess::NormalExit && exitCode == 0 && code.size() == 6) {
            m_keyCode = code;
            m_keyWaiting = false;
        } else if (status == QProcess::NormalExit && (exitCode == 126 || exitCode == 127)) {
            m_keyMessage = i18nc("@info", "Nothing was changed: the administrator password was not given.");
        } else {
            m_keyMessage = i18nc("@info", "The key could not be prepared for approval. Restart the computer and try again from this page.");
        }
        m_keyApprove->deleteLater();
        m_keyApprove = nullptr;
        Q_EMIT keyChanged();
    });
    m_keyApprove->start(u"pkexec"_s, {helper, u"approve"_s});
    Q_EMIT keyChanged();
}

bool DriversModule::approvingKey() const
{
    return m_keyApprove != nullptr;
}

#include "driversmodule.moc"
