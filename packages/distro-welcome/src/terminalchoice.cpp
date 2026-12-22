// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "terminalchoice.h"

#include <KConfigGroup>

#include <QFile>
#include <QSaveFile>

using namespace Qt::StringLiterals;

namespace TerminalChoice
{
bool migrate(const KSharedConfig::Ptr &globals, const KSharedConfig::Ptr &shared)
{
    KConfigGroup done = shared->group(u"Migrations"_s);
    if (done.readEntry("TerminalKitty", false)) {
        return false;
    }
    done.writeEntry("TerminalKitty", true, KConfig::Notify);
    shared->sync();

    KConfigGroup general = globals->group(u"General"_s);
    if (general.readEntry("TerminalService", QString()) != QString::fromLatin1(alacrittyService)) {
        return false;
    }
    general.deleteEntry("TerminalService", KConfig::Notify);
    general.deleteEntry("TerminalApplication", KConfig::Notify);
    globals->sync();
    return true;
}

void renamePins(const QString &file)
{
    QFile in(file);
    if (!in.open(QIODevice::ReadOnly)) {
        return;
    }
    const QByteArray text = in.readAll();
    in.close();
    const QByteArray old = QByteArray(alacrittyService);
    if (!text.contains(old)) {
        return;
    }
    QSaveFile out(file);
    if (out.open(QIODevice::WriteOnly)) {
        QByteArray changed = text;
        out.write(changed.replace(old, QByteArray(kittyService)));
        out.commit();
    }
}

bool applyFallback(const KSharedConfig::Ptr &globals, const Graphics &graphics, bool alacrittyInstalled, bool konsoleInstalled)
{
    KConfigGroup general = globals->group(u"General"_s);
    if (graphics.openGL33 || general.readEntry("TerminalService", QString()) != QString::fromLatin1(kittyService)) {
        return false;
    }
    if (alacrittyInstalled && graphics.openGLES2) {
        general.writeEntry("TerminalApplication", u"alacritty"_s, KConfig::Notify);
        general.writeEntry("TerminalService", QString::fromLatin1(alacrittyService), KConfig::Notify);
    } else if (konsoleInstalled) {
        general.writeEntry("TerminalApplication", u"konsole"_s, KConfig::Notify);
        general.writeEntry("TerminalService", QString::fromLatin1(konsoleService), KConfig::Notify);
    } else {
        return false;
    }
    globals->sync();
    return true;
}
}
