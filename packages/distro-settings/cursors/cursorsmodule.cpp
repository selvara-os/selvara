// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <KConfigGroup>
#include <KLocalizedString>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KSharedConfig>

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QProcess>
#include <QTemporaryDir>

#include <memory>

using namespace Qt::StringLiterals;

namespace
{
// The optional pointer theme (ADR-0150): a third-party GPL-3.0 theme,
// pinned to one release and checked against its SHA-256 before use. Nothing
// is downloaded unless the user presses the button.
const QUrl archiveUrl(u"https://github.com/ful1e5/apple_cursor/releases/download/v2.0.1/macOS.tar.xz"_s);
const QByteArray archiveSha256 = "9c6e5e13b068ce51a9e90a9abd6ce232ec7d25d4ceb05aa8ac76efbb99c76762";
const QStringList themeDirectories = {u"macOS"_s, u"macOS-White"_s};
const QString ownTheme = u"@DISTRO_ID@-cursors"_s;

// ~/.icons: the user folder Xcursor and plasma-apply-cursortheme search
// (they do not look in ~/.local/share/icons).
QString iconsDirectory()
{
    return QDir::homePath() + u"/.icons"_s;
}
}

class CursorsModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool installed READ installed NOTIFY changed)
    Q_PROPERTY(QString current READ current NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(qreal progress READ progress NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QString sourceUrl READ sourceUrl CONSTANT)

public:
    CursorsModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
    {
        setButtons(NoAdditionalButton);
    }

    bool installed() const
    {
        return QFile::exists(iconsDirectory() + u"/"_s + themeDirectories.first() + u"/index.theme"_s);
    }

    // The pointer theme in use, from kcminputrc.
    QString current() const
    {
        return KConfigGroup(KSharedConfig::openConfig(u"kcminputrc"_s), u"Mouse"_s).readEntry("cursorTheme", ownTheme);
    }

    bool busy() const
    {
        return m_reply || m_busy;
    }
    qreal progress() const
    {
        return m_progress;
    }
    QString error() const
    {
        return m_error;
    }
    QString sourceUrl() const
    {
        return u"https://github.com/ful1e5/apple_cursor"_s;
    }

    // Downloads, checks, unpacks into ~/.icons and applies.
    Q_INVOKABLE void download()
    {
        if (busy()) {
            return;
        }
        m_error.clear();
        m_progress = 0;
        QNetworkRequest request(archiveUrl);
        request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
        m_reply = m_network.get(request);
        connect(m_reply, &QNetworkReply::downloadProgress, this, [this](qint64 received, qint64 total) {
            m_progress = total > 0 ? qreal(received) / total : 0;
            Q_EMIT changed();
        });
        connect(m_reply, &QNetworkReply::finished, this, &CursorsModule::downloaded);
        Q_EMIT changed();
    }

    Q_INVOKABLE void use(const QString &theme)
    {
        m_busy = true;
        Q_EMIT changed();
        auto *process = new QProcess(this);
        connect(process, &QProcess::finished, this, [this, process] {
            process->deleteLater();
            m_busy = false;
            KSharedConfig::openConfig(u"kcminputrc"_s)->reparseConfiguration();
            Q_EMIT changed();
        });
        process->start(u"plasma-apply-cursortheme"_s, {theme});
    }

    // Removes the downloaded theme, going back to ours if it was in use.
    Q_INVOKABLE void remove()
    {
        if (themeDirectories.contains(current())) {
            use(ownTheme);
        }
        for (const QString &directory : themeDirectories) {
            QDir(iconsDirectory() + u"/"_s + directory).removeRecursively();
        }
        Q_EMIT changed();
    }

Q_SIGNALS:
    void changed();

private:
    void fail(const QString &message)
    {
        m_error = message;
        m_busy = false;
        Q_EMIT changed();
    }

    void downloaded()
    {
        QNetworkReply *reply = m_reply;
        m_reply = nullptr;
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            fail(i18nc("@info error, %1 is the reason", "The download failed: %1", reply->errorString()));
            return;
        }
        const QByteArray data = reply->readAll();
        if (QCryptographicHash::hash(data, QCryptographicHash::Sha256).toHex() != archiveSha256) {
            fail(i18nc("@info error", "The downloaded file is not the expected one, so it was not used."));
            return;
        }

        QDir().mkpath(iconsDirectory());
        // Unpacked next to its destination, then moved in place.
        auto staging = std::make_shared<QTemporaryDir>(iconsDirectory() + u"/.@DISTRO_ID@-download-XXXXXX"_s);
        QFile archive(staging->filePath(u"theme.tar.xz"_s));
        if (!staging->isValid() || !archive.open(QIODevice::WriteOnly) || archive.write(data) != data.size()) {
            fail(i18nc("@info error", "The pointer theme could not be saved."));
            return;
        }
        archive.close();

        m_busy = true;
        auto *tar = new QProcess(this);
        connect(tar, &QProcess::finished, this, [this, tar, staging](int exitCode, QProcess::ExitStatus status) {
            tar->deleteLater();
            if (status != QProcess::NormalExit || exitCode != 0) {
                fail(i18nc("@info error", "The pointer theme could not be unpacked."));
                return;
            }
            for (const QString &directory : themeDirectories) {
                const QString target = iconsDirectory() + u"/"_s + directory;
                QDir(target).removeRecursively();
                QDir().rename(staging->filePath(directory), target);
                QFile::copy(staging->filePath(u"LICENSE"_s), target + u"/LICENSE"_s);
            }
            m_busy = false;
            use(themeDirectories.first());
        });
        tar->start(u"tar"_s, {u"-xJf"_s, archive.fileName(), u"-C"_s, staging->path()});
        Q_EMIT changed();
    }

    QNetworkAccessManager m_network;
    QNetworkReply *m_reply = nullptr;
    bool m_busy = false;
    qreal m_progress = 0;
    QString m_error;
};

K_PLUGIN_CLASS_WITH_JSON(CursorsModule, "kcm_@DISTRO_ID@_cursors.json")

#include "cursorsmodule.moc"
