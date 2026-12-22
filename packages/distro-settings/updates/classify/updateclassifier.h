// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Sorts the pending system updates into what Settings > Software Update
// shows (directive Nightly 3, Block 0 items 7 and 10; ADR-0711). Pure
// logic: no D-Bus, no PackageKit, no UI. The rules are in
// docs/update-classification.md.
#pragma once

#include <QDate>
#include <QList>
#include <QRegularExpression>
#include <QString>
#include <QStringList>

namespace UpdateClassify
{

// Where the candidate version of a package comes from.
enum class Origin {
    Selvara, // our own repository (updates.<domain>)
    Debian, // Debian's main archive, updates and backports
    DebianSecurity, // security.debian.org
    Other, // any other repository (Steam, a vendor, a PPA)
};

// One pending update, as read from apt or PackageKit.
struct Entry {
    QString name; // binary package name
    QString arch; // "amd64", "i386", "all"
    QString source; // source package name; empty when unknown
    QString installedVersion;
    QString candidateVersion;
    Origin origin = Origin::Debian;
    qint64 size = 0; // bytes to download
};

enum class Kind {
    SelvaraUpdate, // a numbered release: "Canopy Beta 1 Nightly 3"
    QuickFix, // a point release or an urgent fix of our own packages
    SecurityUpdate, // every Debian update outside the held stack
    ThirdParty, // updates from other repositories
};

enum class Driver {
    None,
    Graphics, // Nvidia driver ("Graphics Driver Update")
    HardwareSupport, // kernel, Mesa, firmware ("Graphics and hardware support update")
};

// "Canopy Beta 1 Nightly 2.2.1": the part before "Nightly" names the
// release line, the numbers after it order the nightlies.
struct ReleaseId {
    QString line; // "Canopy Beta 1"
    QList<int> number; // {2, 2, 1}; empty when the name has no "Nightly N"
    bool isValid() const { return !line.isEmpty(); }
    // True when this label is a Quick Fix: three or more numbers.
    bool isPointRelease() const { return number.size() >= 3; }
};

ReleaseId parseReleaseLabel(const QString &label);
// Negative, zero or positive like strcmp, for two labels of the same line.
// Different lines get a stable order only; classify() orders lines with
// Context::lineOrder.
int compareReleases(const ReleaseId &a, const ReleaseId &b);

struct Item {
    Kind kind = Kind::SecurityUpdate;
    Driver driver = Driver::None;
    QString title; // English; Settings passes it through i18n
    QString releaseLabel; // the full release name, for Update and Quick Fix
    QList<Entry> entries;
    qint64 size = 0;
    bool createsRing = true; // every item that touches packages
};

struct Result {
    QList<Item> items; // in this order: Update, Quick Fix, Security, third party
    QList<Entry> heldBack; // Debian updates inside the held stack with none of ours moving: not offered
    QStringList notes; // anything unexpected, for the log
};

// The held stack: source (or binary) names and fnmatch-style patterns, the
// format of packages/distro-base/apt/held-stack.list.
class HeldStack
{
public:
    HeldStack() = default;
    explicit HeldStack(const QStringList &patterns);
    static HeldStack fromFile(const QString &path);
    static HeldStack fromText(const QString &text);
    // The apt preferences the base package installs (one "Package:
    // src:<name>:any" stanza per held source): what is on a running system.
    static HeldStack fromPref(const QString &path);
    static HeldStack fromPrefText(const QString &text);
    bool matches(const Entry &entry) const;
    bool isEmpty() const { return m_patterns.isEmpty(); }

private:
    QList<QRegularExpression> m_patterns;
};

struct Context {
    HeldStack held;
    QString installedLabel; // os-release VERSION: "Canopy Beta 1 Nightly 2.2.1"
    QString candidateLabel; // the pending release, empty when there is none
    QStringList lineOrder; // known release lines, oldest first
    QDate today;
};

// True for the Nvidia driver packages and for kernel, Mesa and firmware.
Driver driverOf(const Entry &entry);

Result classify(const QList<Entry> &entries, const Context &context);

// Whether installing these packages in the running session needs a restart
// (Block 0 item 7: a Quick Fix or Security Update installs right away and
// asks for a restart only when a package needs it). It does when an entry
// belongs to the held stack (kernel, KWin, Qt, KDE Frameworks, Mesa,
// PipeWire, portals: what the running session has loaded), when `names`
// holds a kernel image or one of `ownRestartNames` (the shell and the KWin
// plugins of ours, bare package names). `why` gets the first reason found.
bool needsRestart(const QList<Entry> &entries, const QStringList &names, const HeldStack &held, const QStringList &ownRestartNames, QString *why = nullptr);

QString kindName(Kind kind);

} // namespace UpdateClassify
