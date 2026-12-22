// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later

#include "updateclassifier.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTest>

using namespace UpdateClassify;

class UpdateClassifierTest : public QObject
{
    Q_OBJECT

private:
    static Origin originFrom(const QString &s)
    {
        if (s == QLatin1String("selvara")) {
            return Origin::Selvara;
        }
        if (s == QLatin1String("debian-security")) {
            return Origin::DebianSecurity;
        }
        if (s == QLatin1String("other")) {
            return Origin::Other;
        }
        return Origin::Debian;
    }

    // The held list is a copy of packages/distro-base/apt/held-stack.list;
    // heldListInSync() fails when the two drift apart.
    static Context load(const QString &fixture, QList<Entry> *entries)
    {
        QFile file(QStringLiteral(FIXTURE_DIR "/") + fixture);
        if (!file.open(QIODevice::ReadOnly)) {
            qFatal("cannot open fixture %s", qPrintable(fixture));
        }
        const QJsonObject root = QJsonDocument::fromJson(file.readAll()).object();
        Context c;
        c.held = HeldStack::fromFile(QStringLiteral(HELD_STACK_LIST));
        c.installedLabel = root[u"installedLabel"].toString();
        c.candidateLabel = root[u"candidateLabel"].toString();
        c.lineOrder = {QStringLiteral("Canopy Beta 1")};
        c.today = QDate(2026, 11, 21);
        for (const QJsonValue &v : root[u"entries"].toArray()) {
            const QJsonObject o = v.toObject();
            Entry e;
            e.name = o[u"name"].toString();
            e.arch = o[u"arch"].toString();
            e.source = o[u"source"].toString();
            e.installedVersion = o[u"installed"].toString();
            e.candidateVersion = o[u"candidate"].toString();
            e.origin = originFrom(o[u"origin"].toString());
            e.size = o[u"size"].toInteger();
            entries->append(e);
        }
        return c;
    }

private Q_SLOTS:
    void heldListNotEmpty()
    {
        QVERIFY(!HeldStack::fromFile(QStringLiteral(HELD_STACK_LIST)).isEmpty());
        QVERIFY(HeldStack::fromFile(QStringLiteral("/nonexistent")).isEmpty());
    }

    void heldListInSync()
    {
        const QString real = QStringLiteral(HELD_STACK_LIST);
        const QString shipped = QStringLiteral(FIXTURE_DIR "/../../../../../distro-base/apt/held-stack.list");
        if (!QFile::exists(shipped)) {
            QSKIP("the shipped list is not in this source tree");
        }
        QFile a(real), b(shipped);
        QVERIFY(a.open(QIODevice::ReadOnly) && b.open(QIODevice::ReadOnly));
        QCOMPARE(a.readAll(), b.readAll());
    }

    void parseLabels()
    {
        const ReleaseId id = parseReleaseLabel(QStringLiteral("Canopy Beta 1 Nightly 2.2.1"));
        QCOMPARE(id.line, QStringLiteral("Canopy Beta 1"));
        QCOMPARE(id.number, (QList<int>{2, 2, 1}));
        QVERIFY(id.isPointRelease());
        QVERIFY(!parseReleaseLabel(QStringLiteral("Canopy Beta 1 Nightly 3")).isPointRelease());
        QVERIFY(!parseReleaseLabel(QStringLiteral("Canopy Beta 1 Nightly 2.2")).isPointRelease());
        const ReleaseId rel = parseReleaseLabel(QStringLiteral("Canopy 1.0"));
        QCOMPARE(rel.line, QStringLiteral("Canopy 1.0"));
        QVERIFY(rel.number.isEmpty());
    }

    void compareLabels()
    {
        const auto p = [](const char *s) { return parseReleaseLabel(QString::fromLatin1(s)); };
        QVERIFY(compareReleases(p("Canopy Beta 1 Nightly 2.2"), p("Canopy Beta 1 Nightly 2.2.1")) < 0);
        QVERIFY(compareReleases(p("Canopy Beta 1 Nightly 2.2.1"), p("Canopy Beta 1 Nightly 3")) < 0);
        QVERIFY(compareReleases(p("Canopy Beta 1 Nightly 10"), p("Canopy Beta 1 Nightly 9")) > 0);
        QCOMPARE(compareReleases(p("Canopy Beta 1 Nightly 2"), p("Canopy Beta 1 Nightly 2.0")), 0);
    }

    void quickFixFrom22()
    {
        QList<Entry> entries;
        const Context c = load(QStringLiteral("release-2.2-to-2.2.1.json"), &entries);
        const Result r = classify(entries, c);
        QCOMPARE(r.items.size(), 1);
        QCOMPARE(r.items[0].kind, Kind::QuickFix);
        QCOMPARE(r.items[0].driver, Driver::None);
        QCOMPARE(r.items[0].title, QStringLiteral("SelvaraOS Canopy Beta 1 Nightly 2.2.1"));
        QCOMPARE(r.items[0].entries.size(), 5);
        QCOMPARE(r.items[0].size, qint64(61440 + 212992 + 98304 + 131072 + 1048576));
        QVERIFY(r.items[0].createsRing);
        QVERIFY(r.heldBack.isEmpty());
    }

    void securityOutsideHeld()
    {
        QList<Entry> entries;
        const Context c = load(QStringLiteral("security-outside-held.json"), &entries);
        const Result r = classify(entries, c);
        QCOMPARE(r.items.size(), 1);
        QCOMPARE(r.items[0].kind, Kind::SecurityUpdate);
        QCOMPARE(r.items[0].title, QStringLiteral("Security Update 21 Nov"));
        // Both architectures of the library move together in one item.
        QCOMPARE(r.items[0].entries.size(), 4);
        QVERIFY(r.heldBack.isEmpty());
    }

    void newKwinWhileHeld()
    {
        QList<Entry> entries;
        const Context c = load(QStringLiteral("kwin-held.json"), &entries);
        const Result r = classify(entries, c);
        // kwin, Qt and a KDE Framework from Debian stay out; tzdata is the Security Update.
        QCOMPARE(r.heldBack.size(), 4);
        QCOMPARE(r.items.size(), 1);
        QCOMPARE(r.items[0].kind, Kind::SecurityUpdate);
        QCOMPARE(r.items[0].entries.size(), 1);
        QCOMPARE(r.items[0].entries[0].name, QStringLiteral("tzdata"));
    }

    void kwinPointReleaseWithPlugins()
    {
        // A KWin point release moves only in the same item as our plugins
        // built for it (ADR-0722): never in the Security Update, never alone.
        QList<Entry> entries;
        const Context c = load(QStringLiteral("kwin-with-plugins.json"), &entries);
        const Result r = classify(entries, c);
        QVERIFY(r.heldBack.isEmpty());
        QCOMPARE(r.items.size(), 2);
        QCOMPARE(r.items[0].kind, Kind::QuickFix);
        QStringList names;
        for (const Entry &e : r.items[0].entries) {
            names.append(e.name);
        }
        for (const char *name : {"kwin-common", "kwin-data", "kwin-wayland", "kwin-x11", "libkwin6", "selvara-decoration", "selvara-rounded-corners",
                                 "selvara-window-motion", "selvara-base"}) {
            QVERIFY2(names.contains(QLatin1String(name)), name);
        }
        QCOMPARE(r.items[1].kind, Kind::SecurityUpdate);
        QCOMPARE(r.items[1].entries.size(), 1);
        QCOMPARE(r.items[1].entries[0].name, QStringLiteral("tzdata"));
    }

    void heldBySourceNotBinary()
    {
        // "libkwin6" matches no pattern as a binary name; its source "kwin" does.
        const HeldStack held = HeldStack::fromFile(QStringLiteral(HELD_STACK_LIST));
        Entry e;
        e.name = QStringLiteral("libkwin6");
        e.source = QStringLiteral("kwin");
        QVERIFY(held.matches(e));
        e.source = QStringLiteral("curl");
        QVERIFY(!held.matches(e));
        e.name = QStringLiteral("libkf6coreaddons6");
        e.source = QString();
        QVERIFY(!held.matches(e)); // unknown source: binary name only, and kf6-* is a source pattern
    }

    void nvidiaDriverQuickFix()
    {
        QList<Entry> entries;
        const Context c = load(QStringLiteral("nvidia-driver.json"), &entries);
        const Result r = classify(entries, c);
        QCOMPARE(r.items.size(), 1);
        QCOMPARE(r.items[0].kind, Kind::QuickFix);
        QCOMPARE(r.items[0].driver, Driver::Graphics);
        QCOMPARE(r.items[0].title, QStringLiteral("Graphics Driver Update"));
        QCOMPARE(r.items[0].releaseLabel, QStringLiteral("Canopy Beta 1 Nightly 3.0.1"));
    }

    void hardwareSupportWithoutRelease()
    {
        QList<Entry> entries;
        Entry e;
        e.name = QStringLiteral("linux-image-6.12.57+deb13-amd64");
        e.source = QStringLiteral("linux-signed-amd64");
        e.origin = Origin::Selvara;
        entries.append(e);
        e.name = QStringLiteral("linux-firmware");
        e.source = QStringLiteral("firmware-nonfree");
        entries.append(e);
        Context c;
        c.installedLabel = QStringLiteral("Canopy Beta 1 Nightly 3");
        const Result r = classify(entries, c);
        QCOMPARE(r.items.size(), 1);
        QCOMPARE(r.items[0].kind, Kind::QuickFix);
        QCOMPARE(r.items[0].driver, Driver::HardwareSupport);
        QCOMPARE(r.items[0].title, QStringLiteral("Graphics and hardware support update"));
    }

    void nightly3IsAnUpdate()
    {
        QList<Entry> entries;
        const Context c = load(QStringLiteral("mixed-update-3.json"), &entries);
        const Result r = classify(entries, c);
        QCOMPARE(r.items.size(), 3);
        QCOMPARE(r.items[0].kind, Kind::SelvaraUpdate);
        QCOMPARE(r.items[0].driver, Driver::None);
        QCOMPARE(r.items[0].title, QStringLiteral("SelvaraOS Canopy Beta 1 Nightly 3"));
        // The new KWin from our repository is part of the release.
        QCOMPARE(r.items[0].entries.size(), 3);
        QCOMPARE(r.items[1].kind, Kind::SecurityUpdate);
        QCOMPARE(r.items[1].entries.size(), 2); // curl and libc6:i386, not held
        QCOMPARE(r.items[2].kind, Kind::ThirdParty);
        QCOMPARE(r.items[2].entries.size(), 1);
    }

    void noUpdatesNoItems()
    {
        Context c;
        QVERIFY(classify({}, c).items.isEmpty());
    }

    void olderCandidateIsNotARelease()
    {
        QList<Entry> entries;
        Context c = load(QStringLiteral("release-2.2-to-2.2.1.json"), &entries);
        c.installedLabel = QStringLiteral("Canopy Beta 1 Nightly 3");
        const Result r = classify(entries, c);
        // Candidate 2.2.1 is older than 3: our packages are a plain Quick Fix, no release name.
        QCOMPARE(r.items.size(), 1);
        QCOMPARE(r.items[0].kind, Kind::QuickFix);
        QVERIFY(r.items[0].releaseLabel.isEmpty());
    }

    void prefListsHeldSources()
    {
        const HeldStack held = HeldStack::fromPrefText(QStringLiteral(
            "# comment\nPackage: src:kwin:any\nPin: version 4:6.3.6-1\nPin-Priority: 990\n\n"
            "Package: src:qt6-base:any\nPin: version 6.8.2\nPin-Priority: 990\n"));
        Entry kwin;
        kwin.name = QStringLiteral("kwin-wayland");
        kwin.source = QStringLiteral("kwin");
        Entry other;
        other.name = QStringLiteral("curl");
        other.source = QStringLiteral("curl");
        QVERIFY(held.matches(kwin));
        QVERIFY(!held.matches(other));
        QVERIFY(HeldStack::fromPref(QStringLiteral("/nonexistent")).isEmpty());
    }

    void securityNeedsNoRestart()
    {
        const HeldStack held = HeldStack::fromPrefText(QStringLiteral("Package: src:kwin:any\n"));
        Entry curl;
        curl.name = QStringLiteral("curl");
        curl.source = QStringLiteral("curl");
        Entry libc;
        libc.name = QStringLiteral("libc6");
        libc.arch = QStringLiteral("i386");
        libc.source = QStringLiteral("glibc");
        QString why = QStringLiteral("unchanged");
        QVERIFY(!needsRestart({curl, libc}, {QStringLiteral("curl"), QStringLiteral("libc6:i386")}, held, {QStringLiteral("selvara-shell")}, &why));
        QCOMPARE(why, QStringLiteral("unchanged"));
    }

    void restartForKwinKernelAndOwnShell()
    {
        const HeldStack held = HeldStack::fromPrefText(QStringLiteral("Package: src:kwin:any\n"));
        const QStringList own{QStringLiteral("selvara-shell"), QStringLiteral("selvara-decoration")};
        Entry kwin;
        kwin.name = QStringLiteral("kwin-wayland");
        kwin.source = QStringLiteral("kwin");
        QString why;
        QVERIFY(needsRestart({kwin}, {}, held, own, &why));
        QCOMPARE(why, QStringLiteral("kwin"));
        QVERIFY(needsRestart({}, {QStringLiteral("linux-image-6.12.74-amd64")}, held, own, &why));
        QCOMPARE(why, QStringLiteral("linux-image-6.12.74-amd64"));
        QVERIFY(needsRestart({}, {QStringLiteral("curl"), QStringLiteral("selvara-shell")}, held, own, &why));
        QCOMPARE(why, QStringLiteral("selvara-shell"));
        // Settings alone is not on the list: the app restarts by itself.
        QVERIFY(!needsRestart({}, {QStringLiteral("selvara-settings")}, held, own));
    }
};

QTEST_APPLESS_MAIN(UpdateClassifierTest)
#include "updateclassifiertest.moc"
