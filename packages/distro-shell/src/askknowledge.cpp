/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "askknowledge.h"

#include <QRegularExpression>
#include <QStringList>

using namespace Qt::StringLiterals;

namespace
{
struct KnowledgeEntry
{
    QStringList keywords;
    QString text;
};

const QList<KnowledgeEntry> entries{
    {{u"selvaraos"_s, u"base"_s, u"debian"_s, u"trixie"_s, u"desktop"_s, u"wayland"_s, u"kwin"_s,
      u"plasma"_s, u"architecture"_s, u"hardware"_s, u"ram"_s, u"memory"_s, u"amd64"_s, u"arm64"_s,
      u"x86_64"_s},
     u"SelvaraOS @DISTRO_VERSION_NAME@ (@DISTRO_VERSION@) is based on Debian stable (Trixie). Its desktop uses KWin and KDE Plasma background services with Selvara Shell in place of plasmashell. The documented minimum hardware target is 4 GB RAM and x86_64 or arm64; this target is not a guarantee for every device. (Source: docs/brief.md, sections 2.0 and 3.1.)"_s},
    {{u"ask"_s, u"assistant"_s, u"privacy"_s, u"provider"_s, u"key"_s, u"wallet"_s, u"network"_s,
      u"search"_s, u"disclosure"_s, u"local"_s, u"loopback"_s},
     u"Spotlight Ask is off by default. To send a question, the user must enable Ask in Settings > Desktop & Dock > Search, accept the provider disclosure, and submit a non-empty question. Hosted-provider keys are read from KWallet only when sending; a local loopback model server can work without a key. The optional Selvara Assistant reuses this provider setup. Its chat history stays in memory unless on-device saving is enabled; Temporary Chat is not saved, and saved chats can be deleted in the app. (Sources: docs/decisions.md, ADR-0013 and ADR-0156; packages/distro-shell/src/askclient.cpp; assistantconversationstore.cpp.)"_s},
    {{u"shortcut"_s, u"shortcuts"_s, u"spotlight"_s, u"meta"_s, u"space"_s, u"alt"_s, u"f2"_s,
      u"search"_s, u"launcher"_s, u"keyboard"_s},
     u"Spotlight opens with Meta+Space by default. Alt+Space and Alt+F2 are also registered. With the macOS shortcut scheme, Ctrl+Space is added. (Sources: docs/decisions.md, ADR-0120; packages/distro-shell/src/spotlightengine.cpp.)"_s},
    {{u"update"_s, u"updates"_s, u"upgrade"_s, u"software"_s, u"security"_s, u"install"_s},
     u"Settings has a Software Update page for reviewing and choosing updates. The Privacy page states that an installed system checks for Debian security fixes once a day and installs them without restarting; this can be turned off in Software Update, and a trial session checks for nothing. (Sources: packages/distro-settings/updates/updatesmodule.cpp and packages/distro-settings/privacy/ui/main.qml.)"_s},
    {{u"driver"_s, u"drivers"_s, u"graphics"_s, u"gpu"_s, u"nvidia"_s, u"wireless"_s, u"wifi"_s,
      u"secure"_s, u"boot"_s},
     u"Settings > System Drivers reports detected graphics cards and wireless adapters, their active driver and source, open-source status and Secure Boot state. It offers a driver installation action only when the Selvara driver helper is available. (Sources: packages/distro-settings/drivers/driversmodule.h and packages/distro-settings/drivers/ui/main.qml.)"_s},
    {{u"migration"_s, u"migrate"_s, u"transfer"_s, u"import"_s, u"files"_s, u"browser"_s, u"bookmarks"_s,
      u"linux"_s, u"external"_s, u"disk"_s},
     u"The Migration Assistant can discover other Linux installations and readable external disks, then offer files, browser data, Wi-Fi networks and apps for transfer. Its source-disk scanner mounts supported filesystems read-only and avoids journal replay where needed. Windows and macOS migration are not implemented in this release. (Sources: packages/distro-migration/src/core/inspector.cpp, packages/distro-migration/src/diskscan.cpp and packages/distro-migration/src/qml/Main.qml.)"_s},
    {{u"rings"_s, u"snapshot"_s, u"snapshots"_s, u"rollback"_s, u"recover"_s, u"recovery"_s,
      u"failed"_s, u"restore"_s, u"btrfs"_s},
     u"SelvaraOS uses Rings to manage system snapshots. The offline update helper makes a pre-update snapshot when the system supports it and attempts rollback if the update fails and a snapshot is available. Snapshot protection is not available on every filesystem or installation, so an upgrade may not have an automatic rollback path. (Sources: packages/distro-base/updates/offline-update and packages/distro-base/rings/rings.sh.)"_s},
    {{u"store"_s, u"flatpak"_s, u"flathub"_s, u"debian"_s, u"repository"_s, u"repositories"_s,
      u"install"_s, u"apps"_s, u"applications"_s},
     u"Selvara Store combines configured Flatpak remotes with Debian and Selvara package sources. Catalog entries retain their source identity; Flatpak operations use Flatpak, and Debian package operations use PackageKit. (Sources: packages/distro-store/src/catalog.cpp and packages/distro-store/src/app.h.)"_s},
};

QStringList words(const QString &text)
{
    static const QRegularExpression separator(u"[^\\p{L}\\p{N}_]+"_s);
    QStringList result = text.toCaseFolded().split(separator, Qt::SkipEmptyParts);
    result.removeDuplicates();
    return result;
}
}

QString AskKnowledge::contextForQuestion(const QString &question)
{
    const QStringList queryWords = words(question);
    QStringList relevant;
    for (const KnowledgeEntry &entry : entries) {
        bool matched = false;
        for (const QString &keyword : entry.keywords) {
            if (queryWords.contains(keyword)) {
                matched = true;
                break;
            }
        }
        if (matched) {
            relevant.append(entry.text);
        }
    }
    return relevant.join(u"\n\n"_s);
}
