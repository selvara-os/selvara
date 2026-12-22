// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// What the Disk page shows and what the user chose on it (ADR-0410). It
// describes the disks and their parts in plain terms (what each part is,
// its size), offers the ways to install that Calamares' engine supports on
// the chosen disk, and applies the choice to PartitionCoreModule with the
// same calls as Calamares' own ChoicePage (PartitionActions, layoutApply,
// resizePartition), so that the partitioning jobs are Calamares' own.

#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>

class Config;
class Device;
class PartitionCoreModule;

class DiskChoice : public QObject
{
    Q_OBJECT
    // True once the disks have been read (in the background, at start).
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    // UEFI (true) or BIOS (false).
    Q_PROPERTY(bool efi READ efi CONSTANT)
    // [{name, size, solid}]
    Q_PROPERTY(QVariantList disks READ disks NOTIFY disksChanged)
    Q_PROPERTY(int disk READ disk WRITE setDisk NOTIFY diskChanged)
    // The parts of the chosen disk, in order:
    // [{kind, name, size, used, path, fs, label, flags, startup}]
    Q_PROPERTY(QVariantList parts READ parts NOTIFY diskChanged)
    // The ways to install on the chosen disk:
    // [{action, part, minSize, maxSize, size}] (action: alongside, replace, erase)
    Q_PROPERTY(QVariantList options READ options NOTIFY diskChanged)
    // Why nothing can be done on the chosen disk: "", "inUse", "raid".
    Q_PROPERTY(QString blocked READ blocked NOTIFY diskChanged)
    // The chosen way: "", "alongside", "replace", "erase", "manual".
    Q_PROPERTY(QString action READ action NOTIFY choiceChanged)
    // The part the chosen way acts on (index into parts), or -1.
    Q_PROPERTY(int part READ part NOTIFY choiceChanged)
    // The size given to the new system next to another one, in bytes.
    Q_PROPERTY(qint64 size READ size WRITE setSize NOTIFY sizeChanged)
    Q_PROPERTY(bool encrypt READ encrypt WRITE setEncrypt NOTIFY encryptChanged)
    Q_PROPERTY(bool passwordSet READ passwordSet NOTIFY encryptChanged)
    Q_PROPERTY(bool nextEnabled READ nextEnabled NOTIFY nextEnabledChanged)
    Q_PROPERTY(qint64 required READ required NOTIFY readyChanged)
    // Written by the page in the page's language, read by the summary.
    Q_PROPERTY(QString summary READ summary WRITE setSummary NOTIFY summaryChanged)

public:
    DiskChoice(Config *config, PartitionCoreModule *core, QObject *parent = nullptr);

    bool ready() const { return m_ready; }
    bool efi() const;
    QVariantList disks() const { return m_disks; }
    int disk() const { return m_disk; }
    void setDisk(int index);
    QVariantList parts() const { return m_parts; }
    QVariantList options() const { return m_options; }
    QString blocked() const { return m_blocked; }
    QString action() const { return m_action; }
    int part() const { return m_part; }
    qint64 size() const { return m_size; }
    void setSize(qint64 bytes);
    bool encrypt() const { return m_encrypt; }
    void setEncrypt(bool on);
    bool passwordSet() const { return !m_passphrase.isEmpty(); }
    bool nextEnabled() const;
    qint64 required() const;
    QString summary() const { return m_summary; }
    void setSummary(const QString &text);

    // action "" clears the choice.
    Q_INVOKABLE void choose(const QString &action, int part);
    // An empty text clears it; the page checks that both fields match.
    Q_INVOKABLE void setPassword(const QString &text);

    // Called by the view step.
    void loaded();
    Device *selectedDevice() const;
    // Applies the choice to the partitioning engine, like ChoicePage does
    // when its page is left.
    void apply();

Q_SIGNALS:
    void readyChanged();
    void disksChanged();
    void diskChanged();
    void choiceChanged();
    void sizeChanged();
    void encryptChanged();
    void nextEnabledChanged();
    void summaryChanged();

private:
    void describeDisk();
    QString passphrase() const;

    Config *m_config;
    PartitionCoreModule *m_core;
    bool m_ready = false;
    QVariantList m_disks;
    int m_disk = -1;
    QVariantList m_parts;
    QVariantList m_options;
    QString m_blocked;
    QString m_action;
    int m_part = -1;
    qint64 m_size = 0;
    bool m_encrypt = false;
    QString m_passphrase;
    QString m_summary;
    // First and last sector, path and kind of each part, for apply().
    struct Span {
        qint64 first;
        qint64 last;
        QString path;
        bool free;
        bool logical;
    };
    QList<Span> m_spans;
};
