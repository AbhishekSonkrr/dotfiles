#include "PowerNotchGeometry.h"

#include <QJSEngine>
#include <QQmlEngine>
#include <QQmlExtensionPlugin>
#include <qqml.h>

class PowerNotchLogicPlugin final : public QQmlExtensionPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)

public:
    void registerTypes(const char *uri) override
    {
        qmlRegisterSingletonType<PowerNotchGeometry>(
            uri, 1, 0, "PowerNotchGeometry",
            [](QQmlEngine *, QJSEngine *) -> QObject * {
                return new PowerNotchGeometry();
            });
    }
};

#include "PowerNotchLogicPlugin.moc"
