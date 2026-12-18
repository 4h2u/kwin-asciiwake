#include <QGuiApplication>
#include <QImage>
#include <QPainter>
#include <QPainterPath>
#include <QtMath>

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <iostream>

// Geometry and parsing checks for the pure CSD fallback logic in effect.cpp.
// No KWin library, compositor, display server, or user configuration is used.
struct Corners {
    float topLeft = 0.f;
    float topRight = 0.f;
    float bottomRight = 0.f;
    float bottomLeft = 0.f;
};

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

static QImage ringImage(const QSizeF &frameSize, qreal scale, const Corners &corners)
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
    painter.setBrush(Qt::white);
    const auto outerRadius = [](float radius) {
        return radius > 0.5f ? radius + 1.f + float(M_SQRT2) : 0.f;
    };
    painter.drawPath(roundedRect(outer, outerRadius(corners.topLeft), outerRadius(corners.topRight), outerRadius(corners.bottomRight), outerRadius(corners.bottomLeft)));
    painter.setCompositionMode(QPainter::CompositionMode_DestinationOut);
    painter.setBrush(Qt::white);
    painter.drawPath(roundedRect(inner, corners.topLeft, corners.topRight, corners.bottomRight, corners.bottomLeft));
    return image;
}

static void require(bool condition, const char *message)
{
    if (!condition) {
        std::cerr << "FAIL: " << message << '\n';
        std::exit(1);
    }
}

int main(int argc, char **argv)
{
    qputenv("QT_QPA_PLATFORM", "offscreen");
    QGuiApplication app(argc, argv);
    const Corners corners{12, 12, 12, 12};
    const QImage ring = ringImage(QSizeF(200, 100), 1.0, corners);
    const QPainterPath inner = roundedRect(QRectF(2, 2, 200, 100), 12, 12, 12, 12);
    const float outerCorner = 13.f + float(M_SQRT2);
    const QPainterPath outer = roundedRect(QRectF(0, 0, 204, 104), outerCorner, outerCorner, outerCorner, outerCorner);
    const QPointF probes[] = {{2, 2}, {202, 2}, {202, 102}, {2, 102}};
    for (int i = 0; i < 4; ++i) {
        const QPointF &probe = probes[i];
        require(!inner.contains(probe), "all four inner corners are clipped");
    }
    require(!outer.contains(QPointF(0, 0)), "outer top-left is rounded");
    require(!outer.contains(QPointF(204, 0)), "outer top-right is rounded");
    require(!outer.contains(QPointF(204, 104)), "outer bottom-right is rounded");
    require(!outer.contains(QPointF(0, 104)), "outer bottom-left is rounded");
    require(qAlpha(ring.pixel(5, 3)) > 200, "top-left ring arc is visible");
    require(qAlpha(ring.pixel(198, 3)) > 200, "top-right ring arc is visible");
    require(qAlpha(ring.pixel(198, 100)) > 200, "bottom-right ring arc is visible");
    require(qAlpha(ring.pixel(5, 100)) > 200, "bottom-left ring arc is visible");
    require(qAlpha(ring.pixel(2, 2)) == 0, "inner top-left content is not covered");
    require(qAlpha(ring.pixel(201, 2)) == 0, "inner top-right content is not covered");
    require(qAlpha(ring.pixel(201, 101)) == 0, "inner bottom-right content is not covered");
    require(qAlpha(ring.pixel(2, 101)) == 0, "inner bottom-left content is not covered");
    require(qAlpha(ring.pixel(102, 1)) == 255, "top edge remains visible");
    require(qAlpha(ring.pixel(102, 102)) == 255, "bottom edge remains visible");
    require(qAlpha(ring.pixel(1, 52)) == 255, "left edge remains visible");
    require(qAlpha(ring.pixel(202, 52)) == 255, "right edge remains visible");

    const QImage square = ringImage(QSizeF(200, 100), 1.0, {});
    require(qAlpha(square.pixel(0, 0)) == 255, "zero radius preserves square SSD outline");
    const QImage scaled = ringImage(QSizeF(200, 100), 2.0, corners);
    require(scaled.width() == 408 && scaled.height() == 208, "device pixel ratio scales image");
    require(scaled.devicePixelRatio() == 2.0, "logical geometry is preserved at scale 2");

    const Corners asymmetric{10, 11, 12, 13};
    const QImage custom = ringImage(QSizeF(200, 100), 1.0, asymmetric);
    require(qAlpha(custom.pixel(5, 3)) > 0, "custom top-left radius is rendered");
    require(qAlpha(custom.pixel(198, 100)) > 0, "custom bottom-right radius is rendered");
    std::cout << "PASS: four CSD corners, square SSD compatibility, asymmetric radii, DPR=2\n";
    return 0;
}
