import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets

Scope {
    id: root

    property bool switcherVisible: false
    property var wallpapers: []
    property string activeWallpaper: ""
    property int currentIndex: 0

    property string themeMode: "dark-frost"
    readonly property bool isNeoLight: themeMode === "neobrutalism-light"
    readonly property bool isNeo: isNeoLight
    property color accentColor: "#74c69d"
    property color bgBaseColor: "#060a09"

    readonly property color bgColor: isNeoLight
        ? Qt.rgba(bgBaseColor.r, bgBaseColor.g, bgBaseColor.b, 1.0)
        : Qt.rgba(bgBaseColor.r, bgBaseColor.g, bgBaseColor.b, 0.72)
    readonly property color borderColor: isNeoLight ? "#000000" : Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.30)
    readonly property color textPrimary: isNeoLight ? "#000000" : "#eef5f0"
    readonly property color textMuted: isNeoLight ? "#222222" : "#8ea096"
    readonly property color textOnAccent: isNeoLight ? "#000000" : "#050706"
    readonly property string uiFont: isNeoLight ? "Miracode" : "DejaVu Sans"

    readonly property string stateFilePath: Quickshell.env("HOME") + "/.cache/quickshell_wallpaper"
    readonly property string wallpaperDir: Quickshell.env("HOME") + "/Pictures/Wallpapers"

    function open(): void {
        if (!scanProc.running) scanProc.running = true;
        stateFile.reload();
        paletteFile.reload();
        switcherVisible = true;
        autoCloseTimer.restart();
    }

    function close(): void {
        autoCloseTimer.stop();
        switcherVisible = false;
    }

    function bumpAutoClose(): void {
        if (switcherVisible) autoCloseTimer.restart();
    }

    Timer {
        id: autoCloseTimer
        interval: 3500
        repeat: false
        onTriggered: {
            if (!root.dockHovered) root.close();
            else restart();
        }
    }
    property bool dockHovered: false

    function toggle(): void {
        if (switcherVisible) close();
        else open();
    }

    function syncIndex(): void {
        if (!activeWallpaper || wallpapers.length === 0) return;
        const idx = wallpapers.indexOf(activeWallpaper);
        if (idx >= 0) currentIndex = idx;
    }

    function previewApplyWallpaper(path: string): void {
        if (!path || path.length === 0) return;
        activeWallpaper = path;
        syncIndex();
        applyProc.command = [
            "sh", "-c",
            "printf '%s\\n' \"$1\" > \"$2\" && python3 \"$HOME/.config/quickshell/CustomNotch/theme_sync.py\" --apply --reload-hypr",
            "_", path, stateFilePath
        ];
        applyProc.running = true;
    }

    function applyWallpaper(path: string): void {
        previewApplyWallpaper(path);
        close();
    }

    FileView {
        id: stateFile
        path: root.stateFilePath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const p = text().trim();
            if (p.length > 0) {
                root.activeWallpaper = p;
                root.syncIndex();
            }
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
                if (p.theme) root.themeMode = p.theme;
                if (p.accent) root.accentColor = p.accent;
                if (p.bgHex) root.bgBaseColor = p.bgHex;
            } catch (e) {}
        }
    }

    Process {
        id: scanProc
        command: [
            "sh", "-c",
            "find \"$1\" -maxdepth 2 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\) 2>/dev/null | sort",
            "_", root.wallpaperDir
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n").map(s => s.trim()).filter(s => s.length > 0);
                root.wallpapers = lines;
                if (root.currentIndex >= lines.length) {
                    root.currentIndex = Math.max(0, lines.length - 1);
                }
                root.syncIndex();
            }
        }
    }

    Process { id: applyProc }

    IpcHandler {
        target: "wallpaperSwitcher"
        function toggle(): void { root.toggle(); }
        function open(): void { root.open(); }
        function close(): void { root.close(); }
    }

    Component.onCompleted: {
        stateFile.reload();
        paletteFile.reload();
        scanProc.running = true;
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property ShellScreen modelData
            screen: modelData

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell:wallpaper-switcher"
            WlrLayershell.keyboardFocus: root.switcherVisible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            visible: (root.switcherVisible || dock.opacity > 0.01) && (Hyprland.focusedMonitor?.name === modelData.name || Quickshell.screens.length === 1)

            MouseArea {
                anchors.fill: parent
                enabled: root.switcherVisible
                onClicked: root.close()
            }

            // Hard shadow for Neobrutalism Light
            Rectangle {
                visible: root.isNeo && dock.opacity > 0.05
                x: dock.x + 5
                y: dock.y + 5
                width: dock.width
                height: dock.height
                color: "#000000"
                opacity: dock.opacity
            }

            // Bottom Horizontal Filmstrip Dock (notch-like open/close into bottom edge)
            Rectangle {
                id: dock
                readonly property real openW: Math.min(parent.width - 48, 860)
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: root.switcherVisible ? 18 : 4
                width: root.switcherVisible ? openW : 98
                height: root.switcherVisible ? 214 : 4
                radius: root.isNeo ? 0 : (root.switcherVisible ? 18 : 2)
                color: root.bgColor
                border.width: root.isNeo ? (root.switcherVisible ? 3 : 1) : 1
                border.color: root.borderColor
                opacity: root.switcherVisible ? 1.0 : 0.0
                clip: true

                Behavior on width { SpringAnimation { spring: root.switcherVisible ? 2.6 : 2.1; damping: root.switcherVisible ? 0.34 : 0.38; epsilon: 0.01 } }
                Behavior on height { SpringAnimation { spring: root.switcherVisible ? 2.6 : 2.1; damping: root.switcherVisible ? 0.34 : 0.38; epsilon: 0.01 } }
                Behavior on anchors.bottomMargin { SpringAnimation { spring: root.switcherVisible ? 2.8 : 2.3; damping: root.switcherVisible ? 0.36 : 0.40; epsilon: 0.01 } }
                Behavior on radius { SpringAnimation { spring: root.switcherVisible ? 2.8 : 2.3; damping: root.switcherVisible ? 0.36 : 0.40; epsilon: 0.01 } }
                Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.InOutQuad } }

                // Absorb clicks inside dock & track hover for autoclose
                MouseArea { anchors.fill: parent }
                HoverHandler {
                    onHoveredChanged: {
                        root.dockHovered = hovered;
                        if (hovered) root.bumpAutoClose();
                    }
                }

                focus: root.switcherVisible
                Keys.onPressed: event => {
                    const n = root.wallpapers.length;
                    if (event.key === Qt.Key_Escape) {
                        root.close();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_W) {
                        if (n > 0) {
                            const delta = (event.modifiers & Qt.ShiftModifier) ? -1 : 1;
                            const next = (root.currentIndex + delta + n) % n;
                            root.currentIndex = next;
                            root.previewApplyWallpaper(root.wallpapers[next]);
                            root.bumpAutoClose();
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
                        if (n > 0) {
                            root.currentIndex = (root.currentIndex - 1 + n) % n;
                            root.bumpAutoClose();
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
                        if (n > 0) {
                            root.currentIndex = (root.currentIndex + 1) % n;
                            root.bumpAutoClose();
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                        if (n > 0 && root.currentIndex >= 0 && root.currentIndex < n) {
                            root.applyWallpaper(root.wallpapers[root.currentIndex]);
                        }
                        event.accepted = true;
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    // Filmstrip row with side arrows
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        ListView {
                            id: filmstrip
                            anchors.fill: parent
                            anchors.leftMargin: 36
                            anchors.rightMargin: 36
                            orientation: ListView.Horizontal
                            spacing: 12
                            clip: true
                            model: root.wallpapers
                            currentIndex: root.currentIndex
                            highlightRangeMode: ListView.StrictlyEnforceRange
                            preferredHighlightBegin: width / 2 - 134
                            preferredHighlightEnd: width / 2 + 134
                            highlightMoveDuration: 200

                            onCurrentIndexChanged: {
                                if (currentIndex >= 0 && currentIndex !== root.currentIndex) {
                                    root.currentIndex = currentIndex;
                                }
                            }

                            WheelHandler {
                                onWheel: event => {
                                    const n = root.wallpapers.length;
                                    if (n === 0) return;
                                    if (event.angleDelta.y > 0 || event.angleDelta.x > 0) {
                                        root.currentIndex = (root.currentIndex - 1 + n) % n;
                                    } else if (event.angleDelta.y < 0 || event.angleDelta.x < 0) {
                                        root.currentIndex = (root.currentIndex + 1) % n;
                                    }
                                }
                            }

                            delegate: Item {
                                id: card
                                required property string modelData
                                required property int index
                                readonly property bool isCurrent: index === root.currentIndex
                                readonly property bool isActive: modelData === root.activeWallpaper

                                width: 268
                                height: filmstrip.height

                                ClippingRectangle {
                                    anchors.centerIn: parent
                                    width: 260
                                    height: 150
                                    radius: root.isNeo ? 0 : 12
                                    color: root.bgColor
                                    scale: card.isCurrent ? 1.0 : 0.85
                                    opacity: card.isCurrent ? 1.0 : 0.62

                                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                    Image {
                                        anchors.fill: parent
                                        source: "file://" + card.modelData
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        sourceSize: Qt.size(520, 300)
                                    }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: root.isNeo ? 0 : 12
                                        color: "transparent"
                                        border.width: card.isCurrent ? (root.isNeo ? 3 : 2) : 1
                                        border.color: card.isCurrent ? root.accentColor : root.borderColor
                                    }

                                    Rectangle {
                                        visible: card.isActive
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.margins: 7
                                        width: activeTxt.implicitWidth + 12
                                        height: 18
                                        radius: root.isNeo ? 0 : 9
                                        color: root.accentColor
                                        border.width: root.isNeo ? 2 : 0
                                        border.color: "#000000"
                                        Text {
                                            id: activeTxt
                                            anchors.centerIn: parent
                                            text: "Active"
                                            font.family: root.uiFont
                                            font.pixelSize: 9
                                            font.bold: true
                                            color: root.textOnAccent
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (card.isCurrent) root.applyWallpaper(card.modelData);
                                            else root.currentIndex = card.index;
                                        }
                                    }
                                }
                            }
                        }

                        // Left arrow
                        Rectangle {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: 28; height: 48
                            radius: root.isNeo ? 0 : 10
                            color: leftHov.hovered ? root.accentColor : "transparent"
                            border.width: root.isNeo ? 2 : 1
                            border.color: root.borderColor
                            Text {
                                anchors.centerIn: parent
                                text: "‹"
                                font.pixelSize: 20
                                font.bold: true
                                color: leftHov.hovered ? root.textOnAccent : root.textPrimary
                            }
                            HoverHandler { id: leftHov }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const n = root.wallpapers.length;
                                    if (n > 0) root.currentIndex = (root.currentIndex - 1 + n) % n;
                                }
                            }
                        }

                        // Right arrow
                        Rectangle {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 28; height: 48
                            radius: root.isNeo ? 0 : 10
                            color: rightHov.hovered ? root.accentColor : "transparent"
                            border.width: root.isNeo ? 2 : 1
                            border.color: root.borderColor
                            Text {
                                anchors.centerIn: parent
                                text: "›"
                                font.pixelSize: 20
                                font.bold: true
                                color: rightHov.hovered ? root.textOnAccent : root.textPrimary
                            }
                            HoverHandler { id: rightHov }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const n = root.wallpapers.length;
                                    if (n > 0) root.currentIndex = (root.currentIndex + 1) % n;
                                }
                            }
                        }
                    }

                    // Footer: filename + count + hint
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Text {
                            text: (root.currentIndex >= 0 && root.currentIndex < root.wallpapers.length)
                                ? root.wallpapers[root.currentIndex].split("/").pop()
                                : "No wallpapers"
                            font.family: root.uiFont
                            font.pixelSize: 11
                            font.bold: true
                            color: root.textPrimary
                            elide: Text.ElideMiddle
                            Layout.fillWidth: true
                        }

                        Text {
                            text: root.wallpapers.length > 0 ? ((root.currentIndex + 1) + " / " + root.wallpapers.length) : "0 / 0"
                            font.family: root.uiFont
                            font.pixelSize: 10
                            color: root.textMuted
                        }

                        Text {
                            text: "W Switch  •  ←/→ Browse  •  Enter Apply  •  Esc Close"
                            font.family: root.uiFont
                            font.pixelSize: 10
                            color: root.textMuted
                        }
                    }
                }
            }
        }
    }
}
