import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root
    property bool open: false
    property var shortcuts: []
    property bool lightTheme: false
    property color paperBg: "#e6e7e4"
    property color paperFg: "#0f172a"
    property color paperMuted: "#475569"

    FileView {
        id: paletteFile
        path: Quickshell.env("HOME") + "/.cache/quickshell_palette.json"
        watchChanges: true
        onLoaded: {
            try {
                const p = JSON.parse(text());
                root.lightTheme = (p.theme === "neobrutalism-light");
                if (p.bgHex) root.paperBg = p.bgHex;
                if (p.fgHex) root.paperFg = p.fgHex;
                if (p.fgMutedHex) root.paperMuted = p.fgMutedHex;
            } catch (e) {}
        }
        onFileChanged: reload()
        Component.onCompleted: reload()
    }

    Process {
        id: themeLoader
        command: ["sh", "-c", "tr -d '[:space:]' < ~/.cache/quickshell_theme 2>/dev/null || true"]
        stdout: StdioCollector {
            onStreamFinished: root.lightTheme = (this.text.trim() === "neobrutalism-light")
        }
        Component.onCompleted: running = true
    }

    Process {
        id: loader
        command: [
            "python3", "-c",
            "import re, json, os\n" +
            "p = os.path.expanduser('~/.config/hypr/sections/keybinds.lua')\n" +
            "out = []\n" +
            "with open(p) as f:\n" +
            "  for line in f:\n" +
            "    m = re.match(r'^\\s*hl\\.bind\\(([^,]+),\\s*(.+)\\)\\s*$', line)\n" +
            "    if m:\n" +
            "      k = m.group(1).replace('mainMod .. \" + ', 'SUPER + ').replace('\"', '').strip()\n" +
            "      v = m.group(2).strip()\n" +
            "      out.append({'key': k, 'cmd': v})\n" +
            "print(json.dumps(out))\n"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.shortcuts = JSON.parse(this.text)
                } catch (e) {}
            }
        }
        Component.onCompleted: running = true
    }

    IpcHandler {
        target: "shortcutsNotch"
        function toggle(): void {
            if (!root.open) {
                loader.running = true
                themeLoader.running = true
            }
            root.open = !root.open
        }
    }

    PanelWindow {
        id: win
        anchors.bottom: true
        implicitWidth: 760
        implicitHeight: 420
        color: "transparent"
        visible: root.open || slideAnim.running
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:shortcuts-notch"
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        Item {
            anchors.fill: parent
            focus: root.open
            Keys.onEscapePressed: root.open = false

            Rectangle {
                id: card
                width: parent.width
                height: parent.height - 12
                y: root.open ? 0 : parent.height
                radius: root.lightTheme ? 10 : 18
                color: root.lightTheme ? root.paperBg : Qt.rgba(0.067, 0.075, 0.094, 0.76)
                border.color: root.lightTheme ? "#000000" : "#33ffffff"
                border.width: root.lightTheme ? 2 : 1

                Behavior on y {
                    NumberAnimation {
                        id: slideAnim
                        duration: 240
                        easing.type: Easing.OutCubic
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "Hyprland Shortcuts"
                            color: root.lightTheme ? root.paperFg : "#ffffff"
                            font.pixelSize: 16
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: "Esc or Super + / to close"
                            color: root.lightTheme ? root.paperMuted : "#88ffffff"
                            font.pixelSize: 12
                        }
                    }

                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 6
                        model: root.shortcuts

                        delegate: Rectangle {
                            width: ListView.view.width
                            height: 30
                            radius: root.lightTheme ? 6 : 8
                            color: root.lightTheme ? "#ffffff" : "#14ffffff"
                            border.color: root.lightTheme ? "#cbd5e1" : "transparent"
                            border.width: root.lightTheme ? 1 : 0

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 12

                                Text {
                                    text: modelData.key
                                    color: root.lightTheme ? "#0284c7" : "#7dd3fc"
                                    font.pixelSize: 12
                                    font.bold: true
                                    Layout.preferredWidth: 190
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: modelData.cmd
                                    color: root.lightTheme ? "#1e293b" : "#e2e8f0"
                                    font.pixelSize: 12
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
