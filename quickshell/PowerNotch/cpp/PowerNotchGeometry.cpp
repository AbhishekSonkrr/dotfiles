#include "PowerNotchGeometry.h"

#include <algorithm>
#include <cmath>
#include <QString>
#include <QVariant>

QVariantMap PowerNotchGeometry::sliceGeometry(int ringIndex, int index, int count) const
{
    const qreal radiusIn = ringIndex == 0 ? 90.0 : 198.0;
    const qreal radiusOut = ringIndex == 0 ? 190.0 : 306.0;
    const qreal pi = std::acos(-1.0);
    const qreal step = (pi / 2.0) / std::max(1, count);
    const qreal angleStart = pi / 2.0 + index * step + 0.012;
    const qreal angleEnd = pi / 2.0 + (index + 1) * step - 0.012;

    return {
        {QStringLiteral("rIn"), radiusIn},
        {QStringLiteral("rOut"), radiusOut},
        {QStringLiteral("a0"), angleStart},
        {QStringLiteral("a1"), angleEnd},
        {QStringLiteral("aMid"), (angleStart + angleEnd) / 2.0},
        {QStringLiteral("rMid"), (radiusIn + radiusOut) / 2.0}
    };
}

QVariantMap PowerNotchGeometry::hitTest(qreal mouseX, qreal mouseY, qreal centerX, qreal centerY,
                                        const QVariantList &innerSlices,
                                        const QVariantList &outerSlices,
                                        bool hasActiveCategory) const
{
    const qreal dx = mouseX - centerX;
    const qreal dy = mouseY - centerY;
    const qreal radius = std::sqrt(dx * dx + dy * dy);
    if (radius < 86.0) {
        return {{QStringLiteral("id"), QStringLiteral("hub")},
                {QStringLiteral("ring"), -1}};
    }

    const qreal pi = std::acos(-1.0);
    const qreal angle = std::atan2(dy, dx);
    if (angle < pi / 2.0 - 0.02 || angle > pi + 0.02) {
        return {{QStringLiteral("id"), QString()},
                {QStringLiteral("ring"), -1}};
    }

    const auto sliceAtAngle = [angle, pi](const QVariantList &slices, int ring) {
        if (slices.isEmpty()) {
            return QVariantMap{
                {QStringLiteral("id"), QString()},
                {QStringLiteral("ring"), -1}
            };
        }

        const qreal step = (pi / 2.0) / slices.size();
        const int index = std::clamp(
            static_cast<int>(std::floor((angle - pi / 2.0) / step)),
            0,
            static_cast<int>(slices.size()) - 1);
        const QVariant item = slices.at(index);
        const QVariantMap itemMap = item.toMap();
        return QVariantMap{
            {QStringLiteral("id"), itemMap.value(QStringLiteral("id"))},
            {QStringLiteral("ring"), ring},
            {QStringLiteral("item"), item}
        };
    };

    if (radius >= 90.0 && radius <= 192.0) {
        return sliceAtAngle(innerSlices, 0);
    }
    if (hasActiveCategory && !outerSlices.isEmpty() && radius >= 196.0 && radius <= 308.0) {
        return sliceAtAngle(outerSlices, 1);
    }

    return {{QStringLiteral("id"), QString()},
            {QStringLiteral("ring"), -1}};
}
