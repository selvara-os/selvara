// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

// Draws the decoration plugin offscreen, without KWin, through a stand-in
// KDecoration bridge (the way kde-gtk-config draws decoration buttons), and
// writes the title bar as PNG pictures for the tests and for review:
//
//   render-decoration PLUGIN OUTPUT_DIR
//
// For each variant (dark, light), scale (1.0, 1.25, 1.5, 2.0), side (left,
// right) and state (rest, lit), OUTPUT_DIR/<variant>-<scale>-<side>-<state>
// .png is the title bar in device pixels over the theme's background, and
// OUTPUT_DIR/cells.txt lists where each button cell is, in device pixels,
// for tests/check-dot-buttons.py. The data files are found through
// XDG_DATA_DIRS like in the session.
//
// With RENDER_KWINRC set to a kwinrc file, draws one title bar,
// OUTPUT_DIR/kwinrc-1.00-<side>-rest.png, with the buttons that file's
// ButtonsOnLeft and ButtonsOnRight name (KWin's letters, X close,
// I minimize, A maximize, N the application menu of the taskbar layout),
// so a test can follow the side setting from kwinrc to the decoration;
// with N the window has an application menu.
//
// RENDER_FONTS may name a folder of font files to load first (the
// system's Geist, which the build container does not have).

#include <KDecoration3/DecoratedWindow>
#include <KDecoration3/Decoration>
#include <KDecoration3/DecorationButton>
#include <KDecoration3/DecorationButtonGroup>
#include <KDecoration3/DecorationSettings>
#include <KDecoration3/Private/DecoratedWindowPrivate>
#include <KDecoration3/Private/DecorationBridge>
#include <KDecoration3/Private/DecorationSettingsPrivate>

#include <KConfig>
#include <KConfigGroup>
#include <KPluginFactory>

#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QHoverEvent>
#include <QImage>
#include <QPainter>
#include <QPluginLoader>
#include <QTextStream>
#include <QTimer>

#include <cstdio>

using namespace KDecoration3;

namespace
{

struct Options {
    bool dark = true;
    bool left = true;
    qreal scale = 1.0;
    // Set from RENDER_KWINRC: the buttons on each side, else the side
    // setting's two orders.
    bool fromKwinrc = false;
    QList<DecorationButtonType> leftButtons;
    QList<DecorationButtonType> rightButtons;
    bool applicationMenu = false;
};

QList<DecorationButtonType> buttonsFromLetters(const QString &letters)
{
    QList<DecorationButtonType> buttons;
    for (const QChar letter : letters) {
        if (letter == QLatin1Char('X')) {
            buttons.append(DecorationButtonType::Close);
        } else if (letter == QLatin1Char('I')) {
            buttons.append(DecorationButtonType::Minimize);
        } else if (letter == QLatin1Char('A')) {
            buttons.append(DecorationButtonType::Maximize);
        } else if (letter == QLatin1Char('N')) {
            buttons.append(DecorationButtonType::ApplicationMenu);
        }
    }
    return buttons;
}

class TestWindow : public DecoratedWindowPrivateV2
{
public:
    TestWindow(DecoratedWindow *window, Decoration *decoration, const Options &options)
        : DecoratedWindowPrivateV2(window, decoration)
        , m_options(options)
    {
        const QColor ground = options.dark ? QColor(0x1C, 0x1C, 0x1E) : QColor(0xF2, 0xF2, 0xF4);
        m_palette.setColor(QPalette::Window, ground);
    }
    bool isActive() const override { return true; }
    QString caption() const override { return QStringLiteral("Documents"); }
    bool isOnAllDesktops() const override { return false; }
    bool isShaded() const override { return false; }
    QIcon icon() const override { return {}; }
    bool isMaximized() const override { return false; }
    bool isMaximizedHorizontally() const override { return false; }
    bool isMaximizedVertically() const override { return false; }
    bool isKeepAbove() const override { return false; }
    bool isKeepBelow() const override { return false; }
    bool isCloseable() const override { return true; }
    bool isMaximizeable() const override { return true; }
    bool isMinimizeable() const override { return true; }
    bool providesContextHelp() const override { return false; }
    bool isModal() const override { return false; }
    bool isShadeable() const override { return false; }
    bool isMoveable() const override { return true; }
    bool isResizeable() const override { return true; }
    qreal width() const override { return 420; }
    qreal height() const override { return 120; }
    QSizeF size() const override { return QSizeF(width(), height()); }
    QPalette palette() const override { return m_palette; }
    Qt::Edges adjacentScreenEdges() const override { return {}; }
    qreal scale() const override { return m_options.scale; }
    qreal nextScale() const override { return m_options.scale; }
    void requestShowToolTip(const QString &) override { }
    void requestHideToolTip() override { }
    void requestClose() override { }
    void requestToggleMaximization(Qt::MouseButtons) override { }
    void requestMinimize() override { }
    void requestContextHelp() override { }
    void requestToggleOnAllDesktops() override { }
    void requestToggleShade() override { }
    void requestToggleKeepAbove() override { }
    void requestToggleKeepBelow() override { }
    void requestShowWindowMenu(const QRect &) override { }
    QString windowClass() const override { return QStringLiteral("render-decoration"); }
    bool hasApplicationMenu() const override { return m_options.applicationMenu; }
    bool isApplicationMenuActive() const override { return false; }
    void showApplicationMenu(int) override { }
    void requestShowApplicationMenu(const QRect &, int) override { }
    QString applicationMenuServiceName() const override { return {}; }
    QString applicationMenuObjectPath() const override { return {}; }

private:
    Options m_options;
    QPalette m_palette;
};

class TestSettings : public DecorationSettingsPrivate
{
public:
    TestSettings(DecorationSettings *parent, const Options &options)
        : DecorationSettingsPrivate(parent)
        , m_options(options)
    {
    }
    bool isOnAllDesktopsAvailable() const override { return false; }
    bool isAlphaChannelSupported() const override { return true; }
    bool isCloseOnDoubleClickOnMenu() const override { return false; }
    // The orders the side setting writes into kwinrc (XIA or IAX).
    QList<DecorationButtonType> decorationButtonsLeft() const override
    {
        if (m_options.fromKwinrc) {
            return m_options.leftButtons;
        }
        if (!m_options.left) {
            return {};
        }
        return {DecorationButtonType::Close, DecorationButtonType::Minimize, DecorationButtonType::Maximize};
    }
    QList<DecorationButtonType> decorationButtonsRight() const override
    {
        if (m_options.fromKwinrc) {
            return m_options.rightButtons;
        }
        if (m_options.left) {
            return {};
        }
        return {DecorationButtonType::Minimize, DecorationButtonType::Maximize, DecorationButtonType::Close};
    }
    BorderSize borderSize() const override { return BorderSize::Normal; }
    QFont font() const override
    {
        // The title font of the system ([WM] activeFont in kdeglobals of
        // @DISTRO_ID@-base).
        QFont font(QStringLiteral("Geist"), 10);
        font.setWeight(QFont::DemiBold);
        return font;
    }

private:
    Options m_options;
};

class TestBridge : public DecorationBridge
{
public:
    explicit TestBridge(const Options &options)
        : m_options(options)
    {
    }
    std::unique_ptr<DecoratedWindowPrivate> createClient(DecoratedWindow *client, Decoration *decoration) override
    {
        return std::make_unique<TestWindow>(client, decoration, m_options);
    }
    std::unique_ptr<DecorationSettingsPrivate> settings(DecorationSettings *parent) override
    {
        return std::make_unique<TestSettings>(parent, m_options);
    }

private:
    Options m_options;
};

void wait(int ms)
{
    QElapsedTimer clock;
    clock.start();
    while (clock.elapsed() < ms) {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 5);
    }
}

bool render(KPluginFactory *factory, const Options &options, bool lit, const QString &file, QTextStream &cells, const QString &name)
{
    TestBridge bridge(options);
    const QVariantMap args({{QStringLiteral("bridge"), QVariant::fromValue(static_cast<DecorationBridge *>(&bridge))}});
    std::unique_ptr<Decoration> decoration(factory->create<Decoration>(nullptr, QVariantList({args})));
    if (!decoration) {
        std::fprintf(stderr, "the plugin made no decoration\n");
        return false;
    }
    decoration->setSettings(std::make_shared<DecorationSettings>(&bridge));
    decoration->create();
    if (!decoration->init()) {
        std::fprintf(stderr, "the decoration did not start\n");
        return false;
    }
    decoration->apply(decoration->nextState()->clone());

    if (lit) {
        // The pointer comes onto the title bar, away from the buttons;
        // the colour settles within the spring's time.
        const QPointF point(decoration->size().width() / 2, 4);
        QHoverEvent enter(QEvent::HoverEnter, point, point, QPointF());
        QCoreApplication::sendEvent(decoration.get(), &enter);
        wait(600);
    }

    const qreal scale = options.scale;
    const QSize pixels(qRound(decoration->size().width() * scale), qRound(decoration->borderTop() * scale));
    QImage image(pixels, QImage::Format_ARGB32_Premultiplied);
    image.setDevicePixelRatio(scale);
    image.fill(options.dark ? QColor(0x1C, 0x1C, 0x1E) : QColor(0xF2, 0xF2, 0xF4));
    {
        QPainter painter(&image);
        decoration->paint(&painter, QRectF(QPointF(0, 0), decoration->size()));
    }
    image.setDevicePixelRatio(1);
    if (!image.save(file)) {
        std::fprintf(stderr, "could not write %s\n", qPrintable(file));
        return false;
    }

    // Where the buttons are, in device pixels, in the order they are drawn.
    const QList<DecorationButtonGroup *> groups = decoration->findChildren<DecorationButtonGroup *>();
    for (DecorationButtonGroup *group : groups) {
        const auto buttons = group->buttons();
        for (DecorationButton *button : buttons) {
            const QRectF cell = button->geometry();
            const char *type = button->type() == DecorationButtonType::Close ? "close"
                : button->type() == DecorationButtonType::Minimize          ? "minimize"
                                                                             : "maximize";
            cells << name << ' ' << type << ' ' << cell.x() * scale << ' ' << cell.y() * scale << ' ' << cell.width() * scale << ' '
                  << cell.height() * scale << '\n';
        }
    }
    return true;
}

} // namespace

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    const QStringList arguments = app.arguments();
    if (arguments.size() != 3) {
        std::fprintf(stderr, "usage: render-decoration PLUGIN OUTPUT_DIR\n");
        return 2;
    }
    const QString fonts = qEnvironmentVariable("RENDER_FONTS");
    if (!fonts.isEmpty()) {
        const QDir folder(fonts);
        const QStringList files = folder.entryList({QStringLiteral("*.ttf"), QStringLiteral("*.otf")}, QDir::Files);
        for (const QString &file : files) {
            QFontDatabase::addApplicationFont(folder.filePath(file));
        }
    }
    QPluginLoader loader(arguments.at(1));
    auto *factory = qobject_cast<KPluginFactory *>(loader.instance());
    if (!factory) {
        std::fprintf(stderr, "cannot load %s: %s\n", qPrintable(arguments.at(1)), qPrintable(loader.errorString()));
        return 1;
    }

    QFile cellsFile(arguments.at(2) + QStringLiteral("/cells.txt"));
    if (!cellsFile.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        std::fprintf(stderr, "cannot write cells.txt\n");
        return 1;
    }
    QTextStream cells(&cellsFile);

    const QString kwinrc = qEnvironmentVariable("RENDER_KWINRC");
    if (!kwinrc.isEmpty()) {
        // KWin's group and keys (decorations/settings.cpp), read as KWin
        // reads them: a missing key keeps KWin's default.
        const KConfig config(kwinrc, KConfig::SimpleConfig);
        const KConfigGroup group(&config, QStringLiteral("org.kde.kdecoration2"));
        Options options;
        options.fromKwinrc = true;
        options.leftButtons = buttonsFromLetters(group.readEntry("ButtonsOnLeft", QStringLiteral("MS")));
        options.rightButtons = buttonsFromLetters(group.readEntry("ButtonsOnRight", QStringLiteral("HIAX")));
        options.left = !options.leftButtons.isEmpty();
        options.applicationMenu = options.leftButtons.contains(DecorationButtonType::ApplicationMenu) || options.rightButtons.contains(DecorationButtonType::ApplicationMenu);
        const QString name = QStringLiteral("kwinrc-1.00-%1-rest").arg(options.left ? QStringLiteral("left") : QStringLiteral("right"));
        return render(factory, options, false, arguments.at(2) + QLatin1Char('/') + name + QStringLiteral(".png"), cells, name) ? 0 : 1;
    }

    const QList<qreal> scales = {1.0, 1.25, 1.5, 2.0};
    for (bool dark : {true, false}) {
        for (qreal scale : scales) {
            for (bool left : {true, false}) {
                for (bool lit : {false, true}) {
                    Options options;
                    options.dark = dark;
                    options.left = left;
                    options.scale = scale;
                    const QString name = QStringLiteral("%1-%2-%3-%4")
                                             .arg(dark ? QStringLiteral("dark") : QStringLiteral("light"))
                                             .arg(QString::number(scale, 'f', 2))
                                             .arg(left ? QStringLiteral("left") : QStringLiteral("right"))
                                             .arg(lit ? QStringLiteral("lit") : QStringLiteral("rest"));
                    if (!render(factory, options, lit, arguments.at(2) + QLatin1Char('/') + name + QStringLiteral(".png"), cells, name)) {
                        return 1;
                    }
                }
            }
        }
    }
    return 0;
}
