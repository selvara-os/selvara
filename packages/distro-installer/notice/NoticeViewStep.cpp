// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "NoticeViewStep.h"

#include "utils/Retranslator.h"
#include "utils/Variant.h"

#include <QApplication>
#include <QCheckBox>
#include <QMainWindow>
#include <QTimer>
#include <QLabel>
#include <QProcess>
#include <QVBoxLayout>

CALAMARES_PLUGIN_FACTORY_DEFINITION(NoticeViewStepFactory, registerPlugin<NoticeViewStep>();)

namespace
{
Calamares::Locale::TranslatedString translated(const QVariantMap &map, const QString &key)
{
    return map.contains(key) ? Calamares::Locale::TranslatedString(map, key) : Calamares::Locale::TranslatedString(QString());
}
}

NoticeViewStep::NoticeViewStep(QObject *parent)
    : Calamares::ViewStep(parent)
{
}

NoticeViewStep::~NoticeViewStep()
{
    if (m_widget && !m_widget->parent()) {
        delete m_widget;
    }
}

QString NoticeViewStep::prettyName() const
{
    return m_step.get();
}

QWidget *NoticeViewStep::widget()
{
    if (m_widget) {
        return m_widget;
    }
    m_widget = new QWidget;
    auto *layout = new QVBoxLayout(m_widget);
    layout->setContentsMargins(0, 0, 0, 0);
    layout->setSpacing(18);

    m_title = new QLabel;
    m_title->setObjectName(QStringLiteral("noticeTitle"));
    m_title->setWordWrap(true);
    QFont titleFont = m_title->font();
    // As the title and the text of the QML pages (Style.title, Style.body).
    titleFont.setPixelSize(26);
    titleFont.setWeight(QFont::DemiBold);
    m_title->setFont(titleFont);
    layout->addWidget(m_title);

    m_text = new QLabel;
    m_text->setObjectName(QStringLiteral("noticeText"));
    m_text->setWordWrap(true);
    m_text->setTextFormat(Qt::PlainText);
    QFont textFont = m_text->font();
    textFont.setPixelSize(15);
    m_text->setFont(textFont);
    layout->addWidget(m_text);

    if (m_detectSystems) {
        m_systems = new QLabel;
        m_systems->setObjectName(QStringLiteral("noticeSystems"));
        m_systems->setWordWrap(true);
        m_systems->setTextFormat(Qt::RichText);
        m_systems->setFont(textFont);
        layout->addWidget(m_systems);
    }

    if (m_confirm) {
        m_check = new QCheckBox;
        m_check->setObjectName(QStringLiteral("noticeConfirm"));
        m_check->setFont(textFont);
        connect(m_check, &QCheckBox::toggled, this, [this](bool checked) {
            Q_EMIT nextStatusChanged(checked);
        });
        layout->addSpacing(8);
        layout->addWidget(m_check);
    }
    layout->addStretch(1);

    CALAMARES_RETRANSLATE_FOR(m_widget, retranslate(););
    return m_widget;
}

void NoticeViewStep::retranslate()
{
    m_title->setText(m_titleString.get());
    m_title->setAccessibleName(m_titleString.get());
    m_text->setText(m_textString.get());
    if (m_check) {
        m_check->setText(m_confirmString.get());
        m_check->setAccessibleName(m_confirmString.get());
    }
    if (m_systems) {
        showSystems();
    }
    // After Calamares' own retranslation, which sets its generic title.
    QTimer::singleShot(0, this, &NoticeViewStep::applyWindowTitle);
}

// The window title in the chosen language ("Programma di installazione di
// @DISTRO_NAME@"), which Calamares' own translations word differently.
void NoticeViewStep::applyWindowTitle()
{
    const QString title = m_windowTitle.get();
    if (title.isEmpty()) {
        return;
    }
    const auto windows = QApplication::topLevelWidgets();
    for (QWidget *window : windows) {
        if (qobject_cast<QMainWindow *>(window)) {
            window->setWindowTitle(title);
        }
    }
}

// The same margins as the installer's QML pages: 32 px of their own
// (Style.spacingXXL) and the 12 Calamares puts around a QML page.
QSize NoticeViewStep::widgetMargins(Qt::Orientations)
{
    return QSize(44, 44);
}

bool NoticeViewStep::isNextEnabled() const
{
    return !m_confirm || (m_check && m_check->isChecked());
}

bool NoticeViewStep::isBackEnabled() const
{
    return true;
}

bool NoticeViewStep::isAtBeginning() const
{
    return true;
}

bool NoticeViewStep::isAtEnd() const
{
    return true;
}

Calamares::JobList NoticeViewStep::jobs() const
{
    return {};
}

void NoticeViewStep::onActivate()
{
    if (m_detectSystems && !m_detected && !m_detector) {
        startDetection();
    }
    Q_EMIT nextStatusChanged(isNextEnabled());
}

// The detection command prints one line per system it finds; it runs in
// the background so that the page never waits on the disks.
void NoticeViewStep::startDetection()
{
    m_detector = new QProcess(this);
    connect(m_detector, &QProcess::finished, this, [this](int, QProcess::ExitStatus) {
        const QString output = QString::fromUtf8(m_detector->readAllStandardOutput());
        for (const QString &line : output.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
            const QString system = line.trimmed();
            if (!system.isEmpty() && !m_found.contains(system)) {
                m_found.append(system);
            }
        }
        m_detected = true;
        m_detector->deleteLater();
        m_detector = nullptr;
        showSystems();
    });
    connect(m_detector, &QProcess::errorOccurred, this, [this](QProcess::ProcessError) {
        if (m_detector && m_detector->state() == QProcess::NotRunning) {
            m_detected = true;
            m_detector->deleteLater();
            m_detector = nullptr;
            showSystems();
        }
    });
    m_detector->start(m_detectCommand, {});
    showSystems();
}

void NoticeViewStep::showSystems()
{
    if (!m_systems) {
        return;
    }
    if (!m_detected) {
        m_systems->setText(m_searchingString.get().toHtmlEscaped());
        return;
    }
    if (m_found.isEmpty()) {
        m_systems->setText(m_noneString.get().toHtmlEscaped());
        return;
    }
    // Each line is "<kind><tab><name>": the kind's text in the page's
    // language, with the name (a Linux distribution's, a boot loader's
    // directory) in place of %1 (ADR-0323).
    QStringList shown;
    for (const QString &system : std::as_const(m_found)) {
        const QString kind = system.section(QLatin1Char('\t'), 0, 0);
        const QString name = system.section(QLatin1Char('\t'), 1);
        const auto it = m_systemStrings.constFind(kind);
        QString text = it != m_systemStrings.constEnd() ? it->get() : QString();
        text = text.isEmpty() ? (name.isEmpty() ? kind : name) : text.replace(QStringLiteral("%1"), name);
        if (!shown.contains(text)) {
            shown.append(text);
        }
    }
    QString html = QStringLiteral("<p>%1</p><ul>").arg(m_foundString.get().toHtmlEscaped());
    for (const QString &system : std::as_const(shown)) {
        html += QStringLiteral("<li>%1</li>").arg(system.toHtmlEscaped());
    }
    html += QStringLiteral("</ul><p>%1</p>").arg(m_keptString.get().toHtmlEscaped());
    m_systems->setText(html);
}

void NoticeViewStep::setConfigurationMap(const QVariantMap &map)
{
    m_step = translated(map, QStringLiteral("step"));
    m_titleString = translated(map, QStringLiteral("title"));
    m_textString = translated(map, QStringLiteral("text"));
    m_confirm = map.contains(QStringLiteral("confirm"));
    m_confirmString = translated(map, QStringLiteral("confirm"));
    m_detectSystems = Calamares::getBool(map, QStringLiteral("detectSystems"), false);
    m_detectCommand = Calamares::getString(map, QStringLiteral("detectCommand"));
    if (m_detectCommand.isEmpty()) {
        m_detectSystems = false;
    }
    m_searchingString = translated(map, QStringLiteral("searching"));
    m_foundString = translated(map, QStringLiteral("found"));
    m_keptString = translated(map, QStringLiteral("kept"));
    m_noneString = translated(map, QStringLiteral("none"));
    for (auto it = map.constBegin(); it != map.constEnd(); ++it) {
        const QString &key = it.key();
        if (key.startsWith(QStringLiteral("system-")) && !key.contains(QLatin1Char('['))) {
            m_systemStrings.insert(key.mid(7), translated(map, key));
        }
    }
    m_windowTitle = translated(map, QStringLiteral("windowTitle"));
}
