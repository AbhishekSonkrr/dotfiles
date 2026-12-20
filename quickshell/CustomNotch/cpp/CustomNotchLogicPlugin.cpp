#include "CustomNotchDataLogic.h"
#include "LockNotchState.h"

#include <QJSEngine>
#include <QQmlEngine>
#include <QQmlExtensionPlugin>
#include <qqml.h>

class CustomNotchLogicPlugin final : public QQmlExtensionPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)

public:
    void registerTypes(const char *uri) override
    {
        qmlRegisterType<LockNotchState>(uri, 1, 0, "LockNotchState");
        qmlRegisterSingletonType<CustomNotchDataLogic>(
            uri, 1, 0, "CustomNotchDataLogic",
            [](QQmlEngine *, QJSEngine *) -> QObject * {
                return new CustomNotchDataLogic();
            });
    }
};

#include "CustomNotchLogicPlugin.moc"
