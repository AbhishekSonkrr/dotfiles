import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland

Scope {
    id: scope

    required property NotchState state

    // Register runtime blur rule for Hyprland 0.55+ when frosted glass is enabled
    Process {
        running: true
        command: [
            "hyprctl",
            "eval",
            "if rawget(_G, 'custom_notch_glass_rule') == nil then _G.custom_notch_glass_rule = hl.layer_rule({ name = 'custom-notch-glass', match = { namespace = '^quickshell:custom-notch$' }, blur = true, ignore_alpha = 0.2, xray = false }) end"
        ]
    }

    PanelWindow {
        id: win

        readonly property ShellScreen targetScreen: {
            const fm = Hyprland.focusedMonitor;
            if (fm) {
                for (let i = 0; i < Quickshell.screens.length; i++) {
                    if (Quickshell.screens[i].name === fm.name) return Quickshell.screens[i];
                }
            }
            return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
        }
        screen: targetScreen
        visible: true

        WlrLayershell.namespace: "quickshell:custom-notch"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: isLauncherFocused ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0

        anchors {
            top: true
            left: true
            right: true
        }
        implicitHeight: 500
        color: "transparent"

        property bool probeHovered: false
        property bool islandHovered: false
        readonly property bool pointerHover: probeHovered || islandHovered
        property bool hoverOpen: false
        property bool pinnedOpen: false
        property bool launcherOpen: false
        property bool clipboardOpen: false
        property bool calendarLinkOpen: false

        property int calViewYear: new Date().getFullYear()
        property int calViewMonth: new Date().getMonth()
        property string calSelectedDate: Qt.formatDate(new Date(), "yyyy-MM-dd")

        readonly property bool fullscreenBlocked: scope.state.isFullscreen && scope.state.fullscreenMode === "hide"
        readonly property bool fullscreenHiddenIdle: scope.state.isFullscreen && scope.state.fullscreenMode === "reveal"
        readonly property bool isNotifMode: !fullscreenBlocked && scope.state.activePopup !== null && !hoverOpen && !pinnedOpen && !launcherOpen && !clipboardOpen
        readonly property bool isOsdMode: !fullscreenBlocked && !isNotifMode && scope.state.osdVisible && !hoverOpen && !pinnedOpen && !launcherOpen && !clipboardOpen
        readonly property bool isExpandedMode: !fullscreenBlocked && (hoverOpen || pinnedOpen || launcherOpen || clipboardOpen)
        readonly property bool isLauncherFocused: !fullscreenBlocked && (pinnedOpen || launcherOpen || clipboardOpen || (isExpandedMode && (scope.state.activeTab === "apps" || scope.state.activeTab === "clipboard" || (scope.state.activeTab === "calendar" && calendarLinkOpen))))
        readonly property bool showIsland: isExpandedMode || isNotifMode || isOsdMode || (!fullscreenBlocked && !fullscreenHiddenIdle)
        readonly property var tabOrder: ["home", "apps", "clipboard", "calendar", "wifi", "bt", "notifs", "settings"]

        function switchTab(tabKey) {
            if (tabKey !== "calendar") calendarLinkOpen = false;
            if (launcherOpen && tabKey !== "apps") {
                pinnedOpen = true;
                launcherOpen = false;
            }
            if (clipboardOpen && tabKey !== "clipboard") {
                pinnedOpen = true;
                clipboardOpen = false;
            }
            scope.state.activeTab = tabKey;
            if (tabKey === "wifi") scope.state.refreshWifi();
            if (tabKey === "apps") {
                focusTimer.restart();
            } else if (tabKey === "clipboard") {
                clipFocusTimer.restart();
            } else if (tabKey === "calendar" && calendarLinkOpen) {
                calFocusTimer.restart();
            } else {
                notchFocusTimer.restart();
            }
        }

        function cycleTab(delta) {
            const idx = tabOrder.indexOf(scope.state.activeTab);
            const cur = idx >= 0 ? idx : 0;
            const next = (cur + delta + tabOrder.length) % tabOrder.length;
            switchTab(tabOrder[next]);
        }

        function shiftCalSelectedDay(days) {
            const parts = (calSelectedDate || "").split("-");
            const d = parts.length === 3
                ? new Date(parseInt(parts[0]), parseInt(parts[1]) - 1, parseInt(parts[2]))
                : new Date();
            d.setDate(d.getDate() + days);
            calViewYear = d.getFullYear();
            calViewMonth = d.getMonth();
            calSelectedDate = calDateKey(calViewYear, calViewMonth, d.getDate());
        }

        Timer {
            id: notchFocusTimer
            interval: 30
            repeat: false
            onTriggered: notchKeyFocus.forceActiveFocus()
        }

        function openLauncher() {
            if (launcherOpen && scope.state.activeTab === "apps") {
                closeLauncher();
                return;
            }
            calendarLinkOpen = false;
            clipboardOpen = false;
            scope.state.appQuery = "";
            scope.state.appSelectedIndex = 0;
            scope.state.activeTab = "apps";
            launcherOpen = true;
            pinnedOpen = false;
            focusTimer.restart();
        }

        function openClipboard() {
            if (clipboardOpen && scope.state.activeTab === "clipboard") {
                closeLauncher();
                return;
            }
            calendarLinkOpen = false;
            launcherOpen = false;
            scope.state.clipboardQuery = "";
            scope.state.clipboardSelectedIndex = 0;
            scope.state.activeTab = "clipboard";
            clipboardOpen = true;
            pinnedOpen = false;
            clipFocusTimer.restart();
        }

        function closeLauncher() {
            launcherOpen = false;
            clipboardOpen = false;
            pinnedOpen = false;
            hoverOpen = false;
            calendarLinkOpen = false;
            probeHovered = false;
            islandHovered = false;
            scope.state.appQuery = "";
            scope.state.appSelectedIndex = 0;
            scope.state.clipboardQuery = "";
            scope.state.clipboardSelectedIndex = 0;
        }

        Timer {
            id: clipFocusTimer
            interval: 30
            repeat: false
            onTriggered: clipSearchInput.forceActiveFocus()
        }

        function pad2(n) { return n < 10 ? "0" + n : "" + n; }

        function calDateKey(y, m0, d) {
            return y + "-" + pad2(m0 + 1) + "-" + pad2(d);
        }

        function calMonthLabel() {
            return Qt.formatDate(new Date(calViewYear, calViewMonth, 1), "MMMM yyyy");
        }

        function shiftCalMonth(delta) {
            let m = calViewMonth + delta;
            let y = calViewYear;
            while (m < 0) { m += 12; y -= 1; }
            while (m > 11) { m -= 12; y += 1; }
            calViewMonth = m;
            calViewYear = y;
        }

        function jumpCalToday() {
            const d = scope.state.now || new Date();
            calViewYear = d.getFullYear();
            calViewMonth = d.getMonth();
            calSelectedDate = calDateKey(calViewYear, calViewMonth, d.getDate());
        }

        function calGridCells() {
            const firstDow = new Date(calViewYear, calViewMonth, 1).getDay();
            const daysInMonth = new Date(calViewYear, calViewMonth + 1, 0).getDate();
            const prevDays = new Date(calViewYear, calViewMonth, 0).getDate();
            const todayKey = Qt.formatDate(scope.state.now || new Date(), "yyyy-MM-dd");
            const cells = [];

            for (let i = 0; i < 42; i++) {
                let y = calViewYear;
                let m = calViewMonth;
                let day = 0;
                let inMonth = false;
                if (i < firstDow) {
                    day = prevDays - firstDow + i + 1;
                    m -= 1;
                    if (m < 0) { m = 11; y -= 1; }
                } else if (i < firstDow + daysInMonth) {
                    day = i - firstDow + 1;
                    inMonth = true;
                } else {
                    day = i - (firstDow + daysInMonth) + 1;
                    m += 1;
                    if (m > 11) { m = 0; y += 1; }
                }
                const key = calDateKey(y, m, day);
                cells.push({
                    day: day,
                    key: key,
                    inMonth: inMonth,
                    isToday: key === todayKey
                });
            }
            return cells;
        }

        function formatSelectedDayLabel() {
            const parts = (calSelectedDate || "").split("-");
            if (parts.length !== 3) return calSelectedDate;
            const d = new Date(parseInt(parts[0]), parseInt(parts[1]) - 1, parseInt(parts[2]));
            const todayKey = Qt.formatDate(scope.state.now || new Date(), "yyyy-MM-dd");
            const base = Qt.formatDate(d, "ddd d MMM");
            return calSelectedDate === todayKey ? ("Today · " + base) : base;
        }

        Timer {
            id: focusTimer
            interval: 30
            repeat: false
            onTriggered: appSearchInput.forceActiveFocus()
        }

        function accentAlpha(a) {
            return Qt.rgba(scope.state.accentR, scope.state.accentG, scope.state.accentB, a);
        }

        readonly property color accentColor: scope.state.accentColor
        readonly property color bgColor: Qt.rgba(scope.state.bgTintR, scope.state.bgTintG, scope.state.bgTintB, scope.state.frostedGlass ? 0.72 : 1.0)
        readonly property color borderColor: scope.state.frostedGlass ? win.accentAlpha(0.22) : "#24352d"
        readonly property color surfaceCard: Qt.rgba(1, 1, 1, 0.06)
        readonly property color surfaceHover: Qt.rgba(1, 1, 1, 0.11)

        Timer {
            id: openDelay
            interval: 90
            onTriggered: {
                if (win.pointerHover) {
                    if (!win.hoverOpen && !win.pinnedOpen && !win.launcherOpen && !win.clipboardOpen) {
                        scope.state.activeTab = "home";
                    }
                    win.hoverOpen = true;
                }
            }
        }

        Timer {
            id: closeDelay
            interval: 340
            onTriggered: if (!win.pointerHover) win.hoverOpen = false
        }

        onPointerHoverChanged: {
            if (pointerHover) {
                closeDelay.stop();
                openDelay.restart();
            } else {
                openDelay.stop();
                closeDelay.restart();
            }
        }

        function formatSec(sec) {
            const s = Math.max(0, Math.floor(sec || 0));
            const m = Math.floor(s / 60);
            const r = s % 60;
            return m + ":" + (r < 10 ? "0" + r : r);
        }

        function wifiGlyph(sig) {
            if (!scope.state.wifiEnabled) return "wifi_off";
            if (!scope.state.wifiSsid) return "wifi_find";
            if (sig > 70) return "wifi";
            if (sig > 35) return "wifi_2_bar";
            return "wifi_1_bar";
        }

        mask: Region {
            item: notchMaskItem
            regions: [
                Region { item: wsPill.visible ? wsPill : null }
            ]
        }

        Item {
            anchors.fill: parent

            // Input mask tightly tracks only the top-center probe / active notch
            Item {
                id: notchMaskItem
                x: Math.min(island.x - 10, hoverProbe.x)
                y: 0
                width: Math.max(island.width + 20, hoverProbe.width)
                height: win.showIsland ? (island.y + island.height + 10) : (win.fullscreenBlocked ? 0 : (hoverProbe.height + 2))
            }

            // Invisible hover trigger at top center (wider when hidden in fullscreen)
            Item {
                id: hoverProbe
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                width: win.fullscreenHiddenIdle ? 180 : 112
                height: win.fullscreenHiddenIdle ? 12 : 8
                visible: !win.fullscreenBlocked

                HoverHandler {
                    onHoveredChanged: win.probeHovered = hovered
                }
            }

            // Top-left 10px workspace pill on workspace switch
            Rectangle {
                id: wsPill
                readonly property bool activeVisible: scope.state.workspaceHudVisible && scope.state.workspaceList.length > 0 && !win.fullscreenBlocked

                x: activeVisible ? 8 : -width
                y: 6
                width: wsRow.implicitWidth + 8
                height: 10
                radius: 5
                color: win.bgColor
                border.width: 0
                opacity: activeVisible ? 1 : 0
                visible: opacity > 0

                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                Row {
                    id: wsRow
                    anchors.centerIn: parent
                    spacing: 3

                    Repeater {
                        model: scope.state.workspaceList
                        Rectangle {
                            id: wsDot
                            required property var modelData
                            readonly property bool cur: modelData.id === scope.state.activeWorkspaceId
                            width: cur ? 12 : 4
                            height: 4
                            radius: 2
                            color: cur ? win.accentColor : "#4a5d54"

                            Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: 150 } }

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -3
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Hyprland.dispatch("hl.dsp.focus({ workspace = " + wsDot.modelData.id + " })")
                            }
                        }
                    }
                }
            }

            // Reusable components
            component TabBtn: Rectangle {
                id: tb
                property string icon: ""
                property string tabKey: ""
                readonly property bool selected: scope.state.activeTab === tabKey

                implicitWidth: 26
                implicitHeight: 24
                radius: 8
                color: selected ? win.accentColor : (tbHover.hovered ? win.surfaceHover : "transparent")

                NotchIcon {
                    anchors.centerIn: parent
                    glyph: tb.icon
                    size: 15
                    filled: tb.selected
                    color: tb.selected ? "#050706" : "#cdd8d2"
                }

                HoverHandler { id: tbHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if ((win.launcherOpen && tb.tabKey !== "apps") || (win.clipboardOpen && tb.tabKey !== "clipboard")) {
                            win.hoverOpen = true;
                            win.launcherOpen = false;
                            win.clipboardOpen = false;
                        }
                        if (tb.tabKey !== "calendar") win.calendarLinkOpen = false;
                        scope.state.activeTab = tb.tabKey;
                        if (tb.tabKey === "wifi") scope.state.refreshWifi();
                        if (tb.tabKey === "apps") focusTimer.restart();
                        if (tb.tabKey === "clipboard") clipFocusTimer.restart();
                    }
                }
            }

            component SliderBar: RowLayout {
                id: sb
                property string glyph: ""
                property real ratio: 0
                property string labelText: ""
                property string rightText: ""
                property bool muted: false
                signal iconClicked()
                signal valueChangedRequested(real val)

                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    radius: 8
                    color: win.surfaceCard

                    NotchIcon {
                        anchors.centerIn: parent
                        glyph: sb.glyph
                        size: 16
                        color: sb.muted ? "#6b7b73" : win.accentColor
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sb.iconClicked()
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: sb.labelText
                            font.family: "DejaVu Sans"
                            font.pixelSize: 11
                            color: "#b7c4bd"
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Text {
                            text: sb.rightText
                            font.family: "JetBrainsMono Nerd Font Mono"
                            font.pixelSize: 11
                            font.bold: true
                            color: sb.muted ? "#6b7b73" : "#eef5f0"
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 12

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 5
                            radius: 2.5
                            color: Qt.rgba(1, 1, 1, 0.12)

                            Rectangle {
                                width: Math.max(0, Math.min(parent.width, parent.width * Math.max(0, Math.min(1, sb.ratio))))
                                height: parent.height
                                radius: 2.5
                                color: sb.muted ? "#6b7b73" : win.accentColor
                                Behavior on width { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            function push(mx) {
                                if (width > 0) sb.valueChangedRequested(Math.max(0, Math.min(1, mx / width)));
                            }
                            onPressed: m => push(m.x)
                            onPositionChanged: m => { if (pressed) push(m.x); }
                        }
                    }
                }
            }

            // Main Dynamic Island surface
            Rectangle {
                id: island

                readonly property real targetW: {
                    if (win.isExpandedMode) return (scope.state.activeTab === "apps" || scope.state.activeTab === "calendar" || scope.state.activeTab === "clipboard") ? 460 : 420;
                    if (win.isNotifMode) return 390;
                    if (win.isOsdMode) return 310;
                    return 98;
                }
                readonly property real targetH: {
                    if (win.isExpandedMode) return Math.max(150, expandedBody.implicitHeight + 24);
                    if (win.isNotifMode) return Math.max(76, notifBody.implicitHeight + 22);
                    if (win.isOsdMode) return 52;
                    return 4;
                }

                anchors.horizontalCenter: parent.horizontalCenter
                y: win.showIsland ? (win.isExpandedMode || win.isNotifMode || win.isOsdMode ? 6 : 4) : -12
                width: targetW
                height: targetH
                radius: (win.isExpandedMode || win.isNotifMode || win.isOsdMode) ? 18 : 2
                color: win.bgColor
                border.width: 0
                opacity: win.showIsland ? 1 : 0
                clip: true

                Behavior on width { NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 0.28 } }
                Behavior on height { NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 0.28 } }
                Behavior on radius { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                HoverHandler {
                    onHoveredChanged: win.islandHovered = hovered
                }

                // Keyboard controller for non-text tabs (Esc, 1-8, Tab, arrows, quick actions)
                Item {
                    id: notchKeyFocus
                    focus: win.isLauncherFocused && scope.state.activeTab !== "apps" && scope.state.activeTab !== "clipboard" && !(scope.state.activeTab === "calendar" && win.calendarLinkOpen)

                    Keys.onPressed: event => {
                        const tab = scope.state.activeTab;
                        if (event.key === Qt.Key_Escape) {
                            win.closeLauncher();
                            event.accepted = true;
                            return;
                        }
                        if (event.key === Qt.Key_Tab || (event.key === Qt.Key_Right && (event.modifiers & Qt.ControlModifier))) {
                            win.cycleTab(1);
                            event.accepted = true;
                            return;
                        }
                        if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Left && (event.modifiers & Qt.ControlModifier))) {
                            win.cycleTab(-1);
                            event.accepted = true;
                            return;
                        }
                        if (event.key >= Qt.Key_1 && event.key <= Qt.Key_8 && !(event.modifiers & Qt.ControlModifier)) {
                            const idx = event.key - Qt.Key_1;
                            if (idx < win.tabOrder.length) win.switchTab(win.tabOrder[idx]);
                            event.accepted = true;
                            return;
                        }

                        if (tab === "calendar") {
                            if (event.key === Qt.Key_Left || event.key === Qt.Key_H) { win.shiftCalSelectedDay(-1); event.accepted = true; }
                            else if (event.key === Qt.Key_Right || event.key === Qt.Key_L) { win.shiftCalSelectedDay(1); event.accepted = true; }
                            else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) { win.shiftCalSelectedDay(-7); event.accepted = true; }
                            else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) { win.shiftCalSelectedDay(7); event.accepted = true; }
                            else if (event.key === Qt.Key_BracketLeft) { win.shiftCalMonth(-1); event.accepted = true; }
                            else if (event.key === Qt.Key_BracketRight) { win.shiftCalMonth(1); event.accepted = true; }
                            else if (event.key === Qt.Key_T) { win.jumpCalToday(); event.accepted = true; }
                            else if (event.key === Qt.Key_S) { scope.state.syncCalendar(); event.accepted = true; }
                            else if (event.key === Qt.Key_U) {
                                win.calendarLinkOpen = true;
                                calUrlInput.text = scope.state.calendarIcsUrl;
                                calFocusTimer.restart();
                                event.accepted = true;
                            }
                            return;
                        }

                        if (event.key === Qt.Key_Left || event.key === Qt.Key_H) { win.cycleTab(-1); event.accepted = true; return; }
                        if (event.key === Qt.Key_Right || event.key === Qt.Key_L) { win.cycleTab(1); event.accepted = true; return; }

                        if (tab === "home") {
                            if (event.key === Qt.Key_M || event.key === Qt.Key_Space) { scope.state.activePlayer?.togglePlaying(); event.accepted = true; }
                            else if (event.key === Qt.Key_Comma) { scope.state.activePlayer?.previous(); event.accepted = true; }
                            else if (event.key === Qt.Key_Period) { scope.state.activePlayer?.next(); event.accepted = true; }
                            else if (event.key === Qt.Key_Minus) { scope.state.setVolume(scope.state.volume - 0.05); event.accepted = true; }
                            else if (event.key === Qt.Key_Equal || event.key === Qt.Key_Plus) { scope.state.setVolume(scope.state.volume + 0.05); event.accepted = true; }
                            else if (event.key === Qt.Key_X) { scope.state.toggleMute(); event.accepted = true; }
                            else if (event.key === Qt.Key_W) { scope.state.toggleWifi(); event.accepted = true; }
                            else if (event.key === Qt.Key_B) { scope.state.toggleBt(); event.accepted = true; }
                        } else if (tab === "wifi") {
                            if (event.key === Qt.Key_W || event.key === Qt.Key_Space) { scope.state.toggleWifi(); event.accepted = true; }
                            else if (event.key === Qt.Key_R) { scope.state.refreshWifi(); event.accepted = true; }
                        } else if (tab === "bt") {
                            if (event.key === Qt.Key_B || event.key === Qt.Key_Space) { scope.state.toggleBt(); event.accepted = true; }
                        } else if (tab === "notifs") {
                            if (event.key === Qt.Key_D) { scope.state.dnd = !scope.state.dnd; event.accepted = true; }
                            else if (event.key === Qt.Key_X) { scope.state.clearHistory(); event.accepted = true; }
                        } else if (tab === "settings") {
                            if (event.key === Qt.Key_G) { scope.state.setFrostedGlass(!scope.state.frostedGlass); event.accepted = true; }
                            else if (event.key === Qt.Key_P) { win.pinnedOpen = !win.pinnedOpen; event.accepted = true; }
                        }
                    }
                }

                // 1. Notification popup view
                ColumnLayout {
                    id: notifBody
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 8
                    visible: win.isNotifMode
                    opacity: visible ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 160 } }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            radius: 8
                            color: win.accentAlpha(0.16)
                            NotchIcon {
                                anchors.centerIn: parent
                                glyph: "notifications"
                                size: 15
                                filled: true
                                color: win.accentColor
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: scope.state.activePopup?.appName ?? ""
                                    font.family: "DejaVu Sans"
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: win.accentColor
                                }
                                Text {
                                    text: "· " + (scope.state.activePopup?.timeStr ?? "")
                                    font.family: "DejaVu Sans"
                                    font.pixelSize: 10
                                    color: "#7f9288"
                                }
                                Item { Layout.fillWidth: true }
                            }
                            Text {
                                text: scope.state.activePopup?.summary ?? ""
                                font.family: "DejaVu Sans"
                                font.pixelSize: 12
                                font.bold: true
                                color: "#eef5f0"
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            radius: 11
                            color: dismissHov.hovered ? win.surfaceHover : "transparent"
                            NotchIcon { anchors.centerIn: parent; glyph: "close"; size: 14; color: "#9eb0a6" }
                            HoverHandler { id: dismissHov }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: scope.state.dismissPopup()
                            }
                        }
                    }

                    Text {
                        visible: (scope.state.activePopup?.body ?? "") !== ""
                        text: scope.state.activePopup?.body ?? ""
                        font.family: "DejaVu Sans"
                        font.pixelSize: 11
                        color: "#b7c4bd"
                        wrapMode: Text.WordWrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    RowLayout {
                        visible: (scope.state.activePopup?.actions?.length ?? 0) > 0
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: scope.state.activePopup?.actions ?? []
                            Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 26
                                radius: 8
                                color: actHov.hovered ? win.accentColor : win.surfaceCard
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.text || "Action"
                                    font.family: "DejaVu Sans"
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: actHov.hovered ? "#050706" : "#e3ede7"
                                    elide: Text.ElideRight
                                    width: Math.min(implicitWidth, parent.width - 12)
                                }
                                HoverHandler { id: actHov }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        try { modelData.invoke(); } catch (e) {}
                                        scope.state.dismissPopup();
                                    }
                                }
                            }
                        }
                    }
                }

                // 2. Volume / Brightness OSD view
                Item {
                    anchors.fill: parent
                    anchors.margins: 12
                    visible: win.isOsdMode
                    opacity: visible ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 140 } }

                    SliderBar {
                        anchors.fill: parent
                        glyph: scope.state.osdKind === "brightness"
                            ? "light_mode"
                            : (scope.state.muted ? "volume_off" : (scope.state.volume < 0.35 ? "volume_down" : "volume_up"))
                        ratio: scope.state.osdKind === "brightness" ? scope.state.brightness : scope.state.volume
                        muted: scope.state.osdKind === "volume" && scope.state.muted
                        labelText: scope.state.osdKind === "brightness" ? "Brightness" : scope.state.audioDeviceName
                        rightText: scope.state.osdKind === "brightness"
                            ? (Math.round(scope.state.brightness * 100) + "%")
                            : (scope.state.muted ? "Muted" : (Math.round(scope.state.volume * 100) + "%"))
                    }
                }

                // 3. Expanded Interactive Dynamic Island view
                ColumnLayout {
                    id: expandedBody
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 10
                    visible: win.isExpandedMode
                    opacity: visible ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 180 } }

                    // Top bar: Clock/Date + Battery + Navigation Tabs
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: Qt.formatTime(scope.state.now, "HH:mm")
                            font.family: "JetBrainsMono Nerd Font Mono"
                            font.pixelSize: 13
                            font.bold: true
                            color: "#eef5f0"
                        }
                        Text {
                            text: Qt.formatDate(scope.state.now, "ddd d MMM")
                            font.family: "DejaVu Sans"
                            font.pixelSize: 11
                            color: dateHov.hovered ? win.accentColor : "#7f9288"
                            HoverHandler { id: dateHov }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    scope.state.activeTab = "calendar";
                                    win.jumpCalToday();
                                }
                            }
                        }
                        RowLayout {
                            visible: scope.state.batteryAvailable
                            spacing: 2
                            NotchIcon {
                                glyph: scope.state.batteryCharging ? "battery_charging_full" : "battery_std"
                                size: 13
                                color: scope.state.batteryCharging ? win.accentColor : (scope.state.batteryPct <= 20 ? "#ef4444" : "#9eb0a6")
                            }
                            Text {
                                text: scope.state.batteryPct + "%"
                                font.family: "JetBrainsMono Nerd Font Mono"
                                font.pixelSize: 11
                                color: "#b7c4bd"
                            }
                        }

                        Item { Layout.fillWidth: true }

                        TabBtn { icon: "home"; tabKey: "home" }
                        TabBtn { icon: "apps"; tabKey: "apps" }
                        TabBtn { icon: "content_paste"; tabKey: "clipboard" }
                        TabBtn { icon: "calendar_month"; tabKey: "calendar" }
                        TabBtn { icon: win.wifiGlyph(scope.state.wifiSignal); tabKey: "wifi" }
                        TabBtn { icon: scope.state.btEnabled ? "bluetooth" : "bluetooth_disabled"; tabKey: "bt" }
                        TabBtn { icon: scope.state.dnd ? "notifications_off" : "notifications"; tabKey: "notifs" }
                        TabBtn { icon: "tune"; tabKey: "settings" }
                    }

                    // TAB: HOME (Media + Volume/Brightness + Quick status chips)
                    ColumnLayout {
                        visible: scope.state.activeTab === "home"
                        Layout.fillWidth: true
                        spacing: 10

                        // Media player card
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: scope.state.activePlayer ? 74 : 42
                            radius: 12
                            color: win.surfaceCard

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 9
                                spacing: 10
                                visible: scope.state.activePlayer !== null

                                Rectangle {
                                    Layout.preferredWidth: 54
                                    Layout.preferredHeight: 54
                                    radius: 9
                                    color: "#111915"
                                    clip: true

                                    Image {
                                        anchors.fill: parent
                                        source: scope.state.activePlayer?.trackArtUrl ?? ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        visible: (scope.state.activePlayer?.trackArtUrl ?? "") !== ""
                                    }

                                    NotchIcon {
                                        anchors.centerIn: parent
                                        visible: (scope.state.activePlayer?.trackArtUrl ?? "") === ""
                                        glyph: "music_note"
                                        size: 22
                                        color: win.accentColor
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: scope.state.activePlayer?.trackTitle || "Unknown Track"
                                        font.family: "DejaVu Sans"
                                        font.pixelSize: 12
                                        font.bold: true
                                        color: "#eef5f0"
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: scope.state.activePlayer?.trackArtist || scope.state.activePlayer?.identity || ""
                                        font.family: "DejaVu Sans"
                                        font.pixelSize: 10
                                        color: "#8ea096"
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Text {
                                            text: win.formatSec(scope.state.activePlayer?.position)
                                            font.family: "JetBrainsMono Nerd Font Mono"
                                            font.pixelSize: 9
                                            color: "#7f9288"
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 4
                                            radius: 2
                                            color: Qt.rgba(1, 1, 1, 0.14)
                                            Rectangle {
                                                readonly property real p: (scope.state.activePlayer?.length ?? 0) > 0
                                                    ? Math.min(1, (scope.state.activePlayer?.position ?? 0) / scope.state.activePlayer.length) : 0
                                                width: parent.width * p
                                                height: parent.height
                                                radius: 2
                                                color: win.accentColor
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                anchors.margins: -4
                                                enabled: scope.state.activePlayer?.canSeek ?? false
                                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                onClicked: m => {
                                                    if (scope.state.activePlayer && scope.state.activePlayer.length > 0)
                                                        scope.state.activePlayer.position = (m.x / width) * scope.state.activePlayer.length;
                                                }
                                            }
                                        }
                                        Text {
                                            text: win.formatSec(scope.state.activePlayer?.length)
                                            font.family: "JetBrainsMono Nerd Font Mono"
                                            font.pixelSize: 9
                                            color: "#7f9288"
                                        }
                                    }
                                }

                                RowLayout {
                                    spacing: 4
                                    Rectangle {
                                        width: 26; height: 26; radius: 13
                                        color: prevH.hovered ? win.surfaceHover : "transparent"
                                        NotchIcon { anchors.centerIn: parent; glyph: "skip_previous"; size: 17; color: "#e3ede7" }
                                        HoverHandler { id: prevH }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.activePlayer?.previous() }
                                    }
                                    Rectangle {
                                        width: 30; height: 30; radius: 15
                                        color: win.accentColor
                                        NotchIcon { anchors.centerIn: parent; glyph: scope.state.isPlaying ? "pause" : "play_arrow"; size: 18; filled: true; color: "#050706" }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.activePlayer?.togglePlaying() }
                                    }
                                    Rectangle {
                                        width: 26; height: 26; radius: 13
                                        color: nextH.hovered ? win.surfaceHover : "transparent"
                                        NotchIcon { anchors.centerIn: parent; glyph: "skip_next"; size: 17; color: "#e3ede7" }
                                        HoverHandler { id: nextH }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.activePlayer?.next() }
                                    }
                                }
                            }

                            RowLayout {
                                anchors.centerIn: parent
                                visible: scope.state.activePlayer === null
                                spacing: 6
                                NotchIcon { glyph: "music_off"; size: 15; color: "#7f9288" }
                                Text { text: "No active MPRIS media"; font.family: "DejaVu Sans"; font.pixelSize: 11; color: "#7f9288" }
                            }
                        }

                        // Volume + Brightness sliders
                        SliderBar {
                            glyph: scope.state.muted ? "volume_off" : (scope.state.volume < 0.35 ? "volume_down" : "volume_up")
                            ratio: scope.state.volume
                            muted: scope.state.muted
                            labelText: scope.state.audioDeviceName
                            rightText: scope.state.muted ? "Mute" : (Math.round(scope.state.volume * 100) + "%")
                            onIconClicked: scope.state.toggleMute()
                            onValueChangedRequested: v => scope.state.setVolume(v)
                        }

                        SliderBar {
                            visible: scope.state.backlightDir !== ""
                            glyph: "light_mode"
                            ratio: scope.state.brightness
                            labelText: "Brightness"
                            rightText: Math.round(scope.state.brightness * 100) + "%"
                            onValueChangedRequested: v => scope.state.setBrightness(v)
                        }

                        // Quick status chips
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 9
                                color: scope.state.wifiEnabled && scope.state.wifiSsid ? win.accentAlpha(0.16) : win.surfaceCard
                                RowLayout {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width - 12, implicitWidth)
                                    spacing: 5
                                    NotchIcon { glyph: win.wifiGlyph(scope.state.wifiSignal); size: 14; color: scope.state.wifiEnabled && scope.state.wifiSsid ? win.accentColor : "#8ea096" }
                                    Text { text: scope.state.wifiEnabled ? (scope.state.wifiSsid || "Wi-Fi") : "Wi-Fi Off"; font.family: "DejaVu Sans"; font.pixelSize: 11; color: "#e3ede7"; elide: Text.ElideRight; Layout.fillWidth: true }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.toggleWifi() }
                            }

                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 9
                                color: scope.state.btEnabled ? win.accentAlpha(0.16) : win.surfaceCard
                                RowLayout {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width - 12, implicitWidth)
                                    spacing: 5
                                    NotchIcon { glyph: scope.state.btEnabled ? "bluetooth" : "bluetooth_disabled"; size: 14; color: scope.state.btEnabled ? win.accentColor : "#8ea096" }
                                    Text { text: scope.state.btEnabled ? (scope.state.btConnectedCount > 0 ? scope.state.btConnectedCount + " Connected" : "BT On") : "BT Off"; font.family: "DejaVu Sans"; font.pixelSize: 11; color: "#e3ede7"; elide: Text.ElideRight; Layout.fillWidth: true }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.toggleBt() }
                            }
                        }
                    }

                    // TAB: APPS LAUNCHER
                    ColumnLayout {
                        visible: scope.state.activeTab === "apps"
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            radius: 10
                            color: win.surfaceCard
                            border.width: 0

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 8

                                NotchIcon {
                                    glyph: "search"
                                    size: 16
                                    color: win.accentColor
                                }

                                Item {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: appSearchInput.text === ""
                                        text: "Search applications..."
                                        font.family: "DejaVu Sans"
                                        font.pixelSize: 12
                                        color: "#7f9288"
                                    }

                                    TextInput {
                                        id: appSearchInput
                                        anchors.fill: parent
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: "#eef5f0"
                                        font.family: "DejaVu Sans"
                                        font.pixelSize: 12
                                        selectionColor: win.accentColor
                                        selectedTextColor: "#050706"
                                        clip: true
                                        focus: scope.state.activeTab === "apps"

                                        onTextChanged: {
                                            if (scope.state.appQuery !== text) {
                                                scope.state.appQuery = text;
                                            }
                                        }

                                        Connections {
                                            target: scope.state
                                            function onAppQueryChanged() {
                                                if (appSearchInput.text !== scope.state.appQuery) {
                                                    appSearchInput.text = scope.state.appQuery;
                                                }
                                            }
                                            function onAppSelectedIndexChanged() {
                                                appListView.positionViewAtIndex(scope.state.appSelectedIndex, ListView.Contain);
                                            }
                                        }

                                        Keys.onPressed: event => {
                                            const count = scope.state.filteredApps.length;
                                            if (event.key === Qt.Key_Escape) {
                                                win.closeLauncher();
                                                event.accepted = true;
                                            } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab || (event.key === Qt.Key_J && (event.modifiers & Qt.ControlModifier))) {
                                                if (count > 0) {
                                                    scope.state.appSelectedIndex = (scope.state.appSelectedIndex + 1) % count;
                                                }
                                                event.accepted = true;
                                            } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (event.key === Qt.Key_K && (event.modifiers & Qt.ControlModifier))) {
                                                if (count > 0) {
                                                    scope.state.appSelectedIndex = (scope.state.appSelectedIndex - 1 + count) % count;
                                                }
                                                event.accepted = true;
                                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                                if (count > 0) {
                                                    const idx = Math.max(0, Math.min(count - 1, scope.state.appSelectedIndex));
                                                    scope.state.launchApp(scope.state.filteredApps[idx]);
                                                    win.closeLauncher();
                                                }
                                                event.accepted = true;
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    implicitWidth: 32
                                    implicitHeight: 20
                                    radius: 6
                                    color: escHov.hovered ? win.surfaceHover : Qt.rgba(1, 1, 1, 0.05)
                                    Text {
                                        anchors.centerIn: parent
                                        text: appSearchInput.text !== "" ? "CLR" : "ESC"
                                        font.family: "JetBrainsMono Nerd Font Mono"
                                        font.pixelSize: 9
                                        color: "#8ea096"
                                    }
                                    HoverHandler { id: escHov }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (appSearchInput.text !== "") {
                                                scope.state.appQuery = "";
                                                appSearchInput.forceActiveFocus();
                                            } else {
                                                win.closeLauncher();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ListView {
                            id: appListView
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.min(248, Math.max(40, Math.min(scope.state.filteredApps.length, 6) * 40))
                            spacing: 2
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: scope.state.filteredApps

                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                readonly property bool selected: index === scope.state.appSelectedIndex

                                width: appListView.width
                                height: 38
                                radius: 9
                                color: selected ? win.accentAlpha(0.22) : (rowHov.hovered ? win.surfaceHover : "transparent")
                                border.width: 0

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 10
                                    spacing: 9

                                    Item {
                                        Layout.preferredWidth: 22
                                        Layout.preferredHeight: 22

                                        Image {
                                            id: appIconImg
                                            anchors.fill: parent
                                            source: (modelData.icon || "") !== "" ? Quickshell.iconPath(modelData.icon, true) : ""
                                            sourceSize.width: 22
                                            sourceSize.height: 22
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                            visible: status === Image.Ready && source !== ""
                                        }

                                        NotchIcon {
                                            anchors.centerIn: parent
                                            visible: !appIconImg.visible
                                            glyph: "apps"
                                            size: 16
                                            color: selected ? win.accentColor : "#9eb0a6"
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0

                                        Text {
                                            text: modelData.name || ""
                                            font.family: "DejaVu Sans"
                                            font.pixelSize: 12
                                            font.bold: selected
                                            color: "#eef5f0"
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            visible: text !== ""
                                            text: modelData.genericName || modelData.comment || ""
                                            font.family: "DejaVu Sans"
                                            font.pixelSize: 10
                                            color: "#7f9288"
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    Text {
                                        visible: selected
                                        text: "↵"
                                        font.family: "JetBrainsMono Nerd Font Mono"
                                        font.pixelSize: 11
                                        color: win.accentColor
                                    }
                                }

                                HoverHandler { id: rowHov }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: scope.state.appSelectedIndex = index
                                    onClicked: {
                                        scope.state.launchApp(modelData);
                                        win.closeLauncher();
                                    }
                                }
                            }
                        }

                        Text {
                            visible: scope.state.filteredApps.length === 0
                            text: "No matching applications"
                            font.family: "DejaVu Sans"
                            font.pixelSize: 11
                            color: "#7f9288"
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }

                    // TAB: CALENDAR (Month grid + Google Calendar .ics events)
                    ColumnLayout {
                        visible: scope.state.activeTab === "calendar"
                        Layout.fillWidth: true
                        spacing: 7

                        // Month header & controls
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Rectangle {
                                width: 24; height: 24; radius: 7
                                color: prevMHov.hovered ? win.surfaceHover : win.surfaceCard
                                NotchIcon { anchors.centerIn: parent; glyph: "chevron_left"; size: 15; color: "#e3ede7" }
                                HoverHandler { id: prevMHov }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.shiftCalMonth(-1) }
                            }

                            Text {
                                text: win.calMonthLabel()
                                font.family: "DejaVu Sans"
                                font.pixelSize: 12
                                font.bold: true
                                color: "#eef5f0"
                            }

                            Rectangle {
                                width: 24; height: 24; radius: 7
                                color: nextMHov.hovered ? win.surfaceHover : win.surfaceCard
                                NotchIcon { anchors.centerIn: parent; glyph: "chevron_right"; size: 15; color: "#e3ede7" }
                                HoverHandler { id: nextMHov }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.shiftCalMonth(1) }
                            }

                            Rectangle {
                                implicitWidth: 44; implicitHeight: 22; radius: 7
                                color: todayHov.hovered ? win.surfaceHover : win.surfaceCard
                                Text { anchors.centerIn: parent; text: "Today"; font.family: "DejaVu Sans"; font.pixelSize: 10; color: win.accentColor }
                                HoverHandler { id: todayHov }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.jumpCalToday() }
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                width: 24; height: 24; radius: 7
                                visible: scope.state.calendarIcsUrl !== ""
                                color: syncHov.hovered ? win.surfaceHover : win.surfaceCard
                                NotchIcon {
                                    anchors.centerIn: parent
                                    glyph: "sync"
                                    size: 14
                                    color: scope.state.calendarSyncing ? win.accentColor : "#cdd8d2"
                                }
                                HoverHandler { id: syncHov }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.syncCalendar() }
                            }

                            Rectangle {
                                width: 24; height: 24; radius: 7
                                color: (win.calendarLinkOpen || scope.state.calendarIcsUrl !== "") ? win.accentAlpha(0.18) : win.surfaceCard
                                NotchIcon {
                                    anchors.centerIn: parent
                                    glyph: "link"
                                    size: 14
                                    color: (win.calendarLinkOpen || scope.state.calendarIcsUrl !== "") ? win.accentColor : "#cdd8d2"
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        win.calendarLinkOpen = !win.calendarLinkOpen;
                                        if (win.calendarLinkOpen) {
                                            calUrlInput.text = scope.state.calendarIcsUrl;
                                            calFocusTimer.restart();
                                        }
                                    }
                                }
                            }
                        }

                        Timer {
                            id: calFocusTimer
                            interval: 30
                            repeat: false
                            onTriggered: calUrlInput.forceActiveFocus()
                        }

                        // Collapsible Google Calendar secret .ics URL input
                        ColumnLayout {
                            visible: win.calendarLinkOpen
                            Layout.fillWidth: true
                            spacing: 4

                            Text {
                                text: "Google Calendar → Settings → Secret address in iCal format (.ics)"
                                font.family: "DejaVu Sans"
                                font.pixelSize: 10
                                color: "#8ea096"
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 28
                                    radius: 8
                                    color: win.surfaceCard
                                    border.width: 0

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: 8
                                        visible: calUrlInput.text === ""
                                        text: "https://calendar.google.com/calendar/ical/.../basic.ics"
                                        font.family: "DejaVu Sans"
                                        font.pixelSize: 10
                                        color: "#6b7b73"
                                        elide: Text.ElideRight
                                        width: parent.width - 16
                                    }

                                    TextInput {
                                        id: calUrlInput
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: "#eef5f0"
                                        font.family: "DejaVu Sans"
                                        font.pixelSize: 10
                                        selectionColor: win.accentColor
                                        selectedTextColor: "#050706"
                                        clip: true
                                        Keys.onEscapePressed: win.calendarLinkOpen = false
                                        Keys.onReturnPressed: {
                                            scope.state.setCalendarUrl(calUrlInput.text);
                                            win.calendarLinkOpen = false;
                                        }
                                    }
                                }

                                Rectangle {
                                    implicitWidth: 46; implicitHeight: 28; radius: 8
                                    color: win.accentColor
                                    Text { anchors.centerIn: parent; text: "Save"; font.family: "DejaVu Sans"; font.pixelSize: 10; font.bold: true; color: "#050706" }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            scope.state.setCalendarUrl(calUrlInput.text);
                                            win.calendarLinkOpen = false;
                                        }
                                    }
                                }

                                Rectangle {
                                    implicitWidth: 42; implicitHeight: 28; radius: 8
                                    color: win.surfaceCard
                                    Text { anchors.centerIn: parent; text: "Clear"; font.family: "DejaVu Sans"; font.pixelSize: 10; color: "#b7c4bd" }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            calUrlInput.text = "";
                                            scope.state.setCalendarUrl("");
                                            win.calendarLinkOpen = false;
                                        }
                                    }
                                }
                            }
                        }

                        // Weekday headers
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Repeater {
                                model: ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
                                Text {
                                    required property string modelData
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: modelData
                                    font.family: "DejaVu Sans"
                                    font.pixelSize: 10
                                    font.bold: true
                                    color: "#7f9288"
                                }
                            }
                        }

                        // 6x7 Month Grid
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 7
                            columnSpacing: 2
                            rowSpacing: 2

                            Repeater {
                                model: {
                                    win.calViewYear;
                                    win.calViewMonth;
                                    return win.calGridCells();
                                }

                                Rectangle {
                                    required property var modelData
                                    readonly property bool isSelected: modelData.key === win.calSelectedDate
                                    readonly property bool hasEvents: (scope.state.eventsByDate[modelData.key]?.length ?? 0) > 0

                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 23
                                    radius: 6
                                    color: isSelected ? win.accentColor : (modelData.isToday ? win.accentAlpha(0.18) : (cellHov.hovered ? win.surfaceHover : "transparent"))
                                    border.width: 0

                                    Text {
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: hasEvents ? -2 : 0
                                        text: modelData.day
                                        font.family: "JetBrainsMono Nerd Font Mono"
                                        font.pixelSize: 10
                                        font.bold: isSelected || modelData.isToday
                                        color: isSelected ? "#050706" : (modelData.inMonth ? "#eef5f0" : "#4a5d54")
                                    }

                                    Rectangle {
                                        visible: hasEvents
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: 2
                                        width: 4
                                        height: 4
                                        radius: 2
                                        color: isSelected ? "#050706" : win.accentColor
                                    }

                                    HoverHandler { id: cellHov }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: win.calSelectedDate = modelData.key
                                    }
                                }
                            }
                        }

                        // Selected Day Events Header
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: win.formatSelectedDayLabel()
                                font.family: "DejaVu Sans"
                                font.pixelSize: 11
                                font.bold: true
                                color: "#eef5f0"
                                Layout.fillWidth: true
                            }
                            Text {
                                visible: scope.state.calendarError !== ""
                                text: scope.state.calendarError
                                font.family: "DejaVu Sans"
                                font.pixelSize: 9
                                color: "#ef4444"
                                elide: Text.ElideRight
                                Layout.maximumWidth: 210
                            }
                            Text {
                                visible: scope.state.calendarError === "" && scope.state.calendarSyncing
                                text: "Syncing..."
                                font.family: "DejaVu Sans"
                                font.pixelSize: 9
                                color: win.accentColor
                            }
                            Text {
                                visible: scope.state.calendarError === "" && !scope.state.calendarSyncing && scope.state.calendarLastSync !== ""
                                text: "Synced " + scope.state.calendarLastSync
                                font.family: "DejaVu Sans"
                                font.pixelSize: 9
                                color: "#7f9288"
                            }
                            Rectangle {
                                visible: scope.state.calendarIcsUrl === "" && !win.calendarLinkOpen
                                implicitWidth: 112; implicitHeight: 20; radius: 6
                                color: win.accentAlpha(0.16)
                                Text { anchors.centerIn: parent; text: "Link Google .ics"; font.family: "DejaVu Sans"; font.pixelSize: 9; font.bold: true; color: win.accentColor }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        win.calendarLinkOpen = true;
                                        calUrlInput.text = scope.state.calendarIcsUrl;
                                        calFocusTimer.restart();
                                    }
                                }
                            }
                        }

                        // Selected Day Events List
                        Flickable {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.min(104, Math.max(24, calEvCol.implicitHeight))
                            contentHeight: calEvCol.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: calEvCol
                                width: parent.width
                                spacing: 4

                                Text {
                                    visible: (scope.state.eventsByDate[win.calSelectedDate]?.length ?? 0) === 0
                                    text: scope.state.calendarIcsUrl === ""
                                        ? "No calendar linked yet — click the link icon above."
                                        : "No events scheduled on this day."
                                    font.family: "DejaVu Sans"
                                    font.pixelSize: 10
                                    color: "#7f9288"
                                }

                                Repeater {
                                    model: scope.state.eventsByDate[win.calSelectedDate] ?? []
                                    Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: modelData.location ? 36 : 26
                                        radius: 8
                                        color: win.surfaceCard

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            spacing: 8

                                            Text {
                                                text: modelData.allDay ? "All day" : (modelData.startTime + (modelData.endTime ? "–" + modelData.endTime : ""))
                                                font.family: "JetBrainsMono Nerd Font Mono"
                                                font.pixelSize: 9
                                                color: win.accentColor
                                                Layout.preferredWidth: 70
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 0
                                                Text {
                                                    text: modelData.summary
                                                    font.family: "DejaVu Sans"
                                                    font.pixelSize: 11
                                                    font.bold: true
                                                    color: "#eef5f0"
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                                Text {
                                                    visible: (modelData.location || "") !== ""
                                                    text: modelData.location || ""
                                                    font.family: "DejaVu Sans"
                                                    font.pixelSize: 9
                                                    color: "#8ea096"
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                            }

                                            Rectangle {
                                                visible: (modelData.link || "") !== ""
                                                width: 20; height: 20; radius: 6
                                                color: evLinkHov.hovered ? win.surfaceHover : "transparent"
                                                NotchIcon { anchors.centerIn: parent; glyph: "open_in_new"; size: 13; color: win.accentColor }
                                                HoverHandler { id: evLinkHov }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: Quickshell.execDetached(["xdg-open", modelData.link])
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // TAB: CLIPBOARD HISTORY
                    ColumnLayout {
                        visible: scope.state.activeTab === "clipboard"
                        Layout.fillWidth: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 32
                                radius: 10
                                color: win.surfaceCard
                                border.width: 0

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    NotchIcon {
                                        glyph: "content_paste"
                                        size: 15
                                        color: win.accentColor
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: clipSearchInput.text === ""
                                            text: "Search clipboard (" + scope.state.clipboardHistory.length + ")..."
                                            font.family: "DejaVu Sans"
                                            font.pixelSize: 11
                                            color: "#7f9288"
                                        }

                                        TextInput {
                                            id: clipSearchInput
                                            anchors.fill: parent
                                            verticalAlignment: TextInput.AlignVCenter
                                            color: "#eef5f0"
                                            font.family: "DejaVu Sans"
                                            font.pixelSize: 11
                                            selectionColor: win.accentColor
                                            selectedTextColor: "#050706"
                                            clip: true
                                            focus: scope.state.activeTab === "clipboard"

                                            onTextChanged: {
                                                if (scope.state.clipboardQuery !== text) {
                                                    scope.state.clipboardQuery = text;
                                                }
                                            }

                                            Connections {
                                                target: scope.state
                                                function onClipboardQueryChanged() {
                                                    if (clipSearchInput.text !== scope.state.clipboardQuery) {
                                                        clipSearchInput.text = scope.state.clipboardQuery;
                                                    }
                                                }
                                                function onClipboardSelectedIndexChanged() {
                                                    clipListView.positionViewAtIndex(scope.state.clipboardSelectedIndex, ListView.Contain);
                                                }
                                            }

                                            Keys.onPressed: event => {
                                                const count = scope.state.filteredClipboard.length;
                                                if (event.key === Qt.Key_Escape) {
                                                    win.closeLauncher();
                                                    event.accepted = true;
                                                } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
                                                    if (count > 0) scope.state.clipboardSelectedIndex = (scope.state.clipboardSelectedIndex + 1) % count;
                                                    event.accepted = true;
                                                } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
                                                    if (count > 0) scope.state.clipboardSelectedIndex = (scope.state.clipboardSelectedIndex - 1 + count) % count;
                                                    event.accepted = true;
                                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                                    if (count > 0) {
                                                        const idx = Math.max(0, Math.min(count - 1, scope.state.clipboardSelectedIndex));
                                                        scope.state.copyFromHistory(scope.state.filteredClipboard[idx].text);
                                                        win.closeLauncher();
                                                    }
                                                    event.accepted = true;
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                implicitWidth: 46; implicitHeight: 32; radius: 10
                                color: clearClipHov.hovered ? win.surfaceHover : win.surfaceCard
                                Text { anchors.centerIn: parent; text: "Clear"; font.family: "DejaVu Sans"; font.pixelSize: 10; color: "#b7c4bd" }
                                HoverHandler { id: clearClipHov }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: scope.state.clearClipboard()
                                }
                            }
                        }

                        ListView {
                            id: clipListView
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.min(236, Math.max(36, Math.min(scope.state.filteredClipboard.length, 6) * 38))
                            spacing: 2
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: scope.state.filteredClipboard

                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                readonly property bool selected: index === scope.state.clipboardSelectedIndex

                                width: clipListView.width
                                height: 36
                                radius: 9
                                color: selected ? win.accentAlpha(0.20) : (cRowHov.hovered ? win.surfaceHover : win.surfaceCard)
                                border.width: 0

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 6
                                    spacing: 6

                                    Text {
                                        text: (modelData.text || "").replace(/\s+/g, " ").trim()
                                        font.family: "DejaVu Sans"
                                        font.pixelSize: 11
                                        color: "#eef5f0"
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: modelData.timeStr || ""
                                        font.family: "JetBrainsMono Nerd Font Mono"
                                        font.pixelSize: 9
                                        color: "#7f9288"
                                    }

                                    Rectangle {
                                        width: 22; height: 22; radius: 6
                                        color: pinHov.hovered ? win.surfaceHover : "transparent"
                                        NotchIcon {
                                            anchors.centerIn: parent
                                            glyph: "push_pin"
                                            size: 13
                                            filled: modelData.pinned === true
                                            color: modelData.pinned ? win.accentColor : "#7f9288"
                                        }
                                        HoverHandler { id: pinHov }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: scope.state.togglePinClipboard(modelData.text)
                                        }
                                    }

                                    Rectangle {
                                        width: 22; height: 22; radius: 6
                                        color: delHov.hovered ? win.surfaceHover : "transparent"
                                        NotchIcon { anchors.centerIn: parent; glyph: "close"; size: 13; color: "#7f9288" }
                                        HoverHandler { id: delHov }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: scope.state.removeClipboardItem(modelData.text)
                                        }
                                    }
                                }

                                HoverHandler { id: cRowHov }
                                MouseArea {
                                    anchors.fill: parent
                                    anchors.rightMargin: 52
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: scope.state.clipboardSelectedIndex = index
                                    onClicked: {
                                        scope.state.copyFromHistory(modelData.text);
                                        win.closeLauncher();
                                    }
                                }
                            }
                        }

                        Text {
                            visible: scope.state.filteredClipboard.length === 0
                            text: scope.state.clipboardHistory.length === 0 ? "Copy text anywhere to record clipboard history" : "No matching clipboard entries"
                            font.family: "DejaVu Sans"
                            font.pixelSize: 10
                            color: "#7f9288"
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }

                    // TAB: WI-FI
                    ColumnLayout {
                        visible: scope.state.activeTab === "wifi"
                        Layout.fillWidth: true
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Wi-Fi Networks"; font.family: "DejaVu Sans"; font.pixelSize: 12; font.bold: true; color: "#eef5f0"; Layout.fillWidth: true }
                            Rectangle {
                                implicitWidth: 52; implicitHeight: 24; radius: 8
                                color: scope.state.wifiEnabled ? win.accentColor : win.surfaceCard
                                Text { anchors.centerIn: parent; text: scope.state.wifiEnabled ? "ON" : "OFF"; font.family: "DejaVu Sans"; font.pixelSize: 10; font.bold: true; color: scope.state.wifiEnabled ? "#050706" : "#b7c4bd" }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.toggleWifi() }
                            }
                        }

                        Flickable {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.min(180, Math.max(40, wifiCol.implicitHeight))
                            contentHeight: wifiCol.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: wifiCol
                                width: parent.width
                                spacing: 4

                                Repeater {
                                    model: scope.state.wifiEnabled ? scope.state.wifiNetworks : []
                                    Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 30
                                        radius: 8
                                        color: modelData.inUse ? win.accentAlpha(0.18) : (wHov.hovered ? win.surfaceHover : win.surfaceCard)
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                            NotchIcon { glyph: win.wifiGlyph(modelData.signal); size: 15; color: modelData.inUse ? win.accentColor : "#b7c4bd" }
                                            Text { text: modelData.ssid; font.family: "DejaVu Sans"; font.pixelSize: 11; font.bold: modelData.inUse; color: "#eef5f0"; elide: Text.ElideRight; Layout.fillWidth: true }
                                            Text { text: modelData.inUse ? "Connected" : (modelData.signal + "%"); font.family: "JetBrainsMono Nerd Font Mono"; font.pixelSize: 10; color: modelData.inUse ? win.accentColor : "#7f9288" }
                                        }
                                        HoverHandler { id: wHov }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (!modelData.inUse) scope.state.connectWifi(modelData.ssid) }
                                    }
                                }
                            }
                        }
                    }

                    // TAB: BLUETOOTH
                    ColumnLayout {
                        visible: scope.state.activeTab === "bt"
                        Layout.fillWidth: true
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Bluetooth"; font.family: "DejaVu Sans"; font.pixelSize: 12; font.bold: true; color: "#eef5f0"; Layout.fillWidth: true }
                            Rectangle {
                                implicitWidth: 52; implicitHeight: 24; radius: 8
                                color: scope.state.btEnabled ? win.accentColor : win.surfaceCard
                                Text { anchors.centerIn: parent; text: scope.state.btEnabled ? "ON" : "OFF"; font.family: "DejaVu Sans"; font.pixelSize: 10; font.bold: true; color: scope.state.btEnabled ? "#050706" : "#b7c4bd" }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.toggleBt() }
                            }
                        }

                        Flickable {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.min(180, Math.max(40, btCol.implicitHeight))
                            contentHeight: btCol.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: btCol
                                width: parent.width
                                spacing: 4

                                Repeater {
                                    model: scope.state.btEnabled ? scope.state.btDevices : []
                                    Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 30
                                        radius: 8
                                        color: modelData.connected ? win.accentAlpha(0.18) : (bHov.hovered ? win.surfaceHover : win.surfaceCard)
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                            NotchIcon { glyph: modelData.connected ? "bluetooth_connected" : "bluetooth"; size: 15; color: modelData.connected ? win.accentColor : "#b7c4bd" }
                                            Text { text: modelData.name || modelData.address || "Device"; font.family: "DejaVu Sans"; font.pixelSize: 11; color: "#eef5f0"; elide: Text.ElideRight; Layout.fillWidth: true }
                                            Text {
                                                text: modelData.connected ? (modelData.batteryAvailable ? Math.round(modelData.battery * 100) + "%" : "Connected") : (modelData.paired ? "Paired" : "Tap")
                                                font.family: "JetBrainsMono Nerd Font Mono"; font.pixelSize: 10
                                                color: modelData.connected ? win.accentColor : "#7f9288"
                                            }
                                        }
                                        HoverHandler { id: bHov }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: { if (modelData.connected) modelData.disconnect(); else modelData.connect(); }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // TAB: NOTIFICATIONS
                    ColumnLayout {
                        visible: scope.state.activeTab === "notifs"
                        Layout.fillWidth: true
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Notifications (" + scope.state.notifHistory.length + ")"; font.family: "DejaVu Sans"; font.pixelSize: 12; font.bold: true; color: "#eef5f0"; Layout.fillWidth: true }
                            Rectangle {
                                implicitWidth: 52; implicitHeight: 24; radius: 8
                                color: scope.state.dnd ? win.accentColor : win.surfaceCard
                                Text { anchors.centerIn: parent; text: "DND"; font.family: "DejaVu Sans"; font.pixelSize: 10; font.bold: true; color: scope.state.dnd ? "#050706" : "#b7c4bd" }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.dnd = !scope.state.dnd }
                            }
                            Rectangle {
                                implicitWidth: 52; implicitHeight: 24; radius: 8
                                color: win.surfaceCard
                                Text { anchors.centerIn: parent; text: "Clear"; font.family: "DejaVu Sans"; font.pixelSize: 10; color: "#b7c4bd" }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.clearHistory() }
                            }
                        }

                        Flickable {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.min(180, Math.max(36, nCol.implicitHeight))
                            contentHeight: nCol.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: nCol
                                width: parent.width
                                spacing: 4

                                Text {
                                    visible: scope.state.notifHistory.length === 0
                                    text: "No recent notifications"
                                    font.family: "DejaVu Sans"; font.pixelSize: 11; color: "#7f9288"
                                }

                                Repeater {
                                    model: scope.state.notifHistory
                                    Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 42
                                        radius: 8
                                        color: win.surfaceCard
                                        ColumnLayout {
                                            anchors.fill: parent; anchors.margins: 7; spacing: 1
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { text: modelData.appName + " · " + modelData.summary; font.family: "DejaVu Sans"; font.pixelSize: 11; font.bold: true; color: "#eef5f0"; elide: Text.ElideRight; Layout.fillWidth: true }
                                                Text { text: modelData.timeStr; font.family: "JetBrainsMono Nerd Font Mono"; font.pixelSize: 9; color: "#7f9288" }
                                            }
                                            Text { text: modelData.body; font.family: "DejaVu Sans"; font.pixelSize: 10; color: "#9eb0a6"; elide: Text.ElideRight; Layout.fillWidth: true }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // TAB: SETTINGS (Fullscreen Behaviour + Frosted Glass + Pin)
                    ColumnLayout {
                        visible: scope.state.activeTab === "settings"
                        Layout.fillWidth: true
                        spacing: 8

                        Text { text: "Fullscreen Behaviour"; font.family: "DejaVu Sans"; font.pixelSize: 11; font.bold: true; color: "#b7c4bd" }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: [
                                    { key: "reveal", label: "Reveal on Hover" },
                                    { key: "hide", label: "Hide Always" },
                                    { key: "visible", label: "Keep Visible" }
                                ]
                                Rectangle {
                                    required property var modelData
                                    readonly property bool active: scope.state.fullscreenMode === modelData.key
                                    Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 8
                                    color: active ? win.accentColor : win.surfaceCard
                                    Text { anchors.centerIn: parent; text: modelData.label; font.family: "DejaVu Sans"; font.pixelSize: 10; font.bold: active; color: active ? "#050706" : "#e3ede7" }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.setFullscreenMode(modelData.key) }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 8
                                color: scope.state.frostedGlass ? win.accentAlpha(0.18) : win.surfaceCard
                                Text { anchors.centerIn: parent; text: "Frosted Glass: " + (scope.state.frostedGlass ? "On" : "Off"); font.family: "DejaVu Sans"; font.pixelSize: 11; color: "#eef5f0" }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.setFrostedGlass(!scope.state.frostedGlass) }
                            }

                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 8
                                color: win.pinnedOpen ? win.accentAlpha(0.18) : win.surfaceCard
                                Text { anchors.centerIn: parent; text: win.pinnedOpen ? "Unpin Notch" : "Pin Open"; font.family: "DejaVu Sans"; font.pixelSize: 11; color: "#eef5f0" }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.pinnedOpen = !win.pinnedOpen }
                            }
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "customNotch"
        function toggle(): void {
            if (win.launcherOpen || win.clipboardOpen || win.pinnedOpen) {
                win.closeLauncher();
            } else {
                win.pinnedOpen = true;
                win.switchTab("home");
            }
        }
        function launcher(): void { win.openLauncher(); }
        function clipboard(): void { win.openClipboard(); }
        function calendar(): void {
            if (win.pinnedOpen && scope.state.activeTab === "calendar") {
                win.closeLauncher();
            } else {
                win.launcherOpen = false;
                win.clipboardOpen = false;
                win.jumpCalToday();
                win.pinnedOpen = true;
                win.switchTab("calendar");
            }
        }
        function setCalendarUrl(url: string): void { scope.state.setCalendarUrl(url); }
        function syncCalendar(): void { scope.state.syncCalendar(); }
        function syncTheme(): void { scope.state.syncTheme(); }
        function fullscreenMode(mode: string): void {
            if (mode === "reveal" || mode === "hide" || mode === "visible") scope.state.setFullscreenMode(mode);
        }
        function frostedGlass(enabled: string): void {
            scope.state.setFrostedGlass(enabled === "true" || enabled === "1");
        }
    }
}
