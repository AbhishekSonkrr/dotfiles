import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root

    // Theme & palette (synced from ~/.cache/quickshell_palette.json)
    property string themeMode: "neobrutalism-light"
    readonly property bool isNeoLight: themeMode === "neobrutalism-light"
    property color accentColor: "#36a9f7"
    property color bgBaseColor: "#e6e7e4"
    property color cardBaseColor: "#eeefec"

    readonly property color bgColor: isNeoLight
        ? Qt.rgba(bgBaseColor.r, bgBaseColor.g, bgBaseColor.b, 1.0)
        : Qt.rgba(0.025, 0.03, 0.035, 0.74)
    readonly property color surfaceCard: isNeoLight
        ? cardBaseColor
        : Qt.rgba(1, 1, 1, 0.05)
    readonly property color surfaceHover: isNeoLight
        ? Qt.darker(surfaceCard, 1.07)
        : Qt.rgba(1, 1, 1, 0.10)
    readonly property color borderColor: isNeoLight ? "#000000" : Qt.rgba(1, 1, 1, 0.14)
    readonly property real cardBorderWidth: isNeoLight ? 2 : 0
    readonly property color textPrimary: isNeoLight ? "#000000" : "#eef5f0"
    readonly property color textSecondary: isNeoLight ? "#222222" : "#b8c7be"
    readonly property color textMuted: isNeoLight ? "#444444" : "#8ea096"
    readonly property color textOnAccent: ((accentColor.r * 0.299 + accentColor.g * 0.587 + accentColor.b * 0.114) > 0.58) ? "#111111" : "#ffffff"
    readonly property string uiFont: isNeoLight ? "Miracode" : "DejaVu Sans"
    readonly property string monoFont: isNeoLight ? "Miracode" : "JetBrains Mono"

    function accentAlpha(a) {
        return Qt.rgba(accentColor.r, accentColor.g, accentColor.b, a);
    }

    // Live clock
    property date now: new Date()
    Timer {
        interval: 30000
        running: true
        repeat: true
        onTriggered: root.now = new Date()
    }

    // Calendar state
    property var eventsByDate: ({})
    property string calendarLastSync: ""
    property bool hoverOpen: false
    property bool pinnedOpen: false
    readonly property bool isOpen: hoverOpen || pinnedOpen

    property int calViewYear: new Date().getFullYear()
    property int calViewMonth: new Date().getMonth()
    property string calSelectedDate: Qt.formatDate(new Date(), "yyyy-MM-dd")

    function pad2(n) { return (n < 10 ? "0" : "") + n; }

    function dateKey(y, m, d) {
        return y + "-" + pad2(m + 1) + "-" + pad2(d);
    }

    function eventsForDate(key) {
        return eventsByDate[key] ?? [];
    }

    function shiftCalMonth(delta) {
        let m = calViewMonth + delta;
        let y = calViewYear;
        while (m < 0) { m += 12; y -= 1; }
        while (m > 11) { m -= 12; y += 1; }
        calViewMonth = m;
        calViewYear = y;
    }

    function shiftCalDay(delta) {
        const parts = (calSelectedDate || "").split("-");
        const d = parts.length === 3
            ? new Date(parseInt(parts[0]), parseInt(parts[1]) - 1, parseInt(parts[2]))
            : new Date();
        d.setDate(d.getDate() + delta);
        calViewYear = d.getFullYear();
        calViewMonth = d.getMonth();
        calSelectedDate = Qt.formatDate(d, "yyyy-MM-dd");
    }

    function jumpCalToday() {
        const d = new Date();
        calViewYear = d.getFullYear();
        calViewMonth = d.getMonth();
        calSelectedDate = Qt.formatDate(d, "yyyy-MM-dd");
    }

    function calMonthLabel() {
        const names = ["January", "February", "March", "April", "May", "June",
                       "July", "August", "September", "October", "November", "December"];
        return names[calViewMonth] + " " + calViewYear;
    }

    function calGridCells() {
        const firstDay = new Date(calViewYear, calViewMonth, 1).getDay();
        const daysInMonth = new Date(calViewYear, calViewMonth + 1, 0).getDate();
        const prevMonthDays = new Date(calViewYear, calViewMonth, 0).getDate();
        const todayStr = Qt.formatDate(root.now, "yyyy-MM-dd");
        const cells = [];

        for (let i = 0; i < 42; i++) {
            const idx = i - firstDay + 1;
            let y = calViewYear, m = calViewMonth, d = idx, inMonth = true;
            if (idx <= 0) {
                inMonth = false;
                m -= 1;
                if (m < 0) { m = 11; y -= 1; }
                d = prevMonthDays + idx;
            } else if (idx > daysInMonth) {
                inMonth = false;
                m += 1;
                if (m > 11) { m = 0; y += 1; }
                d = idx - daysInMonth;
            }
            const k = dateKey(y, m, d);
            cells.push({ day: d, key: k, inMonth: inMonth, isToday: k === todayStr });
        }
        return cells;
    }

    function formatSelectedDayLabel() {
        const parts = (calSelectedDate || "").split("-");
        if (parts.length !== 3) return calSelectedDate;
        const d = new Date(parseInt(parts[0]), parseInt(parts[1]) - 1, parseInt(parts[2]));
        const todayStr = Qt.formatDate(root.now, "yyyy-MM-dd");
        const label = Qt.formatDate(d, "ddd d MMM");
        return (calSelectedDate === todayStr) ? ("Today · " + label) : label;
    }

    function parseMinutes(hhmm) {
        if (!hhmm || typeof hhmm !== "string") return -1;
        const p = hhmm.split(":");
        if (p.length < 2) return -1;
        const h = parseInt(p[0], 10);
        const m = parseInt(p[1], 10);
        if (isNaN(h) || isNaN(m)) return -1;
        return Math.max(0, Math.min(1440, h * 60 + m));
    }

    function eventEndMinutes(ev, clampToDay, minDur) {
        const s = parseMinutes(ev?.startTime);
        if (s < 0) return -1;
        const rawE = ev?.endTime ? parseMinutes(ev.endTime) : -1;
        let e = (rawE >= 0) ? (rawE <= s ? rawE + 1440 : rawE) : (s + 45);
        if (minDur > 0) e = Math.max(s + minDur, e);
        return clampToDay ? Math.min(1440, e) : e;
    }

    function fmtMin(m) {
        const h = Math.floor(m / 60);
        const mm = m % 60;
        return pad2(h) + ":" + pad2(mm);
    }

    function fmtDur(mins) {
        const h = Math.floor(mins / 60);
        const m = mins % 60;
        if (h > 0 && m > 0) return h + "h " + m + "m";
        if (h > 0) return h + "h";
        return m + "m";
    }

    function eventCategoryColor(ev) {
        const s = String(ev?.summary || "").toLowerCase();
        if (/\b(code|coding|dev|work|study|college|project|class|lab|lecture|hw|assignment)\b/.test(s)) return "#3b82f6";
        if (/\b(breakfast|lunch|dinner|meal|food|eat|fresh|coffee|tea|snack|break)\b/.test(s)) return "#f59e0b";
        if (/\b(gym|workout|walk|run|exercise|yoga|health|sleep|rest)\b/.test(s)) return "#10b981";
        if (/\b(meet|meeting|call|sync|interview|exam|quiz|test|deadline)\b/.test(s)) return "#ec4899";
        return root.accentColor;
    }

    function applyPalette(raw) {
        try {
            const p = JSON.parse(raw);
            if (p.theme) root.themeMode = p.theme;
            if (p.accent) root.accentColor = p.accent;
            if (p.bgHex) root.bgBaseColor = p.bgHex;
            if (p.bgCardHex) root.cardBaseColor = p.bgCardHex;
        } catch (e) {}
    }

    function applyCalendarCache(raw) {
        try {
            const d = JSON.parse(raw);
            const map = {};
            const list = Array.isArray(d.events) ? d.events : [];
            for (let i = 0; i < list.length; i++) {
                const ev = list[i];
                const k = ev.date || "";
                if (!k) continue;
                if (!map[k]) map[k] = [];
                map[k].push(ev);
            }
            root.eventsByDate = map;
            root.calendarLastSync = d.updated || "";
        } catch (e) {}
    }

    property var checkedEvents: ({})

    function eventCheckKey(ev) {
        return (ev.date || "") + "|" + (ev.startTime || "") + "|" + (ev.summary || "");
    }

    function isEventChecked(ev) {
        return root.checkedEvents[eventCheckKey(ev)] === true;
    }

    function toggleEventCheck(ev) {
        const k = eventCheckKey(ev);
        const next = Object.assign({}, root.checkedEvents);
        if (next[k]) {
            delete next[k];
        } else {
            next[k] = true;
        }
        root.checkedEvents = next;
        checksFile.setText(JSON.stringify(next));
    }

    function checkedCountForSelected() {
        const list = root.eventsByDate[root.calSelectedDate] ?? [];
        let c = 0;
        for (let i = 0; i < list.length; i++) {
            if (isEventChecked(list[i])) c++;
        }
        return c;
    }

    FileView {
        id: checksFile
        path: Quickshell.statePath("calendar-checks.json")
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (parsed && typeof parsed === "object") root.checkedEvents = parsed;
            } catch (e) {}
        }
    }

    FileView {
        id: paletteFile
        path: Quickshell.env("HOME") + "/.cache/quickshell_palette.json"
        watchChanges: true
        onLoaded: root.applyPalette(text())
        onFileChanged: reload()
    }

    FileView {
        id: calCacheFile
        path: Quickshell.env("HOME") + "/.local/state/quickshell/by-shell/4733373e9f543f882dad84384f63887a/calendar-cache.json"
        watchChanges: true
        onLoaded: root.applyCalendarCache(text())
        onFileChanged: reload()
    }

    Timer {
        id: openDelay
        interval: 90
        repeat: false
        onTriggered: root.hoverOpen = true
    }

    Timer {
        id: closeDelay
        interval: 260
        repeat: false
        onTriggered: root.hoverOpen = false
    }

    IpcHandler {
        target: "calendarNotch"
        function toggle(): void {
            if (root.pinnedOpen) {
                root.pinnedOpen = false;
                root.hoverOpen = false;
            } else {
                root.pinnedOpen = true;
            }
        }
        function open(): void { root.pinnedOpen = true; }
        function close(): void { root.pinnedOpen = false; root.hoverOpen = false; }
        function today(): void { root.jumpCalToday(); root.pinnedOpen = true; }
    }

    PanelWindow {
        id: win
        anchors {
            right: true
            top: true
            bottom: true
        }
        implicitWidth: 400
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "calendar-notch"
        WlrLayershell.keyboardFocus: root.pinnedOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        // Keep input mask tight to either the slim right-edge pill or the open panel
        mask: Region {
            item: notchMaskItem
        }

        Item {
            id: notchMaskItem
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: notchContainer.width
            height: notchContainer.height
        }

        // Right-edge notch container (invisible hover trigger when collapsed, intense fade in/out)
        Rectangle {
            id: notchContainer
            property real fadeProgress: root.isOpen ? 1.0 : 0.0
            Behavior on fadeProgress { NumberAnimation { duration: 480; easing.type: Easing.InOutCubic } }

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: (root.isOpen || fadeProgress > 0.01) ? 380 : 10
            height: (root.isOpen || fadeProgress > 0.01) ? Math.min(win.height - 40, Math.max(180, bodyCol.implicitHeight + 24)) : 128
            radius: root.isNeoLight ? 0 : 14
            topRightRadius: 0
            bottomRightRadius: 0
            color: (root.isOpen || fadeProgress > 0.01) ? root.bgColor : "transparent"
            border.width: (root.isOpen || fadeProgress > 0.01) ? (root.isNeoLight ? 2 : 1) : 0
            border.color: root.borderColor
            opacity: (root.isOpen || fadeProgress > 0.01) ? fadeProgress : 1.0
            scale: (root.isOpen || fadeProgress > 0.01) ? (0.86 + 0.14 * fadeProgress) : 1.0
            transformOrigin: Item.Right
            transform: Translate { x: (notchContainer.fadeProgress > 0.01) ? (1.0 - notchContainer.fadeProgress) * 32 : 0 }
            clip: true

            HoverHandler {
                id: edgeHover
                onHoveredChanged: {
                    if (hovered) {
                        closeDelay.stop();
                        openDelay.restart();
                    } else {
                        openDelay.stop();
                        closeDelay.restart();
                    }
                }
            }

            // Expanded Calendar + Timeline + Events panel
            ColumnLayout {
                id: bodyCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 8
                visible: root.isOpen || notchContainer.width > 40
                opacity: root.isOpen ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.InOutQuad } }

                Keys.onEscapePressed: {
                    root.pinnedOpen = false;
                    root.hoverOpen = false;
                }

                // Header bar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    Rectangle {
                        width: 24; height: 24; radius: root.isNeoLight ? 0 : 6
                        color: prevMHov.hovered ? root.surfaceHover : root.surfaceCard
                        border.width: root.isNeoLight ? 1 : 0; border.color: root.borderColor
                        Text { anchors.centerIn: parent; text: "‹"; font.family: root.monoFont; font.pixelSize: 13; font.bold: true; color: root.textPrimary }
                        HoverHandler { id: prevMHov }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.shiftCalDay(-1) }
                    }

                    Text {
                        text: root.formatSelectedDayLabel()
                        font.family: root.uiFont
                        font.pixelSize: 12
                        font.bold: true
                        color: root.textPrimary
                    }

                    Rectangle {
                        width: 24; height: 24; radius: root.isNeoLight ? 0 : 6
                        color: nextMHov.hovered ? root.surfaceHover : root.surfaceCard
                        border.width: root.isNeoLight ? 1 : 0; border.color: root.borderColor
                        Text { anchors.centerIn: parent; text: "›"; font.family: root.monoFont; font.pixelSize: 13; font.bold: true; color: root.textPrimary }
                        HoverHandler { id: nextMHov }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.shiftCalDay(1) }
                    }

                    Rectangle {
                        implicitWidth: 44; implicitHeight: 22; radius: root.isNeoLight ? 0 : 6
                        color: todayHov.hovered ? root.surfaceHover : root.surfaceCard
                        border.width: root.isNeoLight ? 1 : 0; border.color: root.borderColor
                        Text { anchors.centerIn: parent; text: "Today"; font.family: root.uiFont; font.pixelSize: 9; font.bold: true; color: (root.isNeoLight || root.isNeutralism) ? "#111111" : root.accentColor }
                        HoverHandler { id: todayHov }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.jumpCalToday() }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        implicitWidth: 54; implicitHeight: 22; radius: root.isNeoLight ? 0 : 6
                        color: potdHov.hovered ? root.surfaceHover : root.surfaceCard
                        border.width: root.isNeoLight ? 1 : 0; border.color: root.borderColor
                        Row {
                            anchors.centerIn: parent
                            spacing: 3
                            Image {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 13
                                height: 13
                                source: "file:///usr/share/icons/hicolor/64x64/apps/obsidian.png"
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "POTD"
                                font.family: root.uiFont
                                font.pixelSize: 9
                                font.bold: true
                                color: root.textPrimary
                            }
                        }
                        HoverHandler { id: potdHov }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Quickshell.execDetached([
                                    "python3", "-c",
                                    "import pathlib, datetime, urllib.parse, subprocess; " +
                                    "vault = pathlib.Path.home() / 'Documents/POTD'; " +
                                    "qdir = vault / '+/DSA/Questions'; " +
                                    "today = datetime.date.today().isoformat(); " +
                                    "files = sorted(qdir.glob('*.md'), key=lambda p: p.stat().st_mtime, reverse=True) if qdir.exists() else []; " +
                                    "target = next((p for p in files if f'date: {today}' in p.read_text(errors='ignore')[:800] and 'potd: true' in p.read_text(errors='ignore')[:800]), None) or next((p for p in files if f'date: {today}' in p.read_text(errors='ignore')[:800]), None); " +
                                    "rel = str(target.relative_to(vault)) if target else 'DSA.base'; " +
                                    "subprocess.Popen(['xdg-open', 'obsidian://open?vault=POTD&file=' + urllib.parse.quote(rel)])"
                                ]);
                                root.pinnedOpen = false;
                                root.hoverOpen = false;
                            }
                        }
                    }

                    Rectangle {
                        implicitWidth: 24; implicitHeight: 22; radius: root.isNeoLight ? 0 : 6
                        color: root.pinnedOpen ? root.accentColor : root.surfaceCard
                        border.width: root.isNeoLight ? 1 : 0; border.color: root.borderColor
                        Text {
                            anchors.centerIn: parent
                            text: root.pinnedOpen ? "×" : "📌"
                            font.family: root.monoFont
                            font.pixelSize: 10
                            font.bold: true
                            color: root.pinnedOpen ? root.textOnAccent : root.textPrimary
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.pinnedOpen) {
                                    root.pinnedOpen = false;
                                    root.hoverOpen = false;
                                } else {
                                    root.pinnedOpen = true;
                                }
                            }
                        }
                    }
                }

                // Dropping Next / Active Event Countdown Bar
                Rectangle {
                    id: nextEvDropBar
                    readonly property var nextEvObj: {
                        const todayKey = Qt.formatDate(root.now, "yyyy-MM-dd");
                        const list = root.eventsForDate(todayKey);
                        const nowMin = root.now.getHours() * 60 + root.now.getMinutes();
                        for (let i = 0; i < list.length; i++) {
                            const ev = list[i];
                            if (ev.allDay) continue;
                            const s = root.parseMinutes(ev.startTime);
                            const e = root.eventEndMinutes(ev, false, 0);
                            if (s <= nowMin && e >= nowMin) {
                                const total = Math.max(1, e - s);
                                const progress = Math.max(0, Math.min(1, (nowMin - s) / total));
                                return { active: true, ev: ev, badge: "NOW", countdown: root.fmtDur(Math.max(1, e - nowMin)) + " left", progress: progress, color: root.eventCategoryColor(ev) };
                            }
                            if (s > nowMin) {
                                const wait = s - nowMin;
                                const progress = Math.max(0.06, Math.min(1, 1.0 - (wait / 360.0)));
                                return { active: false, ev: ev, badge: "NEXT", countdown: "in " + root.fmtDur(wait), progress: progress, color: root.eventCategoryColor(ev) };
                            }
                        }
                        return null;
                    }
                    readonly property bool hasNext: nextEvObj !== null
                    readonly property color barAccent: hasNext ? nextEvObj.color : root.accentColor
                    readonly property color onBarAccent: ((barAccent.r * 0.299 + barAccent.g * 0.587 + barAccent.b * 0.114) > 0.58) ? "#111111" : "#ffffff"

                    Layout.fillWidth: true
                    Layout.preferredHeight: (root.isOpen && hasNext) ? 36 : 0
                    opacity: (root.isOpen && hasNext) ? 1.0 : 0.0
                    visible: opacity > 0.01 || height > 1
                    radius: root.isNeoLight ? 0 : 8
                    color: Qt.rgba(barAccent.r, barAccent.g, barAccent.b, root.isNeoLight ? 0.14 : 0.16)
                    border.width: root.cardBorderWidth
                    border.color: root.borderColor
                    clip: true

                    Behavior on Layout.preferredHeight { SpringAnimation { spring: 4.2; damping: 0.55; epsilon: 0.5 } }
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutQuad } }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        anchors.topMargin: 5
                        anchors.bottomMargin: 4
                        spacing: 3
                        visible: nextEvDropBar.hasNext

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                implicitWidth: nextBadgeTxt.implicitWidth + 8
                                implicitHeight: 15
                                radius: root.isNeoLight ? 0 : 4
                                color: nextEvDropBar.barAccent
                                border.width: root.isNeoLight ? 1 : 0; border.color: "#000000"
                                Text {
                                    id: nextBadgeTxt
                                    anchors.centerIn: parent
                                    text: nextEvDropBar.nextEvObj ? nextEvDropBar.nextEvObj.badge : ""
                                    font.family: root.monoFont
                                    font.pixelSize: 8
                                    font.bold: true
                                    color: nextEvDropBar.onBarAccent
                                }
                            }

                            Text {
                                text: nextEvDropBar.nextEvObj ? (nextEvDropBar.nextEvObj.ev.summary || "Event") : ""
                                font.family: root.uiFont
                                font.pixelSize: 10
                                font.bold: true
                                color: root.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: nextEvDropBar.nextEvObj ? nextEvDropBar.nextEvObj.countdown : ""
                                font.family: root.monoFont
                                font.pixelSize: 9
                                font.bold: true
                                color: (root.isNeoLight || root.isNeutralism) ? "#111111" : nextEvDropBar.barAccent
                            }
                        }

                        // Countdown / progress bar
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 4
                            radius: root.isNeoLight ? 0 : 2
                            color: root.isNeoLight ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.14)
                            Rectangle {
                                width: parent.width * (nextEvDropBar.nextEvObj ? nextEvDropBar.nextEvObj.progress : 0)
                                height: parent.height
                                radius: root.isNeoLight ? 0 : 2
                                color: nextEvDropBar.barAccent
                                Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutQuad } }
                            }
                        }
                    }
                }

                // Events header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        text: "Events"
                        font.family: root.uiFont
                        font.pixelSize: 11
                        font.bold: true
                        color: root.textPrimary
                        Layout.fillWidth: true
                    }
                    Text {
                        visible: root.calendarLastSync !== ""
                        text: "Synced " + root.calendarLastSync
                        font.family: root.uiFont
                        font.pixelSize: 9
                        color: root.textMuted
                    }
                }

                // Scrollable Selected Day Events
                Flickable {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(320, Math.max(60, rEvCol.implicitHeight + 4))
                    contentHeight: rEvCol.implicitHeight
                    clip: true

                    ColumnLayout {
                        id: rEvCol
                        width: parent.width
                        spacing: 4

                        Text {
                            visible: (root.eventsByDate[root.calSelectedDate]?.length ?? 0) === 0
                            text: "No events scheduled on this day."
                            font.family: root.uiFont
                            font.pixelSize: 10
                            color: root.textMuted
                        }

                        Repeater {
                            model: root.eventsByDate[root.calSelectedDate] ?? []
                            Rectangle {
                                required property var modelData
                                readonly property color evCatColor: root.eventCategoryColor(modelData)

                                Layout.fillWidth: true
                                Layout.preferredHeight: modelData.location ? 38 : 28
                                radius: root.isNeoLight ? 0 : 8
                                border.width: root.cardBorderWidth
                                border.color: root.borderColor
                                color: root.surfaceCard

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 7
                                    anchors.rightMargin: 8
                                    spacing: 7

                                    Rectangle {
                                        width: 4
                                        height: modelData.location ? 20 : 14
                                        radius: root.isNeoLight ? 0 : 2
                                        color: evCatColor
                                    }

                                    Text {
                                        text: modelData.allDay ? "All day" : (modelData.startTime + (modelData.endTime ? "–" + modelData.endTime : ""))
                                        font.family: root.monoFont
                                        font.pixelSize: 9
                                        color: (root.isNeoLight || root.isNeutralism) ? Qt.darker(evCatColor, 2.2) : root.accentColor
                                        Layout.preferredWidth: 64
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        Text {
                                            text: modelData.summary
                                            font.family: root.uiFont
                                            font.pixelSize: 11
                                            font.bold: true
                                            color: root.textPrimary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            visible: (modelData.location || "") !== ""
                                            text: modelData.location || ""
                                            font.family: root.uiFont
                                            font.pixelSize: 9
                                            color: root.textMuted
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
