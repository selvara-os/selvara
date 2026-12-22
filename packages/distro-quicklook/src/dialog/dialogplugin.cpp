// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Quick Look in open and save dialogs, first half (ADR-0925): a Qt generic
// plugin that the session loads into every Qt program through
// QT_QPA_GENERIC_PLUGINS. It links QtCore and QtGui only and does one thing:
// when the focus moves to a widget inside a file dialog (KFileWidget), it
// loads the second half, which has the widgets, KIO and D-Bus code. Programs
// without a file dialog never load that.

#include <QCoreApplication>
#include <QGenericPlugin>
#include <QGuiApplication>
#include <QLoggingCategory>
#include <QPluginLoader>

Q_LOGGING_CATEGORY(DIALOG_STUB, "org.@DISTRO_ID@.quicklook.dialog", QtWarningMsg)

namespace
{
class FocusWatcher : public QObject
{
public:
    FocusWatcher()
    {
        connect(qGuiApp, &QGuiApplication::focusObjectChanged, this, &FocusWatcher::focusMoved);
    }

private:
    void focusMoved(QObject *focus)
    {
        if (m_failed || !focus || !focus->isWidgetType()) {
            return;
        }
        QObject *dialog = focus->parent();
        while (dialog && !dialog->inherits("KFileWidget")) {
            dialog = dialog->parent();
        }
        if (!dialog) {
            return;
        }
        if (!m_look) {
            QPluginLoader loader(QStringLiteral("@DISTRO_ID@/@DISTRO_ID@quicklookfiledialog"));
            m_look = loader.instance();
            if (!m_look) {
                m_failed = true;
                qCWarning(DIALOG_STUB) << "no Quick Look in file dialogs:" << loader.errorString();
                return;
            }
        }
        QMetaObject::invokeMethod(m_look, "attach", Qt::DirectConnection, Q_ARG(QObject *, focus));
    }

    QObject *m_look = nullptr;
    bool m_failed = false;
};
}

class QuickLookDialogPlugin : public QGenericPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QGenericPluginFactoryInterface_iid FILE "dialogplugin.json")

public:
    QObject *create(const QString &key, const QString &) override
    {
        // The variable may name the plugin twice (the session reloaded its
        // environment): one watcher per program is enough.
        if (key.compare(QLatin1String("@DISTRO_ID@quicklookdialog"), Qt::CaseInsensitive) != 0 || !qGuiApp
            || qGuiApp->property("_@DISTRO_ID@_quicklookdialog").toBool()) {
            return nullptr;
        }
        qGuiApp->setProperty("_@DISTRO_ID@_quicklookdialog", true);
        // Qt owns what a generic plugin returns and deletes it when the
        // program ends: with a parent as well it would be deleted twice.
        return new FocusWatcher;
    }
};

#include "dialogplugin.moc"
