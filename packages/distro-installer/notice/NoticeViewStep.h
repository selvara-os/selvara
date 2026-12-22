// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "DllMacro.h"
#include "locale/TranslatableConfiguration.h"
#include "utils/PluginFactory.h"
#include "viewpages/ViewStep.h"

#include <QMap>
#include <QPointer>

class QCheckBox;
class QLabel;
class QProcess;
class QWidget;

// A page with a title, a text, the other systems found on the computer
// (detectSystems) and a confirmation checkbox (confirm). With a checkbox,
// Next stays disabled until it is ticked (ADR-0204).
class PLUGINDLLEXPORT NoticeViewStep : public Calamares::ViewStep
{
    Q_OBJECT

public:
    explicit NoticeViewStep(QObject *parent = nullptr);
    ~NoticeViewStep() override;

    QString prettyName() const override;
    QWidget *widget() override;
    QSize widgetMargins(Qt::Orientations panelSides) override;
    bool isNextEnabled() const override;
    bool isBackEnabled() const override;
    bool isAtBeginning() const override;
    bool isAtEnd() const override;
    Calamares::JobList jobs() const override;
    void onActivate() override;
    void setConfigurationMap(const QVariantMap &configurationMap) override;

private:
    void retranslate();
    void startDetection();
    void showSystems();
    void applyWindowTitle();

    QPointer<QWidget> m_widget;
    QLabel *m_title = nullptr;
    QLabel *m_text = nullptr;
    QLabel *m_systems = nullptr;
    QCheckBox *m_check = nullptr;
    QProcess *m_detector = nullptr;

    Calamares::Locale::TranslatedString m_step;
    Calamares::Locale::TranslatedString m_titleString;
    Calamares::Locale::TranslatedString m_textString;
    Calamares::Locale::TranslatedString m_confirmString;
    Calamares::Locale::TranslatedString m_searchingString;
    Calamares::Locale::TranslatedString m_foundString;
    Calamares::Locale::TranslatedString m_keptString;
    Calamares::Locale::TranslatedString m_noneString;
    Calamares::Locale::TranslatedString m_windowTitle;
    bool m_confirm = false;
    bool m_detectSystems = false;
    QString m_detectCommand;
    bool m_detected = false;
    QStringList m_found;
    QMap<QString, Calamares::Locale::TranslatedString> m_systemStrings;
};

CALAMARES_PLUGIN_FACTORY_DECLARATION(NoticeViewStepFactory)
