#pragma once

#include <QObject>
#include <QVariantList>
#include <QVariantMap>

class PowerNotchGeometry : public QObject
{
    Q_OBJECT

public:
    using QObject::QObject;

    Q_INVOKABLE QVariantMap sliceGeometry(int ringIndex, int index, int count) const;
    Q_INVOKABLE QVariantMap hitTest(qreal mouseX, qreal mouseY, qreal centerX, qreal centerY,
                                    const QVariantList &innerSlices,
                                    const QVariantList &outerSlices,
                                    bool hasActiveCategory) const;
};
