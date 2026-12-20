# CustomNotch C++ logic

Build the QML extension before starting the CustomNotch config:

```sh
cmake -S quickshell/CustomNotch/cpp -B quickshell/CustomNotch/cpp/build
cmake --build quickshell/CustomNotch/cpp/build
cmake --install quickshell/CustomNotch/cpp/build --prefix "$HOME/.local"
```

`LockScreen.qml` and `NotchState.qml` import the generated module from the
installed QML module path; `NotchWindow.qml` uses its calendar helpers through
`NotchState`. This repository adds `$HOME/.local/lib/qt6/qml` to
`QML2_IMPORT_PATH` through Hyprland's environment config. It contains app
filtering, clipboard, calendar, formatting, and Wi-Fi glyph logic; Quickshell
service bindings and visual UI remain in QML. Rebuild and install it after
changing the C++ sources.

Run the plugin tests with:

```sh
QML2_IMPORT_PATH="$HOME/.local/lib/qt6/qml" QT_QPA_PLATFORM=offscreen \
  /usr/lib/qt6/bin/qmltestrunner \
  -input quickshell/CustomNotch/cpp/tests
```
