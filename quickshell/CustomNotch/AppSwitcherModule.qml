import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root

    property bool switcherVisible: false
    property bool _needsInitialSelect: false
    property var windows: []
    property int currentIndex: 0

    property string themeMode: "dark-frost"
    readonly property bool isNeoLight: themeMode === "neobrutalism-light"
    readonly property bool isNeo: isNeoLight
    property color accentColor: "#74c69d"
    property color bgBaseColor: "#060a09"

    readonly property color bgColor: isNeoLight
        ? Qt.rgba(bgBaseColor.r, bgBaseColor.g, bgBaseColor.b, 1.0)
        : Qt.rgba(bgBaseColor.r, bgBaseColor.g, bgBaseColor.b, 0.72)
    readonly property color surfaceCard: isNeoLight
        ? Qt.tint(bgColor, Qt.rgba(0.92, 0.89, 0.82, 0.22))
        : Qt.rgba(1, 1, 1, 0.06)
    readonly property color borderColor: isNeoLight ? "#000000" : Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.30)
    readonly property color textPrimary: isNeoLight ? "#000000" : "#eef5f0"
    readonly property color textMuted: isNeoLight ? "#222222" : "#8ea096"
    readonly property color textOnAccent: isNeoLight ? "#000000" : "#050706"
    readonly property string uiFont: isNeoLight ? "Miracode" : "DejaVu Sans"

    function open(): void {
        _needsInitialSelect = true;
        refreshClients();
        paletteFile.reload();
        switcherVisible = true;
        autoCloseTimer.restart();
    }

    function close(): void {
        autoCloseTimer.stop();
        switcherVisible = false;
    }

    function toggle(): void {
        if (switcherVisible) {
            if (windows.length > 0) {
                currentIndex = (currentIndex + 1) % windows.length;
                autoCloseTimer.restart();
            } else {
                close();
            }
        } else {
            open();
        }
    }

    function refreshClients(): void {
        if (!clientsProc.running) clientsProc.running = true;
    }

    property string _pendingFocusAddr: ""

    function focusWindow(addr: string, wsId: int): void {
        if (!addr) return;
        _pendingFocusAddr = addr;
        close();
        focusDelayTimer.restart();
    }

    Timer {
        id: focusDelayTimer
        interval: 45
        repeat: false
        onTriggered: {
            if (root._pendingFocusAddr !== "") {
                const a = root._pendingFocusAddr;
                root._pendingFocusAddr = "";
                Hyprland.dispatch("hl.dsp.focus({ window = 'address:" + a + "' })");
            }
        }
    }

    Timer {
        id: autoCloseTimer
        interval: 700
        repeat: false
        onTriggered: {
            if (root.windows.length > 0 && root.currentIndex >= 0 && root.currentIndex < root.windows.length) {
                const w = root.windows[root.currentIndex];
                root.focusWindow(w.address, w.workspace ? w.workspace.id : -1);
            } else {
                root.close();
            }
        }
    }

    function closeWindow(addr: string): void {
        if (!addr) return;
        Hyprland.dispatch("hl.dsp.close({ window = 'address:" + addr + "' })");
        refreshTimer.restart();
    }

    Timer {
        id: refreshTimer
        interval: 150
        repeat: false
        onTriggered: root.refreshClients()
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
        id: clientsProc
        command: ["hyprctl", "-j", "clients"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(text.trim() || "[]");
                    if (!Array.isArray(list)) return;
                    const mapped = list.filter(c => c && c.mapped !== false && !c.hidden && c.address);
                    mapped.sort((a, b) => (a.focusHistoryID ?? 999) - (b.focusHistoryID ?? 999));
                    root.windows = mapped;
                    if (root._needsInitialSelect || !root.switcherVisible) {
                        root._needsInitialSelect = false;
                        root.currentIndex = mapped.length > 1 ? 1 : 0;
                    } else if (root.currentIndex >= mapped.length) {
                        root.currentIndex = Math.max(0, mapped.length - 1);
                    }
                } catch (e) {}
            }
        }
    }

    Process { id: actionProc }

    IpcHandler {
        target: "appSwitcher"
        function toggle(): void { root.toggle(); }
        function open(): void { root.open(); }
        function close(): void { root.close(); }
    }

    Component.onCompleted: {
        paletteFile.reload();
        refreshClients();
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
            WlrLayershell.namespace: "quickshell:app-switcher"
            WlrLayershell.keyboardFocus: root.switcherVisible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            visible: (root.switcherVisible || sidebar.opacity > 0.01) && (Hyprland.focusedMonitor?.name === modelData.name || Quickshell.screens.length === 1)

            MouseArea {
                anchors.fill: parent
                enabled: root.switcherVisible
                onClicked: root.close()
            }

            // Hard shadow for Neobrutalism Light
            Rectangle {
                visible: root.isNeo && sidebar.opacity > 0.05
                x: sidebar.x + 5
                y: sidebar.y + 5
                width: sidebar.width
                height: sidebar.height
                color: "#000000"
                opacity: sidebar.opacity
            }

            // Left-Side App Switcher Sidebar (notch-like open/close into left screen edge)
            Rectangle {
                id: sidebar
                readonly property real openH: Math.min(parent.height - 64, Math.max(160, root.windows.length * 52 + 68))
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: root.switcherVisible ? 14 : 4
                width: root.switcherVisible ? 350 : 4
                height: root.switcherVisible ? openH : 98
                radius: root.isNeo ? 0 : (root.switcherVisible ? 18 : 2)
                color: root.bgColor
                border.width: root.isNeo ? (root.switcherVisible ? 3 : 1) : 1
                border.color: root.borderColor
                opacity: root.switcherVisible ? 1.0 : 0.0
                clip: true

                Behavior on width { SpringAnimation { spring: root.switcherVisible ? 2.8 : 3.0; damping: root.switcherVisible ? 0.35 : 0.40; epsilon: 0.01 } }
                Behavior on height { SpringAnimation { spring: root.switcherVisible ? 2.8 : 3.0; damping: root.switcherVisible ? 0.35 : 0.40; epsilon: 0.01 } }
                Behavior on anchors.leftMargin { SpringAnimation { spring: root.switcherVisible ? 3.0 : 3.2; damping: root.switcherVisible ? 0.36 : 0.42; epsilon: 0.01 } }
                Behavior on radius { SpringAnimation { spring: root.switcherVisible ? 3.0 : 3.2; damping: root.switcherVisible ? 0.36 : 0.42; epsilon: 0.01 } }
                Behavior on opacity { NumberAnimation { duration: root.switcherVisible ? 220 : 200; easing.type: Easing.InOutQuad } }

                MouseArea { anchors.fill: parent }

                focus: root.switcherVisible
                Keys.onPressed: event => {
                    const n = root.windows.length;
                    if (event.key === Qt.Key_Escape) {
                        root.close();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Down || event.key === Qt.Key_J) {
                        if (n > 0) {
                            root.currentIndex = (root.currentIndex + 1) % n;
                            autoCloseTimer.restart();
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Up || event.key === Qt.Key_K) {
                        if (n > 0) {
                            root.currentIndex = (root.currentIndex - 1 + n) % n;
                            autoCloseTimer.restart();
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                        if (n > 0 && root.currentIndex >= 0 && root.currentIndex < n) {
                            const w = root.windows[root.currentIndex];
                            root.focusWindow(w.address, w.workspace ? w.workspace.id : -1);
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_X || event.key === Qt.Key_Delete) {
                        if (n > 0 && root.currentIndex >= 0 && root.currentIndex < n) {
                            root.closeWindow(root.windows[root.currentIndex].address);
                        }
                        event.accepted = true;
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "Apps"
                            font.family: root.uiFont
                            font.pixelSize: 12
                            font.bold: true
                            color: root.textPrimary
                        }
                        Rectangle {
                            implicitWidth: cntLbl.implicitWidth + 10
                            implicitHeight: 18
                            radius: root.isNeo ? 0 : 9
                            color: root.accentColor
                            border.width: root.isNeo ? 1 : 0
                            border.color: "#000000"
                            Text {
                                id: cntLbl
                                anchors.centerIn: parent
                                text: root.windows.length
                                font.family: root.uiFont
                                font.pixelSize: 9
                                font.bold: true
                                color: root.textOnAccent
                            }
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: "Tab Switch • X Close"
                            font.family: root.uiFont
                            font.pixelSize: 9
                            color: root.textMuted
                            elide: Text.ElideRight
                        }
                    }

                    ListView {
                        id: appList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 6
                        clip: true
                        model: root.windows
                        currentIndex: root.currentIndex
                        boundsBehavior: Flickable.StopAtBounds

                        delegate: Rectangle {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool selected: index === root.currentIndex

                            width: appList.width
                            height: 46
                            radius: root.isNeo ? 0 : 10
                            color: selected ? root.accentColor : (rowHov.hovered ? root.surfaceCard : "transparent")
                            border.width: root.isNeo ? (selected ? 2 : 1) : (selected ? 0 : 1)
                            border.color: root.borderColor

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 8

                                Image {
                                    Layout.preferredWidth: 22
                                    Layout.preferredHeight: 22
                                    source: {
                                        const cls = (row.modelData.class || "").toLowerCase();
                                        return cls ? Quickshell.iconPath(cls, true) : "";
                                    }
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        text: row.modelData.title || row.modelData.class || "Window"
                                        font.family: root.uiFont
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: row.selected ? root.textOnAccent : root.textPrimary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: (row.modelData.class || "") + "  •  WS " + (row.modelData.workspace ? row.modelData.workspace.id : "?")
                                        font.family: root.uiFont
                                        font.pixelSize: 9
                                        color: row.selected ? root.textOnAccent : root.textMuted
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                Rectangle {
                                    width: 20; height: 20
                                    radius: root.isNeo ? 0 : 6
                                    color: closeH.hovered ? "#ef4444" : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "×"
                                        font.pixelSize: 13
                                        font.bold: true
                                        color: closeH.hovered ? "#ffffff" : (row.selected ? root.textOnAccent : root.textMuted)
                                    }
                                    HoverHandler { id: closeH }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.closeWindow(row.modelData.address)
                                    }
                                }
                            }

                            HoverHandler { id: rowHov }
                            MouseArea {
                                anchors.fill: parent
                                z: -1
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.focusWindow(row.modelData.address, row.modelData.workspace ? row.modelData.workspace.id : -1)
                            }
                        }
                    }

                    Text {
                        visible: root.windows.length === 0
                        Layout.alignment: Qt.AlignHCenter
                        text: "No open windows"
                        font.family: root.uiFont
                        font.pixelSize: 11
                        color: root.textMuted
                    }
                }
            }
        }
    }
}
