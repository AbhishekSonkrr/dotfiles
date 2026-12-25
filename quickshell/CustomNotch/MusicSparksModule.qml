import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root

    property bool isPlaying: false
    property string playerName: ""
    property bool isNeoLight: false
    property color accentCol: Qt.rgba(0.45, 0.78, 0.62, 1.0)
    property color accentDarkCol: Qt.rgba(0.15, 0.31, 0.36, 1.0)

    // Playing app window geometry
    property bool hasAppWin: false
    property real appX: 0
    property real appY: 0
    property real appW: 0
    property real appH: 0
    property bool appFullscreen: false

    readonly property real pad: 24.0

    FileView {
        id: playingFile
        path: Quickshell.env("HOME") + "/.cache/quickshell_playing.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.isPlaying = d.playing === true;
                root.playerName = String(d.player || "").toLowerCase();
                if (root.isPlaying) root.refreshClients();
            } catch (e) {}
        }
    }

    FileView {
        id: paletteFile
        path: Quickshell.env("HOME") + "/.cache/quickshell_palette.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const p = JSON.parse(text());
                root.isNeoLight = (p.theme === "neobrutalism-light");
                if (Array.isArray(p.accentRgb) && p.accentRgb.length === 3) {
                    root.accentCol = Qt.rgba(p.accentRgb[0] / 255.0, p.accentRgb[1] / 255.0, p.accentRgb[2] / 255.0, 1.0);
                }
                if (Array.isArray(p.accentDarkRgb) && p.accentDarkRgb.length === 3) {
                    root.accentDarkCol = Qt.rgba(p.accentDarkRgb[0] / 255.0, p.accentDarkRgb[1] / 255.0, p.accentDarkRgb[2] / 255.0, 1.0);
                }
            } catch (e) {}
        }
    }

    Process {
        id: clientsProc
        command: ["hyprctl", "-j", "clients"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(text.trim() || "[]");
                    if (!Array.isArray(list)) return;
                    const pname = root.playerName;
                    let match = null;
                    // Match window by MPRIS player name (e.g. firefox, zen, chromium, mpv, vlc, spotify)
                    const visible = list.filter(c => c && c.mapped !== false && !c.hidden && c.size && c.size[0] > 0 && c.size[1] > 0);
                    visible.sort((a, b) => (a.focusHistoryID ?? 999) - (b.focusHistoryID ?? 999));

                    if (pname !== "") {
                        for (let i = 0; i < visible.length; i++) {
                            const c = visible[i];
                            const cls = String(c.class || "").toLowerCase();
                            const ttl = String(c.title || "").toLowerCase();
                            if (cls.includes(pname) || pname.includes(cls) || ttl.includes(pname) ||
                                (pname.includes("mozilla") && (cls.includes("zen") || cls.includes("firefox"))) ||
                                (pname.includes("firefox") && (cls.includes("zen") || cls.includes("firefox")))) {
                                match = c;
                                break;
                            }
                        }
                    }
                    if (!match && visible.length > 0) match = visible[0];

                    if (match) {
                        root.appX = match.at[0];
                        root.appY = match.at[1];
                        root.appW = match.size[0];
                        root.appH = match.size[1];
                        root.appFullscreen = (match.fullscreen && match.fullscreen > 0) || (match.fullscreenClient && match.fullscreenClient > 0);
                        root.hasAppWin = true;
                    } else {
                        root.hasAppWin = false;
                    }
                } catch (e) {
                    root.hasAppWin = false;
                }
            }
        }
    }

    function refreshClients() {
        if (!root.isPlaying) return;
        if (!clientsProc.running) clientsProc.running = true;
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (root.isPlaying) root.refreshClients();
        }
    }

    Timer {
        interval: 250
        running: root.isPlaying
        repeat: true
        onTriggered: root.refreshClients()
    }

    Component.onCompleted: {
        playingFile.reload();
        paletteFile.reload();
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: overlayWin
            required property ShellScreen modelData
            screen: modelData

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "quickshell:music-sparks"
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            mask: Region {}

            visible: root.isPlaying
            readonly property real monX: modelData.x ?? 0
            readonly property real monY: modelData.y ?? 0
            readonly property bool isFocusedMon: Hyprland.focusedMonitor?.name === modelData.name || Quickshell.screens.length === 1

            property real shaderTime: 0.0
            FrameAnimation {
                running: root.isPlaying
                onTriggered: overlayWin.shaderTime += frameTime
            }

            // 1. Colored fire-dust flowing from the Notch (top-center)
            ShaderEffect {
                visible: root.isPlaying && overlayWin.isFocusedMon
                x: (overlayWin.width - 98) * 0.5 - root.pad
                y: 4 - root.pad
                width: 98 + root.pad * 2.0
                height: 4 + root.pad * 2.0

                property real uTime: overlayWin.shaderTime
                property real uWidth: width
                property real uHeight: height
                property real uPad: root.pad
                property real uRadius: root.isNeoLight ? 0.0 : 2.0
                property real uIsLight: root.isNeoLight ? 1.0 : 0.0
                property real uDownward: 1.0
                property color uAccent: root.accentCol
                property color uAccentDark: root.accentDarkCol

                fragmentShader: "sparks.frag.qsb"
            }

            // 2. Colored fire-dust flowing from the Playing App window
            ShaderEffect {
                readonly property bool appOnMon: root.isPlaying && root.hasAppWin && !root.appFullscreen &&
                    (root.appX + root.appW > overlayWin.monX) && (root.appX < overlayWin.monX + overlayWin.width) &&
                    (root.appY + root.appH > overlayWin.monY) && (root.appY < overlayWin.monY + overlayWin.height)
                visible: appOnMon
                x: (root.appX - overlayWin.monX) - root.pad
                y: (root.appY - overlayWin.monY) - root.pad
                width: root.appW + root.pad * 2.0
                height: root.appH + root.pad * 2.0

                property real uTime: overlayWin.shaderTime
                property real uWidth: width
                property real uHeight: height
                property real uPad: root.pad
                property real uRadius: root.isNeoLight ? 0.0 : 10.0
                property real uIsLight: root.isNeoLight ? 1.0 : 0.0
                property real uDownward: 0.0
                property color uAccent: root.accentCol
                property color uAccentDark: root.accentDarkCol

                fragmentShader: "sparks.frag.qsb"
            }
        }
    }
}
