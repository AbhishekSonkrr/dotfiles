# PowerNotch C++ logic

Build the QML extension before starting the PowerNotch config:

```sh
cmake -S quickshell/PowerNotch/cpp -B quickshell/PowerNotch/cpp/build
cmake --build quickshell/PowerNotch/cpp/build
cmake --install quickshell/PowerNotch/cpp/build --prefix "$HOME/.local"
```

The extension is installed under `$HOME/.local/lib/qt6/qml`, which this
repository adds to `QML2_IMPORT_PATH` in Hyprland's environment config. It
handles only ring geometry and hit testing. Quickshell state, device services,
and visual rendering remain in QML.

Run its tests with:

```sh
QML2_IMPORT_PATH="$HOME/.local/lib/qt6/qml" QT_QPA_PLATFORM=offscreen \
  /usr/lib/qt6/bin/qmltestrunner \
  -input quickshell/PowerNotch/cpp/tests
```
