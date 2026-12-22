// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QString>
#include <QUrl>

// "Recover Files" (ADR-0465): a ring opened read-only by the helper, and
// copies out of it. Nothing in the destination is ever replaced without
// the user's choice, and a replaced item goes to the Trash first.
class RingFiles : public QObject
{
    Q_OBJECT
    // The ring's folder while one is open, empty otherwise.
    Q_PROPERTY(QString root READ root NOTIFY rootChanged)
    Q_PROPERTY(bool copying READ copying NOTIFY copyingChanged)

public:
    explicit RingFiles(QObject *parent = nullptr);
    ~RingFiles() override;

    QString root() const { return m_root; }
    bool copying() const { return m_copying; }

    // Opens NAME (no password); false when it cannot be opened.
    Q_INVOKABLE bool open(const QString &name);
    Q_INVOKABLE void close();

    Q_INVOKABLE bool readable(const QString &path) const;
    // The folder the copies go to unless another is chosen: FOLDER_NAME
    // (translated by the caller) in the home folder.
    Q_INVOKABLE QString defaultDestination(const QString &folderName) const;
    Q_INVOKABLE QString toLocalFile(const QUrl &url) const;
    // The item in DESTINATION a copy of SOURCE would replace, or "".
    Q_INVOKABLE QString conflict(const QString &source, const QString &destination) const;
    // MODE: "new" (no conflict), "keep-both" (the copy gets SUFFIX in its
    // name, "name (SUFFIX).ext"), "replace" (the existing item goes to the
    // Trash, then the copy takes its place).
    Q_INVOKABLE void copy(const QString &source, const QString &destination, const QString &mode, const QString &suffix);
    Q_INVOKABLE void showFolder(const QString &path) const;

Q_SIGNALS:
    void rootChanged();
    void copyingChanged();
    // FILES copied; SKIPPED could not be read; TARGET the copy's path; an
    // ERROR of "" means success ("trash", "write", "exists").
    void copied(int files, int skipped, const QString &target, const QString &error);

private:
    QString m_name;
    QString m_root;
    bool m_copying = false;
};
