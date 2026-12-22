/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "peversion.h"

#include <QByteArray>
#include <QFile>
#include <QIODevice>
#include <QList>

#include <algorithm>
#include <optional>

using namespace Qt::StringLiterals;

namespace
{
constexpr quint16 DosMagic = 0x5A4D; // "MZ"
constexpr quint32 PeMagic = 0x00004550; // "PE\0\0"
constexpr quint16 OptionalPe32 = 0x10B;
constexpr quint16 OptionalPe32Plus = 0x20B;
constexpr quint32 ResourceTypeVersion = 16;
constexpr quint32 HighBit = 0x80000000;
constexpr int MaxSections = 96;
constexpr int MaxDirectoryEntries = 1024;
constexpr qint64 MaxVersionBytes = 256 * 1024;
constexpr int MaxStringChars = 1024;
constexpr quint16 LanguageEnglishUs = 0x0409;

// Little-endian reads that never go past the end of the device.
class Reader
{
public:
    explicit Reader(QIODevice *device)
        : m_device(device)
        , m_size(device->size())
    {
    }

    qint64 size() const
    {
        return m_size;
    }

    std::optional<quint16> u16(qint64 offset) const
    {
        const QByteArray bytes = bytesAt(offset, 2);
        if (bytes.size() != 2) {
            return std::nullopt;
        }
        const auto *p = reinterpret_cast<const uchar *>(bytes.constData());
        return quint16(p[0] | (p[1] << 8));
    }

    std::optional<quint32> u32(qint64 offset) const
    {
        const QByteArray bytes = bytesAt(offset, 4);
        if (bytes.size() != 4) {
            return std::nullopt;
        }
        const auto *p = reinterpret_cast<const uchar *>(bytes.constData());
        return quint32(p[0]) | (quint32(p[1]) << 8) | (quint32(p[2]) << 16) | (quint32(p[3]) << 24);
    }

    QByteArray bytesAt(qint64 offset, qint64 count) const
    {
        if (offset < 0 || count < 0 || offset > m_size || count > m_size - offset) {
            return {};
        }
        if (!m_device->seek(offset)) {
            return {};
        }
        const QByteArray bytes = m_device->read(count);
        return bytes.size() == count ? bytes : QByteArray();
    }

private:
    QIODevice *m_device;
    qint64 m_size;
};

struct Section {
    quint32 virtualAddress;
    quint32 virtualSize;
    quint32 rawSize;
    quint32 rawPointer;
};

std::optional<qint64> rvaToOffset(const QList<Section> &sections, quint32 rva)
{
    for (const Section &section : sections) {
        if (rva >= section.virtualAddress && rva - section.virtualAddress < std::max(section.virtualSize, section.rawSize)) {
            const quint32 inside = rva - section.virtualAddress;
            if (inside >= section.rawSize) {
                return std::nullopt; // in memory only, not in the file
            }
            return qint64(section.rawPointer) + inside;
        }
    }
    return std::nullopt;
}

// A directory entry of the resource tree: its name or id, and where it goes.
struct ResourceEntry {
    quint32 id;
    quint32 target;
};

QList<ResourceEntry> resourceEntries(const Reader &reader, qint64 base, quint32 directoryOffset, int &budget)
{
    QList<ResourceEntry> entries;
    const qint64 directory = base + directoryOffset;
    const auto named = reader.u16(directory + 12);
    const auto ids = reader.u16(directory + 14);
    if (!named || !ids) {
        return entries;
    }
    const int count = int(*named) + int(*ids);
    for (int i = 0; i < count; ++i) {
        if (--budget < 0) {
            break;
        }
        const auto id = reader.u32(directory + 16 + qint64(i) * 8);
        const auto target = reader.u32(directory + 20 + qint64(i) * 8);
        if (!id || !target) {
            break;
        }
        entries.append({*id, *target});
    }
    return entries;
}

// One block of a version resource: length, value length, type, key, then
// the value and the children, each part aligned to four bytes from the
// start of the resource.
struct Block {
    qint64 start = 0;
    qint64 end = 0;
    QString key;
    qint64 valueStart = 0;
    qint64 valueLength = 0; // bytes
    qint64 childrenStart = 0;
    bool text = false;
};

qint64 align4(qint64 value)
{
    return (value + 3) & ~qint64(3);
}

std::optional<Block> readBlock(const QByteArray &data, qint64 start, qint64 limit)
{
    if (start < 0 || start + 6 > limit || limit > data.size()) {
        return std::nullopt;
    }
    const auto *p = reinterpret_cast<const uchar *>(data.constData());
    auto word = [p](qint64 at) {
        return quint16(p[at] | (p[at + 1] << 8));
    };
    Block block;
    block.start = start;
    const qint64 length = word(start);
    block.end = start + length;
    if (length < 6 || block.end > limit) {
        return std::nullopt;
    }
    block.text = word(start + 4) == 1;
    // The key is UTF-16 up to a NUL.
    qint64 at = start + 6;
    QString key;
    while (true) {
        if (at + 2 > block.end || key.size() > MaxStringChars) {
            return std::nullopt;
        }
        const quint16 unit = word(at);
        at += 2;
        if (unit == 0) {
            break;
        }
        key.append(QChar(unit));
    }
    block.key = key;
    block.valueStart = align4(at);
    qint64 valueLength = word(start + 2);
    if (block.text) {
        valueLength *= 2;
    }
    block.valueLength = valueLength;
    block.childrenStart = align4(block.valueStart + valueLength);
    return block;
}

// The text of a String block: UTF-16 from the value start to its NUL or the
// block's end (the declared value length is not trusted: producers differ).
QString blockText(const QByteArray &data, const Block &block)
{
    const auto *p = reinterpret_cast<const uchar *>(data.constData());
    QString text;
    for (qint64 at = block.valueStart; at + 2 <= block.end && text.size() < MaxStringChars; at += 2) {
        const quint16 unit = quint16(p[at] | (p[at + 1] << 8));
        if (unit == 0) {
            break;
        }
        text.append(QChar(unit));
    }
    return text.trimmed();
}

// StringFileInfo > StringTable > String, three fixed levels: no recursion.
void parseVersionInfo(const QByteArray &data, QHash<QString, QString> &strings)
{
    const auto root = readBlock(data, 0, data.size());
    if (!root || root->key != u"VS_VERSION_INFO"_s) {
        return;
    }
    qint64 at = root->childrenStart;
    while (at < root->end) {
        const auto info = readBlock(data, at, root->end);
        if (!info) {
            return;
        }
        if (info->key == u"StringFileInfo"_s) {
            qint64 tableAt = info->childrenStart;
            while (tableAt < info->end) {
                const auto table = readBlock(data, tableAt, info->end);
                if (!table) {
                    break;
                }
                qint64 stringAt = table->childrenStart;
                while (stringAt < table->end) {
                    const auto entry = readBlock(data, stringAt, table->end);
                    if (!entry) {
                        break;
                    }
                    const QString text = blockText(data, *entry);
                    if (!text.isEmpty() && !strings.contains(entry->key)) {
                        strings.insert(entry->key, text);
                    }
                    stringAt = align4(entry->end);
                }
                tableAt = align4(table->end);
            }
        }
        at = align4(info->end);
    }
}
}

QString PeVersion::Info::value(const QString &name) const
{
    for (auto it = strings.cbegin(); it != strings.cend(); ++it) {
        if (it.key().compare(name, Qt::CaseInsensitive) == 0) {
            return it.value();
        }
    }
    return {};
}

PeVersion::Info PeVersion::read(QIODevice *device)
{
    Info info;
    if (!device || !device->isOpen() || !device->isReadable() || device->isSequential()) {
        return info;
    }
    const Reader reader(device);
    if (reader.u16(0) != DosMagic) {
        return info;
    }
    const auto peOffset = reader.u32(0x3C);
    if (!peOffset || *peOffset < 0x40 || reader.u32(*peOffset) != PeMagic) {
        return info;
    }
    info.isPe = true;

    const qint64 coff = qint64(*peOffset) + 4;
    const auto sectionCount = reader.u16(coff + 2);
    const auto optionalSize = reader.u16(coff + 16);
    if (!sectionCount || !optionalSize || *sectionCount == 0 || *sectionCount > MaxSections) {
        return info;
    }
    const qint64 optional = coff + 20;
    const auto magic = reader.u16(optional);
    qint64 directories = 0;
    if (magic == OptionalPe32) {
        directories = optional + 96;
    } else if (magic == OptionalPe32Plus) {
        directories = optional + 112;
    } else {
        return info;
    }
    const auto directoryCount = reader.u32(directories - 4);
    if (!directoryCount || *directoryCount <= 2) {
        return info;
    }
    const auto resourceRva = reader.u32(directories + 2 * 8);
    if (!resourceRva || *resourceRva == 0) {
        return info;
    }

    QList<Section> sections;
    for (int i = 0; i < *sectionCount; ++i) {
        const qint64 at = optional + *optionalSize + qint64(i) * 40;
        const auto virtualSize = reader.u32(at + 8);
        const auto virtualAddress = reader.u32(at + 12);
        const auto rawSize = reader.u32(at + 16);
        const auto rawPointer = reader.u32(at + 20);
        if (!virtualSize || !virtualAddress || !rawSize || !rawPointer) {
            return info;
        }
        sections.append({*virtualAddress, *virtualSize, *rawSize, *rawPointer});
    }
    const auto base = rvaToOffset(sections, *resourceRva);
    if (!base) {
        return info;
    }

    // Root > resource type 16 (version) > name > language > data entry.
    int budget = MaxDirectoryEntries;
    quint32 versionDirectory = 0;
    for (const ResourceEntry &entry : resourceEntries(reader, *base, 0, budget)) {
        if (entry.id == ResourceTypeVersion && (entry.target & HighBit)) {
            versionDirectory = entry.target & ~HighBit;
            break;
        }
    }
    if (versionDirectory == 0) {
        return info;
    }
    struct Leaf {
        quint32 language;
        quint32 dataEntry;
    };
    QList<Leaf> leaves;
    for (const ResourceEntry &name : resourceEntries(reader, *base, versionDirectory, budget)) {
        if (!(name.target & HighBit)) {
            continue;
        }
        for (const ResourceEntry &language : resourceEntries(reader, *base, name.target & ~HighBit, budget)) {
            if (!(language.target & HighBit)) {
                leaves.append({language.id, language.target});
            }
        }
    }
    // English first: where the same string exists in several languages the
    // first one read is kept.
    std::stable_sort(leaves.begin(), leaves.end(), [](const Leaf &a, const Leaf &b) {
        return (a.language == LanguageEnglishUs) > (b.language == LanguageEnglishUs);
    });
    for (const Leaf &leaf : std::as_const(leaves)) {
        const qint64 entry = *base + leaf.dataEntry;
        const auto rva = reader.u32(entry);
        const auto size = reader.u32(entry + 4);
        if (!rva || !size || *size == 0 || *size > MaxVersionBytes) {
            continue;
        }
        const auto offset = rvaToOffset(sections, *rva);
        if (!offset) {
            continue;
        }
        const QByteArray data = reader.bytesAt(*offset, *size);
        if (!data.isEmpty()) {
            parseVersionInfo(data, info.strings);
        }
    }
    return info;
}

PeVersion::Info PeVersion::read(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return read(&file);
}
