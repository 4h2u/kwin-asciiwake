#include <effect/effect.h>
#include <effect/effecthandler.h>
#include <effect/effectwindow.h>
#include <window.h>

#include <core/output.h>
#include <scene/imageitem.h>
#include <scene/windowitem.h>

#include <KDecoration3/Decoration>

#include <KConfigGroup>
#include <KConfigWatcher>
#include <KSharedConfig>

#include <QDir>
#include <QFile>
#include <QColor>
#include <QHash>
#include <QImage>
#include <QSet>
#include <QRegularExpression>
#include <QPainter>
#include <QPainterPath>
#include <QPointer>
#include <QSvgRenderer>
#include <QtMath>

#include <algorithm>
#include <cmath>

namespace KWin
{

// The outline is a child of the window item. Wobbly Windows renders that
// subtree into one texture and deforms it. Slide translates that same texture.
// A paintScreen rectangle cannot follow either of those.
class ThemeOutlineEffect : public Effect
{
public:
    ThemeOutlineEffect()
    {
        m_accent = readAccent();
        m_windowRadii = readWindowRadii();
        m_watcher = KConfigWatcher::create(KSharedConfig::openConfig(QStringLiteral("kdeglobals")));
        if (m_watcher) {
            connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group, const QByteArrayList &) {
                if (group.name() != QLatin1String("General")) {
                    return;
                }
                const QColor next = readAccent();
                if (next == m_accent) {
                    return;
                }
                m_accent = next;
                rebuildAll();
            });
        }
        m_kwinWatcher = KConfigWatcher::create(KSharedConfig::openConfig(QStringLiteral("kwinrc")));
        if (m_kwinWatcher) {
            connect(m_kwinWatcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group, const QByteArrayList &) {
                if (group.name() == QLatin1String("org.kde.kdecoration2")) {
                    m_themeCornerRadius = -1.f;
                    rebuildAll();
                    return;
                }
                if (group.name() != QLatin1String("WindowRadii")) {
                    return;
                }
                const auto next = readWindowRadii();
                if (next == m_windowRadii) {
                    return;
                }
                m_windowRadii = next;
                rebuildAll();
            });
        }
        connect(effects, &EffectsHandler::windowAdded, this, [this](EffectWindow *window) {
            watch(window);
        });
        connect(effects, &EffectsHandler::windowClosed, this, [this](EffectWindow *window) {
            m_watched.remove(window);
            m_ringStates.remove(window);
            m_rings.remove(window);
        });
        const auto windows = effects->stackingOrder();
        for (EffectWindow *window : windows) {
            watch(window);
        }
    }

    bool isActive() const override
    {
        return m_accent.isValid();
    }

    int requestedEffectChainPosition() const override
    {
        return 0;
    }

private:
    static QColor readAccent()
    {
        const KSharedConfig::Ptr config = KSharedConfig::openConfig(QStringLiteral("kdeglobals"));
        const KConfigGroup general(config, QStringLiteral("General"));
        const QString raw = general.readEntry(QStringLiteral("AccentColor"), QStringLiteral("20,255,239"));
        const QStringList parts = raw.split(QLatin1Char(','), Qt::SkipEmptyParts);
        if (parts.size() >= 3) {
            return QColor(parts.at(0).trimmed().toInt(), parts.at(1).trimmed().toInt(), parts.at(2).trimmed().toInt());
        }
        return QColor(20, 255, 239);
    }

    static bool fillsScreen(EffectWindow *window)
    {
        LogicalOutput *output = window->screen();
        if (!output) {
            return false;
        }
        const Rect screen = output->geometry();
        const Rect frame = window->frameGeometry().toAlignedRect();
        return frame.x() <= screen.x() && frame.y() <= screen.y() && frame.right() >= screen.right() && frame.bottom() >= screen.bottom();
    }

    static bool shouldOutline(EffectWindow *window)
    {
        if (!window || window->isDeleted() || window->isMinimized() || window->isOutline() || window->isLockScreen() || window->isFullScreen() || fillsScreen(window)) {
            return false;
        }
        if (window->isDesktop() || window->isDock() || window->isPopupWindow() || window->isPopupMenu()
            || window->isDropdownMenu() || window->isTooltip() || window->isNotification()
            || window->isCriticalNotification() || window->isAppletPopup() || window->isOnScreenDisplay()
            || window->isComboBox() || window->isSplash() || window->isMenu()) {
            return false;
        }
        const QString klass = window->windowClass();
        if (klass.contains(QLatin1String("plasmashell")) || klass.contains(QLatin1String("kwin"))) {
            return false;
        }
        return window->isNormalWindow() || window->isDialog() || window->isUtility();
    }

    struct Corners {
        float topLeft = 0.f;
        float topRight = 0.f;
        float bottomRight = 0.f;
        float bottomLeft = 0.f;
        bool operator==(const Corners &other) const = default;
    };

    static bool hasCorners(const Corners &corners)
    {
        return corners.topLeft > 0.5f || corners.topRight > 0.5f || corners.bottomRight > 0.5f || corners.bottomLeft > 0.5f;
    }

    static Corners fromKWinRadius(const BorderRadius &radius)
    {
        return {
            .topLeft = float(radius.topLeft()),
            .topRight = float(radius.topRight()),
            .bottomRight = float(radius.bottomRight()),
            .bottomLeft = float(radius.bottomLeft()),
        };
    }

    // The key is a case-insensitive windowClass match. A value is either one
    // radius for all corners or TL,TR,BR,BL. Zero explicitly disables a radius.
    // COSMIC's default radius_s is 8; libcosmic adds 4 for the outer window.
    static QHash<QString, Corners> readWindowRadii()
    {
        const KSharedConfig::Ptr config = KSharedConfig::openConfig(QStringLiteral("kwinrc"));
        const KConfigGroup group(config, QStringLiteral("WindowRadii"));
        QHash<QString, Corners> radii;
        const QStringList keys = group.keyList();
        for (const QString &key : keys) {
            const QStringList values = group.readEntry(key, QString()).split(QRegularExpression(QStringLiteral("[,;\\s]+")), Qt::SkipEmptyParts);
            if (values.size() != 1 && values.size() != 4) {
                continue;
            }
            QList<float> parsed;
            for (const QString &value : values) {
                bool ok = false;
                const float radius = value.toFloat(&ok);
                if (!ok || !std::isfinite(radius) || radius < 0.f) {
                    parsed.clear();
                    break;
                }
                parsed.append(radius);
            }
            if (parsed.isEmpty()) {
                continue;
            }
            Corners corners;
            if (parsed.size() == 1) {
                corners = {parsed[0], parsed[0], parsed[0], parsed[0]};
            } else {
                corners = {parsed[0], parsed[1], parsed[2], parsed[3]};
            }
            radii.insert(key.toLower(), corners);
        }
        // Defaults are used only when the user has not configured the class.
        // They match libcosmic's standard theme, not an inferred pixel contour.
        if (!radii.contains(QStringLiteral("cosmic-files"))) {
            radii.insert(QStringLiteral("cosmic-files"), {12.f, 12.f, 12.f, 12.f});
        }
        if (!radii.contains(QStringLiteral("com.system76.cosmicfiles"))) {
            radii.insert(QStringLiteral("com.system76.cosmicfiles"), {12.f, 12.f, 12.f, 12.f});
        }
        return radii;
    }

    Corners configuredCorners(EffectWindow *window) const
    {
        if (window->decoration()) {
            return {};
        }
        const QString klass = window->windowClass().trimmed().toLower();
        if (klass.isEmpty()) {
            return {};
        }
        const auto exact = m_windowRadii.constFind(klass);
        if (exact != m_windowRadii.cend()) {
            return exact.value();
        }
        // X11 windowClass is commonly "name class"; Wayland uses the app id.
        const QStringList tokens = klass.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
        for (const QString &token : tokens) {
            const auto match = m_windowRadii.constFind(token);
            if (match != m_windowRadii.cend()) {
                return match.value();
            }
        }
        return {};
    }

    // Aurorae does not report borderRadius. The titlebar mask is transparent until
    // the theme colors it, so decoration->paint() only shows buttons on the right.
    // Measure the corner from the theme artwork itself. Same curve for both sides.
    static float themeCornerRadius()
    {
        const KSharedConfig::Ptr config = KSharedConfig::openConfig(QStringLiteral("kwinrc"));
        const KConfigGroup group(config, QStringLiteral("org.kde.kdecoration2"));
        QString theme = group.readEntry(QStringLiteral("theme"), QString());
        theme.remove(QStringLiteral("__aurorae__svg__"));
        if (theme.isEmpty()) {
            return 0.f;
        }
        QFile file(QDir::homePath() + QStringLiteral("/.local/share/aurorae/themes/") + theme + QStringLiteral("/decoration.svgz"));
        if (!file.open(QIODevice::ReadOnly)) {
            return 0.f;
        }
        QString svg = QString::fromUtf8(file.readAll());
        svg.replace(QStringLiteral("opacity:0;fill:#000000"), QStringLiteral("opacity:1;fill:#ffffff"));
        QSvgRenderer renderer(svg.toUtf8());
        if (!renderer.isValid() || !renderer.elementExists(QStringLiteral("decoration-topleft"))) {
            return 0.f;
        }
        const QRectF bounds = renderer.boundsOnElement(QStringLiteral("decoration-topleft"));
        const int width = std::max(1, qRound(bounds.width()));
        const int height = std::max(1, qRound(bounds.height()));
        QImage image(width, height, QImage::Format_ARGB32_Premultiplied);
        image.fill(Qt::transparent);
        QPainter painter(&image);
        renderer.render(&painter, QStringLiteral("decoration-topleft"), QRectF(0, 0, width, height));
        painter.end();
        int minX = width;
        int minY = height;
        for (int y = 0; y < height; ++y) {
            for (int x = 0; x < width; ++x) {
                if (qAlpha(image.pixel(x, y)) < 160) {
                    continue;
                }
                minX = std::min(minX, x);
                minY = std::min(minY, y);
            }
        }
        if (minX >= width || minY >= height) {
            return 0.f;
        }
        return float(std::max(minX, minY));
    }

    float cachedThemeCornerRadius() const
    {
        if (m_themeCornerRadius < 0.f) {
            m_themeCornerRadius = themeCornerRadius();
        }
        return m_themeCornerRadius;
    }

    Corners measureCorners(EffectWindow *window) const
    {
        Corners corners;
        if (KDecoration3::Decoration *decoration = window->decoration()) {
            const auto reported = decoration->borderRadius();
            if (reported.topLeft() > 0.5 || reported.topRight() > 0.5 || reported.bottomRight() > 0.5 || reported.bottomLeft() > 0.5) {
                corners.topLeft = float(reported.topLeft());
                corners.topRight = float(reported.topRight());
                corners.bottomRight = float(reported.bottomRight());
                corners.bottomLeft = float(reported.bottomLeft());
                return corners;
            }
        }
        // WindowItem copies this native radius to its window container. Unlike
        // shape(), it can represent a rounded client surface on every corner.
        if (Window *nativeWindow = window->window()) {
            corners = fromKWinRadius(nativeWindow->borderRadius());
            if (hasCorners(corners)) {
                return corners;
            }
        }
        if (!window->decoration()) {
            // Wayland's SurfaceItem::shape() is just rect(), and buffer alpha is
            // not exposed as a shape. Only an explicit class radius can describe
            // CSD corners without guessing from opaque regions or window content.
            return configuredCorners(window);
        }
        const float radius = cachedThemeCornerRadius();
        if (radius < 0.5f) {
            return corners;
        }
        const RectF frame = window->frameGeometry();
        const RectF client = window->clientGeometry();
        if (client.top() > frame.top() + 1.0) {
            corners.topLeft = radius;
            corners.topRight = radius;
        }
        if (client.bottom() < frame.bottom() - 1.0) {
            corners.bottomLeft = radius;
            corners.bottomRight = radius;
        }
        return corners;
    }

    static QPainterPath roundedRect(const QRectF &rect, float topLeft, float topRight, float bottomRight, float bottomLeft)
    {
        const float limit = float(std::min(rect.width(), rect.height()) * 0.5);
        const auto clamp = [limit](float value) {
            return std::clamp(value, 0.f, limit);
        };
        topLeft = clamp(topLeft);
        topRight = clamp(topRight);
        bottomRight = clamp(bottomRight);
        bottomLeft = clamp(bottomLeft);
        const float x = float(rect.x());
        const float y = float(rect.y());
        const float w = float(rect.width());
        const float h = float(rect.height());
        QPainterPath path;
        path.moveTo(x + topLeft, y);
        path.lineTo(x + w - topRight, y);
        if (topRight > 0.5f) {
            path.arcTo(QRectF(x + w - 2.f * topRight, y, 2.f * topRight, 2.f * topRight), 90, -90);
        }
        path.lineTo(x + w, y + h - bottomRight);
        if (bottomRight > 0.5f) {
            path.arcTo(QRectF(x + w - 2.f * bottomRight, y + h - 2.f * bottomRight, 2.f * bottomRight, 2.f * bottomRight), 0, -90);
        }
        path.lineTo(x + bottomLeft, y + h);
        if (bottomLeft > 0.5f) {
            path.arcTo(QRectF(x, y + h - 2.f * bottomLeft, 2.f * bottomLeft, 2.f * bottomLeft), 270, -90);
        }
        path.lineTo(x, y + topLeft);
        if (topLeft > 0.5f) {
            path.arcTo(QRectF(x, y, 2.f * topLeft, 2.f * topLeft), 180, -90);
        }
        path.closeSubpath();
        return path;
    }

    static QImage ringImage(const QSizeF &frameSize, const QColor &accent, qreal scale, const Corners &corners)
    {
        const int width = std::max(1, qRound((frameSize.width() + 4.0) * scale));
        const int height = std::max(1, qRound((frameSize.height() + 4.0) * scale));
        QImage image(width, height, QImage::Format_ARGB32_Premultiplied);
        image.setDevicePixelRatio(scale);
        image.fill(Qt::transparent);
        const QRectF outer(0, 0, frameSize.width() + 4.0, frameSize.height() + 4.0);
        const QRectF inner(2, 2, frameSize.width(), frameSize.height());
        QPainter painter(&image);
        painter.setRenderHint(QPainter::Antialiasing, true);
        painter.setPen(Qt::NoPen);
        painter.setBrush(accent);
        // Concentric outer curve for a 2px ring. Simply adding the full ring
        // width makes the outer arc cross the inner cutout at its diagonal.
        const auto outerRadius = [](float radius) {
            return radius > 0.5f ? radius + 1.f + float(M_SQRT2) : 0.f;
        };
        painter.drawPath(roundedRect(outer, outerRadius(corners.topLeft), outerRadius(corners.topRight), outerRadius(corners.bottomRight), outerRadius(corners.bottomLeft)));
        painter.setCompositionMode(QPainter::CompositionMode_DestinationOut);
        painter.setBrush(Qt::white);
        painter.drawPath(roundedRect(inner, corners.topLeft, corners.topRight, corners.bottomRight, corners.bottomLeft));
        return image;
    }

    ~ThemeOutlineEffect() override
    {
        const auto windows = m_rings.keys();
        for (EffectWindow *window : windows) {
            delete m_rings.take(window);
        }
    }

    static void removeLeftoverRings(EffectWindow *window)
    {
        WindowItem *item = window ? window->windowItem() : nullptr;
        if (!item) {
            return;
        }
        const auto children = item->childItems();
        for (Item *child : children) {
            if (dynamic_cast<ImageItem *>(child)) {
                delete child;
            }
        }
    }

    void watch(EffectWindow *window)
    {
        if (!window || m_watched.contains(window)) {
            sync(window);
            return;
        }
        m_watched.insert(window);
        connect(window, &EffectWindow::windowFrameGeometryChanged, this, [this](EffectWindow *changed, const RectF &) {
            sync(changed);
        });
        connect(window, &EffectWindow::windowFullScreenChanged, this, [this](EffectWindow *changed) {
            sync(changed);
        });
        connect(window, &EffectWindow::windowDecorationChanged, this, [this](EffectWindow *changed) {
            sync(changed);
        });
        if (Window *nativeWindow = window->window()) {
            connect(nativeWindow, &Window::borderRadiusChanged, this, [this, window]() {
                sync(window);
            });
            connect(nativeWindow, &Window::windowClassChanged, this, [this, window]() {
                sync(window);
            });
        }
        sync(window);
    }

    struct RingState {
        QSizeF frameSize;
        qreal scale = 0.0;
        Corners corners;
        QColor accent;
        bool operator==(const RingState &other) const = default;
    };

    void sync(EffectWindow *window)
    {
        if (!window) {
            return;
        }
        if (!shouldOutline(window) || !window->windowItem()) {
            delete m_rings.take(window);
            m_ringStates.remove(window);
            removeLeftoverRings(window);
            return;
        }
        const QSizeF frameSize = window->frameGeometry().size();
        const qreal scale = window->screen() ? window->screen()->scale() : 1.0;
        const Corners corners = measureCorners(window);
        const RingState nextState{frameSize, scale, corners, m_accent};
        ImageItem *ring = m_rings.value(window);
        if (ring && m_ringStates.value(window) == nextState) {
            return;
        }
        if (!ring) {
            removeLeftoverRings(window);
            ring = new ImageItem(window->windowItem());
            m_rings.insert(window, ring);
        }
        ring->setPosition(QPointF(-2.0, -2.0));
        ring->setSize(frameSize + QSizeF(4.0, 4.0));
        ring->setZ(1000);
        ring->setImage(ringImage(frameSize, m_accent, scale, corners));
        m_ringStates.insert(window, nextState);
        ring->scheduleRepaint(RectF(QPointF(0, 0), frameSize + QSizeF(4.0, 4.0)));
        window->addRepaintFull();
    }

    void rebuildAll()
    {
        const auto windows = m_rings.keys();
        for (EffectWindow *window : windows) {
            sync(window);
        }
    }

    QColor m_accent;
    mutable float m_themeCornerRadius = -1.f;
    KConfigWatcher::Ptr m_watcher;
    KConfigWatcher::Ptr m_kwinWatcher;
    QHash<QString, Corners> m_windowRadii;
    QHash<EffectWindow *, ImageItem *> m_rings;
    QHash<EffectWindow *, RingState> m_ringStates;
    QSet<EffectWindow *> m_watched;
};

KWIN_EFFECT_FACTORY(ThemeOutlineEffect, "themeoutline.json")

} // namespace KWin

#include "effect.moc"
