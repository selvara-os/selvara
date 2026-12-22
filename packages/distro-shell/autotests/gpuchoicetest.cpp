/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "gpuchoice.h"

#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

Q_DECLARE_METATYPE(GpuChoice::Environment)

namespace
{
const QStringList nvidia = {u"__NV_PRIME_RENDER_OFFLOAD=1"_s, u"__GLX_VENDOR_LIBRARY_NAME=nvidia"_s, u"__VK_LAYER_NV_optimus=NVIDIA_only"_s};
const QStringList mesa = {u"DRI_PRIME=pci-0000_01_00_0"_s};

// A display controller under root/bus/pci/devices/slot, as the kernel
// shows it; driver "" for a card no driver runs.
void addCard(const QString &root, const QString &slot, const QString &pciClass, bool boot, const QString &driver)
{
    const QString dir = root + u"/bus/pci/devices/"_s + slot;
    QDir().mkpath(dir);
    auto write = [&dir](const QString &name, const QString &text) {
        QFile file(dir + u'/' + name);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(text.toLatin1() + '\n');
    };
    write(u"class"_s, pciClass);
    write(u"boot_vga"_s, boot ? u"1"_s : u"0"_s);
    if (!driver.isEmpty()) {
        const QString target = root + u"/bus/pci/drivers/"_s + driver;
        QDir().mkpath(target);
        QVERIFY(QFile::link(target, dir + u"/driver"_s));
    }
}
}

// GpuChoice (ADR-0313): which card an application starts on.
class GpuChoiceTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void decide_data()
    {
        QTest::addColumn<GpuChoice::Mode>("mode");
        QTest::addColumn<bool>("listed");
        QTest::addColumn<bool>("prefers");
        QTest::addColumn<QStringList>("dedicated");
        QTest::addColumn<GpuChoice::Environment>("expected");

        using M = GpuChoice::Mode;
        const GpuChoice::Environment none;
        const GpuChoice::Environment onNvidia{nvidia, {}};
        const GpuChoice::Environment offNvidia{{}, {u"__NV_PRIME_RENDER_OFFLOAD"_s, u"__GLX_VENDOR_LIBRARY_NAME"_s, u"__VK_LAYER_NV_optimus"_s}};

        QTest::newRow("one card, performance") << M::HighPerformance << true << true << QStringList() << none;
        QTest::newRow("one card, automatic") << M::Automatic << true << true << QStringList() << none;
        QTest::newRow("automatic, ordinary app") << M::Automatic << false << false << nvidia << none;
        QTest::newRow("automatic, on our list") << M::Automatic << true << false << nvidia << onNvidia;
        QTest::newRow("automatic, PrefersNonDefaultGPU") << M::Automatic << false << true << nvidia << onNvidia;
        QTest::newRow("performance, ordinary app") << M::HighPerformance << false << false << nvidia << onNvidia;
        QTest::newRow("performance, Mesa card") << M::HighPerformance << false << false << mesa << GpuChoice::Environment{mesa, {}};
        QTest::newRow("power saving, on our list") << M::PowerSaving << true << false << nvidia << none;
        QTest::newRow("power saving, PrefersNonDefaultGPU") << M::PowerSaving << false << true << nvidia << offNvidia;
        QTest::newRow("power saving, Mesa, PrefersNonDefaultGPU")
            << M::PowerSaving << true << true << mesa << GpuChoice::Environment{{}, {u"DRI_PRIME"_s}};
    }

    void decide()
    {
        QFETCH(GpuChoice::Mode, mode);
        QFETCH(bool, listed);
        QFETCH(bool, prefers);
        QFETCH(QStringList, dedicated);
        QFETCH(GpuChoice::Environment, expected);
        const GpuChoice::Environment result = GpuChoice::decide(mode, listed, prefers, dedicated);
        QCOMPARE(result.set, expected.set);
        QCOMPARE(result.unset, expected.unset);
        QCOMPARE(result.isEmpty(), expected.set.isEmpty() && expected.unset.isEmpty());
    }

    void parseMode_data()
    {
        QTest::addColumn<QString>("value");
        QTest::addColumn<GpuChoice::Mode>("mode");
        QTest::newRow("auto") << u"auto"_s << GpuChoice::Mode::Automatic;
        QTest::newRow("powersave") << u"powersave"_s << GpuChoice::Mode::PowerSaving;
        QTest::newRow("performance") << u"performance"_s << GpuChoice::Mode::HighPerformance;
        QTest::newRow("case and spaces") << u" Performance "_s << GpuChoice::Mode::HighPerformance;
        QTest::newRow("missing") << QString() << GpuChoice::Mode::Automatic;
        QTest::newRow("unknown") << u"fast"_s << GpuChoice::Mode::Automatic;
    }

    void parseMode()
    {
        QFETCH(QString, value);
        QFETCH(GpuChoice::Mode, mode);
        QCOMPARE(GpuChoice::parseMode(value), mode);
    }

    void parseList()
    {
        const QString text = u"# comment\nsteam.desktop\n\n  org.blender.Blender.desktop  # Flathub\nnet.lutris.Lutris\n"_s;
        QCOMPARE(GpuChoice::parseList(text), (QStringList{u"steam"_s, u"org.blender.Blender"_s, u"net.lutris.Lutris"_s}));
    }

    void shippedList()
    {
        // The list the package installs parses into desktop ids only.
        QFile file(QStringLiteral(SOURCE_DIR "/data/dedicated-gpu-apps"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        const QStringList ids = GpuChoice::parseList(QString::fromUtf8(file.readAll()));
        QVERIFY(ids.contains(u"steam"_s));
        QVERIFY(ids.contains(u"com.valvesoftware.Steam"_s));
        QVERIFY(ids.contains(u"org.kde.krita"_s));
        for (const QString &id : ids) {
            QVERIFY2(!id.contains(u' ') && !id.isEmpty(), qPrintable(id));
        }
    }

    void baseId()
    {
        QCOMPARE(GpuChoice::baseId(u"org.kde.krita.desktop"_s), u"org.kde.krita"_s);
        QCOMPARE(GpuChoice::baseId(u"org.kde.krita"_s), u"org.kde.krita"_s);
    }

    void fromSwitcheroo()
    {
        const QList<QVariantMap> gpus = {
            {{u"Name"_s, u"Intel Corporation 4th Gen Core Processor Integrated Graphics Controller"_s},
             {u"Environment"_s, QStringList{u"DRI_PRIME"_s, u"pci-0000_00_02_0"_s}},
             {u"Default"_s, true}},
            {{u"Name"_s, u"NVIDIA Corporation GK104GLM [Quadro K4100M]"_s},
             {u"Environment"_s,
              QStringList{u"__GLX_VENDOR_LIBRARY_NAME"_s, u"nvidia"_s, u"__NV_PRIME_RENDER_OFFLOAD"_s, u"1"_s, u"__VK_LAYER_NV_optimus"_s, u"NVIDIA_only"_s}},
             {u"Default"_s, false}},
        };
        QCOMPARE(GpuChoice::fromSwitcheroo(gpus),
                 (QStringList{u"__GLX_VENDOR_LIBRARY_NAME=nvidia"_s, u"__NV_PRIME_RENDER_OFFLOAD=1"_s, u"__VK_LAYER_NV_optimus=NVIDIA_only"_s}));
        QCOMPARE(GpuChoice::fromSwitcheroo({gpus.first()}), QStringList());
        QCOMPARE(GpuChoice::fromSwitcheroo({}), QStringList());
    }

    void fromSysfs_data()
    {
        QTest::addColumn<QString>("layout");
        QTest::addColumn<QStringList>("expected");
        // layout: slot,class,boot,driver;...
        QTest::newRow("Dell M6800 switchable, 470 driver")
            << u"0000:00:02.0,0x030000,1,i915;0000:01:00.0,0x030000,0,nvidia"_s << nvidia;
        QTest::newRow("Optimus 3D controller") << u"0000:00:02.0,0x030000,1,i915;0000:01:00.0,0x030200,0,nvidia"_s << nvidia;
        QTest::newRow("Kepler on the free driver") << u"0000:00:02.0,0x030000,1,i915;0000:01:00.0,0x030000,0,nouveau"_s << mesa;
        QTest::newRow("AMD laptop with AMD card") << u"0000:01:00.0,0x030000,0,amdgpu;0000:05:00.0,0x030000,1,amdgpu"_s << mesa;
        QTest::newRow("discrete only") << u"0000:01:00.0,0x030000,1,nvidia"_s << QStringList();
        QTest::newRow("integrated only") << u"0000:00:02.0,0x030000,1,i915"_s << QStringList();
        QTest::newRow("second card without driver") << u"0000:00:02.0,0x030000,1,i915;0000:01:00.0,0x030000,0,"_s << QStringList();
        QTest::newRow("no display controller") << u"0000:00:1f.3,0x040300,0,snd_hda_intel"_s << QStringList();
    }

    void fromSysfs()
    {
        QFETCH(QString, layout);
        QFETCH(QStringList, expected);
        QTemporaryDir root;
        QVERIFY(root.isValid());
        const QStringList cards = layout.split(u';');
        for (const QString &card : cards) {
            const QStringList f = card.split(u',');
            addCard(root.path(), f.at(0), f.at(1), f.at(2) == u"1", f.at(3));
        }
        QCOMPARE(GpuChoice::fromSysfs(root.path()), expected);
    }
};

QTEST_GUILESS_MAIN(GpuChoiceTest)

#include "gpuchoicetest.moc"
