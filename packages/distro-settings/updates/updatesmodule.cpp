// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <KConfigGroup>
#include <KFormat>
#include <KLocalizedString>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KSharedConfig>

#include <PackageKit/Daemon>
#include <PackageKit/Offline>
#include <PackageKit/Transaction>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QClipboard>
#include <QHash>
#include <QLocale>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>

#include <memory>

#include "installnow.h"
#include "updateclassifier.h"

using namespace Qt::StringLiterals;
using PackageKit::Daemon;
using PackageKit::Transaction;

namespace
{
// PackageKit's trigger: a downloaded update waits for the next restart.
const QString triggerFile = u"/system-update"_s;
// The outcome of the last update installed at a restart (ADR-0380).
const QString resultFile = u"/var/lib/@DISTRO_ID@/update-result"_s;
// The release waiting on the update site, from its signed release.json
// (release-label, Nightly 3 Block 0 item 7).
const QString pendingReleaseFile = u"/var/lib/@DISTRO_ID@/pending-release"_s;
// Ubuntu's release names, from distro-info-data when it is installed.
const QString ubuntuReleasesFile = u"/usr/share/distro-info/ubuntu.csv"_s;

struct TransactionFailure {
    bool failed = false;
    Transaction::Error error = Transaction::ErrorUnknown;
    QString details;
};

// The kinds of failure the page tells apart (Nightly 3 Block 0 item 2,
// docs/research/error-audit.md U1 to U7): each has its own sentence and
// its own next step.
enum class Failure {
    Network, // the computer has no connection at all
    Server, // a server of updates did not answer or sent something wrong
    Busy, // another installation holds the lists
    Space, // the disk is full
    NotAllowed, // the password was not given
    Conflict, // the parts of the update do not fit together
    RemovesOwn, // the update would take away a part of the system
    Other,
};

// The kind of a PackageKit error. The internet connection is blamed only
// when PackageKit itself says there is none: a server that answers with
// an error, or a list that cannot be fetched, is the server's problem,
// not the user's (the tester of Block 0 item 1 had internet, only one
// server was unreachable).
Failure failureOf(Transaction::Error error)
{
    switch (error) {
    case Transaction::ErrorNoNetwork:
        return Failure::Network;
    case Transaction::ErrorRepoNotAvailable:
    case Transaction::ErrorCannotFetchSources:
    case Transaction::ErrorPackageDownloadFailed:
    case Transaction::ErrorRepoNotFound:
    case Transaction::ErrorNoMoreMirrorsToTry:
    case Transaction::ErrorGpgFailure:
    case Transaction::ErrorBadGpgSignature:
    case Transaction::ErrorMissingGpgSignature:
    case Transaction::ErrorCannotUpdateRepoUnsigned:
    case Transaction::ErrorRestrictedDownload:
        return Failure::Server;
    case Transaction::ErrorCannotGetLock:
    case Transaction::ErrorLockRequired:
    case Transaction::ErrorUnfinishedTransaction:
        return Failure::Busy;
    case Transaction::ErrorNoSpaceOnDevice:
        return Failure::Space;
    case Transaction::ErrorNotAuthorized:
        return Failure::NotAllowed;
    case Transaction::ErrorDepResolutionFailed:
    case Transaction::ErrorPackageConflicts:
    case Transaction::ErrorFileConflicts:
        return Failure::Conflict;
    default:
        return Failure::Other;
    }
}

// The step that failed decides the words of Server and Other.
enum class Step {
    Check, // downloading the lists of what is new
    Plan, // working out the update, nothing changed
    Download,
    Install, // the installation in the running session
};

QString messageFor(Failure failure, Step step)
{
    switch (failure) {
    case Failure::Network:
        return i18nc("@info", "The computer isn't connected to the internet. Connect it and try again.");
    case Failure::Server:
        return step == Step::Download || step == Step::Install ? i18nc("@info", "The update could not be downloaded. Your computer wasn't changed. Check the connection and try again.")
                                                               : i18nc("@info", "The update server could not be reached. Try again later.");
    case Failure::Busy:
        return i18nc("@info", "Another update or installation is running. Try again when it has finished.");
    case Failure::Space:
        return step == Step::Download || step == Step::Install ? i18nc("@info", "There is not enough free space to download the update. Remove some files or apps, then try again.")
                                                               : i18nc("@info", "There is not enough free space to check for updates. Remove some files or apps, then try again.");
    case Failure::NotAllowed:
        return step == Step::Install ? i18nc("@info", "The update was not allowed, so nothing was changed. Try again and enter the password when asked.")
                                     : i18nc("@info", "The check was not allowed. Enter the password when asked.");
    case Failure::Conflict:
        return i18nc("@info", "This update can't be installed yet: some of its parts don't fit together. Your computer wasn't changed. Try again later.");
    case Failure::RemovesOwn:
        return i18nc("@info",
                     "This update can't be installed yet: it would take away parts of @DISTRO_NAME@. Your computer wasn't changed. A fixed update will come soon. "
                     "You do not need to do anything.");
    case Failure::Other:
        break;
    }
    switch (step) {
    case Step::Check:
        return i18nc("@info", "The check for updates did not work. Try again in a few minutes; if it keeps failing, restart the computer.");
    case Step::Plan:
        return i18nc("@info", "This update could not be checked before installing. Your computer wasn't changed. Try again in a few minutes.");
    case Step::Download:
    case Step::Install:
        break;
    }
    return i18nc("@info", "The update could not be downloaded. Your computer wasn't changed. Check the connection and try again.");
}

// The next step the page offers: "retry" (Try Again), "network" (Network
// Settings and Try Again) or "" (nothing to do, the fix comes by itself).
QString actionFor(Failure failure)
{
    switch (failure) {
    case Failure::Network:
        return u"network"_s;
    case Failure::RemovesOwn:
        return {};
    default:
        return u"retry"_s;
    }
}

// The servers named in the report of a refresh that failed ("Failed to
// fetch http://deb.debian.org/...", "http://... InRelease is not (yet)
// available"), at most three, for the message.
QString hostsIn(const QString &details)
{
    static const QRegularExpression url(uR"((?:https?|ftp)://([^/\s:]+))"_s);
    QStringList hosts;
    for (auto it = url.globalMatch(details); it.hasNext() && hosts.size() < 3;) {
        const QString host = it.next().captured(1);
        if (!hosts.contains(host)) {
            hosts.append(host);
        }
    }
    return QLocale().createSeparatedList(hosts);
}

// A refresh of the lists that failed (Nightly 3, 22 Nov: an update worked
// out from lists that were not brought up to date failed with "unmet
// dependencies"). It says which server did not answer, and, when the
// refresh came before an update, that nothing was installed.
QString refreshMessage(Failure failure, const QString &details, bool beforeUpdate)
{
    if (failure != Failure::Server && failure != Failure::Other) {
        return messageFor(failure, beforeUpdate ? Step::Plan : Step::Check);
    }
    const QString hosts = hostsIn(details);
    if (beforeUpdate) {
        return hosts.isEmpty() ? i18nc("@info",
                                       "Nothing was installed: the newest list of updates could not be downloaded. Your computer wasn't changed. Try again later.")
                               : i18nc("@info %1 is the name of one or more servers",
                                       "Nothing was installed: the newest list of updates could not be downloaded from %1. Your computer wasn't changed. Try again "
                                       "later.",
                                       hosts);
    }
    return hosts.isEmpty() ? messageFor(failure, Step::Check)
                           : i18nc("@info %1 is the name of one or more servers", "The newest list of updates could not be downloaded from %1. Try again later.", hosts);
}

// "kwin-wayland (= 4:6.3.6-1+deb13u1)" in words: the name and the version
// it must have.
QString describeNeed(const QString &need)
{
    static const QRegularExpression versioned(uR"(^(\S+) \((=|>=|<=|<<|>>) (\S+)\)$)"_s);
    const auto match = versioned.match(need.trimmed());
    if (!match.hasMatch()) {
        return need.trimmed();
    }
    const QString op = match.captured(2);
    if (op == u"="_s) {
        return i18nc("@item %1 a part, %2 its version", "%1 version %2", match.captured(1), match.captured(3));
    }
    if (op == u">="_s || op == u">>"_s) {
        return i18nc("@item %1 a part, %2 its version", "%1 version %2 or newer", match.captured(1), match.captured(3));
    }
    return i18nc("@item %1 a part, %2 its version", "%1 older than version %2", match.captured(1), match.captured(3));
}

// The parts that do not fit, one sentence each, from apt's report
// ("The following packages have unmet dependencies:" and the lines after
// it, apt 3.0, LC_ALL=C): which part needs what, and why that is not there.
QStringList explainParts(const QString &report)
{
    static const QRegularExpression first(uR"(^ (\S+) : (Depends|Pre-Depends|PreDepends|Breaks|Conflicts): (.+)$)"_s);
    static const QRegularExpression more(uR"(^\s{2,}(Depends|Pre-Depends|PreDepends|Breaks|Conflicts): (.+)$)"_s);
    static const QRegularExpression isToBe(uR"(^(.+?) but (\S+) is to be installed$)"_s);
    static const QString notInstallable = u" but it is not installable"_s;
    static const QString notGoing = u" but it is not going to be installed"_s;
    QStringList parts;
    QString part;
    const auto lines = report.split(u'\n');
    for (const QString &line : lines) {
        QString relation, rest;
        if (const auto m = first.match(line); m.hasMatch()) {
            part = m.captured(1);
            relation = m.captured(2);
            rest = m.captured(3).trimmed();
        } else if (const auto m2 = more.match(line); m2.hasMatch() && !part.isEmpty()) {
            relation = m2.captured(1);
            rest = m2.captured(2).trimmed();
        } else {
            if (!line.startsWith(u' ')) {
                part.clear();
            }
            continue;
        }
        QString sentence;
        if (relation == u"Breaks"_s || relation == u"Conflicts"_s) {
            sentence = i18nc("@item %1 and %2 are parts of the system", "%1 can't be installed together with %2.", part, describeNeed(rest.section(u" but "_s, 0, 0)));
        } else if (rest.endsWith(notInstallable)) {
            sentence = i18nc("@item %1 and %2 are parts of the system", "%1 needs %2, which the update servers don't offer yet.", part,
                             describeNeed(rest.chopped(notInstallable.size())));
        } else if (rest.endsWith(notGoing)) {
            sentence = i18nc("@item %1 and %2 are parts of the system", "%1 needs %2, which can't be installed with this update.", part,
                             describeNeed(rest.chopped(notGoing.size())));
        } else if (const auto m3 = isToBe.match(rest); m3.hasMatch()) {
            sentence = i18nc("@item %1 and %2 are parts of the system, %3 a version", "%1 needs %2, but only version %3 can be installed now.", part,
                             describeNeed(m3.captured(1)), m3.captured(2));
        } else {
            sentence = i18nc("@item %1 and %2 are parts of the system", "%1 needs %2.", part, describeNeed(rest));
        }
        if (!parts.contains(sentence)) {
            parts.append(sentence);
        }
    }
    return parts;
}

// What apt-get full-upgrade does, from its simulation (LC_ALL=C): the
// packages it installs or upgrades, with the version, and the ones it
// removes. The key of a package is its name, with ":<arch>" only for a
// foreign architecture (i386 on amd64), so "libc6" and "libc6:i386" are
// two entries that must move together.
struct Plan {
    QHash<QString, QString> installs; // key -> version
    QSet<QString> removals; // keys
    // Newer, but kept back: what they need is not in the lists (names as
    // apt prints them).
    QSet<QString> keptBack;
    bool failed = false;
    Failure failure = Failure::Other;
    QString output;
};

QString keyOf(const QString &name, const QString &arch, const QString &native)
{
    return arch.isEmpty() || arch == native || arch == u"all"_s ? name : name + u':' + arch;
}

Plan parsePlan(const QString &output, int exitCode, const QString &native)
{
    Plan plan;
    plan.output = output;
    // "Inst libc6:i386 [2.41-12+deb13u1] (2.41-12+deb13u5 Debian:13.8/stable [i386]) [...]"
    static const QRegularExpression inst(uR"(^Inst (\S+) (?:\[[^\]]*\] )?\((\S+) .*?\[([^\]]+)\]\))"_s);
    // "Remv selvara-decoration [0.1.0]" or "Remv libfoo:i386 [1.0]"
    static const QRegularExpression remv(uR"(^Remv (\S+))"_s);
    const auto lines = output.split(u'\n');
    bool inKeptBack = false;
    for (const QString &line : lines) {
        // "The following packages have been kept back:" and the names, two
        // spaces in, on the lines after it (apt 3.0, LC_ALL=C).
        if (line.startsWith(u"The following packages have been kept back"_s)) {
            inKeptBack = true;
            continue;
        }
        if (inKeptBack && line.startsWith(u"  "_s)) {
            const auto names = line.split(u' ', Qt::SkipEmptyParts);
            for (const QString &name : names) {
                plan.keptBack.insert(name);
            }
            continue;
        }
        inKeptBack = false;
        if (const auto match = inst.match(line); match.hasMatch()) {
            const QString token = match.captured(1);
            const qsizetype colon = token.indexOf(u':');
            const QString name = colon < 0 ? token : token.left(colon);
            const QString arch = colon < 0 ? match.captured(3) : token.mid(colon + 1);
            plan.installs.insert(keyOf(name, arch, native), match.captured(2));
        } else if (const auto match = remv.match(line); match.hasMatch()) {
            const QString token = match.captured(1);
            const qsizetype colon = token.indexOf(u':');
            plan.removals.insert(colon < 0 ? token : keyOf(token.left(colon), token.mid(colon + 1), native));
        }
    }
    if (exitCode != 0) {
        plan.failed = true;
        if (output.contains(u"unmet dependencies"_s) || output.contains(u"Unable to correct problems"_s) || output.contains(u"--fix-broken"_s)
            || output.contains(u"broken packages"_s)) {
            plan.failure = Failure::Conflict;
        } else if (output.contains(u"Could not get lock"_s) || output.contains(u"Unable to acquire"_s) || output.contains(u"dpkg was interrupted"_s)) {
            plan.failure = Failure::Busy;
        }
    }
    return plan;
}

// The name and key of a PackageKit id ("name;version;arch;data").
QString keyOfId(const QString &id, const QString &native)
{
    const QStringList fields = id.split(u';');
    return keyOf(fields.value(0), fields.value(2), native);
}

// The architecture dpkg installs natively ("amd64", "arm64").
QString nativeArchitecture()
{
    QProcess dpkg;
    dpkg.start(u"dpkg"_s, {u"--print-architecture"_s});
    dpkg.waitForFinished(5000);
    return QString::fromUtf8(dpkg.readAllStandardOutput()).trimmed();
}

QString sortedList(const QSet<QString> &set)
{
    QStringList list(set.cbegin(), set.cend());
    list.sort();
    return list.join(u' ');
}

// A part of the system: @DISTRO_ID@ or @DISTRO_ID@-<name>.
bool isOwnPackage(const QString &key)
{
    const QString name = key.section(u':', 0, 0);
    return name == u"@DISTRO_ID@"_s || name.startsWith(u"@DISTRO_ID@-"_s);
}

// The parts of @DISTRO_NAME@ that are loaded by the running session: their
// update is complete only after a restart.
const QStringList ownRestartNames{u"@DISTRO_ID@-shell"_s,
                                  u"@DISTRO_ID@-decoration"_s,
                                  u"@DISTRO_ID@-rounded-corners"_s,
                                  u"@DISTRO_ID@-window-motion"_s,
                                  u"@DISTRO_ID@-desktop"_s};
// The held stack as installed on this system (apt preferences, ADR-0711).
const QString heldStackPref = u"/etc/apt/preferences.d/@DISTRO_ID@-held-stack.pref"_s;

QString readValue(const QString &fileName, const QString &key)
{
    QFile file(fileName);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    const auto lines = QString::fromUtf8(file.readAll()).split(u'\n');
    for (const QString &line : lines) {
        if (line.startsWith(key)) {
            return line.mid(key.size()).trimmed();
        }
    }
    return {};
}

// One pending package of the full-upgrade simulation: "Inst libc6:i386
// [2.41-12+deb13u1] (2.41-12+deb13u5 Debian:13.8/stable, Debian-Security:13/stable-security [i386])".
QList<UpdateClassify::Entry> parseEntries(const QString &output)
{
    static const QRegularExpression inst(uR"(^Inst (\S+) (?:\[([^\]]*)\] )?\((\S+) (.*?) \[([^\]]+)\]\))"_s);
    QList<UpdateClassify::Entry> entries;
    const auto lines = output.split(u'\n');
    for (const QString &line : lines) {
        const auto match = inst.match(line);
        if (!match.hasMatch()) {
            continue;
        }
        UpdateClassify::Entry entry;
        const QString token = match.captured(1);
        const qsizetype colon = token.indexOf(u':');
        entry.name = colon < 0 ? token : token.left(colon);
        entry.arch = colon < 0 ? match.captured(5) : token.mid(colon + 1);
        entry.installedVersion = match.captured(2);
        entry.candidateVersion = match.captured(3);
        // The labels of the archives that have the version.
        const QString origins = match.captured(4);
        if (origins.contains(u"Debian-Security:"_s)) {
            entry.origin = UpdateClassify::Origin::DebianSecurity;
        } else if (origins.startsWith(u"@DISTRO_NAME@:"_s) || origins.contains(u", @DISTRO_NAME@:"_s)) {
            entry.origin = UpdateClassify::Origin::Selvara;
        } else if (origins.startsWith(u"Debian"_s)) {
            entry.origin = UpdateClassify::Origin::Debian;
        } else {
            entry.origin = UpdateClassify::Origin::Other;
        }
        entries.append(entry);
    }
    return entries;
}

// What apt-get installs for one pending package: name[:arch]=version.
QString specOf(const UpdateClassify::Entry &entry, const QString &native)
{
    return keyOf(entry.name, entry.arch, native) + u'=' + entry.candidateVersion;
}

// A repository made for another system: one entry of the sources that
// uses an Ubuntu release name (Nightly 3 Block 0 item 4).
struct ForeignRepo {
    QString file;
    QString suite;
    QString host;
    QString system; // "Ubuntu 22.04 LTS"
};

// Ubuntu's release names and versions: "jammy" -> "Ubuntu 22.04 LTS".
// Without distro-info-data, the names of distro-info-data 0.66 (trixie).
QHash<QString, QString> ubuntuReleases()
{
    QHash<QString, QString> releases;
    QFile file(ubuntuReleasesFile);
    if (file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        // version,codename,series,created,release,eol...
        const auto lines = QString::fromUtf8(file.readAll()).split(u'\n', Qt::SkipEmptyParts);
        for (qsizetype i = 1; i < lines.size(); ++i) {
            const QStringList fields = lines.at(i).split(u',');
            if (fields.size() > 2 && !fields.at(2).isEmpty()) {
                releases.insert(fields.at(2), u"Ubuntu "_s + fields.at(0));
            }
        }
    }
    if (releases.isEmpty()) {
        const QStringList names{u"trusty"_s, u"xenial"_s, u"bionic"_s, u"focal"_s, u"jammy"_s, u"kinetic"_s, u"lunar"_s,
                                u"mantic"_s, u"noble"_s, u"oracular"_s, u"plucky"_s, u"questing"_s, u"resolute"_s};
        for (const QString &name : names) {
            releases.insert(name, u"Ubuntu"_s);
        }
    }
    return releases;
}

QList<ForeignRepo> findForeignRepos()
{
    const QHash<QString, QString> ubuntu = ubuntuReleases();
    QList<ForeignRepo> found;
    auto check = [&](const QString &file, const QString &uri, const QString &suite) {
        // "jammy-updates" and "jammy-security" are the same release.
        const QString release = suite.section(u'-', 0, 0).section(u'/', 0, 0);
        if (!ubuntu.contains(release)) {
            return;
        }
        for (const ForeignRepo &repo : std::as_const(found)) {
            if (repo.file == file && repo.suite == suite) {
                return;
            }
        }
        const QString host = QUrl(uri).host();
        found.append({file, suite, host.isEmpty() ? uri : host, ubuntu.value(release)});
    };
    QStringList files{u"/etc/apt/sources.list"_s};
    const QDir dir(u"/etc/apt/sources.list.d"_s);
    for (const QString &name : dir.entryList({u"*.list"_s, u"*.sources"_s}, QDir::Files, QDir::Name)) {
        files.append(dir.filePath(name));
    }
    static const QRegularExpression space(u"\\s+"_s);
    for (const QString &path : std::as_const(files)) {
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
            continue;
        }
        const QString text = QString::fromUtf8(file.readAll());
        if (path.endsWith(u".sources"_s)) {
            const auto stanzas = text.split(QRegularExpression(u"\\n[ \\t]*\\n"_s));
            for (const QString &stanza : stanzas) {
                QString uris, suites;
                bool enabled = true;
                for (const QString &line : stanza.split(u'\n')) {
                    if (line.startsWith(u"URIs:"_s)) {
                        uris = line.mid(5).trimmed();
                    } else if (line.startsWith(u"Suites:"_s)) {
                        suites = line.mid(7).trimmed();
                    } else if (line.startsWith(u"Enabled:"_s)) {
                        enabled = line.mid(8).trimmed().toLower() != u"no"_s;
                    }
                }
                if (!enabled) {
                    continue;
                }
                for (const QString &suite : suites.split(space, Qt::SkipEmptyParts)) {
                    check(path, uris.section(space, 0, 0), suite);
                }
            }
        } else {
            for (QString line : text.split(u'\n')) {
                line = line.trimmed();
                if (!line.startsWith(u"deb "_s) && !line.startsWith(u"deb\t"_s) && !line.startsWith(u"deb-src"_s)) {
                    continue;
                }
                if (const qsizetype open = line.indexOf(u'['), close = line.indexOf(u']'); open >= 0 && close > open) {
                    line.remove(open, close - open + 1);
                }
                const QStringList fields = line.split(space, Qt::SkipEmptyParts);
                if (fields.size() >= 3) {
                    check(path, fields.at(1), fields.at(2));
                }
            }
        }
    }
    return found;
}
}

// Settings > Software Update (ADR-0237, ADR-0380 to ADR-0384).
// System updates are downloaded through PackageKit and installed at a
// restart with no app open (PackageKit's offline update, run by the
// @DISTRO_ID@-base wrapper with a snapshot and a rollback): "Restart and
// Update" restarts through the session's normal logout, so apps with
// unsaved documents ask first; "Update Tonight" lets the session restart
// between 2 and 5 at night (the shell does it), and any restart before
// installs it too. Only the system is here: app updates live in the Store
// (Nightly 3 Block 0 item 8). The pending updates are shown as releases
// (item 7): the Selvara Update or Quick Fix by its name, every Debian
// update outside the held stack as one Security Update, each installable
// on its own. Automatic security updates and the daily check stay as before
// (ADR-0237, ADR-0254).
class UpdatesModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool autoSecurity READ autoSecurity WRITE setAutoSecurity NOTIFY changed)
    Q_PROPERTY(bool checkDaily READ checkDaily WRITE setCheckDaily NOTIFY changed)
    // The helper and pkexec are installed; without them the switch cannot
    // act.
    Q_PROPERTY(bool helperAvailable READ helperAvailable CONSTANT)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    // The real reason of the error, the whole report of the update
    // service (technical, in English), for "Show Details" and "Copy
    // Details"; empty when unknown.
    Q_PROPERTY(QString errorDetails READ errorDetails NOTIFY changed)
    // What the error offers: "retry", "network" or "" (see actionFor).
    Q_PROPERTY(QString errorAction READ errorAction NOTIFY changed)
    // The parts an update could not take, one plain sentence each, always
    // shown under the message (never an empty list, ADR-0722).
    Q_PROPERTY(QStringList errorParts READ errorParts NOTIFY changed)
    // Packages waiting, from the lists already on disk (no network); -1
    // while looking. Never shown as a number.
    Q_PROPERTY(int available READ available NOTIFY changed)
    // The updates as the page lists them, in this order: Selvara Update,
    // Quick Fix, Security Update, other updates. Each a map: kind
    // ("update", "quickfix", "security", "other"), kindName, title,
    // notes, size, packages (lines for "Show Details"), ring (a Ring is
    // made first).
    Q_PROPERTY(QVariantList items READ items NOTIFY changed)
    // Repositories made for another system (Ubuntu): file, suite, host,
    // system. Software Update warns and offers to turn them off.
    Q_PROPERTY(QVariantList foreignRepos READ foreignRepos NOTIFY changed)
    // The name of the update waiting for the restart, empty when unknown.
    Q_PROPERTY(QString preparedTitle READ preparedTitle NOTIFY changed)
    // The names of the last installed updates, newest first, each
    // "<name>\t<date>".
    Q_PROPERTY(QStringList history READ history NOTIFY changed)
    // "idle", "checking", "downloading", "restarting", and while a Quick Fix
    // or Security Update installs right away: "installplan" (working out
    // what to install), "installring" (the Ring made first) and
    // "installing".
    Q_PROPERTY(QString stage READ stage NOTIFY changed)
    // The name of the update being installed right away, empty otherwise.
    Q_PROPERTY(QString installTitle READ installTitle NOTIFY changed)
    // An update installed right away is complete only after a restart (a
    // part of the running session was replaced); until then, or until the
    // computer restarts, the page offers "Restart Now".
    Q_PROPERTY(bool restartDue READ restartDue NOTIFY changed)
    Q_PROPERTY(QString restartDueTitle READ restartDueTitle NOTIFY changed)
    // Percent of the current download or installation, -1 when not known.
    Q_PROPERTY(int progress READ progress NOTIFY changed)
    // A downloaded update waits for the next restart.
    Q_PROPERTY(bool pending READ pending NOTIFY changed)
    Q_PROPERTY(bool tonight READ tonight NOTIFY changed)
    // The live system: nothing installed there survives a restart.
    Q_PROPERTY(bool live READ live CONSTANT)
    // The release notes of this version are installed (the Welcome app
    // shows them).
    Q_PROPERTY(bool whatsNewAvailable READ whatsNewAvailable CONSTANT)
    // "rolled-back", "no-ring" or "failed" when the last update could not be
    // installed, empty otherwise.
    Q_PROPERTY(QString lastFailure READ lastFailure NOTIFY changed)
    // The current update channel ("nightly", "beta", "stable"), the ones
    // the computer can show (the current one and the steadier ones that
    // exist, from the lists already on disk) and whether the current
    // one has older versions than the installed ones (ADR-0384, helper
    // @DISTRO_ID@ channel).
    Q_PROPERTY(QString channel READ channel NOTIFY changed)
    Q_PROPERTY(QStringList channels READ channels NOTIFY changed)
    Q_PROPERTY(bool channelBehind READ channelBehind NOTIFY changed)

public:
    UpdatesModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_group(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"Updates"_s)
    {
        setButtons(NoAdditionalButton);
        m_helperAvailable = QFileInfo(QStringLiteral(AUTO_UPDATES_HELPER)).isExecutable() && !QStandardPaths::findExecutable(u"pkexec"_s).isEmpty();
        m_live = QFile::exists(u"/run/live/medium"_s);
        setupInstallNow();
        readStatus();
        readChannels();
        readResult();
        readForeignRepos();
        countUpdates();
    }

    int available() const
    {
        return m_available;
    }

    QVariantList items() const
    {
        return m_items;
    }

    QVariantList foreignRepos() const
    {
        return m_foreignRepos;
    }

    QString preparedTitle() const
    {
        return pending() ? m_group.readEntry("PreparedTitle", QString()) : QString();
    }

    QStringList history() const
    {
        return m_group.readEntry("History", QStringList());
    }

    QString stage() const
    {
        return m_stage;
    }

    int progress() const
    {
        return m_progress;
    }

    QString installTitle() const
    {
        return m_installRightAway || m_stage.startsWith(u"install"_s) ? m_installTitle : QString();
    }

    bool restartDue() const
    {
        return !m_group.readEntry("RestartDueBoot", QString()).isEmpty() && m_group.readEntry("RestartDueBoot", QString()) == bootId();
    }

    QString restartDueTitle() const
    {
        return restartDue() ? m_group.readEntry("RestartDueTitle", QString()) : QString();
    }

    bool pending() const
    {
        return QFileInfo(triggerFile).isSymLink();
    }

    bool tonight() const
    {
        return pending() && m_group.readEntry("Tonight", false);
    }

    bool live() const
    {
        return m_live;
    }

    QString lastFailure() const
    {
        return m_lastFailure;
    }

    QString channel() const
    {
        return m_channel;
    }

    QStringList channels() const
    {
        return m_channels;
    }

    bool channelBehind() const
    {
        return m_channelBehind;
    }

    bool whatsNewAvailable() const
    {
        return QFileInfo::exists(u"/usr/share/@DISTRO_ID@/release-notes/current.json"_s) && !QStandardPaths::findExecutable(u"@DISTRO_ID@-welcome"_s).isEmpty();
    }

    // The "What's new" screen, now, whether or not it was seen.
    Q_INVOKABLE void showWhatsNew()
    {
        QProcess::startDetached(u"@DISTRO_ID@-welcome"_s, {u"--whats-new"_s});
    }

    // Moves to a steadier channel through the helper (a password is asked
    // by polkit). Never to an earlier one: the helper refuses it, and the
    // computer keeps its newer versions until the channel catches up.
    Q_INVOKABLE void switchChannel(const QString &channel)
    {
        if (m_busy || !m_helperAvailable || channel == m_channel || !m_channels.contains(channel)) {
            return;
        }
        m_busy = true;
        clearError();
        Q_EMIT changed();
        auto process = new QProcess(this);
        connect(process, &QProcess::finished, this, [this, process](int exitCode, QProcess::ExitStatus status) {
            process->deleteLater();
            m_busy = false;
            if (status != QProcess::NormalExit || exitCode != 0) {
                m_error = i18nc("@info", "The channel couldn't be changed. Try again.");
            }
            readChannels();
            countUpdates();
            Q_EMIT changed();
        });
        process->start(u"pkexec"_s, {QStringLiteral(CHANNEL_HELPER), u"set"_s, channel});
    }

    // Downloads the lists of what is new from every source (network,
    // asked by the user).
    Q_INVOKABLE void checkNow()
    {
        if (m_stage != u"idle"_s) {
            return;
        }
        setStage(u"checking"_s);
        clearError();
        refreshAll(false, [this] {
            countUpdates();
        });
    }

    // Installs the item at `index` of `items` (all of them when -1) at the
    // restart that follows, after the user confirmed that apps will close.
    Q_INVOKABLE void restartAndUpdate(int index = -1)
    {
        prepare(index, [this] {
            setStage(u"restarting"_s);
            // The session's normal logout: every app is asked to close and
            // apps with unsaved documents ask to save them first.
            QDBusConnection::sessionBus().asyncCall(
                QDBusMessage::createMethodCall(u"org.kde.Shutdown"_s, u"/Shutdown"_s, u"org.kde.Shutdown"_s, u"logoutAndReboot"_s));
        });
    }

    Q_INVOKABLE void updateTonight(int index = -1)
    {
        prepare(index, [this] {
            m_group.writeEntry("Tonight", true, KConfig::Notify);
            m_group.sync();
            setStage(u"idle"_s);
        });
    }

    // Installs the Quick Fix or Security Update at `index` of `items` in the
    // running session: the same plan as for the restart (apt-get
    // simulation, PackageKit's simulation must match, nothing of
    // @DISTRO_NAME@ removed), then a Ring, then PackageKit installs it, with
    // progress and errors on the page (installnow.h). A restart is asked for
    // only when a part of the running session is replaced. The Selvara Update
    // is never installed here: it needs the restart.
    Q_INVOKABLE void installNow(int index)
    {
        if (m_stage != u"idle"_s || m_live || index < 0 || index >= m_items.size() || m_install->running()) {
            return;
        }
        const QString kind = m_items.at(index).toMap().value(u"kind"_s).toString();
        if (kind != u"quickfix"_s && kind != u"security"_s) {
            return;
        }
        prepare(index, [] {}, true);
    }

    // Restarts the computer for an update that was installed right away.
    Q_INVOKABLE void restartForUpdate()
    {
        setStage(u"restarting"_s);
        QDBusConnection::sessionBus().asyncCall(
            QDBusMessage::createMethodCall(u"org.kde.Shutdown"_s, u"/Shutdown"_s, u"org.kde.Shutdown"_s, u"logoutAndReboot"_s));
    }

    // Restarts now for an update already waiting.
    Q_INVOKABLE void restartNow()
    {
        if (!pending()) {
            return;
        }
        setStage(u"restarting"_s);
        QDBusConnection::sessionBus().asyncCall(
            QDBusMessage::createMethodCall(u"org.kde.Shutdown"_s, u"/Shutdown"_s, u"org.kde.Shutdown"_s, u"logoutAndReboot"_s));
    }

    Q_INVOKABLE void cancelUpdate()
    {
        m_group.deleteEntry("Tonight", KConfig::Notify);
        m_group.sync();
        auto watcher = new QDBusPendingCallWatcher(Daemon::global()->offline()->cancel(), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
            call->deleteLater();
            if (call->isError()) {
                m_error = i18nc("@info", "The update couldn't be canceled. Try again.");
            }
            Q_EMIT changed();
        });
    }

    // Turns off a repository made for another system (the polkit rule of
    // the updates helper), then looks again.
    Q_INVOKABLE void turnOffRepo(const QString &file, const QString &suite)
    {
        if (m_busy || !m_helperAvailable) {
            return;
        }
        m_busy = true;
        clearError();
        Q_EMIT changed();
        auto process = new QProcess(this);
        connect(process, &QProcess::finished, this, [this, process](int exitCode, QProcess::ExitStatus status) {
            process->deleteLater();
            m_busy = false;
            // 126: the password window was closed, not a failure.
            if ((status != QProcess::NormalExit || exitCode != 0) && exitCode != 126) {
                setError(i18nc("@info", "The source couldn't be turned off. Try again."), QString::fromUtf8(process->readAllStandardError()).trimmed(), {});
            }
            readForeignRepos();
            countUpdates();
            Q_EMIT changed();
        });
        process->start(u"pkexec"_s, {QStringLiteral(AUTO_UPDATES_HELPER), u"repo-off"_s, file, suite});
    }

    // The message and the full report, for a request for help.
    Q_INVOKABLE void copyDetails()
    {
        QString text = m_error;
        if (!m_errorDetails.isEmpty()) {
            text += u"\n\n"_s + m_errorDetails;
        }
        if (auto clipboard = QGuiApplication::clipboard()) {
            clipboard->setText(text);
        }
    }

    // Wi-Fi & Internet in Settings, for an error of the connection.
    Q_INVOKABLE void openNetworkSettings()
    {
        QProcess::startDetached(u"@DISTRO_ID@-settings"_s, {u"kcm_networkmanagement"_s});
    }

    Q_INVOKABLE void dismissFailure()
    {
        m_group.writeEntry("FailureSeen", readValue(resultFile, u"Time="_s));
        m_group.sync();
        m_lastFailure.clear();
        Q_EMIT changed();
    }

    bool autoSecurity() const
    {
        return m_autoSecurity;
    }

    void setAutoSecurity(bool on)
    {
        if (!m_helperAvailable || m_busy || on == m_autoSecurity) {
            return;
        }
        m_busy = true;
        clearError();
        Q_EMIT changed();
        auto process = new QProcess(this);
        connect(process, &QProcess::finished, this, [this, process](int exitCode, QProcess::ExitStatus status) {
            process->deleteLater();
            m_busy = false;
            // 126: the password window was closed, not a failure.
            if ((status != QProcess::NormalExit || exitCode != 0) && exitCode != 126) {
                m_error = i18nc("@info", "The setting could not be changed. Try again.");
            }
            readStatus();
            m_group.writeEntry("AutoSecurity", m_autoSecurity, KConfig::Notify);
            m_group.sync();
            Q_EMIT changed();
        });
        process->start(u"pkexec"_s, {QStringLiteral(AUTO_UPDATES_HELPER), on ? u"on"_s : u"off"_s});
    }

    bool checkDaily() const
    {
        return m_group.readEntry("CheckDaily", false);
    }

    // The user's key is read by the daily check of the session; the
    // system's part, apt's daily refresh of the package lists, is switched
    // by the same helper as the security updates (ADR-0455).
    void setCheckDaily(bool check)
    {
        m_group.writeEntry("CheckDaily", check, KConfig::Notify);
        m_group.sync();
        if (m_helperAvailable) {
            auto process = new QProcess(this);
            connect(process, &QProcess::finished, this, [this, process](int exitCode, QProcess::ExitStatus status) {
                process->deleteLater();
                // 126: the password window was closed, not a failure.
                if ((status != QProcess::NormalExit || exitCode != 0) && exitCode != 126) {
                    setError(i18nc("@info", "The setting could not be changed. Try again."), QString::fromUtf8(process->readAllStandardError()).trimmed());
                    Q_EMIT changed();
                }
            });
            process->start(u"pkexec"_s, {QStringLiteral(AUTO_UPDATES_HELPER), u"check"_s, check ? u"on"_s : u"off"_s});
        }
        Q_EMIT changed();
    }

    bool helperAvailable() const
    {
        return m_helperAvailable;
    }

    bool busy() const
    {
        return m_busy;
    }

    QString error() const
    {
        return m_error;
    }

    QString errorDetails() const
    {
        return m_errorDetails;
    }

    QString errorAction() const
    {
        return m_errorAction;
    }

    QStringList errorParts() const
    {
        return m_errorParts;
    }

Q_SIGNALS:
    void changed();

private:
    void setStage(const QString &stage)
    {
        m_stage = stage;
        if (stage != u"downloading"_s && stage != u"installing"_s) {
            m_progress = -1;
        }
        Q_EMIT changed();
    }

    // Downloads the update at `index` of the list (every one when -1, or
    // when there is only one) and sets it to install at the next restart;
    // then runs `ready`.
    //
    // The update is exactly what apt-get full-upgrade would do (Nightly 3
    // Block 0 item 3): its simulation is the plan, PackageKit gets the ids
    // of exactly the packages the plan installs or upgrades (i386 pairs,
    // new dependencies included), and PackageKit's own simulation of those
    // ids must give the same transaction, package by package, removals
    // included, or nothing is downloaded. Before Nightly 3 every id of
    // GetUpdates went in, including the ones PackageKit lists as removals:
    // it gives them with the candidate version, so UpdatePackages marked
    // them to stay and a required removal turned into "unmet
    // dependencies".
    //
    // One item alone (a Security Update without the Selvara Update, say)
    // is planned the same way with apt-get install of exactly its
    // packages and versions: new dependencies and required removals come
    // in as apt decides them, and the same checks apply.
    //
    // Every source (Debian, its security updates, backports, ours) is
    // downloaded again first, each time (22 Nov): the plan was worked out
    // from the lists on disk, and with Debian's from before its 13.8 point
    // release next to ours from after it, apt kept our KWin plugins back
    // (they need the KWin of 13.8) and the update failed with "unmet
    // dependencies" or went in without them. A refresh that fails stops
    // with its own message; a plan that does not work out is made once
    // more after a second refresh before the page says so.
    void prepare(int index, const std::function<void()> &done, bool installRightAway = false)
    {
        if (m_stage != u"idle"_s || m_live || index >= m_itemSpecs.size()) {
            return;
        }
        // The item is found again by its kind in the list made after the
        // refresh: its packages and versions may have changed.
        const QString kind = index >= 0 ? m_items.at(index).toMap().value(u"kind"_s).toString() : QString();
        clearError();
        setStage(installRightAway ? u"installplan"_s : u"downloading"_s);
        m_planRetried = false;
        m_replan = [this, kind, done, installRightAway] {
            refreshAll(true, [this, kind, done, installRightAway] {
                countUpdates([this, kind, done, installRightAway] {
                    planUpdate(kind, done, installRightAway);
                });
            });
        };
        m_replan();
    }

    // Every source downloaded again, then `then`. Through the updates
    // helper (apt-get update, no password for the person at the computer):
    // PackageKit's refresh ends well when a server does not answer and
    // keeps that source's old list, so a refresh that "worked" could leave
    // Debian's lists from before a point release next to ours from after
    // it. A source that did not answer stops here with its name; nothing
    // is installed from lists that could not be brought up to date.
    void refreshAll(bool beforeUpdate, const std::function<void()> &then)
    {
        if (!m_helperAvailable) {
            refreshWithPackageKit(beforeUpdate, then);
            return;
        }
        auto process = new QProcess(this);
        process->setProcessChannelMode(QProcess::MergedChannels);
        connect(process, &QProcess::finished, this, [this, process, beforeUpdate, then](int exitCode, QProcess::ExitStatus status) {
            process->deleteLater();
            const QString output = QString::fromUtf8(process->readAllStandardOutput()).trimmed();
            if (status == QProcess::NormalExit && exitCode == 0) {
                then();
                return;
            }
            const QString details = u"apt-get update:\n"_s + output;
            if (status == QProcess::NormalExit && (exitCode == 126 || exitCode == 127)) {
                // The password window was closed, or the person is not allowed.
                fail(messageFor(Failure::NotAllowed, beforeUpdate ? Step::Plan : Step::Check), details, u"retry"_s);
            } else if (status == QProcess::NormalExit && exitCode == 4) {
                fail(i18nc("@info", "The check took too long and was stopped. The connection may be slow. Try again."), details, u"retry"_s);
            } else if (output.contains(u"Could not get lock"_s) || output.contains(u"Unable to acquire"_s)) {
                fail(messageFor(Failure::Busy, Step::Check), details, actionFor(Failure::Busy));
            } else {
                // Only the sources that failed name their server.
                QStringList failed;
                const auto lines = output.split(u'\n');
                for (const QString &line : lines) {
                    if (line.startsWith(u"Err:"_s) || line.contains(u": Failed to fetch "_s)) {
                        failed.append(line);
                    }
                }
                fail(refreshMessage(Failure::Server, failed.join(u'\n'), beforeUpdate), details, actionFor(Failure::Server));
            }
            countUpdates();
        });
        connect(process, &QProcess::errorOccurred, this, [this, process, beforeUpdate, then](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                process->deleteLater();
                refreshWithPackageKit(beforeUpdate, then);
            }
        });
        process->start(u"pkexec"_s, {QStringLiteral(AUTO_UPDATES_HELPER), u"refresh"_s});
    }

    // PackageKit's refresh, where the helper is missing: it cannot tell a
    // server that did not answer (see refreshAll), the plan's checks
    // remain.
    void refreshWithPackageKit(bool beforeUpdate, const std::function<void()> &then)
    {
        Transaction *refresh = Daemon::refreshCache(true);
        auto failure = std::make_shared<TransactionFailure>();
        const QString stage = m_stage;
        auto watchdog = new QTimer(refresh);
        watchdog->setSingleShot(true);
        connect(watchdog, &QTimer::timeout, this, [this, refresh, stage] {
            if (m_stage == stage) {
                refresh->disconnect(this);
                refresh->cancel();
                fail(i18nc("@info", "The check took too long and was stopped. The connection may be slow. Try again."), {}, u"retry"_s);
            }
        });
        watchdog->start(5 * 60 * 1000);
        connect(refresh, &Transaction::errorCode, this, [failure](Transaction::Error error, const QString &details) {
            *failure = {true, error, details};
        });
        connect(refresh, &Transaction::finished, this, [this, failure, watchdog, beforeUpdate, then](Transaction::Exit status) {
            watchdog->stop();
            if (status != Transaction::ExitSuccess || failure->failed) {
                const Failure kind = failureOf(failure->error);
                fail(refreshMessage(kind, failure->details, beforeUpdate), failure->details, actionFor(kind));
                countUpdates();
                return;
            }
            then();
        });
    }

    // A plan that did not work out: made once more after a new refresh,
    // then the message.
    // `parts`: the sentences of what does not fit when already known;
    // `explain`: apt-get arguments whose simulation names them (the parts
    // apt kept back, say). Without either they are read from `details`.
    void planFailed(const QString &message, const QString &details, const QString &action, const QStringList &parts = {}, const QStringList &explain = {})
    {
        if (!m_planRetried && m_replan) {
            m_planRetried = true;
            m_replan();
            return;
        }
        const auto show = [this, message, details, action](QStringList found, const QString &more) {
            if (found.isEmpty()) {
                found.append(i18nc("@info", "The update service did not say which parts don't fit. The full report is under Show Details."));
            }
            fail(message, more.isEmpty() ? details : details + u"\n\n"_s + more, action);
            m_errorParts = found;
            Q_EMIT changed();
        };
        if (!parts.isEmpty() || explain.isEmpty()) {
            show(parts.isEmpty() ? explainParts(details) : parts, {});
            return;
        }
        auto process = new QProcess(this);
        QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
        environment.insert(u"LC_ALL"_s, u"C"_s);
        process->setProcessEnvironment(environment);
        process->setProcessChannelMode(QProcess::MergedChannels);
        connect(process, &QProcess::finished, this, [process, explain, show] {
            process->deleteLater();
            const QString output = QString::fromUtf8(process->readAllStandardOutput()).trimmed();
            show(explainParts(output), u"apt-get "_s + explain.join(u' ') + u":\n"_s + output);
        });
        connect(process, &QProcess::errorOccurred, this, [process, show](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                process->deleteLater();
                show({}, {});
            }
        });
        process->start(u"apt-get"_s, explain);
    }

    void planUpdate(const QString &kind, const std::function<void()> &done, bool installRightAway)
    {
        int index = -1;
        if (!kind.isEmpty()) {
            for (int i = 0; i < m_items.size(); ++i) {
                if (m_items.at(i).toMap().value(u"kind"_s).toString() == kind) {
                    index = i;
                    break;
                }
            }
        }
        if (m_items.isEmpty() || (!kind.isEmpty() && index < 0)) {
            // Nothing of it left after the refresh: the page shows the new
            // list.
            m_installRightAway = false;
            setStage(u"idle"_s);
            return;
        }
        m_installRightAway = installRightAway;
        m_installIndex = qMax(index, 0);
        QStringList arguments{u"-s"_s, u"-q"_s, u"full-upgrade"_s};
        QString title = i18nc("@info the name of an update when several are installed together", "System updates");
        // A Security Update alone may leave parts of @DISTRO_NAME@ for later;
        // every other plan takes all of them or none.
        bool wholeSystem = true;
        if (index >= 0 || m_itemSpecs.size() == 1) {
            const int chosen = qMax(index, 0);
            title = m_items.at(chosen).toMap().value(u"title"_s).toString();
            if (m_itemSpecs.size() > 1) {
                arguments = QStringList{u"-s"_s, u"-q"_s, u"install"_s} + m_itemSpecs.at(chosen);
                wholeSystem = kind != u"security"_s && kind != u"other"_s;
            }
        }
        m_installTitle = title;
        const auto ready = [this, title, done] {
            m_group.writeEntry("PreparedTitle", title);
            m_group.sync();
            done();
        };
        const QString native = nativeArchitecture();
        auto process = new QProcess(this);
        QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
        environment.insert(u"LC_ALL"_s, u"C"_s);
        process->setProcessEnvironment(environment);
        process->setProcessChannelMode(QProcess::MergedChannels);
        connect(process, &QProcess::finished, this, [this, process, native, ready, wholeSystem](int exitCode, QProcess::ExitStatus status) {
            process->deleteLater();
            const QString output = QString::fromUtf8(process->readAllStandardOutput());
            const Plan plan = parsePlan(output, status == QProcess::NormalExit ? exitCode : -1, native);
            const QString details = u"apt-get "_s + process->arguments().join(u' ') + u":\n"_s + output.trimmed();
            if (plan.failed) {
                if (plan.failure == Failure::Busy) {
                    fail(messageFor(plan.failure, Step::Plan), details, actionFor(plan.failure));
                } else {
                    planFailed(messageFor(plan.failure, Step::Plan), details, actionFor(plan.failure));
                }
                return;
            }
            QStringList removedOwn;
            for (const QString &key : plan.removals) {
                if (isOwnPackage(key)) {
                    removedOwn.append(i18nc("@item %1 is a part of the system", "%1 would be removed.", key));
                }
            }
            if (!removedOwn.isEmpty()) {
                removedOwn.sort();
                planFailed(messageFor(Failure::RemovesOwn, Step::Plan), details, actionFor(Failure::RemovesOwn), removedOwn);
                return;
            }
            // All parts of @DISTRO_NAME@ move together or none does: a part
            // kept back would leave the system half on the new version (the
            // KWin plugins of 2.2.1 next to Debian lists from before 13.8).
            // PackageKit's GetUpdates does not list them (checked with
            // PackageKit 1.3.1), apt's plan does.
            QSet<QString> keptOwn;
            for (const QString &key : plan.keptBack) {
                if (isOwnPackage(key)) {
                    keptOwn.insert(key);
                }
            }
            if (wholeSystem && !keptOwn.isEmpty()) {
                QStringList kept(keptOwn.cbegin(), keptOwn.cend());
                kept.sort();
                planFailed(messageFor(Failure::Conflict, Step::Plan),
                           u"Kept back by apt: "_s + kept.join(u' ') + u"\n\n"_s + details,
                           actionFor(Failure::Conflict),
                           {},
                           QStringList{u"-s"_s, u"-q"_s, u"install"_s} + kept);
                return;
            }
            if (plan.installs.isEmpty() && plan.removals.isEmpty()) {
                // Nothing left to install: the count was out of date.
                m_installRightAway = false;
                setStage(u"idle"_s);
                countUpdates();
                return;
            }
            listIds(plan, native, ready);
        });
        connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                process->deleteLater();
                fail(messageFor(Failure::Other, Step::Plan), process->errorString(), u"retry"_s);
            }
        });
        process->start(u"apt-get"_s, arguments);
    }

    // The PackageKit id of every package the plan installs or upgrades.
    void listIds(const Plan &plan, const QString &native, const std::function<void()> &ready)
    {
        auto known = std::make_shared<QHash<QString, QString>>();
        Transaction *list = Daemon::getUpdates();
        connect(list, &Transaction::package, this, [known, native](Transaction::Info encoded, const QString &id) {
            // PackageKit 1.3 puts the severity of an update in the high 16
            // bits (pk-transaction.c), and also lists the removals here, with
            // the candidate version: never an id to update.
            const auto info = Transaction::Info(uint(encoded) & 0xFFFF);
            if (info != Transaction::InfoBlocked && info != Transaction::InfoRemove && info != Transaction::InfoObsolete) {
                known->insert(keyOfId(id, native), id);
            }
        });
        auto listFailure = std::make_shared<TransactionFailure>();
        connect(list, &Transaction::errorCode, this, [listFailure](Transaction::Error error, const QString &details) {
            *listFailure = {true, error, details};
        });
        connect(list, &Transaction::finished, this, [this, known, plan, native, ready, listFailure](Transaction::Exit status) {
            if (status != Transaction::ExitSuccess) {
                const Failure kind = failureOf(listFailure->error);
                fail(messageFor(kind, Step::Plan), listFailure->details, actionFor(kind));
                return;
            }
            QStringList ids;
            QSet<QString> missing;
            for (auto it = plan.installs.cbegin(); it != plan.installs.cend(); ++it) {
                const QString id = known->value(it.key());
                if (id.isEmpty() || id.section(u';', 1, 1) != it.value()) {
                    missing.insert(it.key() + u'=' + it.value());
                } else {
                    ids.append(id);
                }
            }
            if (!missing.isEmpty() || ids.isEmpty()) {
                QStringList notOffered;
                for (const QString &spec : std::as_const(missing)) {
                    notOffered.append(i18nc("@item %1 a part of the system, %2 its version", "%1 version %2 is not offered by the update service yet.",
                                            spec.section(u'=', 0, 0), spec.section(u'=', 1)));
                }
                notOffered.sort();
                planFailed(messageFor(Failure::Other, Step::Plan),
                           u"Not offered by PackageKit's GetUpdates: "_s + sortedList(missing) + u"\n\n"_s + u"apt-get -s full-upgrade:\n"_s + plan.output.trimmed(),
                           u"retry"_s,
                           notOffered);
                return;
            }
            ids.sort();
            simulate(ids, plan, native, ready);
        });
    }

    // PackageKit's simulation of the ids, nothing changed: the same
    // transaction as the plan, and never an update that takes away a part
    // of @DISTRO_NAME@ (Nightly 2.2.1, ADR-0711).
    void simulate(const QStringList &ids, const Plan &plan, const QString &native, const std::function<void()> &ready)
    {
        auto installs = std::make_shared<QSet<QString>>();
        auto removals = std::make_shared<QSet<QString>>();
        Transaction *simulate = Daemon::updatePackages(ids, Transaction::TransactionFlagOnlyTrusted | Transaction::TransactionFlagSimulate);
        connect(simulate, &Transaction::package, this, [installs, removals, native](Transaction::Info info, const QString &id) {
            switch (info) {
            case Transaction::InfoRemoving:
            case Transaction::InfoObsoleting:
                removals->insert(keyOfId(id, native));
                break;
            case Transaction::InfoInstalling:
            case Transaction::InfoUpdating:
            case Transaction::InfoDowngrading:
            case Transaction::InfoReinstalling:
                installs->insert(keyOfId(id, native));
                break;
            default:
                break;
            }
        });
        auto simulateFailure = std::make_shared<TransactionFailure>();
        connect(simulate, &Transaction::errorCode, this, [simulateFailure](Transaction::Error error, const QString &details) {
            *simulateFailure = {true, error, details};
        });
        connect(simulate, &Transaction::finished, this, [this, ids, plan, ready, installs, removals, simulateFailure](Transaction::Exit status) {
            if (status != Transaction::ExitSuccess) {
                const Failure kind = failureOf(simulateFailure->error);
                if (kind == Failure::Conflict || kind == Failure::Other) {
                    // PackageKit's report can list nothing (22 Nov: "unmet
                    // dependencies:" and an empty list): apt names the parts.
                    QStringList explain{u"-s"_s, u"-q"_s, u"install"_s};
                    for (auto it = plan.installs.cbegin(); it != plan.installs.cend(); ++it) {
                        explain.append(it.key() + u'=' + it.value());
                    }
                    QStringList parts = explainParts(simulateFailure->details);
                    planFailed(messageFor(kind, Step::Plan), simulateFailure->details, actionFor(kind), parts, parts.isEmpty() ? explain : QStringList{});
                } else {
                    fail(messageFor(kind, Step::Plan), simulateFailure->details, actionFor(kind));
                }
                return;
            }
            for (const QString &key : std::as_const(*removals)) {
                if (isOwnPackage(key)) {
                    QStringList removedOwn;
                    for (const QString &k : std::as_const(*removals)) {
                        if (isOwnPackage(k)) {
                            removedOwn.append(i18nc("@item %1 is a part of the system", "%1 would be removed.", k));
                        }
                    }
                    removedOwn.sort();
                    planFailed(messageFor(Failure::RemovesOwn, Step::Plan), u"PackageKit would remove: "_s + sortedList(*removals), actionFor(Failure::RemovesOwn), removedOwn);
                    return;
                }
            }
            const QSet<QString> planInstalls(plan.installs.keyBegin(), plan.installs.keyEnd());
            if (*installs != planInstalls || *removals != plan.removals) {
                QStringList lines;
                lines << u"PackageKit and apt-get full-upgrade do not agree; nothing was downloaded."_s
                      << u"Only PackageKit installs: "_s + sortedList(*installs - planInstalls) << u"Only apt installs: "_s + sortedList(planInstalls - *installs)
                      << u"Only PackageKit removes: "_s + sortedList(*removals - plan.removals) << u"Only apt removes: "_s + sortedList(plan.removals - *removals);
                planFailed(messageFor(Failure::Other, Step::Plan), lines.join(u'\n'), u"retry"_s);
                return;
            }
            if (m_installRightAway) {
                beginInstall(ids, plan);
            } else {
                download(ids, ready);
            }
        });
    }

    // The Ring and the installation in the running session (InstallNow).
    void beginInstall(const QStringList &ids, const Plan &plan)
    {
        m_installRightAway = false;
        const QStringList names(plan.installs.keyBegin(), plan.installs.keyEnd());
        QString why;
        m_installRestart = UpdateClassify::needsRestart(m_itemEntries.value(m_installIndex), names, UpdateClassify::HeldStack::fromPref(heldStackPref), ownRestartNames, &why);
        m_installRestartWhy = why;
        m_install->start(ids, i18nc("@info the note of a Ring made before an update, %1 is the name of the update", "Before %1", m_installTitle));
    }

    // InstallNow reports the Ring, the progress and the end on the page.
    void setupInstallNow()
    {
        m_install = new InstallNow(this);
        connect(m_install, &InstallNow::stageChanged, this, [this](const QString &stage) {
            setStage(stage == u"ring"_s ? u"installring"_s : u"installing"_s);
        });
        connect(m_install, &InstallNow::progress, this, [this](int percent) {
            m_progress = percent;
            Q_EMIT changed();
        });
        connect(m_install, &InstallNow::ringFailed, this, [this](const QString &details) {
            fail(i18nc("@info",
                       "Nothing was changed: a Ring could not be made before the update. Try again; if it keeps failing, restart the computer and check again."),
                 details,
                 u"retry"_s);
        });
        connect(m_install, &InstallNow::failed, this, [this](Transaction::Error error, const QString &details, bool changed) {
            if (changed) {
                fail(i18nc("@info",
                           "The update stopped before it was finished. Restart the computer and check for updates again. If something doesn't work, you can go back to the Ring made before the update."),
                     details,
                     u"retry"_s);
            } else {
                fail(messageFor(failureOf(error), Step::Install), details, actionFor(failureOf(error)));
            }
        });
        connect(m_install, &InstallNow::finished, this, [this](bool restartHint) {
            recordHistory(m_installTitle);
            if (m_installRestart || restartHint) {
                m_group.writeEntry("RestartDueBoot", bootId());
                m_group.writeEntry("RestartDueTitle", m_installTitle);
                m_group.sync();
            }
            clearError();
            setStage(u"idle"_s);
            countUpdates();
        });
    }

    void recordHistory(const QString &name)
    {
        QStringList history = m_group.readEntry("History", QStringList());
        history.prepend(name + u'\t' + QLocale().toString(QDate::currentDate(), QLocale::ShortFormat));
        m_group.writeEntry("History", history.mid(0, 10));
        m_group.sync();
    }

    // Changes with every start of the computer: what "a restart is due"
    // is measured against.
    static QString bootId()
    {
        return readValue(u"/proc/sys/kernel/random/boot_id"_s, QString()).trimmed();
    }

    void download(const QStringList &ids, const std::function<void()> &ready)
    {
        Transaction *download = Daemon::updatePackages(ids, Transaction::TransactionFlagOnlyTrusted | Transaction::TransactionFlagOnlyDownload);
        connect(download, &Transaction::percentageChanged, this, [this, download] {
            const uint percent = download->percentage();
            m_progress = percent > 100 ? -1 : int(percent);
            Q_EMIT changed();
        });
        auto downloadFailure = std::make_shared<TransactionFailure>();
        connect(download, &Transaction::errorCode, this, [downloadFailure](Transaction::Error error, const QString &details) {
            *downloadFailure = {true, error, details};
        });
        connect(download, &Transaction::finished, this, [this, ready, downloadFailure](Transaction::Exit status) {
            if (status != Transaction::ExitSuccess) {
                const Failure kind = failureOf(downloadFailure->error);
                fail(messageFor(kind, Step::Download), downloadFailure->details, actionFor(kind));
                return;
            }
            auto watcher = new QDBusPendingCallWatcher(Daemon::global()->offline()->trigger(PackageKit::Offline::ActionReboot), this);
            connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, ready](QDBusPendingCallWatcher *call) {
                call->deleteLater();
                if (call->isError()) {
                    fail(i18nc("@info",
                               "The update could not be set up for the next restart. Nothing was changed. Try again; if it keeps failing, restart the computer and "
                               "check again."),
                         call->error().message(),
                         u"retry"_s);
                    return;
                }
                ready();
            });
        });
    }

    void setError(const QString &message, const QString &details = {}, const QString &action = {})
    {
        m_errorParts.clear();
        m_error = message;
        m_errorDetails = details.trimmed();
        m_errorAction = action;
    }

    void clearError()
    {
        m_error.clear();
        m_errorDetails.clear();
        m_errorAction.clear();
        m_errorParts.clear();
    }

    void fail(const QString &message, const QString &details = {}, const QString &action = {})
    {
        m_installRightAway = false;
        setError(message, details, action);
        setStage(u"idle"_s);
    }

    // What is waiting, from the lists already on disk (nothing is
    // downloaded): the full-upgrade simulation, the source package and size
    // of each package, then the update kinds (updateclassify).
    // `then` runs once the list is made from the new data.
    void countUpdates(const std::function<void()> &then = {})
    {
        const QString native = nativeArchitecture();
        auto process = new QProcess(this);
        QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
        environment.insert(u"LC_ALL"_s, u"C"_s);
        process->setProcessEnvironment(environment);
        process->setProcessChannelMode(QProcess::MergedChannels);
        connect(process, &QProcess::finished, this, [this, process, native, then] {
            process->deleteLater();
            const QList<UpdateClassify::Entry> entries = parseEntries(QString::fromUtf8(process->readAllStandardOutput()));
            if (entries.isEmpty()) {
                showItems({}, native, then);
                return;
            }
            describe(entries, native, then);
        });
        connect(process, &QProcess::errorOccurred, this, [this, process, native, then](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                process->deleteLater();
                showItems({}, native, then);
            }
        });
        process->start(u"apt-get"_s, {u"-s"_s, u"-q"_s, u"full-upgrade"_s});
    }

    // The source package and download size of each entry (apt-cache show).
    void describe(const QList<UpdateClassify::Entry> &entries, const QString &native, const std::function<void()> &then)
    {
        QStringList specs;
        for (const auto &entry : entries) {
            specs.append(specOf(entry, native));
        }
        auto process = new QProcess(this);
        QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
        environment.insert(u"LC_ALL"_s, u"C"_s);
        process->setProcessEnvironment(environment);
        connect(process, &QProcess::finished, this, [this, process, entries, native, then] {
            process->deleteLater();
            QHash<QString, QPair<QString, qint64>> known;
            const auto stanzas = QString::fromUtf8(process->readAllStandardOutput()).split(u"\n\n"_s, Qt::SkipEmptyParts);
            for (const QString &stanza : stanzas) {
                QString name, arch, version, source;
                qint64 size = 0;
                for (const QString &line : stanza.split(u'\n')) {
                    if (line.startsWith(u"Package: "_s)) {
                        name = line.mid(9).trimmed();
                    } else if (line.startsWith(u"Architecture: "_s)) {
                        arch = line.mid(14).trimmed();
                    } else if (line.startsWith(u"Version: "_s)) {
                        version = line.mid(9).trimmed();
                    } else if (line.startsWith(u"Source: "_s)) {
                        source = line.mid(8).section(u' ', 0, 0).trimmed();
                    } else if (line.startsWith(u"Size: "_s)) {
                        size = line.mid(6).trimmed().toLongLong();
                    }
                }
                known.insert(keyOf(name, arch, native) + u'=' + version, {source.isEmpty() ? name : source, size});
            }
            QList<UpdateClassify::Entry> described = entries;
            for (auto &entry : described) {
                const auto info = known.value(specOf(entry, native));
                entry.source = info.first.isEmpty() ? entry.name : info.first;
                entry.size = info.second;
            }
            showItems(described, native, then);
        });
        connect(process, &QProcess::errorOccurred, this, [this, process, entries, native, then](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                process->deleteLater();
                showItems(entries, native, then);
            }
        });
        process->start(u"apt-cache"_s, QStringList{u"show"_s} + specs);
    }

    void showItems(const QList<UpdateClassify::Entry> &entries, const QString &native, const std::function<void()> &then = {})
    {
        UpdateClassify::Context context;
        // The held stack as installed: its Debian updates go with ours or
        // not at all (ADR-0722).
        context.held = UpdateClassify::HeldStack::fromPref(heldStackPref);
        context.installedLabel = readOsVersion();
        context.candidateLabel = readValue(pendingReleaseFile, u"Label="_s);
        context.today = QDate::currentDate();
        const UpdateClassify::Result result = UpdateClassify::classify(entries, context);
        // The short notes in the user's language, else in English.
        const QString language = QLocale().name().section(u'_', 0, 0);
        QString notes = readValue(pendingReleaseFile, u"Notes["_s + language + u"]="_s);
        if (notes.isEmpty()) {
            notes = readValue(pendingReleaseFile, u"Notes="_s);
        }
        const KFormat format;
        m_items.clear();
        m_itemSpecs.clear();
        m_itemEntries.clear();
        int count = 0;
        for (const auto &item : result.items) {
            QVariantMap map;
            QStringList packages, specs;
            for (const auto &entry : item.entries) {
                const QString name = keyOf(entry.name, entry.arch, native);
                packages.append(entry.installedVersion.isEmpty() ? i18nc("@item %1 package name, %2 version", "%1 %2 (new)", name, entry.candidateVersion)
                                                                 : i18nc("@item %1 package name, %2 old version, %3 new version", "%1 %2 → %3", name, entry.installedVersion, entry.candidateVersion));
                specs.append(specOf(entry, native));
            }
            packages.sort();
            count += item.entries.size();
            switch (item.kind) {
            case UpdateClassify::Kind::SelvaraUpdate:
            case UpdateClassify::Kind::QuickFix: {
                const bool update = item.kind == UpdateClassify::Kind::SelvaraUpdate;
                map[u"kind"_s] = update ? u"update"_s : u"quickfix"_s;
                map[u"kindName"_s] = update ? i18nc("@label kind of update", "@DISTRO_BRAND@ Update") : i18nc("@label kind of update", "@DISTRO_BRAND@ Quick Fix");
                if (item.driver == UpdateClassify::Driver::Graphics) {
                    map[u"title"_s] = i18nc("@title an update of the Nvidia driver", "Graphics Driver Update");
                } else if (item.driver == UpdateClassify::Driver::HardwareSupport) {
                    map[u"title"_s] = i18nc("@title an update of the graphics and hardware support", "Graphics and hardware support update");
                } else if (!item.releaseLabel.isEmpty()) {
                    map[u"title"_s] = QString(u"@DISTRO_NAME@ "_s + item.releaseLabel);
                } else {
                    map[u"title"_s] = i18nc("@title", "@DISTRO_BRAND@ Quick Fix");
                }
                map[u"notes"_s] = !item.releaseLabel.isEmpty() && item.releaseLabel == context.candidateLabel && !notes.isEmpty()
                    ? notes
                    : i18nc("@info", "Fixes and improvements for @DISTRO_NAME@, tested together.");
                break;
            }
            case UpdateClassify::Kind::SecurityUpdate:
                map[u"kind"_s] = u"security"_s;
                map[u"kindName"_s] = i18nc("@label kind of update", "Security Update");
                map[u"title"_s] = i18nc("@title %1 is a day and month", "Security Update %1", QLocale().toString(context.today, u"d MMM"_s));
                map[u"notes"_s] = i18nc("@info", "Security and reliability fixes from Debian for the parts of the system outside the tested base.");
                break;
            case UpdateClassify::Kind::ThirdParty:
                map[u"kind"_s] = u"other"_s;
                map[u"kindName"_s] = i18nc("@label kind of update", "Other Updates");
                map[u"title"_s] = i18nc("@title", "Updates from other sources");
                map[u"notes"_s] = i18nc("@info", "Updates for software you added from sources outside @DISTRO_NAME@ and Debian.");
                break;
            }
            map[u"size"_s] = item.size > 0 ? format.formatByteSize(double(item.size)) : QString();
            map[u"packages"_s] = packages;
            map[u"ring"_s] = item.createsRing;
            m_items.append(map);
            m_itemSpecs.append(specs);
            m_itemEntries.append(item.entries);
        }
        m_available = count;
        if (m_stage == u"checking"_s) {
            setStage(u"idle"_s);
        } else {
            Q_EMIT changed();
        }
        if (then) {
            then();
        }
    }

    static QString readOsVersion()
    {
        QString version = readValue(u"/etc/os-release"_s, u"VERSION="_s);
        if (version.isEmpty()) {
            version = readValue(u"/usr/lib/os-release"_s, u"VERSION="_s);
        }
        if (version.size() >= 2 && version.startsWith(u'"') && version.endsWith(u'"')) {
            version = version.mid(1, version.size() - 2);
        }
        return version;
    }

    void readForeignRepos()
    {
        m_foreignRepos.clear();
        for (const ForeignRepo &repo : findForeignRepos()) {
            m_foreignRepos.append(QVariantMap{{u"file"_s, repo.file}, {u"suite"_s, repo.suite}, {u"host"_s, repo.host}, {u"system"_s, repo.system}});
        }
    }

    void readResult()
    {
        const QString result = readValue(resultFile, u"Result="_s);
        const QString time = readValue(resultFile, u"Time="_s);
        // The update history: the name of each update installed at a
        // restart, as the page named it when it was set up.
        if (result == u"installed"_s && !time.isEmpty() && time != m_group.readEntry("HistorySeen", QString())) {
            QStringList history = m_group.readEntry("History", QStringList());
            // An update set up before Nightly 3 has no name: the system's own
            // name after it is the closest.
            QString name = m_group.readEntry("PreparedTitle", QString());
            if (name.isEmpty() && !readOsVersion().isEmpty()) {
                name = u"@DISTRO_NAME@ "_s + readOsVersion();
            }
            const QDateTime when = QDateTime::fromSecsSinceEpoch(time.toLongLong());
            history.prepend((name.isEmpty() ? i18nc("@info the name of an update when several are installed together", "System updates") : name) + u'\t'
                            + QLocale().toString(when.date(), QLocale::ShortFormat));
            m_group.writeEntry("History", history.mid(0, 10));
            m_group.writeEntry("HistorySeen", time);
            m_group.sync();
        }
        if ((result == u"rolled-back"_s || result == u"failed"_s || result == u"no-ring"_s) && time != m_group.readEntry("FailureSeen", QString())) {
            m_lastFailure = result;
        }
    }

    // "<channel> current|next behind|level" per line; nothing is downloaded.
    void readChannels()
    {
        if (!QFileInfo(QStringLiteral(CHANNEL_HELPER)).isExecutable()) {
            return;
        }
        auto process = new QProcess(this);
        connect(process, &QProcess::finished, this, [this, process](int exitCode) {
            process->deleteLater();
            if (exitCode != 0) {
                return;
            }
            QString channel;
            QStringList channels;
            bool behind = false;
            const auto lines = QString::fromUtf8(process->readAllStandardOutput()).split(u'\n', Qt::SkipEmptyParts);
            for (const QString &line : lines) {
                const QStringList fields = line.simplified().split(u' ');
                if (fields.size() != 3) {
                    continue;
                }
                channels.append(fields.at(0));
                if (fields.at(1) == u"current"_s) {
                    channel = fields.at(0);
                    behind = fields.at(2) == u"behind"_s;
                }
            }
            m_channel = channel;
            m_channels = channels;
            m_channelBehind = behind;
            Q_EMIT changed();
        });
        process->start(QStringLiteral(CHANNEL_HELPER), {u"list"_s});
    }

    void readStatus()
    {
        if (!m_helperAvailable) {
            m_autoSecurity = m_group.readEntry("AutoSecurity", true);
            return;
        }
        QProcess status;
        status.start(QStringLiteral(AUTO_UPDATES_HELPER), {u"status"_s});
        status.waitForFinished(5000);
        m_autoSecurity = status.readAllStandardOutput().trimmed() == "on";
    }

    KConfigGroup m_group;
    bool m_helperAvailable = false;
    bool m_live = false;
    bool m_autoSecurity = true;
    bool m_busy = false;
    QString m_error;
    QString m_errorDetails;
    QString m_errorAction;
    QStringList m_errorParts;
    int m_available = -1;
    QVariantList m_items;
    QList<QStringList> m_itemSpecs;
    QList<QList<UpdateClassify::Entry>> m_itemEntries;
    InstallNow *m_install = nullptr;
    bool m_installRightAway = false;
    // The refresh and plan of the update being set up, and whether it was
    // already made a second time.
    std::function<void()> m_replan;
    bool m_planRetried = false;
    int m_installIndex = 0;
    QString m_installTitle;
    bool m_installRestart = false;
    QString m_installRestartWhy;
    QVariantList m_foreignRepos;
    QString m_stage = u"idle"_s;
    int m_progress = -1;
    QString m_lastFailure;
    QString m_channel;
    QStringList m_channels;
    bool m_channelBehind = false;
};

K_PLUGIN_CLASS_WITH_JSON(UpdatesModule, "kcm_@DISTRO_ID@_updates.json")

#include "updatesmodule.moc"
