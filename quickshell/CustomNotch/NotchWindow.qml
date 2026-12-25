import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland
import Quickshell.Widgets

Scope {
    id: scope

    required property NotchState state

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
        property bool emojiOpen: false
        property bool calendarLinkOpen: false

        property string emojiQuery: ""
        property int emojiSelectedIndex: 0
        property var emojiList: []
        readonly property var filteredEmojis: {
            const q = (emojiQuery || "").trim().toLowerCase();
            if (!q) return emojiList;
            return emojiList.filter(item => (item.n || "").toLowerCase().includes(q) || (item.e || "") === q);
        }

        FileView {
            id: emojiDataFile
            path: Quickshell.shellDir + "/emojis.json"
            watchChanges: true
            onLoaded: {
                try {
                    const parsed = JSON.parse(text());
                    if (Array.isArray(parsed)) win.emojiList = parsed;
                } catch (e) {}
            }
            onFileChanged: reload()
            Component.onCompleted: reload()
        }

        function pickEmoji(em) {
            if (!em) return;
            Quickshell.execDetached(["wl-copy", "--", em]);
            win.closeLauncher();
        }

        property int calViewYear: new Date().getFullYear()
        property int calViewMonth: new Date().getMonth()
        property string calSelectedDate: Qt.formatDate(new Date(), "yyyy-MM-dd")

        readonly property bool fullscreenBlocked: scope.state.isFullscreen && scope.state.fullscreenMode === "hide"
        readonly property bool fullscreenHiddenIdle: scope.state.isFullscreen && scope.state.fullscreenMode === "reveal"
        readonly property bool isNotifMode: !fullscreenBlocked && scope.state.activePopup !== null && !hoverOpen && !pinnedOpen && !launcherOpen && !clipboardOpen && !emojiOpen
        readonly property bool isOsdMode: !fullscreenBlocked && !isNotifMode && scope.state.osdVisible && !hoverOpen && !pinnedOpen && !launcherOpen && !clipboardOpen && !emojiOpen
        readonly property bool isExpandedMode: !fullscreenBlocked && (hoverOpen || pinnedOpen || launcherOpen || clipboardOpen || emojiOpen)
        readonly property bool isLauncherFocused: !fullscreenBlocked && (pinnedOpen || launcherOpen || clipboardOpen || emojiOpen || (isExpandedMode && (scope.state.activeTab === "apps" || scope.state.activeTab === "clipboard" || scope.state.activeTab === "emoji" || (scope.state.activeTab === "calendar" && calendarLinkOpen))))
        readonly property bool showIsland: isExpandedMode || isNotifMode || isOsdMode || (!fullscreenBlocked && !fullscreenHiddenIdle)
        readonly property var tabOrder: ["home", "media", "apps", "clipboard", "emoji", "calendar", "wallpaper", "network", "notifs", "settings"]
        property int _lastTabIndex: 0
        property real tabAnimX: 0
        property real tabAnimOpacity: 1
        property real tabAnimScale: 1

        ParallelAnimation {
            id: tabSwitchAnim
            NumberAnimation { target: win; property: "tabAnimX"; to: 0; duration: 260; easing.type: Easing.OutCubic }
            NumberAnimation { target: win; property: "tabAnimScale"; to: 1.0; duration: 260; easing.type: Easing.OutCubic }
        }

        Connections {
            target: scope.state
            function onActiveTabChanged() {
                const nextIdx = win.tabOrder.indexOf(scope.state.activeTab);
                const dir = (nextIdx >= 0 && win._lastTabIndex >= 0 && nextIdx !== win._lastTabIndex)
                    ? (nextIdx > win._lastTabIndex ? 1 : -1)
                    : 1;
                if (nextIdx >= 0) win._lastTabIndex = nextIdx;
                tabSwitchAnim.stop();
                win.tabAnimX = dir * 26;
                win.tabAnimOpacity = 1.0;
                win.tabAnimScale = 0.95;
                tabSwitchAnim.start();
            }
        }
        property string pendingPowerAction: ""

        Timer {
            id: powerConfirmTimer
            interval: 3000
            repeat: false
            onTriggered: win.pendingPowerAction = ""
        }

        function triggerPower(action, needsConfirm) {
            if (needsConfirm && pendingPowerAction !== action) {
                pendingPowerAction = action;
                powerConfirmTimer.restart();
                return;
            }
            pendingPowerAction = "";
            powerConfirmTimer.stop();
            win.closeLauncher();
            scope.state.runPowerAction(action);
        }

        function parseMinutes(hhmm) {
            return scope.state.dataLogic.parseMinutes(hhmm);
        }

        function eventEndMinutes(ev, clampToDay, minDur) {
            return scope.state.dataLogic.eventEndMinutes(ev || {}, clampToDay, minDur);
        }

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
            if (emojiOpen && tabKey !== "emoji") {
                pinnedOpen = true;
                emojiOpen = false;
            }
            scope.state.activeTab = tabKey;
            if (tabKey === "network") scope.state.refreshWifi();
            if (tabKey === "wallpaper") scope.state.refreshWallpapers();
            if (tabKey === "apps") {
                focusTimer.restart();
            } else if (tabKey === "clipboard") {
                clipFocusTimer.restart();
            } else if (tabKey === "emoji") {
                emojiFocusTimer.restart();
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
            emojiOpen = false;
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
            emojiOpen = false;
            scope.state.clipboardQuery = "";
            scope.state.clipboardSelectedIndex = 0;
            scope.state.activeTab = "clipboard";
            clipboardOpen = true;
            pinnedOpen = false;
            clipFocusTimer.restart();
        }

        function openEmoji() {
            if (emojiOpen && scope.state.activeTab === "emoji") {
                closeLauncher();
                return;
            }
            calendarLinkOpen = false;
            launcherOpen = false;
            clipboardOpen = false;
            emojiQuery = "";
            emojiSelectedIndex = 0;
            scope.state.activeTab = "emoji";
            emojiOpen = true;
            pinnedOpen = false;
            emojiFocusTimer.restart();
        }

        function closeLauncher() {
            launcherOpen = false;
            clipboardOpen = false;
            emojiOpen = false;
            pinnedOpen = false;
            hoverOpen = false;
            calendarLinkOpen = false;
            probeHovered = false;
            islandHovered = false;
            scope.state.appQuery = "";
            scope.state.appSelectedIndex = 0;
            scope.state.clipboardQuery = "";
            scope.state.clipboardSelectedIndex = 0;
            emojiQuery = "";
            emojiSelectedIndex = 0;
        }

        Timer {
            id: emojiFocusTimer
            interval: 30
            repeat: false
            onTriggered: emojiSearchInput.forceActiveFocus()
        }

        Timer {
            id: clipFocusTimer
            interval: 30
            repeat: false
            onTriggered: clipSearchInput.forceActiveFocus()
        }

        function calDateKey(y, m0, d) {
            return scope.state.dataLogic.calendarDateKey(y, m0, d);
        }

        function calMonthLabel() {
            return scope.state.dataLogic.calendarMonthLabel(calViewYear, calViewMonth);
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
            const todayKey = Qt.formatDate(scope.state.now || new Date(), "yyyy-MM-dd");
            return scope.state.dataLogic.calendarGridCells(calViewYear, calViewMonth, todayKey);
        }

        function formatSelectedDayLabel() {
            const todayKey = Qt.formatDate(scope.state.now || new Date(), "yyyy-MM-dd");
            return scope.state.dataLogic.selectedDayLabel(calSelectedDate, todayKey);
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

        readonly property bool isNeoLight: scope.state.isNeoLight
        readonly property bool isNeo: isNeoLight
        readonly property color accentColor: scope.state.accentColor
        readonly property color accentAlt: isNeoLight ? Qt.hsla((accentColor.hslHue + 0.14) % 1.0, 0.78, 0.64, 1.0) : win.accentAlpha(0.24)
        readonly property color accentWarm: isNeoLight ? Qt.hsla((accentColor.hslHue + 0.50) % 1.0, 0.72, 0.70, 1.0) : win.accentAlpha(0.18)
        readonly property color accentSoft: isNeoLight ? Qt.tint(win.surfaceCard, win.accentAlpha(0.24)) : win.surfaceCard
        readonly property color accentText: isNeoLight ? scope.state.fgColor : accentColor
        readonly property color bgColor: isNeoLight ? Qt.rgba(scope.state.bgTintR, scope.state.bgTintG, scope.state.bgTintB, 1.0) : Qt.rgba(0.025, 0.03, 0.035, 0.74)
        readonly property color borderColor: isNeoLight ? "#000000" : Qt.rgba(1, 1, 1, 0.14)
        readonly property color surfaceCard: isNeoLight ? Qt.tint(win.bgColor, Qt.rgba(0.92, 0.89, 0.82, 0.22)) : Qt.rgba(1, 1, 1, 0.05)
        readonly property color surfaceHover: isNeo ? win.accentAlpha(0.24) : Qt.rgba(1, 1, 1, 0.10)
        readonly property color textPrimary: isNeoLight ? scope.state.fgColor : "#eef5f0"
        readonly property color textSecondary: isNeoLight ? Qt.lighter(scope.state.fgColor, 1.3) : "#b7c4bd"
        readonly property color textMuted: isNeoLight ? scope.state.fgMutedColor : "#7f9288"
        readonly property color textOnAccent: isNeoLight
            ? (((accentColor.r * 0.299 + accentColor.g * 0.587 + accentColor.b * 0.114) > 0.45) ? "#0a0e0d" : "#ffffff")
            : "#050706"
        readonly property int cardBorderWidth: isNeoLight ? 2 : 0
        readonly property string uiFont: isNeoLight ? "Miracode" : "DejaVu Sans"
        readonly property string monoFont: isNeoLight ? "Miracode" : "JetBrainsMono Nerd Font Mono"

        Timer {
            id: openDelay
            interval: 90
            onTriggered: {
                if (win.pointerHover && scope.state.activePopup === null) {
                    if (!win.hoverOpen && !win.pinnedOpen && !win.launcherOpen && !win.clipboardOpen && !win.emojiOpen) {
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
            return scope.state.dataLogic.formatSeconds(sec);
        }

        function wifiGlyph(sig) {
            return scope.state.dataLogic.wifiGlyph(
                scope.state.wifiEnabled, Boolean(scope.state.wifiSsid), sig);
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

            // Top-left Workspace & Active App Switcher Indicator (consumed by left screen edge like the notch)
            Rectangle {
                id: wsShadow
                visible: win.isNeo && wsPill.opacity > 0.05 && wsPill.activeVisible
                x: wsPill.x + 3
                y: wsPill.y + 3
                width: wsPill.width
                height: wsPill.height
                color: "#000000"
                opacity: wsPill.opacity
            }

            Rectangle {
                id: wsPill
                readonly property bool activeVisible: scope.state.workspaceHudVisible && scope.state.workspaceList.length > 0 && !win.fullscreenBlocked
                readonly property string activeAppLabel: {
                    const top = Hyprland.activeToplevel;
                    if (!top) return "";
                    const app = (top.appId || top.title || "").trim();
                    return app.length > 18 ? app.slice(0, 17) + "…" : app;
                }
                readonly property real targetW: wsRow.implicitWidth + 14

                x: activeVisible ? 10 : -2
                y: activeVisible ? 8 : 12
                width: activeVisible ? targetW : 3
                height: activeVisible ? 24 : 16
                radius: win.isNeo ? 0 : (activeVisible ? 12 : 2)
                color: win.bgColor
                border.width: win.isNeo ? (activeVisible ? 2 : 1) : 1
                border.color: win.borderColor
                opacity: activeVisible ? 1 : 0
                visible: opacity > 0
                clip: true

                Behavior on opacity { NumberAnimation { duration: 420; easing.type: Easing.InOutQuad } }
                Behavior on x { NumberAnimation { duration: 460; easing.type: Easing.InOutCubic } }
                Behavior on y { NumberAnimation { duration: 460; easing.type: Easing.InOutCubic } }
                Behavior on width { NumberAnimation { duration: 460; easing.type: Easing.InOutCubic } }
                Behavior on height { NumberAnimation { duration: 460; easing.type: Easing.InOutCubic } }
                Behavior on radius { NumberAnimation { duration: 460; easing.type: Easing.InOutCubic } }

                Row {
                    id: wsRow
                    anchors.centerIn: parent
                    spacing: 4

                    Repeater {
                        model: scope.state.workspaceList
                        Rectangle {
                            id: wsDot
                            required property var modelData
                            readonly property bool cur: modelData.id === scope.state.activeWorkspaceId
                            width: cur ? 24 : 18
                            height: 16
                            radius: win.isNeo ? 0 : 8
                            color: cur ? win.accentColor : win.surfaceCard
                            border.width: win.isNeo && cur ? 1 : 0
                            border.color: "#000000"

                            Behavior on width { SpringAnimation { spring: 3.0; damping: 0.36; epsilon: 0.01 } }
                            Behavior on color { ColorAnimation { duration: 200; easing.type: Easing.InOutQuad } }

                            Text {
                                anchors.centerIn: parent
                                text: wsDot.modelData.id
                                font.family: win.monoFont
                                font.pixelSize: 10
                                font.bold: wsDot.cur
                                color: wsDot.cur ? win.textOnAccent : win.textMuted
                            }

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -2
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Hyprland.dispatch("hl.dsp.focus({ workspace = " + wsDot.modelData.id + " })")
                            }
                        }
                    }

                    Rectangle {
                        visible: wsPill.activeAppLabel !== ""
                        width: 1
                        height: 12
                        anchors.verticalCenter: parent.verticalCenter
                        color: win.borderColor
                        opacity: 0.45
                    }

                    Text {
                        visible: wsPill.activeAppLabel !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: wsPill.activeAppLabel
                        font.family: win.uiFont
                        font.pixelSize: 10
                        font.bold: true
                        color: win.textPrimary
                    }
                }
            }

            // Reusable components
            component TabBtn: Rectangle {
                id: tb
                property string icon: ""
                property string tabKey: ""
                readonly property bool selected: scope.state.activeTab === tabKey

                implicitWidth: 24
                implicitHeight: 24
                radius: win.isNeo ? 0 : 8
                border.width: win.cardBorderWidth
                border.color: win.isNeo ? win.borderColor : (selected ? win.accentColor : (tbHover.hovered ? win.borderColor : Qt.rgba(1, 1, 1, 0.12)))
                color: selected ? (win.isNeo ? win.accentColor : win.accentAlpha(0.22)) : (tbHover.hovered ? (win.isNeo ? win.accentAlt : win.accentAlpha(0.12)) : (win.isNeo ? win.accentSoft : "transparent"))
                scale: tbMouse.pressed ? 0.92 : (tbHover.hovered ? 1.06 : 1.0)
                Behavior on color { ColorAnimation { duration: 200; easing.type: Easing.InOutQuad } }
                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.InOutQuad } }

                NotchIcon {
                    anchors.centerIn: parent
                    glyph: tb.icon
                    size: 15
                    filled: tb.selected
                    color: win.isNeo ? ((tb.selected || tbHover.hovered) ? win.textOnAccent : win.textSecondary) : (tb.selected ? win.accentColor : win.textSecondary)
                }

                HoverHandler { id: tbHover }
                MouseArea {
                    id: tbMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onPressed: {
                        if ((win.launcherOpen && tb.tabKey !== "apps") || (win.clipboardOpen && tb.tabKey !== "clipboard") || (win.emojiOpen && tb.tabKey !== "emoji")) {
                            win.hoverOpen = true;
                            win.launcherOpen = false;
                            win.clipboardOpen = false;
                            win.emojiOpen = false;
                        }
                        if (tb.tabKey !== "calendar") win.calendarLinkOpen = false;
                        scope.state.activeTab = tb.tabKey;
                        if (tb.tabKey === "network") scope.state.refreshWifi();
                        if (tb.tabKey === "wallpaper") scope.state.refreshWallpapers();
                        if (tb.tabKey === "apps") focusTimer.restart();
                        if (tb.tabKey === "clipboard") clipFocusTimer.restart();
                        if (tb.tabKey === "emoji") emojiFocusTimer.restart();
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
                    readonly property bool isLight: sb.glyph === "light_mode"
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    radius: win.isNeo ? 0 : 8
                    color: sb.muted
                        ? win.surfaceCard
                        : (isLight
                            ? Qt.tint(win.isNeo ? win.accentColor : win.surfaceCard, Qt.rgba(1.0, 0.78, 0.18, Math.max(0.0, Math.min(0.75, sb.ratio * 0.75))))
                            : (win.isNeo ? win.accentColor : win.surfaceCard))
                    border.width: win.cardBorderWidth
                    border.color: win.borderColor

                    NotchIcon {
                        anchors.centerIn: parent
                        glyph: sb.glyph
                        size: 16
                        color: sb.muted
                            ? win.textMuted
                            : (parent.isLight
                                ? (win.isNeo
                                    ? Qt.tint(win.textOnAccent, Qt.rgba(0.72, 0.35, 0.0, Math.min(0.65, sb.ratio * 0.65)))
                                    : Qt.rgba(0.55 + 0.45 * sb.ratio, 0.55 + 0.28 * sb.ratio, 0.55 - 0.35 * sb.ratio, 1.0))
                                : (win.isNeo ? win.textOnAccent : win.accentText))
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
                            font.family: win.uiFont
                            font.pixelSize: 11
                            color: win.textSecondary
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Text {
                            text: sb.rightText
                            font.family: win.monoFont
                            font.pixelSize: 11
                            font.bold: true
                            color: sb.muted ? win.textMuted : win.textPrimary
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 12

                        Rectangle {
                            readonly property int bw: win.cardBorderWidth
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: win.isNeo ? 12 : 5
                            radius: win.isNeo ? 0 : 2.5
                            color: win.isNeo ? win.surfaceCard : Qt.rgba(1, 1, 1, 0.12)
                            border.width: bw
                            border.color: win.borderColor

                            Rectangle {
                                readonly property real innerW: Math.max(0, parent.width - parent.bw * 2)
                                x: parent.bw
                                y: parent.bw
                                width: Math.max(0, Math.min(innerW, innerW * Math.max(0, Math.min(1, sb.ratio))))
                                height: Math.max(0, parent.height - parent.bw * 2)
                                radius: win.isNeo ? 0 : 2.5
                                color: sb.muted ? win.textMuted : win.accentColor
                                Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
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

            // Neobrutalism hard offset shadow behind open notch
            Rectangle {
                visible: win.isNeo && island.opacity > 0.05 && (island.isOpenState || island.width > 120)
                x: island.x + 5
                y: island.y + 5
                width: island.width
                height: island.height
                radius: island.radius
                color: "#000000"
                opacity: island.opacity
            }

            // Main Dynamic Island surface
            Rectangle {
                id: island

                readonly property real targetW: {
                    if (win.isExpandedMode) {
                        const minW = scope.state.activeTab === "wallpaper"
                            ? 660
                            : ((scope.state.activeTab === "home" || scope.state.activeTab === "calendar")
                                ? 640
                                : ((scope.state.activeTab === "apps" || scope.state.activeTab === "clipboard") ? 540 : 520));
                        return Math.min(win.width - 32, Math.max(minW, expandedBody.implicitWidth + 36));
                    }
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
                radius: win.isNeo ? 0 : ((win.isExpandedMode || win.isNotifMode || win.isOsdMode) ? 18 : 2)
                color: win.bgColor
                border.width: win.isNeo ? ((island.isOpenState || island.width > 120) ? 3 : 1) : 1
                border.color: win.borderColor
                opacity: (win.showIsland || island.width > 105) ? 1 : 0
                clip: true

                readonly property bool isOpenState: win.isExpandedMode || win.isNotifMode || win.isOsdMode

                Behavior on width { NumberAnimation { duration: 500; easing.type: Easing.InOutCubic } }
                Behavior on height { NumberAnimation { duration: 500; easing.type: Easing.InOutCubic } }
                Behavior on radius { NumberAnimation { duration: 500; easing.type: Easing.InOutCubic } }
                Behavior on y { NumberAnimation { duration: 500; easing.type: Easing.InOutCubic } }

                HoverHandler {
                    onHoveredChanged: {
                        win.islandHovered = hovered;
                        scope.state.notifHoverPaused = hovered && win.isNotifMode;
                    }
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
                        if ((event.key >= Qt.Key_1 && event.key <= Qt.Key_9)) {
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

                        if (tab === "wallpaper") {
                            const count = scope.state.wallpapers.length;
                            if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
                                if (count > 0) scope.state.wallpaperIndex = (scope.state.wallpaperIndex - 1 + count) % count;
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
                                if (count > 0) scope.state.wallpaperIndex = (scope.state.wallpaperIndex + 1) % count;
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                if (count > 0 && scope.state.wallpaperIndex >= 0 && scope.state.wallpaperIndex < count) {
                                    scope.state.applyWallpaper(scope.state.wallpapers[scope.state.wallpaperIndex]);
                                }
                                event.accepted = true;
                            } else if (event.key === Qt.Key_R) {
                                scope.state.refreshWallpapers();
                                event.accepted = true;
                            }
                            return;
                        }

                        if (event.key === Qt.Key_Left || event.key === Qt.Key_H) { win.cycleTab(-1); event.accepted = true; return; }
                        if (event.key === Qt.Key_Right || event.key === Qt.Key_L) { win.cycleTab(1); event.accepted = true; return; }

                        if (tab === "home") {
                            if (event.key === Qt.Key_M || event.key === Qt.Key_Space) { scope.state.activePlayer?.togglePlaying(); event.accepted = true; }
                            else if (event.key === Qt.Key_Comma) { scope.state.playerPrev(); event.accepted = true; }
                            else if (event.key === Qt.Key_Period) { scope.state.playerNext(); event.accepted = true; }
                            else if (event.key === Qt.Key_Minus) { scope.state.setVolume(scope.state.volume - 0.05); event.accepted = true; }
                            else if (event.key === Qt.Key_Equal || event.key === Qt.Key_Plus) { scope.state.setVolume(scope.state.volume + 0.05); event.accepted = true; }
                            else if (event.key === Qt.Key_X) { scope.state.toggleMute(); event.accepted = true; }
                            else if (event.key === Qt.Key_W) { scope.state.toggleWifi(); event.accepted = true; }
                            else if (event.key === Qt.Key_B) { scope.state.toggleBt(); event.accepted = true; }
                        } else if (tab === "network") {
                            if (event.key === Qt.Key_W) { scope.state.toggleWifi(); event.accepted = true; }
                            else if (event.key === Qt.Key_B) { scope.state.toggleBt(); event.accepted = true; }
                            else if (event.key === Qt.Key_R) { scope.state.rescanWifi(); scope.state.refreshBt(); event.accepted = true; }
                        } else if (tab === "notifs") {
                            if (event.key === Qt.Key_D) { scope.state.dnd = !scope.state.dnd; event.accepted = true; }
                            else if (event.key === Qt.Key_X) { scope.state.clearHistory(); event.accepted = true; }
                        } else if (tab === "settings") {
                            if (event.key === Qt.Key_P) { win.pinnedOpen = !win.pinnedOpen; event.accepted = true; }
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
                    opacity: (win.isNotifMode && !expandedBody.visible) ? 1 : 0
                    scale: (win.isNotifMode && !expandedBody.visible) ? 1.0 : 0.94
                    transformOrigin: Item.Top
                    visible: opacity > 0 && !expandedBody.visible
                    enabled: win.isNotifMode && !expandedBody.visible
                    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.InOutQuad } }
                    Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            radius: win.isNeo ? 0 : 8
                            border.width: win.cardBorderWidth
                            border.color: win.borderColor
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
                                    font.family: win.uiFont
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: win.accentColor
                                }
                                Text {
                                    text: "· " + (scope.state.activePopup?.timeStr ?? "")
                                    font.family: win.uiFont
                                    font.pixelSize: 10
                                    color: win.textMuted
                                }
                                Item { Layout.fillWidth: true }
                            }
                            Text {
                                text: scope.state.activePopup?.summary ?? ""
                                font.family: win.uiFont
                                font.pixelSize: 12
                                font.bold: true
                                color: win.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            radius: win.isNeo ? 0 : 11
                            border.width: win.cardBorderWidth
                            border.color: win.borderColor
                            color: dismissHov.hovered ? win.surfaceHover : "transparent"
                            NotchIcon { anchors.centerIn: parent; glyph: "close"; size: 14; color: win.textSecondary }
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
                        font.family: win.uiFont
                        font.pixelSize: 11
                        color: win.textSecondary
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
                                radius: win.isNeo ? 0 : 8
                                border.width: win.cardBorderWidth
                                border.color: win.borderColor
                                color: actHov.hovered ? win.accentColor : win.surfaceCard
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.text || "Action"
                                    font.family: win.uiFont
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: actHov.hovered ? win.textOnAccent : win.textPrimary
                                    elide: Text.ElideRight
                                    width: Math.min(implicitWidth, parent.width - 12)
                                }
                                HoverHandler { id: actHov }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: scope.state.invokeNotifAction(scope.state.activePopup, modelData)
                                }
                            }
                        }
                    }
                }

                // 2. Volume / Brightness OSD view
                Item {
                    anchors.fill: parent
                    anchors.margins: 12
                    opacity: win.isOsdMode ? 1 : 0
                    scale: win.isOsdMode ? 1.0 : 0.94
                    transformOrigin: Item.Top
                    visible: opacity > 0
                    enabled: win.isOsdMode
                    Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.InOutQuad } }
                    Behavior on scale { NumberAnimation { duration: 340; easing.type: Easing.InOutQuad } }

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
                    opacity: 1
                    scale: win.isExpandedMode ? 1.0 : 0.72
                    transformOrigin: Item.Top
                    visible: (win.isExpandedMode || scale > 0.74) && !win.isNotifMode && !win.isOsdMode
                    enabled: win.isExpandedMode
                    Behavior on scale { NumberAnimation { duration: 500; easing.type: Easing.InOutCubic } }

                    // Top bar: Clock/Date + Battery + Navigation Tabs
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            text: Qt.formatTime(scope.state.now, "h:mm AP")
                            font.family: win.monoFont
                            font.pixelSize: 13
                            font.bold: true
                            color: win.textPrimary
                        }
                        Text {
                            text: Qt.formatDate(scope.state.now, "ddd d MMM")
                            font.family: win.uiFont
                            font.pixelSize: 11
                            color: dateHov.hovered ? win.accentText : win.textMuted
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
                        Item { Layout.fillWidth: true }

                        TabBtn { icon: "home"; tabKey: "home" }
                        TabBtn { icon: "music_note"; tabKey: "media" }
                        TabBtn { icon: "apps"; tabKey: "apps" }
                        TabBtn { icon: "content_paste"; tabKey: "clipboard" }
                        TabBtn { icon: "mood"; tabKey: "emoji" }
                        TabBtn { icon: "calendar_month"; tabKey: "calendar" }
                        TabBtn { icon: "image"; tabKey: "wallpaper" }
                        TabBtn { icon: "hub"; tabKey: "network" }
                        TabBtn { icon: scope.state.dnd ? "notifications_off" : "notifications"; tabKey: "notifs" }
                        TabBtn { icon: "tune"; tabKey: "settings" }
                    }

                    ColumnLayout {
                        id: tabStage
                        Layout.fillWidth: true
                        opacity: win.tabAnimOpacity
                        scale: win.tabAnimScale
                        transform: Translate { x: win.tabAnimX }

                    // TAB: HOME (Top: Media/Sliders + Events | Bottom: Day Timeline)
                    ColumnLayout {
                        visible: scope.state.activeTab === "home"
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.InOutQuad } }
                        Layout.fillWidth: true
                        spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        // Left Column: Dedicated Vertical Music Player Card
                        Rectangle {
                            id: homeMediaCard
                            Layout.preferredWidth: 210
                            Layout.fillHeight: true
                            Layout.minimumHeight: 158
                            radius: win.isNeo ? 0 : 12
                            color: miniMediaH.hovered && scope.state.activePlayer ? win.surfaceHover : win.accentSoft
                            border.width: win.cardBorderWidth
                            border.color: win.borderColor
                            clip: true

                            HoverHandler { id: miniMediaH }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 7
                                visible: scope.state.activePlayer !== null

                                Rectangle {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.preferredWidth: 68
                                    Layout.preferredHeight: 68
                                    radius: win.isNeo ? 0 : 10
                                    color: win.surfaceCard
                                    border.width: win.cardBorderWidth
                                    border.color: win.borderColor
                                    clip: true

                                    Image {
                                        anchors.fill: parent
                                        source: scope.state.activeTrackArt
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        visible: scope.state.activeTrackArt !== ""
                                    }

                                    NotchIcon {
                                        anchors.centerIn: parent
                                        visible: scope.state.activeTrackArt === ""
                                        glyph: "music_note"
                                        size: 24
                                        color: win.accentColor
                                    }

                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: win.switchTab("media") }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: scope.state.activePlayer?.trackTitle || "Unknown Track"
                                        font.family: win.uiFont
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: win.textPrimary
                                        elide: Text.ElideRight
                                        horizontalAlignment: Text.AlignHCenter
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: (scope.state.activePlayer?.trackArtist || scope.state.activePlayer?.identity || "Media")
                                              + (scope.state.displayLen > 0 ? (" · " + win.formatSec(scope.state.displayPos)) : "")
                                        font.family: win.monoFont
                                        font.pixelSize: 9
                                        color: win.textMuted
                                        elide: Text.ElideRight
                                        horizontalAlignment: Text.AlignHCenter
                                        Layout.fillWidth: true
                                    }

                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: win.switchTab("media") }
                                }

                                RowLayout {
                                    Layout.alignment: Qt.AlignHCenter
                                    spacing: 8
                                    Rectangle {
                                        Layout.preferredWidth: 28; Layout.preferredHeight: 28
                                        width: 28; height: 28; radius: win.isNeo ? 0 : 14
                                        border.width: win.cardBorderWidth
                                        border.color: win.borderColor
                                        color: prevH.hovered ? win.surfaceHover : win.surfaceCard
                                        NotchIcon { anchors.centerIn: parent; glyph: "skip_previous"; size: 16; color: win.textPrimary }
                                        HoverHandler { id: prevH }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.playerPrev() }
                                    }
                                    Rectangle {
                                        Layout.preferredWidth: 32; Layout.preferredHeight: 32
                                        width: 32; height: 32; radius: win.isNeo ? 0 : 16
                                        border.width: win.cardBorderWidth
                                        border.color: win.borderColor
                                        color: win.accentColor
                                        NotchIcon { anchors.centerIn: parent; glyph: scope.state.isPlaying ? "pause" : "play_arrow"; size: 18; filled: true; color: win.textOnAccent }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.playerToggle() }
                                    }
                                    Rectangle {
                                        Layout.preferredWidth: 28; Layout.preferredHeight: 28
                                        width: 28; height: 28; radius: win.isNeo ? 0 : 14
                                        border.width: win.cardBorderWidth
                                        border.color: win.borderColor
                                        color: nextH.hovered ? win.surfaceHover : win.surfaceCard
                                        NotchIcon { anchors.centerIn: parent; glyph: "skip_next"; size: 16; color: win.textPrimary }
                                        HoverHandler { id: nextH }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.playerNext() }
                                    }
                                }
                            }

                            Column {
                                anchors.centerIn: parent
                                visible: scope.state.activePlayer === null
                                spacing: 6
                                NotchIcon { anchors.horizontalCenter: parent.horizontalCenter; glyph: "music_off"; size: 20; color: win.textMuted }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "No active media"; font.family: win.uiFont; font.pixelSize: 10; color: win.textMuted }
                            }
                        }

                        // Right Column: Volume, Brightness, Quick Toggles
                        ColumnLayout {
                            id: homeLeftCol
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 10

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
                                Layout.fillWidth: true; Layout.preferredHeight: 30; radius: win.isNeo ? 0 : 9
                                color: scope.state.wifiEnabled && scope.state.wifiSsid ? (win.isNeo ? win.accentColor : win.accentAlpha(0.22)) : win.surfaceCard
                                border.width: win.cardBorderWidth
                                border.color: win.borderColor
                                RowLayout {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width - 12, implicitWidth)
                                    spacing: 5
                                    NotchIcon { glyph: win.wifiGlyph(scope.state.wifiSignal); size: 14; color: scope.state.wifiEnabled && scope.state.wifiSsid ? (win.isNeo ? win.textOnAccent : win.accentText) : win.textMuted }
                                    Text { text: scope.state.wifiEnabled ? (scope.state.wifiSsid || "Wi-Fi") : "Wi-Fi Off"; font.family: win.uiFont; font.pixelSize: 11; font.bold: win.isNeo && scope.state.wifiEnabled && scope.state.wifiSsid; color: (win.isNeo && scope.state.wifiEnabled && scope.state.wifiSsid) ? win.textOnAccent : win.textPrimary; elide: Text.ElideRight; Layout.fillWidth: true }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.toggleWifi() }
                            }

                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 30; radius: win.isNeo ? 0 : 9
                                color: scope.state.btEnabled ? (win.isNeo ? win.accentAlt : win.accentAlpha(0.22)) : win.surfaceCard
                                border.width: win.cardBorderWidth
                                border.color: win.borderColor
                                RowLayout {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width - 12, implicitWidth)
                                    spacing: 5
                                    NotchIcon { glyph: scope.state.btEnabled ? "bluetooth" : "bluetooth_disabled"; size: 14; color: scope.state.btEnabled ? (win.isNeo ? win.textOnAccent : win.accentText) : win.textMuted }
                                    Text { text: scope.state.btEnabled ? (scope.state.btConnectedCount > 0 ? scope.state.btConnectedCount + " Connected" : "BT On") : "BT Off"; font.family: win.uiFont; font.pixelSize: 11; font.bold: win.isNeo && scope.state.btEnabled; color: (win.isNeo && scope.state.btEnabled) ? win.textOnAccent : win.textPrimary; elide: Text.ElideRight; Layout.fillWidth: true }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.toggleBt() }
                            }
                        }
                        }

                    }

                    // Bottom Day Timeline (Full 24h view + pop-up hover effect on event blocks)
                    Rectangle {
                        id: dayTimelineCard
                        readonly property string todayKey: Qt.formatDate(scope.state.now, "yyyy-MM-dd")
                        readonly property var todayEvents: scope.state.eventsForDate(todayKey)
                        readonly property int nowHour: scope.state.now.getHours()
                        readonly property int nowMin: nowHour * 60 + scope.state.now.getMinutes()
                        property string hoveredInfo: ""
                        property real hoveredX: 0
                        property string hoveredTitle: ""
                        property string hoveredTime: ""
                        property bool hoveredActive: false
                        property color hoveredColor: win.accentColor
                        property string hoveredKey: ""

                        function eventCategoryColor(ev) {
                            return scope.state.dataLogic.eventCategoryColor(
                                String(ev?.summary || ""), win.isNeoLight || win.isNeutralism);
                        }

                        function fmtMin(m) {
                            return scope.state.dataLogic.formatMinuteTime(m);
                        }

                        function fmtDur(mins) {
                            return scope.state.dataLogic.formatDuration(mins);
                        }

                        readonly property var freeGaps: {
                            const spans = [];
                            for (let i = 0; i < todayEvents.length; i++) {
                                const ev = todayEvents[i];
                                if (ev.allDay) continue;
                                const s = win.parseMinutes(ev.startTime);
                                if (s < 0) continue;
                                const e = win.eventEndMinutes(ev, true, 25);
                                spans.push({ s: s, e: e });
                            }
                            spans.sort((a, b) => a.s - b.s);
                            const gaps = [];
                            let cur = Math.max(0, nowMin);
                            const dayEnd = 1440;
                            for (let i = 0; i < spans.length; i++) {
                                const sp = spans[i];
                                if (sp.e <= cur) continue;
                                if (sp.s > cur && (sp.s - cur) >= 45) {
                                    gaps.push({ s: cur, e: sp.s });
                                }
                                if (sp.e > cur) cur = sp.e;
                            }
                            if (dayEnd - cur >= 45) gaps.push({ s: cur, e: dayEnd });
                            return gaps;
                        }

                        readonly property string nextSummary: {
                            for (let i = 0; i < todayEvents.length; i++) {
                                const ev = todayEvents[i];
                                if (ev.allDay) continue;
                                const s = win.parseMinutes(ev.startTime);
                                const e = win.eventEndMinutes(ev, false, 0);
                                if (e >= nowMin) {
                                    const prefix = (s <= nowMin) ? "NOW: " : ("Next " + ev.startTime + ": ");
                                    return prefix + (ev.summary || "Event");
                                }
                            }
                            return todayEvents.length > 0 ? (todayEvents.length + " all-day event(s)") : "Clear schedule today";
                        }

                        Layout.fillWidth: true
                        Layout.preferredHeight: 82
                        radius: win.isNeo ? 0 : 12
                        color: win.surfaceCard
                        border.width: win.cardBorderWidth
                        border.color: win.borderColor

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 5

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Rectangle {
                                    implicitWidth: tlTitle.implicitWidth + 10
                                    implicitHeight: 16
                                    radius: win.isNeo ? 0 : 4
                                    color: win.accentColor
                                    border.width: win.isNeo ? 1 : 0
                                    border.color: "#000000"
                                    Text {
                                        id: tlTitle
                                        anchors.centerIn: parent
                                        text: "TIMELINE"
                                        font.family: win.monoFont
                                        font.pixelSize: 8
                                        font.bold: true
                                        color: win.textOnAccent
                                    }
                                }

                                Text {
                                    text: dayTimelineCard.hoveredInfo !== "" ? dayTimelineCard.hoveredInfo : dayTimelineCard.nextSummary
                                    font.family: win.uiFont
                                    font.pixelSize: 10
                                    font.bold: dayTimelineCard.hoveredInfo !== ""
                                    color: dayTimelineCard.hoveredInfo !== "" ? win.textPrimary : win.textSecondary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Rectangle {
                                    implicitWidth: evCountTxt.implicitWidth + 8
                                    implicitHeight: 16
                                    radius: win.isNeo ? 0 : 4
                                    color: win.isNeoLight ? Qt.rgba(0, 0, 0, 0.07) : Qt.rgba(1, 1, 1, 0.08)
                                    Text {
                                        id: evCountTxt
                                        anchors.centerIn: parent
                                        text: dayTimelineCard.todayEvents.length + " task" + (dayTimelineCard.todayEvents.length === 1 ? "" : "s")
                                        font.family: win.monoFont
                                        font.pixelSize: 8
                                        color: win.textMuted
                                    }
                                }

                                Text {
                                    text: Qt.formatTime(scope.state.now, "h:mm AP")
                                    font.family: win.monoFont
                                    font.pixelSize: 10
                                    font.bold: true
                                    color: win.accentText
                                }
                            }

                            Item {
                                id: timelineTrack
                                Layout.fillWidth: true
                                Layout.preferredHeight: 42

                                // Number Line Axis
                                Item {
                                    id: trackBg
                                    x: 0
                                    y: 0
                                    width: parent.width
                                    height: 28

                                    // Base axis line
                                    Rectangle {
                                        x: 0; y: 20
                                        width: parent.width; height: 2
                                        radius: 1
                                        color: win.isNeoLight ? Qt.rgba(0, 0, 0, 0.28) : Qt.rgba(1, 1, 1, 0.20)
                                    }

                                    // Elapsed day progress along axis
                                    Rectangle {
                                        x: 0; y: 20
                                        width: Math.max(0, Math.min(parent.width, (dayTimelineCard.nowMin / 1440.0) * parent.width))
                                        height: 2
                                        radius: 1
                                        color: win.accentColor
                                        opacity: 0.75
                                    }

                                    // Upcoming free-time segments on the number line
                                    Repeater {
                                        model: dayTimelineCard.freeGaps
                                        Item {
                                            id: freeGapRect
                                            required property var modelData
                                            required property int index
                                            readonly property string myKey: "free-" + index
                                            readonly property bool isHov: freeHov.hovered
                                            x: (modelData.s / 1440.0) * trackBg.width
                                            y: 15
                                            width: Math.max(6, ((modelData.e - modelData.s) / 1440.0) * trackBg.width)
                                            height: 12

                                            Rectangle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: parent.width
                                                height: isHov ? 4 : 3
                                                radius: win.isNeo ? 0 : 1.5
                                                color: Qt.rgba(0.06, 0.72, 0.50, isHov ? 0.90 : 0.45)
                                            }

                                            HoverHandler { id: freeHov }
                                            MouseArea {
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                onEntered: {
                                                    const t = dayTimelineCard.fmtMin(modelData.s) + "–" + dayTimelineCard.fmtMin(modelData.e);
                                                    const dur = dayTimelineCard.fmtDur(modelData.e - modelData.s);
                                                    dayTimelineCard.hoveredKey = freeGapRect.myKey;
                                                    dayTimelineCard.hoveredInfo = "Free " + dur + " · " + t;
                                                    dayTimelineCard.hoveredTime = t;
                                                    dayTimelineCard.hoveredTitle = "Free (" + dur + ")";
                                                    dayTimelineCard.hoveredColor = "#10b981";
                                                    dayTimelineCard.hoveredX = freeGapRect.x + freeGapRect.width * 0.5;
                                                    dayTimelineCard.hoveredActive = true;
                                                }
                                                onExited: {
                                                    if (dayTimelineCard.hoveredKey === freeGapRect.myKey) {
                                                        dayTimelineCard.hoveredKey = "";
                                                        dayTimelineCard.hoveredInfo = "";
                                                        dayTimelineCard.hoveredActive = false;
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // 24 hourly tick marks perpendicular to the number line
                                    Repeater {
                                        model: 24
                                        Rectangle {
                                            required property int index
                                            readonly property bool major: (index % 6 === 0)
                                            x: (index / 24.0) * trackBg.width + ((trackBg.width / 24.0) - width) * 0.5
                                            y: major ? 16 : 18
                                            width: 1
                                            height: major ? 10 : 6
                                            color: win.isNeoLight ? Qt.rgba(0, 0, 0, major ? 0.55 : 0.26) : Qt.rgba(1, 1, 1, major ? 0.45 : 0.18)
                                        }
                                    }
                                }

                                // All 24 hour labels (00..23)
                                Repeater {
                                    model: 24
                                    Text {
                                        required property int index
                                        readonly property bool isCurHr: index === dayTimelineCard.nowHour
                                        x: (index / 24.0) * timelineTrack.width + ((timelineTrack.width / 24.0) - width) * 0.5
                                        y: 30
                                        text: (index < 10 ? "0" : "") + index
                                        font.family: win.monoFont
                                        font.pixelSize: 7
                                        font.bold: isCurHr
                                        color: isCurHr ? win.accentText : win.textMuted
                                        opacity: isCurHr ? 1.0 : (index % 2 === 0 ? 0.92 : 0.62)
                                    }
                                }

                                // Number line event spans with start/end nodes & mini-labels
                                Repeater {
                                    model: dayTimelineCard.todayEvents
                                    Item {
                                        id: evBlock
                                        required property var modelData
                                        required property int index
                                        readonly property string myKey: "ev-" + index
                                        readonly property int sMin: win.parseMinutes(modelData.startTime)
                                        readonly property int eMin: win.eventEndMinutes(modelData, true, 25)
                                        readonly property bool activeNow: sMin <= dayTimelineCard.nowMin && eMin >= dayTimelineCard.nowMin
                                        readonly property bool isPast: eMin < dayTimelineCard.nowMin
                                        readonly property bool isHov: evHov.hovered
                                        readonly property color catColor: dayTimelineCard.eventCategoryColor(modelData)
                                        readonly property color catOnColor: ((catColor.r * 0.299 + catColor.g * 0.587 + catColor.b * 0.114) > 0.58) ? "#111111" : "#ffffff"
                                        visible: !modelData.allDay && sMin >= 0
                                        x: (sMin / 1440.0) * timelineTrack.width
                                        y: 2
                                        width: Math.max(10, ((eMin - sMin) / 1440.0) * timelineTrack.width)
                                        height: 26
                                        z: isHov ? 10 : (activeNow ? 5 : 2)
                                        scale: isHov ? 1.16 : 1.0
                                        Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.42; epsilon: 0.01 } }

                                        Rectangle {
                                            visible: parent.width >= 30
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            y: 0
                                            width: Math.min(parent.width + 6, hEvMiniTxt.implicitWidth + 8)
                                            height: 13
                                            radius: win.isNeo ? 0 : 4
                                            color: (isHov || activeNow) ? catColor : Qt.rgba(catColor.r, catColor.g, catColor.b, isPast ? 0.40 : 0.85)
                                            border.width: win.isNeo ? 1 : 0
                                            border.color: "#000000"
                                            Text {
                                                id: hEvMiniTxt
                                                anchors.centerIn: parent
                                                width: parent.width - 4
                                                text: modelData.summary || ""
                                                font.family: win.uiFont
                                                font.pixelSize: 7
                                                font.bold: true
                                                color: parent.parent.catOnColor
                                                elide: Text.ElideRight
                                                horizontalAlignment: Text.AlignHCenter
                                            }
                                        }

                                        Rectangle {
                                            x: 0; y: 17
                                            width: parent.width
                                            height: (isHov || activeNow) ? 5 : 4
                                            radius: win.isNeo ? 0 : 2
                                            color: (isHov || activeNow) ? catColor : Qt.rgba(catColor.r, catColor.g, catColor.b, isPast ? 0.45 : 0.92)
                                        }

                                        Rectangle {
                                            x: -3; y: 15
                                            width: 8; height: 8
                                            radius: win.isNeo ? 0 : 4
                                            color: catColor
                                            border.width: 1
                                            border.color: win.isNeo ? win.borderColor : "#0b0f0e"
                                        }
                                        Rectangle {
                                            x: parent.width - 5; y: 15
                                            width: 8; height: 8
                                            radius: win.isNeo ? 0 : 4
                                            color: catColor
                                            border.width: 1
                                            border.color: win.isNeo ? win.borderColor : "#0b0f0e"
                                        }

                                        HoverHandler { id: evHov }
                                        MouseArea {
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onEntered: {
                                                const t = modelData.startTime + (modelData.endTime ? "–" + modelData.endTime : "");
                                                const s = modelData.summary || "Event";
                                                dayTimelineCard.hoveredKey = evBlock.myKey;
                                                dayTimelineCard.hoveredInfo = t + " · " + s;
                                                dayTimelineCard.hoveredTime = t;
                                                dayTimelineCard.hoveredTitle = s;
                                                dayTimelineCard.hoveredColor = evBlock.catColor;
                                                dayTimelineCard.hoveredX = evBlock.x + evBlock.width * 0.5;
                                                dayTimelineCard.hoveredActive = true;
                                            }
                                            onExited: {
                                                if (dayTimelineCard.hoveredKey === evBlock.myKey) {
                                                    dayTimelineCard.hoveredKey = "";
                                                    dayTimelineCard.hoveredInfo = "";
                                                    dayTimelineCard.hoveredActive = false;
                                                }
                                            }
                                            onClicked: win.switchTab("calendar")
                                        }
                                    }
                                }

                                // Live NOW needle
                                Rectangle {
                                    z: 8
                                    x: Math.max(0, Math.min(timelineTrack.width - 2, (dayTimelineCard.nowMin / 1440.0) * timelineTrack.width - 1))
                                    y: 5
                                    width: 2
                                    height: 25
                                    color: win.isNeoLight ? "#dc2626" : "#f87171"
                                    Rectangle {
                                        width: 6; height: 6
                                        radius: win.isNeo ? 0 : 3
                                        color: parent.color
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.top: parent.top
                                        anchors.topMargin: -2
                                    }
                                }

                                // Pop-up Event Name Pill on Hover
                                Rectangle {
                                    id: evPopTooltip
                                    z: 20
                                    visible: opacity > 0.01
                                    opacity: dayTimelineCard.hoveredActive ? 1.0 : 0.0
                                    x: Math.max(0, Math.min(timelineTrack.width - width, dayTimelineCard.hoveredX - width * 0.5))
                                    y: dayTimelineCard.hoveredActive ? -22 : -14
                                    scale: dayTimelineCard.hoveredActive ? 1.0 : 0.82
                                    width: popRow.implicitWidth + 14
                                    height: 20
                                    radius: win.isNeo ? 0 : 6
                                    color: dayTimelineCard.hoveredColor
                                    border.width: win.isNeo ? 2 : 1
                                    border.color: win.isNeo ? win.borderColor : "#ffffff"

                                    readonly property color popOnColor: ((color.r * 0.299 + color.g * 0.587 + color.b * 0.114) > 0.58) ? "#111111" : "#ffffff"

                                    Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
                                    Behavior on y { SpringAnimation { spring: 4.2; damping: 0.48; epsilon: 0.01 } }
                                    Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.45; epsilon: 0.01 } }

                                    Row {
                                        id: popRow
                                        anchors.centerIn: parent
                                        spacing: 5
                                        Text {
                                            text: dayTimelineCard.hoveredTime
                                            font.family: win.monoFont
                                            font.pixelSize: 8
                                            font.bold: true
                                            color: evPopTooltip.popOnColor
                                        }
                                        Text {
                                            text: dayTimelineCard.hoveredTitle
                                            font.family: win.uiFont
                                            font.pixelSize: 9
                                            font.bold: true
                                            color: evPopTooltip.popOnColor
                                        }
                                    }
                                }
                            }
                        }
                    }
                    }

                    // TAB: APPS LAUNCHER
                    ColumnLayout {
                        visible: scope.state.activeTab === "apps"
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.InOutQuad } }
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            radius: win.isNeo ? 0 : 10
                            color: win.surfaceCard
                            border.width: win.isNeo ? 1 : 0
                                    border.color: win.borderColor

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
                                        font.family: win.uiFont
                                        font.pixelSize: 12
                                        color: win.textMuted
                                    }

                                    TextInput {
                                        id: appSearchInput
                                        anchors.fill: parent
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: win.textPrimary
                                        font.family: win.uiFont
                                        font.pixelSize: 12
                                        selectionColor: win.accentColor
                                        selectedTextColor: win.textOnAccent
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
                                            if (event.modifiers & Qt.ControlModifier) {
                                                if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
                                                    win.cycleTab(1);
                                                    event.accepted = true;
                                                    return;
                                                }
                                                if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
                                                    win.cycleTab(-1);
                                                    event.accepted = true;
                                                    return;
                                                }
                                                if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                                                    const idx = event.key - Qt.Key_1;
                                                    if (idx < win.tabOrder.length) win.switchTab(win.tabOrder[idx]);
                                                    event.accepted = true;
                                                    return;
                                                }
                                            }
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
                                    radius: win.isNeo ? 0 : 6
                                    border.width: win.cardBorderWidth
                                    border.color: win.borderColor
                                    color: escHov.hovered ? win.surfaceHover : win.surfaceCard
                                    Text {
                                        anchors.centerIn: parent
                                        text: appSearchInput.text !== "" ? "CLR" : "ESC"
                                        font.family: win.monoFont
                                        font.pixelSize: 9
                                        color: win.textMuted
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
                                radius: win.isNeo ? 0 : 9
                                color: selected ? (win.isNeo ? win.accentColor : win.accentAlpha(0.24)) : (rowHov.hovered ? win.surfaceHover : "transparent")
                                border.width: win.isNeo && selected ? 2 : 0
                                border.color: "#000000"

                                Rectangle {
                                    visible: selected && !win.isNeo
                                    width: 3
                                    height: 20
                                    radius: win.isNeo ? 0 : 2
                                    color: win.accentColor
                                    anchors.left: parent.left
                                    anchors.leftMargin: 2
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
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
                                            color: selected ? (win.isNeo ? win.textOnAccent : win.accentColor) : win.textSecondary
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0

                                        Text {
                                            text: modelData.name || ""
                                            font.family: win.uiFont
                                            font.pixelSize: 12
                                            font.bold: selected
                                            color: (selected && win.isNeo) ? win.textOnAccent : win.textPrimary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            visible: text !== ""
                                            text: modelData.genericName || modelData.comment || ""
                                            font.family: win.uiFont
                                            font.pixelSize: 10
                                            color: (selected && win.isNeo) ? win.textOnAccent : win.textMuted
                                            opacity: (selected && win.isNeo) ? 0.78 : 1.0
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    Text {
                                        visible: selected
                                        text: "↵"
                                        font.family: win.monoFont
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
                            font.family: win.uiFont
                            font.pixelSize: 11
                            color: win.textMuted
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }

                    // TAB: CALENDAR (Left: Month Grid | Right: Selected Day Timeline + Events)
                    RowLayout {
                        visible: scope.state.activeTab === "calendar"
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.InOutQuad } }
                        Layout.fillWidth: true
                        spacing: 12

                        // LEFT: Month Calendar
                        ColumnLayout {
                            Layout.preferredWidth: 278
                            Layout.alignment: Qt.AlignTop
                            spacing: 6

                            // Month header & controls
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                Rectangle {
                                    width: 24; height: 24; radius: win.isNeo ? 0 : 7
                                    color: prevMHov.hovered ? win.surfaceHover : win.surfaceCard
                                    border.width: win.isNeo ? 1 : 0
                                    border.color: win.borderColor
                                    NotchIcon { anchors.centerIn: parent; glyph: "chevron_left"; size: 15; color: win.textPrimary }
                                    HoverHandler { id: prevMHov }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.shiftCalMonth(-1) }
                                }

                                Text {
                                    text: win.calMonthLabel()
                                    font.family: win.uiFont
                                    font.pixelSize: 12
                                    font.bold: true
                                    color: win.textPrimary
                                }

                                Rectangle {
                                    width: 24; height: 24; radius: win.isNeo ? 0 : 7
                                    color: nextMHov.hovered ? win.surfaceHover : win.surfaceCard
                                    border.width: win.isNeo ? 1 : 0
                                    border.color: win.borderColor
                                    NotchIcon { anchors.centerIn: parent; glyph: "chevron_right"; size: 15; color: win.textPrimary }
                                    HoverHandler { id: nextMHov }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.shiftCalMonth(1) }
                                }

                                Rectangle {
                                    implicitWidth: 42; implicitHeight: 22; radius: win.isNeo ? 0 : 7
                                    color: todayHov.hovered ? win.surfaceHover : win.surfaceCard
                                    border.width: win.isNeo ? 1 : 0
                                    border.color: win.borderColor
                                    Text { anchors.centerIn: parent; text: "Today"; font.family: win.uiFont; font.pixelSize: 10; color: win.accentText }
                                    HoverHandler { id: todayHov }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.jumpCalToday() }
                                }

                                Item { Layout.fillWidth: true }

                                Rectangle {
                                    width: 24; height: 24; radius: win.isNeo ? 0 : 7
                                    visible: scope.state.calendarIcsUrl !== ""
                                    color: syncHov.hovered ? win.surfaceHover : win.surfaceCard
                                    border.width: win.isNeo ? 1 : 0
                                    border.color: win.borderColor
                                    NotchIcon {
                                        anchors.centerIn: parent
                                        glyph: "sync"
                                        size: 14
                                        color: scope.state.calendarSyncing ? win.accentText : win.textSecondary
                                    }
                                    HoverHandler { id: syncHov }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.syncCalendar() }
                                }

                                Rectangle {
                                    width: 24; height: 24; radius: win.isNeo ? 0 : 7
                                    color: (win.calendarLinkOpen || scope.state.calendarIcsUrl !== "") ? win.accentAlpha(0.18) : win.surfaceCard
                                    border.width: win.isNeo ? 1 : 0
                                    border.color: win.borderColor
                                    NotchIcon {
                                        anchors.centerIn: parent
                                        glyph: "link"
                                        size: 14
                                        color: (win.calendarLinkOpen || scope.state.calendarIcsUrl !== "") ? win.accentText : win.textSecondary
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
                                    text: "Google Calendar → Settings → Secret .ics"
                                    font.family: win.uiFont
                                    font.pixelSize: 9
                                    color: win.textMuted
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 26
                                        radius: win.isNeo ? 0 : 7
                                        color: win.surfaceCard
                                        border.width: win.isNeo ? 1 : 0
                                        border.color: win.borderColor

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.left: parent.left
                                            anchors.leftMargin: 6
                                            visible: calUrlInput.text === ""
                                            text: "https://calendar.google.com/.../basic.ics"
                                            font.family: win.uiFont
                                            font.pixelSize: 9
                                            color: win.textMuted
                                            elide: Text.ElideRight
                                            width: parent.width - 12
                                        }

                                        TextInput {
                                            id: calUrlInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 6
                                            anchors.rightMargin: 6
                                            verticalAlignment: TextInput.AlignVCenter
                                            color: win.textPrimary
                                            font.family: win.uiFont
                                            font.pixelSize: 9
                                            selectionColor: win.accentColor
                                            selectedTextColor: win.textOnAccent
                                            clip: true
                                            Keys.onEscapePressed: win.calendarLinkOpen = false
                                            Keys.onReturnPressed: {
                                                scope.state.setCalendarUrl(calUrlInput.text);
                                                win.calendarLinkOpen = false;
                                            }
                                        }
                                    }

                                    Rectangle {
                                        implicitWidth: 38; implicitHeight: 26; radius: win.isNeo ? 0 : 7
                                        color: win.accentColor
                                        Text { anchors.centerIn: parent; text: "Save"; font.family: win.uiFont; font.pixelSize: 9; font.bold: true; color: win.textOnAccent }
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
                                        implicitWidth: 36; implicitHeight: 26; radius: win.isNeo ? 0 : 7
                                        color: win.surfaceCard
                                        border.width: win.isNeo ? 1 : 0
                                        border.color: win.borderColor
                                        Text { anchors.centerIn: parent; text: "Clear"; font.family: win.uiFont; font.pixelSize: 9; color: win.textSecondary }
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
                                        font.family: win.uiFont
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: win.textMuted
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
                                        Layout.preferredHeight: 26
                                        radius: win.isNeo ? 0 : 6
                                        color: isSelected ? win.accentColor : (modelData.isToday ? win.accentAlpha(0.18) : (cellHov.hovered ? win.surfaceHover : "transparent"))
                                        border.width: win.isNeo ? 1 : 0
                                        border.color: win.borderColor

                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData.day
                                            font.family: win.monoFont
                                            font.pixelSize: 10
                                            font.bold: isSelected || modelData.isToday
                                            color: isSelected ? win.textOnAccent : (modelData.inMonth ? win.textPrimary : (win.isNeoLight ? "#444444" : "#4a5d54"))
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
                        }

                        // RIGHT: Selected Day Timeline + Events
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignTop
                            spacing: 7

                            // Selected Day 24h Timeline Card
                            Rectangle {
                                id: calTimelineCard
                                readonly property string todayKey: Qt.formatDate(scope.state.now, "yyyy-MM-dd")
                                readonly property bool isToday: win.calSelectedDate === todayKey
                                readonly property var dayEvents: scope.state.eventsForDate(win.calSelectedDate)
                                readonly property int nowHour: scope.state.now.getHours()
                                readonly property int nowMin: nowHour * 60 + scope.state.now.getMinutes()
                                property string hoveredInfo: ""
                                property real hoveredX: 0
                                property string hoveredTitle: ""
                                property string hoveredTime: ""
                                property bool hoveredActive: false
                                property color hoveredColor: win.accentColor
                                property string hoveredKey: ""

                                readonly property var freeGaps: {
                                    const spans = [];
                                    for (let i = 0; i < dayEvents.length; i++) {
                                        const ev = dayEvents[i];
                                        if (ev.allDay) continue;
                                        const s = win.parseMinutes(ev.startTime);
                                        if (s < 0) continue;
                                        const e = win.eventEndMinutes(ev, true, 25);
                                        spans.push({ s: s, e: e });
                                    }
                                    spans.sort((a, b) => a.s - b.s);
                                    const gaps = [];
                                    let cur = isToday ? Math.max(0, nowMin) : 0;
                                    const dayEnd = 1440;
                                    for (let i = 0; i < spans.length; i++) {
                                        const sp = spans[i];
                                        if (sp.e <= cur) continue;
                                        if (sp.s > cur && (sp.s - cur) >= 45) gaps.push({ s: cur, e: sp.s });
                                        if (sp.e > cur) cur = sp.e;
                                    }
                                    if (dayEnd - cur >= 45) gaps.push({ s: cur, e: dayEnd });
                                    return gaps;
                                }

                                Layout.fillWidth: true
                                Layout.preferredHeight: 74
                                radius: win.isNeo ? 0 : 10
                                color: win.surfaceCard
                                border.width: win.cardBorderWidth
                                border.color: win.borderColor

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 7
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 5
                                        Rectangle {
                                            implicitWidth: calTlLbl.implicitWidth + 8
                                            implicitHeight: 15
                                            radius: win.isNeo ? 0 : 4
                                            color: win.accentColor
                                            border.width: win.isNeo ? 1 : 0
                                            border.color: "#000000"
                                            Text {
                                                id: calTlLbl
                                                anchors.centerIn: parent
                                                text: "TIMELINE"
                                                font.family: win.monoFont
                                                font.pixelSize: 8
                                                font.bold: true
                                                color: win.textOnAccent
                                            }
                                        }
                                        Text {
                                            text: calTimelineCard.hoveredInfo !== "" ? calTimelineCard.hoveredInfo : win.formatSelectedDayLabel()
                                            font.family: win.uiFont
                                            font.pixelSize: 10
                                            font.bold: calTimelineCard.hoveredInfo !== ""
                                            color: calTimelineCard.hoveredInfo !== "" ? win.textPrimary : win.textSecondary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: calTimelineCard.dayEvents.length + " ev"
                                            font.family: win.monoFont
                                            font.pixelSize: 8
                                            color: win.textMuted
                                        }
                                    }

                                    Item {
                                        id: calTlTrack
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 38

                                        Rectangle {
                                            id: calTrackBg
                                            x: 0; y: 6
                                            width: parent.width; height: 18
                                            radius: win.isNeo ? 0 : 5
                                            color: win.isNeoLight ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(1, 1, 1, 0.06)
                                            border.width: win.isNeo ? 1 : 0
                                            border.color: "#000000"
                                            clip: true

                                            Rectangle {
                                                visible: calTimelineCard.isToday
                                                x: 0; y: 0
                                                width: Math.max(0, Math.min(parent.width, (calTimelineCard.nowMin / 1440.0) * parent.width))
                                                height: parent.height
                                                color: win.isNeoLight ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.06)
                                            }

                                            Repeater {
                                                model: calTimelineCard.freeGaps
                                                Rectangle {
                                                    id: calFreeRect
                                                    required property var modelData
                                                    required property int index
                                                    readonly property string myKey: "cfree-" + index
                                                    readonly property bool isHov: calFreeHov.hovered
                                                    x: (modelData.s / 1440.0) * calTrackBg.width
                                                    y: 2
                                                    width: Math.max(4, ((modelData.e - modelData.s) / 1440.0) * calTrackBg.width)
                                                    height: calTrackBg.height - 4
                                                    color: Qt.rgba(0.06, 0.72, 0.50, isHov ? 0.30 : 0.13)
                                                    border.width: isHov ? 1 : 0
                                                    border.color: "#10b981"

                                                    HoverHandler { id: calFreeHov }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        onEntered: {
                                                            const t = dayTimelineCard.fmtMin(modelData.s) + "–" + dayTimelineCard.fmtMin(modelData.e);
                                                            const dur = dayTimelineCard.fmtDur(modelData.e - modelData.s);
                                                            calTimelineCard.hoveredKey = calFreeRect.myKey;
                                                            calTimelineCard.hoveredInfo = "Free " + dur + " · " + t;
                                                            calTimelineCard.hoveredTime = t;
                                                            calTimelineCard.hoveredTitle = "Free (" + dur + ")";
                                                            calTimelineCard.hoveredColor = "#10b981";
                                                            calTimelineCard.hoveredX = calFreeRect.x + calFreeRect.width * 0.5;
                                                            calTimelineCard.hoveredActive = true;
                                                        }
                                                        onExited: {
                                                            if (calTimelineCard.hoveredKey === calFreeRect.myKey) {
                                                                calTimelineCard.hoveredKey = "";
                                                                calTimelineCard.hoveredInfo = "";
                                                                calTimelineCard.hoveredActive = false;
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            Repeater {
                                                model: 23
                                                Rectangle {
                                                    required property int index
                                                    readonly property int hr: index + 1
                                                    readonly property bool major: (hr % 6 === 0)
                                                    x: (hr / 24.0) * calTrackBg.width
                                                    y: major ? 0 : 4
                                                    width: 1
                                                    height: major ? calTrackBg.height : (calTrackBg.height - 8)
                                                    color: win.isNeoLight ? Qt.rgba(0, 0, 0, major ? 0.35 : 0.14) : Qt.rgba(1, 1, 1, major ? 0.22 : 0.08)
                                                }
                                            }
                                        }

                                        Repeater {
                                            model: 24
                                            Text {
                                                required property int index
                                                readonly property bool isCurHr: calTimelineCard.isToday && index === calTimelineCard.nowHour
                                                x: (index / 24.0) * calTlTrack.width + ((calTlTrack.width / 24.0) - width) * 0.5
                                                y: 26
                                                text: (index < 10 ? "0" : "") + index
                                                font.family: win.monoFont
                                                font.pixelSize: 6
                                                font.bold: isCurHr
                                                color: isCurHr ? win.accentText : win.textMuted
                                                opacity: isCurHr ? 1.0 : (index % 2 === 0 ? 0.92 : 0.65)
                                            }
                                        }

                                        Repeater {
                                            model: calTimelineCard.dayEvents
                                            Rectangle {
                                                id: calEvBlock
                                                required property var modelData
                                                required property int index
                                                readonly property string myKey: "cev-" + index
                                                readonly property int sMin: win.parseMinutes(modelData.startTime)
                                                readonly property int eMin: win.eventEndMinutes(modelData, true, 25)
                                                readonly property bool activeNow: calTimelineCard.isToday && sMin <= calTimelineCard.nowMin && eMin >= calTimelineCard.nowMin
                                                readonly property bool isPast: calTimelineCard.isToday && eMin < calTimelineCard.nowMin
                                                readonly property bool isHov: calEvHov.hovered
                                                readonly property color catColor: dayTimelineCard.eventCategoryColor(modelData)
                                                readonly property color catOnColor: ((catColor.r * 0.299 + catColor.g * 0.587 + catColor.b * 0.114) > 0.58) ? "#111111" : "#ffffff"
                                                visible: !modelData.allDay && sMin >= 0
                                                x: (sMin / 1440.0) * calTlTrack.width
                                                y: 7
                                                width: Math.max(8, ((eMin - sMin) / 1440.0) * calTlTrack.width)
                                                height: 16
                                                z: isHov ? 10 : (activeNow ? 5 : 2)
                                                scale: isHov ? 1.2 : 1.0
                                                radius: win.isNeo ? 0 : 4
                                                color: (isHov || activeNow) ? catColor : Qt.rgba(catColor.r, catColor.g, catColor.b, isPast ? 0.36 : 0.82)
                                                border.width: isHov ? 2 : (win.isNeo ? 1 : 0)
                                                border.color: win.isNeo ? win.borderColor : "#ffffff"

                                                Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.42; epsilon: 0.01 } }

                                                HoverHandler { id: calEvHov }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    onEntered: {
                                                        const t = modelData.startTime + (modelData.endTime ? "–" + modelData.endTime : "");
                                                        const s = modelData.summary || "Event";
                                                        calTimelineCard.hoveredKey = calEvBlock.myKey;
                                                        calTimelineCard.hoveredInfo = t + " · " + s;
                                                        calTimelineCard.hoveredTime = t;
                                                        calTimelineCard.hoveredTitle = s;
                                                        calTimelineCard.hoveredColor = calEvBlock.catColor;
                                                        calTimelineCard.hoveredX = calEvBlock.x + calEvBlock.width * 0.5;
                                                        calTimelineCard.hoveredActive = true;
                                                    }
                                                    onExited: {
                                                        if (calTimelineCard.hoveredKey === calEvBlock.myKey) {
                                                            calTimelineCard.hoveredKey = "";
                                                            calTimelineCard.hoveredInfo = "";
                                                            calTimelineCard.hoveredActive = false;
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle {
                                            visible: calTimelineCard.isToday
                                            z: 8
                                            x: Math.max(0, Math.min(calTlTrack.width - 2, (calTimelineCard.nowMin / 1440.0) * calTlTrack.width - 1))
                                            y: 3
                                            width: 2
                                            height: 23
                                            color: win.isNeoLight ? "#dc2626" : "#f87171"
                                        }

                                        Rectangle {
                                            id: calPopTooltip
                                            z: 20
                                            visible: opacity > 0.01
                                            opacity: calTimelineCard.hoveredActive ? 1.0 : 0.0
                                            x: Math.max(0, Math.min(calTlTrack.width - width, calTimelineCard.hoveredX - width * 0.5))
                                            y: calTimelineCard.hoveredActive ? -22 : -14
                                            scale: calTimelineCard.hoveredActive ? 1.0 : 0.82
                                            width: calPopRow.implicitWidth + 12
                                            height: 19
                                            radius: win.isNeo ? 0 : 6
                                            color: calTimelineCard.hoveredColor
                                            border.width: win.isNeo ? 2 : 1
                                            border.color: win.isNeo ? win.borderColor : "#ffffff"
                                            readonly property color popOnColor: ((color.r * 0.299 + color.g * 0.587 + color.b * 0.114) > 0.58) ? "#111111" : "#ffffff"

                                            Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
                                            Behavior on y { SpringAnimation { spring: 4.2; damping: 0.48; epsilon: 0.01 } }
                                            Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.45; epsilon: 0.01 } }

                                            Row {
                                                id: calPopRow
                                                anchors.centerIn: parent
                                                spacing: 5
                                                Text {
                                                    text: calTimelineCard.hoveredTime
                                                    font.family: win.monoFont
                                                    font.pixelSize: 8
                                                    font.bold: true
                                                    color: calPopTooltip.popOnColor
                                                }
                                                Text {
                                                    text: calTimelineCard.hoveredTitle
                                                    font.family: win.uiFont
                                                    font.pixelSize: 9
                                                    font.bold: true
                                                    color: calPopTooltip.popOnColor
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Selected Day Events Header
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "Events"
                                    font.family: win.uiFont
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: win.textPrimary
                                    Layout.fillWidth: true
                                }
                                Text {
                                    visible: scope.state.calendarError !== ""
                                    text: scope.state.calendarError
                                    font.family: win.uiFont
                                    font.pixelSize: 9
                                    color: "#ef4444"
                                    elide: Text.ElideRight
                                    Layout.maximumWidth: 180
                                }
                                Text {
                                    visible: scope.state.calendarError === "" && scope.state.calendarSyncing
                                    text: "Syncing..."
                                    font.family: win.uiFont
                                    font.pixelSize: 9
                                    color: win.accentColor
                                }
                                Text {
                                    visible: scope.state.calendarError === "" && !scope.state.calendarSyncing && scope.state.calendarLastSync !== ""
                                    text: "Synced " + scope.state.calendarLastSync
                                    font.family: win.uiFont
                                    font.pixelSize: 9
                                    color: win.textMuted
                                }
                                Rectangle {
                                    visible: scope.state.calendarIcsUrl === "" && !win.calendarLinkOpen
                                    implicitWidth: 100; implicitHeight: 20; radius: win.isNeo ? 0 : 6
                                    color: win.accentAlpha(0.16)
                                    Text { anchors.centerIn: parent; text: "Link Google .ics"; font.family: win.uiFont; font.pixelSize: 9; font.bold: true; color: win.accentText }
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
                                Layout.preferredHeight: 132
                                contentHeight: calEvCol.implicitHeight
                                clip: true

                                ColumnLayout {
                                    id: calEvCol
                                    width: parent.width
                                    spacing: 4

                                    Text {
                                        visible: (scope.state.eventsByDate[win.calSelectedDate]?.length ?? 0) === 0
                                        text: scope.state.calendarIcsUrl === ""
                                            ? "No calendar linked yet — click the link icon."
                                            : "No events scheduled on this day."
                                        font.family: win.uiFont
                                        font.pixelSize: 10
                                        color: win.textMuted
                                    }

                                    Repeater {
                                        model: scope.state.eventsByDate[win.calSelectedDate] ?? []
                                        Rectangle {
                                            required property var modelData
                                            readonly property color evCatColor: dayTimelineCard.eventCategoryColor(modelData)
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: modelData.location ? 36 : 26
                                            radius: win.isNeo ? 0 : 8
                                            border.width: win.cardBorderWidth
                                            border.color: win.borderColor
                                            color: win.surfaceCard

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 6
                                                anchors.rightMargin: 8
                                                spacing: 7

                                                Rectangle {
                                                    width: 3
                                                    Layout.fillHeight: true
                                                    Layout.topMargin: 4
                                                    Layout.bottomMargin: 4
                                                    radius: win.isNeo ? 0 : 1.5
                                                    color: evCatColor
                                                }

                                                Text {
                                                    text: modelData.allDay ? "All day" : (modelData.startTime + (modelData.endTime ? "–" + modelData.endTime : ""))
                                                    font.family: win.monoFont
                                                    font.pixelSize: 9
                                                    color: (win.isNeoLight || win.isNeutralism) ? Qt.darker(evCatColor, 2.2) : win.accentColor
                                                    Layout.preferredWidth: 66
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 0
                                                    Text {
                                                        text: modelData.summary
                                                        font.family: win.uiFont
                                                        font.pixelSize: 11
                                                        font.bold: true
                                                        color: win.textPrimary
                                                        elide: Text.ElideRight
                                                        Layout.fillWidth: true
                                                    }
                                                    Text {
                                                        visible: (modelData.location || "") !== ""
                                                        text: modelData.location || ""
                                                        font.family: win.uiFont
                                                        font.pixelSize: 9
                                                        color: win.textMuted
                                                        elide: Text.ElideRight
                                                        Layout.fillWidth: true
                                                    }
                                                }

                                                Rectangle {
                                                    visible: (modelData.link || "") !== ""
                                                    width: 20; height: 20; radius: win.isNeo ? 0 : 6
                                                    color: evLinkHov.hovered ? win.surfaceHover : "transparent"
                                                    NotchIcon { anchors.centerIn: parent; glyph: "open_in_new"; size: 13; color: win.accentText }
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
                    }

                    // TAB: CLIPBOARD HISTORY
                    ColumnLayout {
                        visible: scope.state.activeTab === "clipboard"
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.InOutQuad } }
                        Layout.fillWidth: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 32
                                radius: win.isNeo ? 0 : 10
                                color: win.surfaceCard
                                border.width: win.isNeo ? 1 : 0
                                    border.color: win.borderColor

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
                                            font.family: win.uiFont
                                            font.pixelSize: 11
                                            color: win.textMuted
                                        }

                                        TextInput {
                                            id: clipSearchInput
                                            anchors.fill: parent
                                            verticalAlignment: TextInput.AlignVCenter
                                            color: win.textPrimary
                                            font.family: win.uiFont
                                            font.pixelSize: 11
                                            selectionColor: win.accentColor
                                            selectedTextColor: win.textOnAccent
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
                                                if (event.modifiers & Qt.ControlModifier) {
                                                    if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
                                                        win.cycleTab(1);
                                                        event.accepted = true;
                                                        return;
                                                    }
                                                    if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
                                                        win.cycleTab(-1);
                                                        event.accepted = true;
                                                        return;
                                                    }
                                                    if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                                                        const idx = event.key - Qt.Key_1;
                                                        if (idx < win.tabOrder.length) win.switchTab(win.tabOrder[idx]);
                                                        event.accepted = true;
                                                        return;
                                                    }
                                                }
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
                                implicitWidth: 46; implicitHeight: 32; radius: win.isNeo ? 0 : 10
                                color: clearClipHov.hovered ? win.surfaceHover : win.surfaceCard
                                Text { anchors.centerIn: parent; text: "Clear"; font.family: win.uiFont; font.pixelSize: 10; color: win.textSecondary }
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
                                radius: win.isNeo ? 0 : 9
                                color: selected ? win.accentAlpha(0.20) : (cRowHov.hovered ? win.surfaceHover : win.surfaceCard)
                                border.width: win.isNeo ? 1 : 0
                                    border.color: win.borderColor

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 6
                                    spacing: 6

                                    Text {
                                        text: (modelData.text || "").replace(/\s+/g, " ").trim()
                                        font.family: win.uiFont
                                        font.pixelSize: 11
                                        color: win.textPrimary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: modelData.timeStr || ""
                                        font.family: win.monoFont
                                        font.pixelSize: 9
                                        color: win.textMuted
                                    }

                                    Rectangle {
                                        width: 22; height: 22; radius: win.isNeo ? 0 : 6
                                        color: pinHov.hovered ? win.surfaceHover : "transparent"
                                        NotchIcon {
                                            anchors.centerIn: parent
                                            glyph: "push_pin"
                                            size: 13
                                            filled: modelData.pinned === true
                                            color: modelData.pinned ? win.accentText : win.textMuted
                                        }
                                        HoverHandler { id: pinHov }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: scope.state.togglePinClipboard(modelData.text)
                                        }
                                    }

                                    Rectangle {
                                        width: 22; height: 22; radius: win.isNeo ? 0 : 6
                                        color: delHov.hovered ? win.surfaceHover : "transparent"
                                        NotchIcon { anchors.centerIn: parent; glyph: "close"; size: 13; color: win.textMuted }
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
                            font.family: win.uiFont
                            font.pixelSize: 10
                            color: win.textMuted
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }

                    // TAB: EMOJI PICKER
                    ColumnLayout {
                        visible: scope.state.activeTab === "emoji"
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.InOutQuad } }
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 32; radius: win.isNeo ? 0 : 10
                            color: win.surfaceCard
                            border.width: win.isNeo ? 2 : 1
                            border.color: emojiSearchInput.activeFocus ? win.accentColor : win.borderColor
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 7
                                NotchIcon { glyph: "mood"; size: 15; color: win.accentColor }
                                TextInput {
                                    id: emojiSearchInput
                                    Layout.fillWidth: true
                                    font.family: win.uiFont; font.pixelSize: 12; color: win.textPrimary
                                    clip: true; selectByMouse: true
                                    text: win.emojiQuery
                                    onTextChanged: {
                                        if (win.emojiQuery !== text) {
                                            win.emojiQuery = text;
                                            win.emojiSelectedIndex = 0;
                                        }
                                    }
                                    Text {
                                        anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                        text: "Search emojis (fire, heart, rocket...)"; font.family: win.uiFont; font.pixelSize: 11
                                        color: win.textMuted; visible: emojiSearchInput.text.length === 0
                                    }
                                    Keys.onPressed: event => {
                                        const total = win.filteredEmojis.length;
                                        const cols = Math.max(1, Math.floor(emojiGridView.width / emojiGridView.cellWidth));
                                        if (event.key === Qt.Key_Escape) {
                                            if (text.length > 0) {
                                                text = "";
                                                win.emojiQuery = "";
                                            } else {
                                                win.closeLauncher();
                                            }
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Right) {
                                            if (total > 0) {
                                                win.emojiSelectedIndex = Math.min(total - 1, win.emojiSelectedIndex + 1);
                                                emojiGridView.positionViewAtIndex(win.emojiSelectedIndex, GridView.Contain);
                                            }
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Left) {
                                            if (total > 0) {
                                                win.emojiSelectedIndex = Math.max(0, win.emojiSelectedIndex - 1);
                                                emojiGridView.positionViewAtIndex(win.emojiSelectedIndex, GridView.Contain);
                                            }
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Down) {
                                            if (total > 0) {
                                                win.emojiSelectedIndex = Math.min(total - 1, win.emojiSelectedIndex + cols);
                                                emojiGridView.positionViewAtIndex(win.emojiSelectedIndex, GridView.Contain);
                                            }
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Up) {
                                            if (total > 0) {
                                                win.emojiSelectedIndex = Math.max(0, win.emojiSelectedIndex - cols);
                                                emojiGridView.positionViewAtIndex(win.emojiSelectedIndex, GridView.Contain);
                                            }
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            if (total > 0) {
                                                const idx = Math.max(0, Math.min(total - 1, win.emojiSelectedIndex));
                                                win.pickEmoji(win.filteredEmojis[idx].e);
                                            }
                                            event.accepted = true;
                                        }
                                    }
                                }
                            }
                        }

                        GridView {
                            id: emojiGridView
                            Layout.fillWidth: true
                            Layout.preferredHeight: 204
                            cellWidth: 42
                            cellHeight: 42
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.filteredEmojis

                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                readonly property bool selected: index === win.emojiSelectedIndex
                                width: emojiGridView.cellWidth - 4
                                height: emojiGridView.cellHeight - 4
                                radius: win.isNeo ? 0 : 9
                                color: selected ? win.accentColor : (emHov.hovered ? win.surfaceHover : "transparent")
                                border.width: selected && win.isNeo ? 2 : 0
                                border.color: "#000000"

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.e
                                    font.family: "Noto Color Emoji"
                                    font.pixelSize: 21
                                }

                                HoverHandler { id: emHov }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: win.emojiSelectedIndex = index
                                    onClicked: win.pickEmoji(modelData.e)
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: win.filteredEmojis.length > 0
                                    ? (win.filteredEmojis[Math.max(0, Math.min(win.filteredEmojis.length - 1, win.emojiSelectedIndex))].n || "")
                                    : "No matching emojis"
                                font.family: win.uiFont
                                font.pixelSize: 9
                                color: win.textMuted
                                elide: Text.ElideRight
                            }
                            Text {
                                text: "Enter / Click to copy"
                                font.family: win.monoFont
                                font.pixelSize: 9
                                color: win.textMuted
                            }
                        }
                    }

                    // TAB: MEDIA (Dedicated Full Media Player)
                    ColumnLayout {
                        id: mediaTabView
                        property color mediaAccent: scope.state.hasMediaArtAccent ? scope.state.mediaArtAccent : win.accentColor
                        readonly property color mediaOnAccent: ((mediaAccent.r * 0.299 + mediaAccent.g * 0.587 + mediaAccent.b * 0.114) > 0.58) ? "#111111" : "#ffffff"
                        Behavior on mediaAccent { ColorAnimation { duration: 350; easing.type: Easing.InOutQuad } }
                        visible: scope.state.activeTab === "media"
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.InOutQuad } }
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: scope.state.activePlayer ? 216 : 110
                            radius: win.isNeo ? 0 : 12
                            color: Qt.rgba(mediaTabView.mediaAccent.r, mediaTabView.mediaAccent.g, mediaTabView.mediaAccent.b, win.isNeo ? 0.16 : 0.20)
                            border.width: win.cardBorderWidth
                            border.color: win.borderColor
                            clip: true

                            // Backdrop album art + dynamic album-accent scrim
                            ClippingRectangle {
                                anchors.fill: parent
                                anchors.margins: win.cardBorderWidth
                                radius: win.isNeo ? 0 : 10
                                color: "transparent"
                                visible: scope.state.activePlayer !== null

                                Image {
                                    anchors.fill: parent
                                    source: scope.state.activeTrackArt
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    visible: scope.state.activeTrackArt !== ""
                                    opacity: win.isNeo ? 0.24 : 0.32
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop {
                                            position: 0.0
                                            color: Qt.rgba(mediaTabView.mediaAccent.r, mediaTabView.mediaAccent.g, mediaTabView.mediaAccent.b, win.isNeo ? 0.26 : 0.34)
                                        }
                                        GradientStop {
                                            position: 0.45
                                            color: win.isNeo ? Qt.rgba(win.surfaceCard.r, win.surfaceCard.g, win.surfaceCard.b, 0.84) : Qt.rgba(0.02, 0.04, 0.03, 0.80)
                                        }
                                        GradientStop {
                                            position: 1.0
                                            color: win.isNeo ? Qt.rgba(win.surfaceCard.r, win.surfaceCard.g, win.surfaceCard.b, 0.92) : Qt.rgba(0.02, 0.04, 0.03, 0.90)
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 10
                                visible: scope.state.activePlayer !== null

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    // Spinning vinyl disk made from the album thumbnail
                                    Rectangle {
                                        id: mediaVinylDisk
                                        Layout.preferredWidth: 138
                                        Layout.preferredHeight: 138
                                        radius: 69
                                        color: "#151519"
                                        border.width: win.cardBorderWidth
                                        border.color: win.borderColor

                                        RotationAnimator {
                                            target: mediaVinylDisk
                                            from: mediaVinylDisk.rotation
                                            to: mediaVinylDisk.rotation + 360
                                            duration: 8000
                                            loops: Animation.Infinite
                                            running: scope.state.activeTab === "media" && scope.state.isPlaying && win.isExpandedMode && !win.fullscreenBlocked
                                        }

                                        // Subtle vinyl groove ring
                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: 5
                                            radius: 64
                                            color: "transparent"
                                            border.width: 1
                                            border.color: Qt.rgba(1, 1, 1, 0.16)
                                        }

                                        ClippingRectangle {
                                            anchors.fill: parent
                                            anchors.margins: 10
                                            radius: 59
                                            color: win.surfaceCard
                                            border.width: win.isNeo ? 1.5 : 1
                                            border.color: win.borderColor

                                            Image {
                                                anchors.fill: parent
                                                source: scope.state.activeTrackArt
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                visible: scope.state.activeTrackArt !== ""
                                            }

                                            NotchIcon {
                                                anchors.centerIn: parent
                                                visible: scope.state.activeTrackArt === ""
                                                glyph: "music_note"
                                                size: 34
                                                color: win.accentColor
                                            }
                                        }

                                        // Center spindle hole
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 22
                                            height: 22
                                            radius: 11
                                            color: win.surfaceCard
                                            border.width: win.cardBorderWidth
                                            border.color: win.borderColor
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        Rectangle {
                                            implicitWidth: statusLbl.implicitWidth + 12
                                            implicitHeight: 18
                                            radius: win.isNeo ? 0 : 5
                                            color: scope.state.isPlaying ? mediaTabView.mediaAccent : win.surfaceCard
                                            border.width: win.cardBorderWidth
                                            border.color: win.borderColor
                                            Text {
                                                id: statusLbl
                                                anchors.centerIn: parent
                                                text: scope.state.isPlaying ? "NOW PLAYING" : "PAUSED"
                                                font.family: win.monoFont
                                                font.pixelSize: 8
                                                font.bold: true
                                                color: scope.state.isPlaying ? mediaTabView.mediaOnAccent : win.textMuted
                                            }
                                        }

                                        Text {
                                            text: scope.state.activePlayer?.trackTitle || "Unknown Track"
                                            font.family: win.uiFont
                                            font.pixelSize: 14
                                            font.bold: true
                                            color: win.textPrimary
                                            maximumLineCount: 2
                                            wrapMode: Text.Wrap
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            text: scope.state.activePlayer?.trackArtist || scope.state.activePlayer?.identity || "Media"
                                            font.family: win.uiFont
                                            font.pixelSize: 11
                                            color: win.textSecondary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        // Full-width visualizer inside media tab
                                        Row {
                                            readonly property bool wantViz: scope.state.activeTab === "media" && scope.state.isPlaying && !win.fullscreenBlocked
                                            onWantVizChanged: scope.state.vizActive = wantViz
                                            Component.onCompleted: scope.state.vizActive = wantViz
                                            Layout.topMargin: 4
                                            spacing: 4
                                            height: 24
                                            opacity: scope.state.isPlaying ? 0.85 : 0.25
                                            Repeater {
                                                model: 12
                                                Rectangle {
                                                    required property int index
                                                    width: 4
                                                    radius: win.isNeo ? 0 : 2
                                                    color: mediaTabView.mediaAccent
                                                    anchors.bottom: parent.bottom
                                                    height: scope.state.isPlaying ? (4 + (scope.state.audioBars[index] || 0) * 20) : 4
                                                    Behavior on height { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Centered tactile playback controls
                                RowLayout {
                                    Layout.alignment: Qt.AlignHCenter
                                    spacing: 14
                                    Rectangle {
                                        Layout.preferredWidth: 36; Layout.preferredHeight: 36
                                        radius: win.isNeo ? 0 : 18
                                        border.width: win.cardBorderWidth; border.color: win.borderColor
                                        color: mPrevH.hovered ? win.surfaceHover : win.surfaceCard
                                        NotchIcon { anchors.centerIn: parent; glyph: "skip_previous"; size: 20; color: win.textPrimary }
                                        HoverHandler { id: mPrevH }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.playerPrev() }
                                    }
                                    Rectangle {
                                        Layout.preferredWidth: 42; Layout.preferredHeight: 42
                                        radius: win.isNeo ? 0 : 21
                                        border.width: win.cardBorderWidth; border.color: win.borderColor
                                        color: mediaTabView.mediaAccent
                                        NotchIcon { anchors.centerIn: parent; glyph: scope.state.isPlaying ? "pause" : "play_arrow"; size: 22; filled: true; color: mediaTabView.mediaOnAccent }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.playerToggle() }
                                    }
                                    Rectangle {
                                        Layout.preferredWidth: 36; Layout.preferredHeight: 36
                                        radius: win.isNeo ? 0 : 18
                                        border.width: win.cardBorderWidth; border.color: win.borderColor
                                        color: mNextH.hovered ? win.surfaceHover : win.surfaceCard
                                        NotchIcon { anchors.centerIn: parent; glyph: "skip_next"; size: 20; color: win.textPrimary }
                                        HoverHandler { id: mNextH }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.playerNext() }
                                    }
                                }
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                visible: scope.state.activePlayer === null
                                spacing: 6
                                NotchIcon { Layout.alignment: Qt.AlignHCenter; glyph: "music_off"; size: 24; color: win.textMuted }
                                Text { text: "No active MPRIS media"; font.family: win.uiFont; font.pixelSize: 12; color: win.textMuted }
                            }
                        }
                    }

                    // TAB: NETWORK (WI-FI + BLUETOOTH)
                    RowLayout {
                        visible: scope.state.activeTab === "network"
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.InOutQuad } }
                        Layout.fillWidth: true
                        spacing: 10

                        // Left: Wi-Fi
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.alignment: Qt.AlignTop
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Text { text: "Wi-Fi"; font.family: win.uiFont; font.pixelSize: 12; font.bold: true; color: win.textPrimary; Layout.fillWidth: true }
                                Rectangle {
                                    implicitWidth: 64; implicitHeight: 24; radius: win.isNeo ? 0 : 7
                                    border.width: win.cardBorderWidth; border.color: win.borderColor
                                    color: scope.state.wifiScanning ? win.accentColor : (wifiRefH.hovered ? win.accentColor : (win.isNeo ? win.accentAlt : win.surfaceCard))
                                    RowLayout {
                                        anchors.centerIn: parent
                                        spacing: 3
                                        NotchIcon { glyph: scope.state.wifiScanning ? "wifi_find" : "radar"; size: 12; color: (scope.state.wifiScanning || win.isNeo) ? win.textOnAccent : win.textPrimary }
                                        Text { text: scope.state.wifiScanning ? "Scan..." : "Scan"; font.family: win.uiFont; font.pixelSize: 9; font.bold: true; color: (scope.state.wifiScanning || win.isNeo) ? win.textOnAccent : win.textPrimary }
                                    }
                                    HoverHandler { id: wifiRefH }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.rescanWifi() }
                                }
                                NotchSwitch {
                                    theme: win
                                    checked: scope.state.wifiEnabled
                                    onToggled: scope.state.toggleWifi()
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
                                            radius: win.isNeo ? 0 : 8
                                            border.width: win.cardBorderWidth
                                            border.color: win.borderColor
                                            color: modelData.inUse ? (win.isNeo ? win.accentWarm : win.accentAlpha(0.18)) : (wHov.hovered ? win.surfaceHover : win.accentSoft)
                                            RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                                                NotchIcon { glyph: win.wifiGlyph(modelData.signal); size: 14; color: modelData.inUse ? win.accentText : win.textSecondary }
                                                Text { text: modelData.ssid; font.family: win.uiFont; font.pixelSize: 11; font.bold: modelData.inUse; color: win.textPrimary; elide: Text.ElideRight; Layout.fillWidth: true }
                                                Text { text: modelData.inUse ? "On" : (modelData.signal + "%"); font.family: win.monoFont; font.pixelSize: 10; color: modelData.inUse ? win.accentText : win.textMuted }
                                            }
                                            HoverHandler { id: wHov }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (!modelData.inUse) scope.state.connectWifi(modelData.ssid) }
                                        }
                                    }
                                }
                            }
                        }

                        // Divider
                        Rectangle {
                            Layout.fillHeight: true
                            Layout.preferredWidth: 1
                            color: win.borderColor
                        }

                        // Right: Bluetooth
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.alignment: Qt.AlignTop
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Text { text: "Bluetooth"; font.family: win.uiFont; font.pixelSize: 12; font.bold: true; color: win.textPrimary; Layout.fillWidth: true }
                                Rectangle {
                                    implicitWidth: 64; implicitHeight: 24; radius: win.isNeo ? 0 : 7
                                    border.width: win.cardBorderWidth; border.color: win.borderColor
                                    color: scope.state.btScanning ? win.accentColor : (btRefH.hovered ? win.accentColor : (win.isNeo ? win.accentAlt : win.surfaceCard))
                                    RowLayout {
                                        anchors.centerIn: parent
                                        spacing: 3
                                        NotchIcon { glyph: scope.state.btScanning ? "bluetooth_searching" : "radar"; size: 12; color: (scope.state.btScanning || win.isNeo) ? win.textOnAccent : win.textPrimary }
                                        Text { text: scope.state.btScanning ? "Scan..." : "Scan"; font.family: win.uiFont; font.pixelSize: 9; font.bold: true; color: (scope.state.btScanning || win.isNeo) ? win.textOnAccent : win.textPrimary }
                                    }
                                    HoverHandler { id: btRefH }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.refreshBt() }
                                }
                                NotchSwitch {
                                    theme: win
                                    checked: scope.state.btEnabled
                                    onToggled: scope.state.toggleBt()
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
                                            radius: win.isNeo ? 0 : 8
                                            border.width: win.cardBorderWidth
                                            border.color: win.borderColor
                                            color: modelData.connected ? (win.isNeo ? win.accentWarm : win.accentAlpha(0.18)) : (bHov.hovered ? win.surfaceHover : win.accentSoft)
                                            RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                                                NotchIcon { glyph: modelData.connected ? "bluetooth_connected" : "bluetooth"; size: 14; color: modelData.connected ? win.accentText : win.textSecondary }
                                                Text { text: modelData.name || modelData.address || "Device"; font.family: win.uiFont; font.pixelSize: 11; color: win.textPrimary; elide: Text.ElideRight; Layout.fillWidth: true }
                                                Text {
                                                    text: modelData.connected ? (modelData.batteryAvailable ? Math.round(modelData.battery * 100) + "%" : "On") : (modelData.paired ? "Paired" : "Tap")
                                                    font.family: win.monoFont; font.pixelSize: 10
                                                    color: modelData.connected ? win.accentText : win.textMuted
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
                    }

                    // TAB: NOTIFICATIONS
                    ColumnLayout {
                        id: notifsTab
                        visible: scope.state.activeTab === "notifs"
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.InOutQuad } }
                        Layout.fillWidth: true
                        spacing: 6

                        property var selectedMap: ({})
                        readonly property int selectedCount: {
                            let c = 0;
                            for (const k in selectedMap) if (selectedMap[k]) c++;
                            return c;
                        }

                        function toggleSelect(idx) {
                            const next = Object.assign({}, selectedMap);
                            if (next[idx]) delete next[idx];
                            else next[idx] = true;
                            selectedMap = next;
                        }

                        function selectAll() {
                            const next = {};
                            for (let i = 0; i < scope.state.notifHistory.length; i++) next[i] = true;
                            selectedMap = next;
                        }

                        function clearSelection() {
                            selectedMap = ({});
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Text {
                                text: notifsTab.selectedCount > 0
                                    ? ("Selected: " + notifsTab.selectedCount)
                                    : ("Notifications (" + scope.state.notifHistory.length + ")")
                                font.family: win.uiFont; font.pixelSize: 12; font.bold: true; color: win.textPrimary; Layout.fillWidth: true
                            }
                            Rectangle {
                                visible: scope.state.notifHistory.length > 0
                                implicitWidth: 42; implicitHeight: 24; radius: win.isNeo ? 0 : 8
                                border.width: win.cardBorderWidth; border.color: win.borderColor
                                color: win.isNeo ? win.accentAlt : win.surfaceCard
                                Text { anchors.centerIn: parent; text: notifsTab.selectedCount === scope.state.notifHistory.length && scope.state.notifHistory.length > 0 ? "None" : "All"; font.family: win.uiFont; font.pixelSize: 10; font.bold: win.isNeo; color: win.isNeo ? win.textOnAccent : win.textSecondary }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (notifsTab.selectedCount === scope.state.notifHistory.length) notifsTab.clearSelection();
                                        else notifsTab.selectAll();
                                    }
                                }
                            }
                            RowLayout {
                                spacing: 4
                                Text { text: "DND"; font.family: win.uiFont; font.pixelSize: 10; font.bold: true; color: scope.state.dnd ? win.accentText : win.textSecondary }
                                NotchSwitch {
                                    theme: win
                                    checked: scope.state.dnd
                                    onToggled: scope.state.dnd = !scope.state.dnd
                                }
                            }
                            Rectangle {
                                implicitWidth: notifsTab.selectedCount > 0 ? 72 : 52; implicitHeight: 24; radius: win.isNeo ? 0 : 8
                                border.width: win.cardBorderWidth; border.color: win.borderColor
                                color: notifsTab.selectedCount > 0 ? win.accentColor : win.surfaceCard
                                Text {
                                    anchors.centerIn: parent
                                    text: notifsTab.selectedCount > 0 ? ("Clear (" + notifsTab.selectedCount + ")") : "Clear"
                                    font.family: win.uiFont; font.pixelSize: 10; font.bold: notifsTab.selectedCount > 0
                                    color: notifsTab.selectedCount > 0 ? win.textOnAccent : win.textSecondary
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (notifsTab.selectedCount > 0) {
                                            scope.state.removeHistoryIndices(notifsTab.selectedMap);
                                            notifsTab.clearSelection();
                                        } else {
                                            scope.state.clearHistory();
                                        }
                                    }
                                }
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
                                    font.family: win.uiFont; font.pixelSize: 11; color: win.textMuted
                                }

                                Repeater {
                                    model: scope.state.notifHistory
                                    Rectangle {
                                        id: nItemCard
                                        required property var modelData
                                        required property int index
                                        readonly property bool selected: !!notifsTab.selectedMap[index]
                                        readonly property var notifActions: modelData.actions || []
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: notifActions.length > 0 ? 68 : 42
                                        radius: win.isNeo ? 0 : 8
                                        border.width: win.cardBorderWidth
                                        border.color: selected ? win.accentColor : win.borderColor
                                        color: selected ? (win.isNeo ? win.accentWarm : win.accentAlpha(0.24)) : (nItemHov.hovered ? win.surfaceHover : win.accentSoft)
                                        clip: true
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: notifsTab.toggleSelect(nItemCard.index)
                                        }
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 7
                                            spacing: 8

                                            Rectangle {
                                                width: 14; height: 14
                                                radius: win.isNeo ? 0 : 4
                                                color: selected ? win.accentColor : "transparent"
                                                border.width: win.isNeo ? 2 : 1
                                                border.color: selected ? win.accentColor : win.textMuted
                                                Text {
                                                    visible: selected
                                                    anchors.centerIn: parent
                                                    text: "✓"
                                                    font.pixelSize: 9
                                                    font.bold: true
                                                    color: win.textOnAccent
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Text { text: modelData.appName + " · " + modelData.summary; font.family: win.uiFont; font.pixelSize: 11; font.bold: true; color: win.textPrimary; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { text: modelData.timeStr; font.family: win.monoFont; font.pixelSize: 9; color: win.textMuted }
                                                }
                                                Text { text: modelData.body; font.family: win.uiFont; font.pixelSize: 10; color: win.textSecondary; elide: Text.ElideRight; Layout.fillWidth: true }
                                                RowLayout {
                                                    visible: nItemCard.notifActions.length > 0
                                                    Layout.fillWidth: true
                                                    spacing: 4
                                                    Repeater {
                                                        model: nItemCard.notifActions
                                                        Rectangle {
                                                            required property var modelData
                                                            readonly property var actItem: modelData
                                                            Layout.preferredHeight: 20
                                                            implicitWidth: nActTxt.implicitWidth + 12
                                                            radius: win.isNeo ? 0 : 5
                                                            border.width: win.isNeo ? 1 : 0
                                                            border.color: "#000000"
                                                            color: nActHov.hovered ? win.accentColor : win.surfaceCard
                                                            Text {
                                                                id: nActTxt
                                                                anchors.centerIn: parent
                                                                text: actItem ? (actItem.text || "Action") : ""
                                                                font.family: win.uiFont; font.pixelSize: 9; font.bold: true
                                                                color: nActHov.hovered ? win.textOnAccent : win.textPrimary
                                                            }
                                                            HoverHandler { id: nActHov }
                                                            MouseArea {
                                                                anchors.fill: parent
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: scope.state.invokeNotifAction(nItemCard.modelData, actItem)
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        HoverHandler { id: nItemHov }
                                    }
                                }
                            }
                        }
                    }

                    // TAB: WALLPAPER (In-notch Carousel Switcher)
                    ColumnLayout {
                        visible: scope.state.activeTab === "wallpaper"
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.InOutQuad } }
                        Layout.fillWidth: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Text {
                                text: "Wallpapers"
                                font.family: win.uiFont
                                font.pixelSize: 12
                                font.bold: true
                                color: win.textPrimary
                            }
                            Rectangle {
                                implicitWidth: wpCountText.implicitWidth + 12
                                implicitHeight: 18
                                radius: win.isNeo ? 0 : 9
                                color: win.accentAlpha(0.18)
                                border.width: win.isNeo ? 1 : 0
                                border.color: "#000000"
                                Text {
                                    id: wpCountText
                                    anchors.centerIn: parent
                                    text: scope.state.wallpapers.length > 0
                                        ? (scope.state.wallpaperIndex + 1) + " / " + scope.state.wallpapers.length
                                        : "0 / 0"
                                    font.family: win.monoFont
                                    font.pixelSize: 10
                                    font.bold: true
                                    color: win.accentText
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitWidth: wpAutoRow.implicitWidth + 12
                                implicitHeight: 24
                                radius: win.isNeo ? 0 : 7
                                color: scope.state.autoWallpaper ? win.accentColor : (wpAutoHover.hovered ? win.surfaceHover : win.surfaceCard)
                                border.width: win.isNeo ? 1 : 0
                                border.color: win.borderColor
                                Row {
                                    id: wpAutoRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    NotchIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        glyph: "autorenew"
                                        size: 13
                                        color: scope.state.autoWallpaper ? win.textOnAccent : win.textSecondary
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: scope.state.autoWallpaper ? (scope.state.autoWallpaperMinutes + "m") : "Off"
                                        font.family: win.monoFont
                                        font.pixelSize: 10
                                        font.bold: scope.state.autoWallpaper || win.isNeo
                                        color: scope.state.autoWallpaper ? win.textOnAccent : win.textSecondary
                                    }
                                }
                                HoverHandler { id: wpAutoHover }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: scope.state.cycleAutoWallpaper()
                                }
                            }
                            Rectangle {
                                implicitWidth: 24
                                implicitHeight: 24
                                radius: win.isNeo ? 0 : 7
                                color: wpRandHover.hovered ? win.surfaceHover : win.surfaceCard
                                border.width: win.isNeo ? 1 : 0
                                border.color: win.borderColor
                                NotchIcon {
                                    anchors.centerIn: parent
                                    glyph: "shuffle"
                                    size: 13
                                    color: win.textSecondary
                                }
                                HoverHandler { id: wpRandHover }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        const n = scope.state.wallpapers.length;
                                        if (n > 1) {
                                            const r = Math.floor(Math.random() * n);
                                            scope.state.wallpaperIndex = r;
                                            scope.state.applyWallpaper(scope.state.wallpapers[r]);
                                        }
                                    }
                                }
                            }
                            Rectangle {
                                implicitWidth: 24
                                implicitHeight: 24
                                radius: win.isNeo ? 0 : 7
                                color: wpRefreshHover.hovered ? win.surfaceHover : win.surfaceCard
                                border.width: win.isNeo ? 1 : 0
                                border.color: win.borderColor
                                NotchIcon {
                                    anchors.centerIn: parent
                                    glyph: "refresh"
                                    size: 13
                                    color: win.textSecondary
                                }
                                HoverHandler { id: wpRefreshHover }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: scope.state.refreshWallpapers()
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 224
                            spacing: 10
                            visible: scope.state.wallpapers.length > 0

                            // Left: Scrollable 2-column thumbnail grid
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: win.isNeo ? 0 : 12
                                color: win.surfaceCard
                                border.width: win.cardBorderWidth
                                border.color: win.borderColor
                                clip: true

                                GridView {
                                    id: wpGrid
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    cellWidth: Math.floor(width / 2)
                                    cellHeight: 74
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds
                                    model: scope.state.wallpapers
                                    currentIndex: scope.state.wallpaperIndex

                                    onCurrentIndexChanged: {
                                        if (currentIndex >= 0 && currentIndex !== scope.state.wallpaperIndex) {
                                            scope.state.wallpaperIndex = currentIndex;
                                        }
                                    }

                                    Connections {
                                        target: scope.state
                                        function onWallpaperIndexChanged() {
                                            wpGrid.positionViewAtIndex(scope.state.wallpaperIndex, GridView.Contain);
                                        }
                                    }

                                    delegate: Item {
                                        id: wpGridItem
                                        required property string modelData
                                        required property int index

                                        readonly property bool isCurrent: index === scope.state.wallpaperIndex
                                        readonly property bool isActiveWall: modelData === scope.state.activeWallpaper

                                        width: wpGrid.cellWidth
                                        height: wpGrid.cellHeight

                                        ClippingRectangle {
                                            anchors.fill: parent
                                            anchors.margins: 3
                                            radius: win.isNeo ? 0 : 8
                                            border.width: win.cardBorderWidth
                                            border.color: win.borderColor
                                            color: win.bgColor

                                            Image {
                                                anchors.fill: parent
                                                source: "file://" + wpGridItem.modelData
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                sourceSize: Qt.size(260, 148)
                                            }

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: win.isNeo ? 0 : 8
                                                color: wpGridHover.hovered && !wpGridItem.isCurrent ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                                                border.width: wpGridItem.isCurrent ? (win.isNeo ? 3 : 2) : (win.isNeo ? 1 : 0)
                                                border.color: wpGridItem.isCurrent ? win.accentColor : win.borderColor
                                            }

                                            Rectangle {
                                                visible: wpGridItem.isActiveWall
                                                anchors.top: parent.top
                                                anchors.right: parent.right
                                                anchors.margins: 4
                                                width: 8; height: 8
                                                radius: win.isNeo ? 0 : 4
                                                color: win.accentColor
                                                border.width: 1
                                                border.color: "#000000"
                                            }

                                            HoverHandler { id: wpGridHover }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: scope.state.wallpaperIndex = wpGridItem.index
                                                onDoubleClicked: {
                                                    scope.state.wallpaperIndex = wpGridItem.index;
                                                    scope.state.applyWallpaper(wpGridItem.modelData);
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Right: Large Live Preview + Apply Action
                            Rectangle {
                                id: wpPreviewPane
                                Layout.preferredWidth: 278
                                Layout.fillHeight: true
                                radius: win.isNeo ? 0 : 12
                                color: win.surfaceCard
                                border.width: win.cardBorderWidth
                                border.color: win.borderColor

                                readonly property string selectedPath: (scope.state.wallpaperIndex >= 0 && scope.state.wallpaperIndex < scope.state.wallpapers.length)
                                    ? scope.state.wallpapers[scope.state.wallpaperIndex] : ""
                                readonly property bool isAlreadyActive: selectedPath !== "" && selectedPath === scope.state.activeWallpaper

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 8

                                    ClippingRectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: win.isNeo ? 0 : 9
                                        border.width: win.cardBorderWidth
                                        border.color: win.borderColor
                                        color: win.bgColor

                                        Image {
                                            anchors.fill: parent
                                            source: wpPreviewPane.selectedPath !== "" ? ("file://" + wpPreviewPane.selectedPath) : ""
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            sourceSize: Qt.size(540, 320)
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: win.isNeo ? 0 : 9
                                            color: "transparent"
                                            border.width: win.isNeo ? 2 : 1
                                            border.color: win.borderColor
                                        }

                                        Rectangle {
                                            visible: wpPreviewPane.isAlreadyActive
                                            anchors.top: parent.top
                                            anchors.right: parent.right
                                            anchors.margins: 6
                                            width: wpPreviewActive.implicitWidth + 10
                                            height: 18
                                            radius: win.isNeo ? 0 : 9
                                            color: win.accentColor
                                            border.width: win.isNeo ? 2 : 0
                                            border.color: "#000000"
                                            Text {
                                                id: wpPreviewActive
                                                anchors.centerIn: parent
                                                text: "Active"
                                                font.family: win.uiFont
                                                font.pixelSize: 9
                                                font.bold: true
                                                color: win.textOnAccent
                                            }
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: parent.parent.selectedPath !== "" ? parent.parent.selectedPath.split("/").pop() : ""
                                        font.family: win.monoFont
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: win.textPrimary
                                        elide: Text.ElideMiddle
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 30
                                        radius: win.isNeo ? 0 : 8
                                        color: parent.parent.isAlreadyActive ? win.surfaceHover : win.accentColor
                                        border.width: win.isNeo ? 2 : 0
                                        border.color: "#000000"
                                        Text {
                                            anchors.centerIn: parent
                                            text: parent.parent.parent.isAlreadyActive ? "Applied" : "Apply Wallpaper"
                                            font.family: win.uiFont
                                            font.pixelSize: 11
                                            font.bold: true
                                            color: parent.parent.parent.isAlreadyActive ? win.textPrimary : win.textOnAccent
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                const p = parent.parent.parent.selectedPath;
                                                if (p !== "") scope.state.applyWallpaper(p);
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            visible: scope.state.wallpapers.length === 0
                            Layout.alignment: Qt.AlignHCenter
                            text: "No wallpapers in ~/Pictures/Wallpapers"
                            font.family: win.uiFont
                            font.pixelSize: 11
                            color: win.textMuted
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: {
                                    const list = scope.state.wallpapers;
                                    const idx = scope.state.wallpaperIndex;
                                    if (!list || idx < 0 || idx >= list.length) return "";
                                    const p = list[idx];
                                    const s = p.lastIndexOf("/");
                                    const f = s >= 0 ? p.slice(s + 1) : p;
                                    const d = f.lastIndexOf(".");
                                    return d > 0 ? f.slice(0, d) : f;
                                }
                                font.family: win.uiFont
                                font.pixelSize: 11
                                font.bold: true
                                color: win.textPrimary
                                elide: Text.ElideRight
                            }
                            Text {
                                text: "←/→ browse · Enter apply"
                                font.family: win.uiFont
                                font.pixelSize: 10
                                color: win.textMuted
                            }
                        }
                    }

                    // TAB: SETTINGS (Theme + Fullscreen Behaviour + Frosted Glass + Pin)
                    ColumnLayout {
                        visible: scope.state.activeTab === "settings"
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.InOutQuad } }
                        Layout.fillWidth: true
                        spacing: 8

                        Text { text: "Theme"; font.family: win.uiFont; font.pixelSize: 11; font.bold: true; color: win.textSecondary }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: [
                                    { key: "dark-frost", label: "Dark Frost" },
                                    { key: "neobrutalism-light", label: "Neo Light" }
                                ]
                                Rectangle {
                                    required property var modelData
                                    readonly property bool active: scope.state.themeMode === modelData.key
                                    Layout.fillWidth: true; Layout.preferredHeight: 28; radius: win.isNeo ? 0 : 8
                                    color: active ? win.accentColor : win.surfaceCard
                                    border.width: win.cardBorderWidth
                                    border.color: win.borderColor
                                    Text { anchors.centerIn: parent; text: modelData.label; font.family: win.uiFont; font.pixelSize: 10; font.bold: active || win.isNeo; color: active ? win.textOnAccent : win.textPrimary }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.setThemeMode(modelData.key) }
                                }
                            }
                        }

                        Text { text: "Fullscreen Behaviour"; font.family: win.uiFont; font.pixelSize: 11; font.bold: true; color: win.textSecondary }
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
                                    Layout.fillWidth: true; Layout.preferredHeight: 28; radius: win.isNeo ? 0 : 8
                                    color: active ? win.accentColor : win.surfaceCard
                                    Text { anchors.centerIn: parent; text: modelData.label; font.family: win.uiFont; font.pixelSize: 10; font.bold: active; color: active ? win.textOnAccent : win.textPrimary }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: scope.state.setFullscreenMode(modelData.key) }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 34; radius: win.isNeo ? 0 : 8
                            color: win.surfaceCard
                            border.width: win.cardBorderWidth
                            border.color: win.borderColor
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 6
                                Text { text: "Pin Open"; font.family: win.uiFont; font.pixelSize: 11; color: win.textPrimary; Layout.fillWidth: true }
                                NotchSwitch {
                                    theme: win
                                    checked: win.pinnedOpen
                                    onToggled: win.pinnedOpen = !win.pinnedOpen
                                }
                            }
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
            if (win.launcherOpen || win.clipboardOpen || win.pinnedOpen || win.hoverOpen) {
                win.closeLauncher();
            } else {
                win.pinnedOpen = true;
                win.switchTab("home");
            }
        }
        function close(): void { win.closeLauncher(); }
        function launcher(): void { win.openLauncher(); }
        function clipboard(): void { win.openClipboard(); }
        function emoji(): void { win.openEmoji(); }
        function tab(name: string): void {
            if (!name) return;
            const resolved = (name === "wifi" || name === "bt") ? "network" : name;
            win.launcherOpen = false;
            win.clipboardOpen = false;
            if (resolved === "calendar") win.jumpCalToday();
            win.pinnedOpen = true;
            win.switchTab(resolved);
        }
        function media(): void {
            if (win.pinnedOpen && scope.state.activeTab === "media") {
                win.closeLauncher();
            } else {
                win.launcherOpen = false;
                win.clipboardOpen = false;
                win.pinnedOpen = true;
                win.switchTab("media");
            }
        }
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
        function wallpaper(): void {
            if (win.isExpandedMode && scope.state.activeTab === "wallpaper") {
                const count = scope.state.wallpapers.length;
                if (count > 0) {
                    const nextIdx = (scope.state.wallpaperIndex + 1) % count;
                    scope.state.wallpaperIndex = nextIdx;
                    scope.state.applyWallpaper(scope.state.wallpapers[nextIdx]);
                }
            } else {
                win.launcherOpen = false;
                win.clipboardOpen = false;
                win.pinnedOpen = true;
                win.switchTab("wallpaper");
            }
        }
        function setCalendarUrl(url: string): void { scope.state.setCalendarUrl(url); }
        function syncCalendar(): void { scope.state.syncCalendar(); }
        function syncTheme(): void { scope.state.syncTheme(); }
        function fullscreenMode(mode: string): void {
            if (mode === "reveal" || mode === "hide" || mode === "visible") scope.state.setFullscreenMode(mode);
        }
        function theme(mode: string): void {
            if (mode === "dark-frost" || mode === "neobrutalism-light") {
                scope.state.setThemeMode(mode);
            } else if (mode === "toggle") {
                scope.state.setThemeMode(scope.state.isNeoLight ? "dark-frost" : "neobrutalism-light");
            }
        }
        function lock(): void {
            win.closeLauncher();
            scope.state.locked = true;
        }
    }
}
