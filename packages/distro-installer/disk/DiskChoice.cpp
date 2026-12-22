// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "DiskChoice.h"

#include "Config.h"
#include "core/DeviceModel.h"
#include "core/KPMHelpers.h"
#include "core/PartUtils.h"
#include "core/PartitionActions.h"
#include "core/PartitionCoreModule.h"
#include "core/PartitionInfo.h"

#include "Branding.h"
#include "GlobalStorage.h"
#include "JobQueue.h"
#include "partition/PartitionIterator.h"
#include "partition/PartitionQuery.h"
#include "utils/Logger.h"
#include "utils/String.h"
#include "utils/Units.h"

#include <kpmcore/core/device.h>
#include <kpmcore/core/partition.h>
#include <kpmcore/core/partitiontable.h>
#include <kpmcore/core/softwareraid.h>
#include <kpmcore/fs/filesystem.h>

#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>

namespace
{
Calamares::GlobalStorage *globalStorage()
{
    return Calamares::JobQueue::instance()->globalStorage();
}

// "KINGSTON SA400S37240G" reads "Kingston SA400S37240G": words written
// only in capital letters (and longer than an abbreviation) get one.
QString readableModel(const QString &model)
{
    QStringList words = model.simplified().split(QLatin1Char(' '), Qt::SkipEmptyParts);
    static const QRegularExpression capitals(QStringLiteral("^[A-Z]{4,}$"));
    for (QString &word : words) {
        if (capitals.match(word).hasMatch()) {
            word = word.left(1) + word.mid(1).toLower();
        }
    }
    return words.join(QLatin1Char(' '));
}

bool isSolidState(const Device *device)
{
    const QString name = QFileInfo(device->deviceNode()).fileName();
    QFile file(QStringLiteral("/sys/block/%1/queue/rotational").arg(name));
    if (!file.open(QIODevice::ReadOnly)) {
        return false;
    }
    return file.readAll().trimmed() == "0";
}

// "Ubuntu 24.04.1 LTS (24.04)" reads "Ubuntu 24.04.1 LTS".
QString systemName(const QString &prettyName)
{
    QString name = prettyName;
    name.remove(QRegularExpression(QStringLiteral("\\s*\\([^)]*\\)\\s*$")));
    return name.trimmed();
}

bool isFree(const Partition *partition)
{
    return partition->roles().has(PartitionRole::Unallocated);
}

bool isWindowsEntry(const OsproberEntry &entry)
{
    return entry.prettyName.contains(QLatin1String("Windows"), Qt::CaseInsensitive);
}

// What a part of the disk is, in the page's terms (ADR-0410): free,
// selvara, macos, windows, linux, system (start-up files and other small
// parts systems need), locked (encrypted), files, unknown.
QString kindOf(const Partition *partition, const OsproberEntryList &entries, bool windowsOnDisk, QString *name)
{
    if (isFree(partition)) {
        return QStringLiteral("free");
    }
    // Before os-prober's entries: it names the EFI system partition after
    // the boot manager it holds ("Windows Boot Manager").
    // On an MBR disk the boot flag is the active flag, which the partition
    // of a BIOS Windows carries too: only a FAT partition is a system one.
    const FileSystem::Type fsType = partition->fileSystem().type();
    const bool fat = fsType == FileSystem::Type::Fat12 || fsType == FileSystem::Type::Fat16 || fsType == FileSystem::Type::Fat32;
    if (fat && PartUtils::isEfiBootable(partition)) {
        return QStringLiteral("system");
    }
    for (const OsproberEntry &entry : entries) {
        if (entry.path != partition->partitionPath()) {
            continue;
        }
        if (isWindowsEntry(entry)) {
            return QStringLiteral("windows");
        }
        const QString product = Calamares::Branding::instance()->shortProductName();
        if (!product.isEmpty() && entry.prettyName.contains(product, Qt::CaseInsensitive)) {
            return QStringLiteral("selvara");
        }
        if (entry.prettyName.contains(QLatin1String("macOS"), Qt::CaseInsensitive)
            || entry.prettyName.contains(QLatin1String("Mac OS"), Qt::CaseInsensitive)) {
            return QStringLiteral("macos");
        }
        *name = systemName(entry.prettyName);
        return QStringLiteral("linux");
    }
    switch (fsType) {
    case FileSystem::Type::Apfs:
    case FileSystem::Type::Hfs:
    case FileSystem::Type::HfsPlus:
        return QStringLiteral("macos");
    case FileSystem::Type::Ntfs:
        return windowsOnDisk ? QStringLiteral("windows") : QStringLiteral("files");
    case FileSystem::Type::Luks:
    case FileSystem::Type::Luks2:
        return QStringLiteral("locked");
    case FileSystem::Type::LinuxSwap:
        return QStringLiteral("linux");
    case FileSystem::Type::Unknown:
    case FileSystem::Type::Unformatted:
        // The small parts other systems keep next to them (Windows'
        // reserved part, a BIOS start-up part) hold no files of the user.
        return partition->capacity() <= Calamares::GiBtoBytes(1.0) ? QStringLiteral("system") : QStringLiteral("unknown");
    case FileSystem::Type::Extended:
        return QString();
    default:
        return QStringLiteral("files");
    }
}
}

DiskChoice::DiskChoice(Config *config, PartitionCoreModule *core, QObject *parent)
    : QObject(parent)
    , m_config(config)
    , m_core(core)
{
}

bool DiskChoice::efi() const
{
    return PartUtils::isEfiSystem();
}

qint64 DiskChoice::required() const
{
    return Calamares::GiBtoBytes(globalStorage()->value(QStringLiteral("requiredStorageGiB")).toDouble());
}

void DiskChoice::loaded()
{
    m_disks.clear();
    DeviceModel *model = m_core->deviceModel();
    for (int row = 0; row < model->rowCount(); ++row) {
        const Device *device = model->deviceForIndex(model->index(row));
        QVariantMap disk;
        // KPMcore gives the model, or the device's own name ("vda") when
        // the disk reports none; then the model the kernel read, if any.
        const QString node = QFileInfo(device->deviceNode()).fileName();
        QString name = device->name().trimmed();
        if (name.isEmpty() || name == device->deviceNode() || name == node) {
            QFile model(QStringLiteral("/sys/block/%1/device/model").arg(node));
            name = model.open(QIODevice::ReadOnly) ? QString::fromUtf8(model.readAll()).trimmed() : QString();
        }
        name = readableModel(name);
        disk.insert(QStringLiteral("name"), name);
        disk.insert(QStringLiteral("size"), device->capacity());
        disk.insert(QStringLiteral("solid"), isSolidState(device));
        disk.insert(QStringLiteral("path"), device->deviceNode());
        m_disks.append(disk);
    }
    m_ready = true;
    Q_EMIT disksChanged();
    Q_EMIT readyChanged();
    setDisk(m_disks.isEmpty() ? -1 : 0);
}

Device *DiskChoice::selectedDevice() const
{
    DeviceModel *model = m_core->deviceModel();
    if (m_disk < 0 || m_disk >= model->rowCount()) {
        return nullptr;
    }
    return model->deviceForIndex(model->index(m_disk));
}

void DiskChoice::setDisk(int index)
{
    if (index == m_disk && !m_parts.isEmpty()) {
        return;
    }
    m_disk = index;
    m_action.clear();
    m_part = -1;
    describeDisk();
    Q_EMIT diskChanged();
    Q_EMIT choiceChanged();
    Q_EMIT nextEnabledChanged();
}

void DiskChoice::describeDisk()
{
    m_parts.clear();
    m_options.clear();
    m_spans.clear();
    m_blocked.clear();

    Device *live = selectedDevice();
    if (!live) {
        return;
    }
    // The disk as it is now, before any change of this page.
    Device *device = m_core->immutableDeviceCopy(live);
    if (!device) {
        device = live;
    }
    Logger::Once o;
    const OsproberEntryList allEntries = m_core->osproberEntries();
    OsproberEntryList entries;
    bool windowsOnDisk = false;
    for (const OsproberEntry &entry : allEntries) {
        if (entry.path.startsWith(device->deviceNode())) {
            entries.append(entry);
            windowsOnDisk = windowsOnDisk || isWindowsEntry(entry);
        }
    }

    bool inUse = false;
    const qint64 requiredBytes = required();

    if (!device->partitionTable()) {
        QVariantMap whole;
        whole.insert(QStringLiteral("kind"), QStringLiteral("free"));
        whole.insert(QStringLiteral("size"), device->capacity());
        whole.insert(QStringLiteral("used"), qint64(-1));
        for (const char *key : {"name", "path", "fs", "label", "flags"}) {
            whole.insert(QLatin1String(key), QString());
        }
        whole.insert(QStringLiteral("startup"), false);
        m_parts.append(whole);
        m_spans.append({0, device->totalLogical() - 1, QString(), true, false});
    } else {
        for (auto it = Calamares::Partition::PartitionIterator::begin(device); it != Calamares::Partition::PartitionIterator::end(device); ++it) {
            Partition *partition = *it;
            QString name;
            const QString kind = kindOf(partition, entries, windowsOnDisk, &name);
            if (kind.isEmpty()) {
                continue;
            }
            const bool free = isFree(partition);
            // Free space smaller than 1 MiB is alignment, not space.
            if (free && partition->capacity() < Calamares::MiBtoBytes(1ULL)) {
                continue;
            }
            inUse = inUse || partition->isMounted();
            const bool logical = partition->roles().has(PartitionRole::Logical);
            QVariantMap part;
            part.insert(QStringLiteral("kind"), kind);
            part.insert(QStringLiteral("name"), name);
            part.insert(QStringLiteral("size"), partition->capacity());
            part.insert(QStringLiteral("used"), free ? qint64(-1) : partition->used());
            part.insert(QStringLiteral("path"), free ? QString() : partition->partitionPath());
            part.insert(QStringLiteral("fs"), free ? QString() : partition->fileSystem().name());
            part.insert(QStringLiteral("label"), partition->label());
            part.insert(QStringLiteral("flags"), PartitionTable::flagNames(partition->activeFlags()).join(QStringLiteral(", ")));
            part.insert(QStringLiteral("startup"), PartUtils::isEfiBootable(partition));
            const int index = m_parts.size();
            m_parts.append(part);
            m_spans.append({partition->firstSector(), partition->lastSector(), partition->partitionPath(), free, logical});

            if (kind == QLatin1String("system") || partition->isMounted()) {
                continue;
            }
            // Next to another system: in free space, or by making a part
            // smaller (Calamares' "alongside").
            if (free && PartUtils::canBeReplaced(partition, o)) {
                m_options.append(QVariantMap{{QStringLiteral("action"), QStringLiteral("alongside")},
                                             {QStringLiteral("part"), index},
                                             {QStringLiteral("minSize"), requiredBytes},
                                             {QStringLiteral("maxSize"), partition->capacity()},
                                             {QStringLiteral("size"), partition->capacity()}});
            } else if (!free && PartUtils::canBeResized(partition, o)) {
                // As ChoicePage::doAlongsideSetupSplitter: the old part keeps
                // at least 110% of what it uses, the new one gets at least
                // the required space plus 2.1 GiB.
                const qint64 minimum = Calamares::GiBtoBytes(globalStorage()->value(QStringLiteral("requiredStorageGiB")).toDouble() + 2.1);
                const qint64 maximum = partition->capacity() - qRound64(partition->used() * 1.1);
                if (maximum >= minimum) {
                    m_options.append(QVariantMap{{QStringLiteral("action"), QStringLiteral("alongside")},
                                                 {QStringLiteral("part"), index},
                                                 {QStringLiteral("minSize"), minimum},
                                                 {QStringLiteral("maxSize"), maximum},
                                                 {QStringLiteral("size"), qBound(minimum, partition->capacity() / 2, maximum)}});
                }
            }
            if (!free && PartUtils::canBeReplaced(partition, o)) {
                m_options.append(QVariantMap{{QStringLiteral("action"), QStringLiteral("replace")},
                                             {QStringLiteral("part"), index},
                                             {QStringLiteral("minSize"), partition->capacity()},
                                             {QStringLiteral("maxSize"), partition->capacity()},
                                             {QStringLiteral("size"), partition->capacity()}});
            }
        }
    }

    // As ChoicePage::setupActions: next to or instead of another system only
    // where an EFI system partition can be shared, and with a partition table
    // the configuration accepts; erasing only when nothing on the disk is in
    // use.
    bool inactiveRaid = false;
    if (device->type() == Device::Type::SoftwareRAID_Device
        && static_cast<SoftwareRAID *>(device)->status() == SoftwareRAID::Status::Inactive) {
        inactiveRaid = true;
    }
    const bool tableMismatch = device->partitionTable() && !m_config->acceptPartitionTableType(device->partitionTable()->type());
    if ((efi() && m_core->efiSystemPartitions().isEmpty()) || tableMismatch || inactiveRaid) {
        m_options.clear();
    }
    if (!inUse && !inactiveRaid) {
        m_options.append(QVariantMap{{QStringLiteral("action"), QStringLiteral("erase")},
                                     {QStringLiteral("part"), -1},
                                     {QStringLiteral("minSize"), device->capacity()},
                                     {QStringLiteral("maxSize"), device->capacity()},
                                     {QStringLiteral("size"), device->capacity()}});
    }
    if (m_options.isEmpty()) {
        m_blocked = inactiveRaid ? QStringLiteral("raid") : QStringLiteral("inUse");
    }

    // Nothing is chosen for the user when the disk holds anything; an empty
    // disk can only be erased, so that is chosen (ADR-0410).
    bool empty = true;
    for (const QVariant &part : std::as_const(m_parts)) {
        empty = empty && part.toMap().value(QStringLiteral("kind")).toString() == QLatin1String("free");
    }
    if (empty && !inUse && !inactiveRaid) {
        m_action = QStringLiteral("erase");
        m_part = -1;
    }
}

void DiskChoice::choose(const QString &action, int part)
{
    m_action = action;
    m_part = part;
    for (const QVariant &value : std::as_const(m_options)) {
        const QVariantMap option = value.toMap();
        if (option.value(QStringLiteral("action")).toString() == action && option.value(QStringLiteral("part")).toInt() == part) {
            m_size = option.value(QStringLiteral("size")).toLongLong();
            Q_EMIT sizeChanged();
        }
    }
    cDebug() << "Disk page: chose" << action << "part" << part;
    Q_EMIT choiceChanged();
    Q_EMIT nextEnabledChanged();
}

void DiskChoice::setSize(qint64 bytes)
{
    if (bytes == m_size) {
        return;
    }
    m_size = bytes;
    Q_EMIT sizeChanged();
}

void DiskChoice::setEncrypt(bool on)
{
    if (on == m_encrypt) {
        return;
    }
    m_encrypt = on;
    Q_EMIT encryptChanged();
    Q_EMIT nextEnabledChanged();
}

void DiskChoice::setPassword(const QString &text)
{
    m_passphrase = text;
    Q_EMIT encryptChanged();
    Q_EMIT nextEnabledChanged();
}

QString DiskChoice::passphrase() const
{
    return m_encrypt ? m_passphrase : QString();
}

void DiskChoice::setSummary(const QString &text)
{
    if (text == m_summary) {
        return;
    }
    m_summary = text;
    Q_EMIT summaryChanged();
}

bool DiskChoice::nextEnabled() const
{
    if (!m_ready || m_action.isEmpty()) {
        return false;
    }
    if (m_action == QLatin1String("manual")) {
        return true;
    }
    if ((m_action == QLatin1String("alongside") || m_action == QLatin1String("replace"))
        && (m_part < 0 || m_part >= m_spans.size())) {
        return false;
    }
    if (m_encrypt && m_passphrase.isEmpty()) {
        return false;
    }
    return true;
}

void DiskChoice::apply()
{
    if (!m_ready || m_action.isEmpty() || m_action == QLatin1String("manual")) {
        return;
    }
    if (m_core->isDirty()) {
        m_core->revertAllDevices();
    }
    Device *device = selectedDevice();
    if (!device) {
        return;
    }
    auto *gs = globalStorage();
    const QString secret = passphrase();
    gs->insert(QStringLiteral("luksPassphrase"), secret.isEmpty() ? QString() : Calamares::String::obscure(secret));
    gs->insert(QStringLiteral("reuseHome"), false);

    if (m_action == QLatin1String("erase")) {
        PartitionActions::Choices::AutoPartitionOptions options{gs->value(QStringLiteral("defaultPartitionTableType")).toString(),
                                                                m_config->eraseFsType(),
                                                                m_config->luksFileSystemType(),
                                                                secret,
                                                                gs->value(QStringLiteral("efiSystemPartition")).toString(),
                                                                Calamares::GiBtoBytes(gs->value(QStringLiteral("requiredStorageGiB")).toDouble()),
                                                                m_config->swapChoice()};
        PartitionActions::doAutopartition(m_core, device, options);
    } else {
        const Span span = m_spans.value(m_part);
        PartitionNode *parent = device->partitionTable();
        PartitionRole roles(span.logical ? PartitionRole::Logical : PartitionRole::Primary);
        if (span.logical) {
            Partition *partition = Calamares::Partition::findPartitionByPath({device}, span.path);
            if (partition && partition->parent()) {
                parent = partition->parent();
            }
        }
        if (m_action == QLatin1String("alongside") && span.free) {
            // As ChoicePage::doReplaceSelectedPartition for free space, with
            // the size chosen on the slider.
            const qint64 sectors = qMax<qint64>(1, m_size / device->logicalSize());
            const qint64 last = qMin(span.last, span.first + sectors - 1);
            if (span.logical) {
                // The free space inside an extended partition: its parent is
                // the extended partition that contains these sectors.
                for (auto it = Calamares::Partition::PartitionIterator::begin(device); it != Calamares::Partition::PartitionIterator::end(device); ++it) {
                    Partition *candidate = *it;
                    if (candidate->roles().has(PartitionRole::Extended) && candidate->firstSector() <= span.first
                        && candidate->lastSector() >= span.last) {
                        parent = candidate;
                    }
                }
            }
            m_core->layoutApply(device, span.first, last, m_config->luksFileSystemType(), secret, parent, roles);
        } else if (m_action == QLatin1String("alongside")) {
            // As ChoicePage::doAlongsideApply.
            Partition *candidate = Calamares::Partition::findPartitionByPath({device}, span.path);
            if (candidate) {
                const qint64 firstSector = candidate->firstSector();
                const qint64 oldLastSector = candidate->lastSector();
                const qint64 keep = candidate->capacity() - m_size;
                const qint64 newLastSector = firstSector + keep / device->logicalSize();
                m_core->resizePartition(device, candidate, firstSector, newLastSector);
                m_core->layoutApply(device,
                                    newLastSector + 2,
                                    oldLastSector,
                                    m_config->luksFileSystemType(),
                                    secret,
                                    candidate->parent(),
                                    candidate->roles());
            }
        } else if (m_action == QLatin1String("replace")) {
            // As ChoicePage::doReplaceSelectedPartition.
            Partition *candidate = Calamares::Partition::findPartitionByPath({device}, span.path);
            if (candidate) {
                PartitionActions::doReplacePartition(m_core,
                                                     device,
                                                     candidate,
                                                     {gs->value(QStringLiteral("defaultPartitionType")).toString(),
                                                      m_config->replaceModeFilesystem(),
                                                      m_config->luksFileSystemType(),
                                                      secret});
            }
        }
        // As ChoicePage::onLeave: the existing EFI system partition starts
        // the new system too, mounted and never formatted (ADR-0204). With
        // several, the one on the chosen disk.
        if (efi()) {
            const QList<Partition *> espList = m_core->efiSystemPartitions();
            Partition *esp = nullptr;
            for (Partition *candidate : espList) {
                if (!esp && candidate->devicePath() == device->deviceNode()) {
                    esp = candidate;
                }
            }
            if (!esp && !espList.isEmpty()) {
                esp = espList.first();
            }
            if (esp) {
                PartitionInfo::setMountPoint(esp, gs->value(QStringLiteral("efiSystemPartition")).toString());
            } else {
                cError() << "Disk page: no EFI system partition to share";
            }
        }
    }
    if (!efi()) {
        m_core->setBootLoaderInstallPath(device->deviceNode());
    }
    m_core->dumpQueue();
}
