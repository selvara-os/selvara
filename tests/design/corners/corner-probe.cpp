// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The corner check (Nightly 3 Block 1 item 6): preloaded into a Qt Quick
// application (LD_PRELOAD), it finds every rounded shape on screen (an item
// with a radius and a colour: Rectangle, Kirigami's ShadowedRectangle), puts
// the controls among them in their normal, hover and pressed states, and
// compares the anti-aliased pixels of every rounded corner with what lies
// behind the shape. A pixel on the curve must be a blend of the background
// behind it and the shape's own edge colour; one outside the curve must be
// the background. A corner pixel darker (or lighter) than both is a
// failure: the dark corner pixels of the report.
//
// What lies behind a shape is measured, not guessed: the window is drawn a
// second time with the shape made fully transparent (opacity 0 keeps every
// layout as it is).
//
//   PROBE_OUT=/dir          where the report and the zoomed crops go
//   PROBE_TAG=name          the name of this run in the report (page-theme)
//   PROBE_DELAY_MS=4000     when to start, after the application starts
//   PROBE_STATES=normal,hover,pressed
//   PROBE_SIZE=1280x860     resize the windows first (logical pixels)
//   PROBE_CROPS=3           how many passing corners of controls to save as
//                           zoomed crops (every failing corner is saved)
//   PROBE_QUIT=1            quit the application when done
//
// Report lines go to standard error, prefixed with "corner-probe:", and to
// PROBE_OUT/<tag>.txt: "FAIL ..." per failing corner, "SUMMARY ..." last.

#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFile>
#include <QGuiApplication>
#include <QImage>
#include <QMouseEvent>
#include <QPainter>
#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTextStream>
#include <QTimer>

#include <algorithm>
#include <cmath>
#include <vector>

namespace
{
constexpr int tolerance = 3;

struct Shape {
    QPointer<QQuickItem> item;
    QString name;
    bool control = false;
    int depth = 0;
};

QFile *reportFile = nullptr;

void report(const QString &line)
{
    qInfo("corner-probe: %s", qPrintable(line));
    if (reportFile) {
        QTextStream(reportFile) << line << '\n';
        reportFile->flush();
    }
}

void wait(int ms)
{
    QEventLoop loop;
    QTimer::singleShot(ms, &loop, &QEventLoop::quit);
    loop.exec();
}

qreal effectiveOpacity(const QQuickItem *item)
{
    qreal opacity = 1;
    for (; item; item = item->parentItem()) {
        if (!item->isVisible()) {
            return 0;
        }
        opacity *= item->opacity();
    }
    return opacity;
}

QRectF sceneRect(const QQuickItem *item)
{
    return item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
}

// The part of an item not cut off by a clipping parent.
QRectF visibleRect(const QQuickItem *item)
{
    QRectF rect = sceneRect(item);
    for (const QQuickItem *parent = item->parentItem(); parent; parent = parent->parentItem()) {
        if (parent->clip()) {
            rect &= sceneRect(parent);
        }
    }
    return rect;
}

bool inherits(const QObject *object, const char *className)
{
    for (const QMetaObject *meta = object->metaObject(); meta; meta = meta->superClass()) {
        if (qstrcmp(meta->className(), className) == 0) {
            return true;
        }
    }
    return false;
}

QString typeName(const QObject *object)
{
    QString name = QString::fromLatin1(object->metaObject()->className());
    const int marker = name.indexOf(QLatin1String("_QML"));
    if (marker > 0) {
        name.truncate(marker);
    }
    if (name.startsWith(QLatin1String("QQuick"))) {
        name.remove(0, 6);
    }
    return name;
}

// The control a shape belongs to: itself or a near parent.
QQuickItem *ownerControl(QQuickItem *item)
{
    QQuickItem *candidate = item;
    for (int level = 0; candidate && level < 3; ++level, candidate = candidate->parentItem()) {
        if (inherits(candidate, "QQuickControl")) {
            return candidate;
        }
    }
    return nullptr;
}

// A control of KDE's desktop style, drawn by the widget style (Kvantum)
// into a picture: no radius or colour to read.
bool isStyled(const QObject *object)
{
    if (!inherits(object, "KQuickStyleItem")) {
        return false;
    }
    static const QStringList framed{QStringLiteral("button"), QStringLiteral("toolbutton"), QStringLiteral("edit"), QStringLiteral("combobox"),
                                    QStringLiteral("spinbox"), QStringLiteral("tab"), QStringLiteral("itemrow"), QStringLiteral("menuitem"),
                                    QStringLiteral("tabframe"), QStringLiteral("frame")};
    return framed.contains(object->property("elementType").toString());
}

// The corner radius of the widget style's frames (packages/distro-artwork/
// tools/kvantum-theme.py): rows of lists and menus 5, the rest 6.
qreal styledRadius(const QObject *object)
{
    const QString element = object->property("elementType").toString();
    if (element == QLatin1String("itemrow") || element == QLatin1String("menuitem")) {
        return 5;
    }
    if (element == QLatin1String("tabframe")) {
        return 10;
    }
    return 6;
}

QString describe(QQuickItem *item, QQuickItem *control)
{
    QString text = typeName(item);
    if (!item->objectName().isEmpty()) {
        text += u'#' + item->objectName();
    }
    if (control && control != item) {
        text += QStringLiteral(" in ") + typeName(control);
        const QString label = control->property("text").toString();
        if (!label.isEmpty()) {
            text += QStringLiteral(" \"") + label.left(32) + u'"';
        }
    }
    const QRectF rect = sceneRect(item);
    text += QStringLiteral(" at %1,%2 %3x%4").arg(qRound(rect.x())).arg(qRound(rect.y())).arg(qRound(rect.width())).arg(qRound(rect.height()));
    return text;
}

qreal shapeRadius(QQuickItem *item)
{
    bool ok = false;
    const qreal radius = item->property("radius").toReal(&ok);
    return ok ? radius : 0;
}

bool drawsSomething(QQuickItem *item)
{
    const QColor color = item->property("color").value<QColor>();
    if (color.isValid() && color.alpha() > 0) {
        return true;
    }
    QObject *border = item->property("border").value<QObject *>();
    return border && border->property("width").toReal() > 0 && border->property("color").value<QColor>().alpha() > 0;
}

void collect(QQuickItem *item, QQuickWindow *window, int depth, std::vector<Shape> &shapes)
{
    if (!item || !item->isVisible() || item->opacity() <= 0.01) {
        return;
    }
    const QVariant color = item->property("color");
    const qreal radius = shapeRadius(item);
    if (isStyled(item) && item->width() >= 10 && item->height() >= 10 && effectiveOpacity(item) > 0.3) {
        const QRectF rect = sceneRect(item);
        const QRectF windowRect(0, 0, window->width(), window->height());
        if (visibleRect(item).adjusted(-0.5, -0.5, 0.5, 0.5).contains(rect) && windowRect.contains(rect)) {
            QQuickItem *control = ownerControl(item);
            const QString element = item->property("elementType").toString();
            shapes.push_back({item, describe(item, control) + QStringLiteral(" (widget style: ") + element + u')',
                              control != nullptr && rect.width() <= 480 && rect.height() <= 160, depth});
        }
    } else if (color.isValid() && color.canConvert<QColor>() && radius >= 3 && item->width() >= 10 && item->height() >= 10 && drawsSomething(item)
        && effectiveOpacity(item) > 0.3) {
        const QRectF rect = sceneRect(item);
        const QRectF shown = visibleRect(item);
        const QRectF windowRect(0, 0, window->width(), window->height());
        // Only shapes whole on screen: a corner cut by a scrolling view or
        // the window's edge is not drawn as a corner.
        if (shown.adjusted(-0.5, -0.5, 0.5, 0.5).contains(rect) && windowRect.contains(rect)) {
            QQuickItem *control = ownerControl(item);
            shapes.push_back({item, describe(item, control), control != nullptr && rect.width() <= 480 && rect.height() <= 160, depth});
        }
    }
    const auto children = item->childItems();
    for (QQuickItem *child : children) {
        collect(child, window, depth + 1, shapes);
    }
}

// The places of the visible children that draw over a shape: their pixels
// are the children's, not the shape's.
void childRects(QQuickItem *item, std::vector<QRectF> &rects)
{
    const auto children = item->childItems();
    for (QQuickItem *child : children) {
        if (!child->isVisible() || child->opacity() <= 0.01) {
            continue;
        }
        if (child->flags() & QQuickItem::ItemHasContents) {
            rects.push_back(sceneRect(child));
        }
        childRects(child, rects);
    }
}

QImage grab(QQuickWindow *window)
{
    QImage image = window->grabWindow().convertToFormat(QImage::Format_ARGB32_Premultiplied);
    // Device pixels throughout: the crops copy rectangles of them.
    image.setDevicePixelRatio(1);
    return image;
}

struct Pixel {
    int c[4];
};

Pixel pixelAt(const QImage &image, int x, int y)
{
    const QRgb rgb = image.pixel(std::clamp(x, 0, image.width() - 1), std::clamp(y, 0, image.height() - 1));
    return {{qRed(rgb), qGreen(rgb), qBlue(rgb), qAlpha(rgb)}};
}

QString hex(const Pixel &p)
{
    return QStringLiteral("#%1%2%3/%4")
        .arg(p.c[0], 2, 16, QLatin1Char('0'))
        .arg(p.c[1], 2, 16, QLatin1Char('0'))
        .arg(p.c[2], 2, 16, QLatin1Char('0'))
        .arg(p.c[3], 2, 16, QLatin1Char('0'));
}

int savedSamples = 0;
int failures = 0;
int cornersChecked = 0;
int shapesChecked = 0;
int failedCrops = 0;

void saveCrop(const QImage &shown, const QImage &behind, const QRect &box, const QString &file)
{
    constexpr int zoom = 12;
    const QRect area = box.adjusted(-3, -3, 3, 3).intersected(shown.rect());
    QImage sheet(area.width() * zoom * 2 + zoom, area.height() * zoom, QImage::Format_ARGB32);
    sheet.fill(Qt::white);
    QPainter painter(&sheet);
    painter.setRenderHint(QPainter::SmoothPixmapTransform, false);
    const auto flat = [](const QImage &image, const QRect &rect) {
        QImage part(rect.size(), QImage::Format_ARGB32);
        part.fill(Qt::black);
        QPainter p(&part);
        p.drawImage(QPoint(0, 0), image, rect);
        return part;
    };
    painter.drawImage(QRect(0, 0, area.width() * zoom, area.height() * zoom), flat(shown, area));
    painter.drawImage(QRect(area.width() * zoom + zoom, 0, area.width() * zoom, area.height() * zoom), flat(behind, area));
    painter.end();
    sheet.save(file);
}

// Checks the four corners of one shape. shown has the shape, behind the
// same frame without it.
void checkShape(const Shape &shape, const QString &state, const QImage &shown, const QImage &behind, qreal dpr, const QString &tag, const QString &out)
{
    QQuickItem *item = shape.item;
    if (!item) {
        return;
    }
    const QRectF logical = sceneRect(item);
    const qreal scale = item->width() > 0 ? logical.width() / item->width() : 1;
    QRectF rect(logical.x() * dpr, logical.y() * dpr, logical.width() * dpr, logical.height() * dpr);
    const bool styled = isStyled(item);
    if (styled) {
        // The frame the widget style drew: where the picture differs from
        // what lies behind (a style draws its frame inside the item's margins).
        const QRect area = rect.toAlignedRect().intersected(shown.rect());
        int left = area.right() + 1, right = area.left() - 1, top = area.bottom() + 1, bottom = area.top() - 1;
        for (int y = area.top(); y <= area.bottom(); ++y) {
            for (int x = area.left(); x <= area.right(); ++x) {
                const Pixel a = pixelAt(shown, x, y);
                const Pixel b = pixelAt(behind, x, y);
                int difference = 0;
                for (int i = 0; i < 4; ++i) {
                    difference = std::max(difference, std::abs(a.c[i] - b.c[i]));
                }
                if (difference > 2) {
                    left = std::min(left, x);
                    right = std::max(right, x);
                    top = std::min(top, y);
                    bottom = std::max(bottom, y);
                }
            }
        }
        // No frame in this state (a flat tool button or a tab at rest):
        // only its text and icon differ from the background.
        if (right - left + 1 < rect.width() * 0.75 || bottom - top + 1 < rect.height() * 0.6) {
            return;
        }
        rect = QRectF(left, top, right - left + 1, bottom - top + 1);
    }
    const qreal radius = std::min({(styled ? styledRadius(item) : shapeRadius(item)) * scale * dpr, rect.width() / 2, rect.height() / 2});
    QObject *border = item->property("border").value<QObject *>();
    const qreal edgeWidth = border ? border->property("width").toReal() * scale * dpr : 0;
    // The shape's own colours, as they come out over what lies behind.
    const qreal opacity = effectiveOpacity(item);
    const QColor fillColour = item->property("color").value<QColor>();
    const QColor borderColour = edgeWidth > 0 ? border->property("color").value<QColor>() : QColor(Qt::transparent);
    QObject *shadow = item->property("shadow").value<QObject *>();
    const QColor shadowColour = shadow && shadow->property("size").toReal() > 0 ? shadow->property("color").value<QColor>() : QColor(Qt::transparent);
    const auto over = [opacity](const QColor &colour, const Pixel &below) {
        const qreal a = colour.isValid() ? colour.alphaF() * opacity : 0;
        const int top[4] = {colour.red(), colour.green(), colour.blue(), 255};
        Pixel result;
        for (int i = 0; i < 4; ++i) {
            result.c[i] = qRound(top[i] * a + below.c[i] * (1 - a));
        }
        return result;
    };
    std::vector<QRectF> covered;
    childRects(item, covered);
    for (QRectF &c : covered) {
        c = QRectF(c.x() * dpr - 1, c.y() * dpr - 1, c.width() * dpr + 2, c.height() * dpr + 2);
    }
    ++shapesChecked;

    const struct {
        const char *name;
        int sx, sy;
    } corners[] = {{"top-left", -1, -1}, {"top-right", 1, -1}, {"bottom-left", -1, 1}, {"bottom-right", 1, 1}};
    for (const auto &corner : corners) {
        const qreal cx = corner.sx < 0 ? rect.left() + radius : rect.right() - radius;
        const qreal cy = corner.sy < 0 ? rect.top() + radius : rect.bottom() - radius;
        const int extent = int(std::ceil(radius)) + 1;
        const QRect box = QRect(QPoint(int(std::floor(corner.sx < 0 ? rect.left() - 1 : cx)), int(std::floor(corner.sy < 0 ? rect.top() - 1 : cy))),
                                QSize(extent + 1, extent + 1));
        int bad = 0;
        QString first;
        for (int y = box.top(); y <= box.bottom(); ++y) {
            for (int x = box.left(); x <= box.right(); ++x) {
                const QPointF centre(x + 0.5, y + 0.5);
                if (std::any_of(covered.begin(), covered.end(), [&](const QRectF &c) {
                        return c.contains(centre);
                    })) {
                    continue;
                }
                const qreal dx = centre.x() - cx;
                const qreal dy = centre.y() - cy;
                // Only the quarter of the corner, past the arc's centre.
                if (dx * corner.sx < 0 || dy * corner.sy < 0) {
                    continue;
                }
                const qreal distance = std::hypot(dx, dy);
                const Pixel s = pixelAt(shown, x, y);
                const Pixel b = pixelAt(behind, x, y);
                // A frame of the widget style is measured on its own straight
                // edges: every colour across the top (or bottom) edge and the
                // side, from the outside in to past the corner's depth (the
                // border, its soft edges and the fill). A corner may only use
                // those colours and the background.
                Pixel alongRow = s;
                Pixel alongColumn = s;
                int profileLow[4] = {255, 255, 255, 255};
                int profileHigh[4] = {0, 0, 0, 0};
                if (styled) {
                    const int depth = int(std::ceil(radius)) + 2;
                    const int midX = int(rect.center().x());
                    const int midY = int(rect.center().y());
                    const int rowStart = corner.sy < 0 ? int(rect.top()) : int(rect.bottom()) - depth;
                    const int columnStart = corner.sx < 0 ? int(rect.left()) : int(rect.right()) - depth;
                    for (int k = 0; k <= depth; ++k) {
                        for (const Pixel &p : {pixelAt(shown, midX, rowStart + k), pixelAt(shown, columnStart + k, midY)}) {
                            for (int i = 0; i < 4; ++i) {
                                profileLow[i] = std::min(profileLow[i], p.c[i]);
                                profileHigh[i] = std::max(profileHigh[i], p.c[i]);
                            }
                        }
                    }
                    alongRow = {{profileLow[0], profileLow[1], profileLow[2], profileLow[3]}};
                    alongColumn = {{profileHigh[0], profileHigh[1], profileHigh[2], profileHigh[3]}};
                }
                int low[4];
                int high[4];
                // A shape that casts a shadow (Kirigami's ShadowedRectangle:
                // menus, cards) darkens what lies around it on purpose.
                const Pixel shaded = over(shadowColour, b);
                if (distance < radius - 1.5) {
                    // Inside the curve. A drawn shape is even there; a frame
                    // of the widget style is made of pieces, and a seam
                    // between them shows as a line of a colour its straight
                    // edges do not have.
                    if (!styled) {
                        continue;
                    }
                    for (int i = 0; i < 4; ++i) {
                        low[i] = std::min(alongRow.c[i], alongColumn.c[i]);
                        high[i] = std::max(alongRow.c[i], alongColumn.c[i]);
                    }
                } else if (distance > radius + (styled ? 1.5 : 1.0)) {
                    // Outside the curve: the background only (and the shadow).
                    for (int i = 0; i < 4; ++i) {
                        low[i] = std::min(b.c[i], shaded.c[i]);
                        high[i] = b.c[i];
                    }
                } else {
                    // On the curve: between the background and the shape's
                    // own edge colour, read just inside along the same ray.
                    const qreal ux = distance > 0 ? dx / distance : 0;
                    const qreal uy = distance > 0 ? dy / distance : 0;
                    const Pixel filled = over(fillColour, b);
                    const Pixel candidates[] = {b, shaded, filled, over(borderColour, b), over(borderColour, filled), styled ? alongRow : b, styled ? alongColumn : b};
                    for (int i = 0; i < 4; ++i) {
                        low[i] = high[i] = b.c[i];
                        for (const Pixel &candidate : candidates) {
                            low[i] = std::min(low[i], candidate.c[i]);
                            high[i] = std::max(high[i], candidate.c[i]);
                        }
                    }
                    // Every pixel from the curve inwards past the border:
                    // the border's colour and the fill's.
                    for (qreal inset = 1.5; inset <= edgeWidth + 3.0; inset += 0.5) {
                        const qreal along = std::max<qreal>(0, radius - inset);
                        const Pixel f = pixelAt(shown, int(std::floor(cx + ux * along)), int(std::floor(cy + uy * along)));
                        for (int i = 0; i < 4; ++i) {
                            low[i] = std::min(low[i], f.c[i]);
                            high[i] = std::max(high[i], f.c[i]);
                        }
                    }
                }
                // A frame of the widget style is checked for dark pixels only:
                // where two of them touch (tabs side by side) the pixel on the
                // line holds the lighter neighbour's edge too.
                bool outside = false;
                for (int i = 0; i < 4; ++i) {
                    outside |= s.c[i] < low[i] - tolerance || (!styled && s.c[i] > high[i] + tolerance);
                }
                if (outside) {
                    if (bad++ == 0) {
                        first = QStringLiteral("pixel %1,%2 is %3, behind %4, expected %5..%6")
                                    .arg(x)
                                    .arg(y)
                                    .arg(hex(s), hex(b), hex({{low[0], low[1], low[2], low[3]}}), hex({{high[0], high[1], high[2], high[3]}}));
                    }
                }
            }
        }
        ++cornersChecked;
        const QString base = QStringLiteral("%1-%2-%3-%4").arg(tag, state).arg(shapesChecked).arg(QLatin1String(corner.name));
        if (bad > 0) {
            ++failures;
            report(QStringLiteral("FAIL %1 %2 %3 %4: %5 pixels, %6").arg(tag, state, shape.name, QLatin1String(corner.name)).arg(bad).arg(first));
            if (failedCrops++ < 60) {
                saveCrop(shown, behind, box, out + QStringLiteral("/fail-") + base + QStringLiteral(".png"));
            }
        } else if (shape.control && savedSamples < qEnvironmentVariableIntValue("PROBE_CROPS") && qstrcmp(corner.name, "top-left") == 0) {
            ++savedSamples;
            saveCrop(shown, behind, box, out + QStringLiteral("/sample-") + base + QStringLiteral(".png"));
        }
    }
}

void moveMouse(QQuickWindow *window, const QPointF &point, Qt::MouseButtons buttons)
{
    QMouseEvent move(QEvent::MouseMove, point, window->mapToGlobal(point), Qt::NoButton, buttons, Qt::NoModifier);
    QCoreApplication::sendEvent(window, &move);
}

void setPressed(QQuickWindow *window, const QPointF &point, bool down)
{
    QMouseEvent event(down ? QEvent::MouseButtonPress : QEvent::MouseButtonRelease, point, window->mapToGlobal(point), Qt::LeftButton,
                      down ? Qt::LeftButton : Qt::NoButton, Qt::NoModifier);
    QCoreApplication::sendEvent(window, &event);
}

// Sets the shapes of a group to opacity 0 and back.
struct Hidden {
    std::vector<std::pair<QPointer<QQuickItem>, qreal>> saved;
    explicit Hidden(const std::vector<QQuickItem *> &items)
    {
        for (QQuickItem *item : items) {
            saved.emplace_back(item, item->opacity());
            item->setOpacity(0);
        }
    }
    ~Hidden()
    {
        for (auto &[item, opacity] : saved) {
            if (item) {
                item->setOpacity(opacity);
            }
        }
    }
};

void probeWindow(QQuickWindow *window, const QString &tag, const QString &out, const QStringList &states)
{
    std::vector<Shape> shapes;
    // From the window's root: open popups (menus, dialogs) live in its
    // overlay, beside the content.
    QQuickItem *root = window->contentItem();
    while (root->parentItem()) {
        root = root->parentItem();
    }
    collect(root, window, 0, shapes);
    const qreal dpr = window->effectiveDevicePixelRatio();
    const QPointF away(-50, -50);
    moveMouse(window, away, Qt::NoButton);
    wait(300);

    if (states.contains(QLatin1String("normal"))) {
        // Shapes that neither overlap nor contain one another share one
        // picture of what lies behind them.
        std::vector<bool> done(shapes.size(), false);
        const QImage shown = grab(window);
        for (size_t i = 0; i < shapes.size(); ++i) {
            if (done[i] || !shapes[i].item) {
                continue;
            }
            std::vector<size_t> group{i};
            QRectF taken = sceneRect(shapes[i].item).adjusted(-4, -4, 4, 4);
            std::vector<QRectF> rects{taken};
            for (size_t j = i + 1; j < shapes.size(); ++j) {
                if (done[j] || !shapes[j].item) {
                    continue;
                }
                const QRectF r = sceneRect(shapes[j].item).adjusted(-4, -4, 4, 4);
                if (std::none_of(rects.begin(), rects.end(), [&](const QRectF &o) {
                        return o.intersects(r);
                    })) {
                    group.push_back(j);
                    rects.push_back(r);
                }
            }
            std::vector<QQuickItem *> items;
            for (size_t index : group) {
                done[index] = true;
                items.push_back(shapes[index].item);
            }
            QImage behind;
            {
                Hidden hidden(items);
                behind = grab(window);
            }
            for (size_t index : group) {
                checkShape(shapes[index], QStringLiteral("normal"), shown, behind, dpr, tag, out);
            }
        }
    }

    for (const Shape &shape : shapes) {
        if (!shape.control || !shape.item) {
            continue;
        }
        const QPointF centre = sceneRect(shape.item).center();
        for (const QString &state : states) {
            if (state == QLatin1String("normal") || !shape.item) {
                continue;
            }
            const bool press = state == QLatin1String("pressed");
            moveMouse(window, centre, Qt::NoButton);
            if (press) {
                setPressed(window, centre, true);
            }
            wait(350);
            if (shape.item) {
                const QImage shown = grab(window);
                QImage behind;
                {
                    Hidden hidden({shape.item});
                    behind = grab(window);
                }
                checkShape(shape, state, shown, behind, dpr, tag, out);
            }
            if (press) {
                // Released far away, so nothing is clicked.
                moveMouse(window, away, Qt::LeftButton);
                setPressed(window, away, false);
            }
            moveMouse(window, away, Qt::NoButton);
            wait(150);
        }
    }
}

void probe()
{
    const QString out = qEnvironmentVariable("PROBE_OUT", QStringLiteral("/tmp/corner-probe"));
    const QString tag = qEnvironmentVariable("PROBE_TAG", QStringLiteral("run"));
    const QStringList states = qEnvironmentVariable("PROBE_STATES", QStringLiteral("normal,hover,pressed")).split(u',', Qt::SkipEmptyParts);
    QDir().mkpath(out);
    reportFile = new QFile(out + u'/' + tag + QStringLiteral(".txt"));
    reportFile->open(QIODevice::WriteOnly | QIODevice::Truncate);
    int windows = 0;
    const auto all = QGuiApplication::topLevelWindows();
    for (QWindow *window : all) {
        auto quick = qobject_cast<QQuickWindow *>(window);
        if (!quick || !quick->isVisible()) {
            continue;
        }
        ++windows;
        const QImage picture = grab(quick);
        picture.save(out + u'/' + tag + QStringLiteral("-window") + QString::number(windows) + QStringLiteral(".png"));
        // A picture with nothing drawn would pass every corner: the window
        // was not drawn at all (no graphics surface), which is a failure.
        bool drawn = false;
        for (int y = 0; y < picture.height() && !drawn; y += 7) {
            for (int x = 0; x < picture.width() && !drawn; x += 7) {
                drawn = qAlpha(picture.pixel(x, y)) > 0;
            }
        }
        if (!drawn) {
            ++failures;
            report(QStringLiteral("FAIL %1 window %2 drew nothing").arg(tag).arg(windows));
            continue;
        }
        probeWindow(quick, tag, out, states);
    }
    report(QStringLiteral("SUMMARY %1 windows=%2 shapes=%3 corners=%4 failures=%5").arg(tag).arg(windows).arg(shapesChecked).arg(cornersChecked).arg(failures));
    reportFile->close();
}

void start()
{
    if (!qEnvironmentVariableIsSet("PROBE_OUT")) {
        return;
    }
    const int delay = qEnvironmentVariableIsSet("PROBE_DELAY_MS") ? qEnvironmentVariableIntValue("PROBE_DELAY_MS") : 4000;
    const QStringList size = qEnvironmentVariable("PROBE_SIZE").split(u'x');
    if (size.size() == 2) {
        QTimer::singleShot(delay / 2, qApp, [size] {
            const auto windows = QGuiApplication::topLevelWindows();
            for (QWindow *window : windows) {
                if (window->isVisible()) {
                    window->resize(size.at(0).toInt(), size.at(1).toInt());
                }
            }
        });
    }
    QTimer::singleShot(delay, qApp, [] {
        probe();
        if (qEnvironmentVariableIsSet("PROBE_QUIT")) {
            QCoreApplication::exit(failures > 0 ? 1 : 0);
        }
    });
}
}

Q_COREAPP_STARTUP_FUNCTION(start)
