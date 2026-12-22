// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// A program with a file dialog starts with Quick Look's dialog plugin, puts
// the focus on the dialog's file view, and ends. Every Qt program of the
// session loads the plugin, so ending cleanly matters as much as loading it:
// the test fails on a crash at exit.

#include <KDirOperator>
#include <KFileWidget>

#include <QAbstractItemView>
#include <QApplication>
#include <QDir>
#include <QPluginLoader>

#include <cstdio>

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    if (!app.property("_@DISTRO_ID@_quicklookdialog").toBool()) {
        std::fprintf(stderr, "the plugin was not loaded\n");
        return 1;
    }
    KFileWidget dialog(QUrl::fromLocalFile(QDir::currentPath()));
    dialog.show();
    dialog.activateWindow();
    QCoreApplication::processEvents();
    QAbstractItemView *view = dialog.dirOperator()->view();
    view->setFocus();
    QCoreApplication::processEvents();
    QPluginLoader helper(QStringLiteral("@DISTRO_ID@/@DISTRO_ID@quicklookfiledialog"));
    if (app.focusWidget() != view || !helper.isLoaded()) {
        std::fprintf(stderr, "the focus on the file view did not load the dialog's half\n");
        return 1;
    }
    return 0;
}
