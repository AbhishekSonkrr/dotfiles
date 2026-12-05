import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Notifications
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower

QtObject {
    id: state

    // Persisted user preferences
    property string fullscreenMode: "reveal" // "reveal" | "hide" | "visible"
    property bool frostedGlass: true
    property bool settingsLoaded: false
    readonly property string settingsPath: Quickshell.statePath("settings.json")

    // Live clock
    property date now: new Date()
    property Timer clockTimer: Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: state.now = new Date()
    }

    // Active tab inside expanded notch: "home" | "apps" | "wifi" | "bt" | "notifs" | "settings"
    property string activeTab: "home"

    // App Launcher (DesktopEntries)
    property string appQuery: ""
    property int appSelectedIndex: 0

    readonly property var allApps: {
        const raw = [...(DesktopEntries.applications?.values ?? [])];
        const list = raw.filter(a => a && !a.noDisplay && (a.name || "") !== "");
        list.sort((a, b) => (a.name || "").localeCompare(b.name || ""));
        return list;
    }

    readonly property var filteredApps: {
        const q = (appQuery || "").trim().toLowerCase();
        if (!q) return allApps;

        const prefixMatches = [];
        const otherMatches = [];
        for (let i = 0; i < allApps.length; i++) {
            const a = allApps[i];
            const name = (a.name || "").toLowerCase();
            const generic = (a.genericName || "").toLowerCase();
            const comment = (a.comment || "").toLowerCase();
            const id = (a.id || "").toLowerCase();
            const keywords = Array.isArray(a.keywords) ? a.keywords.join(" ").toLowerCase() : "";

            if (name.startsWith(q)) {
                prefixMatches.push(a);
            } else if (name.includes(q) || generic.includes(q) || comment.includes(q) || id.includes(q) || keywords.includes(q)) {
                otherMatches.push(a);
            }
        }
        return prefixMatches.concat(otherMatches);
    }

    onAppQueryChanged: appSelectedIndex = 0

    function launchApp(app) {
        if (!app) return;
        try {
            if (app.runInTerminal && app.command && app.command.length > 0) {
                Quickshell.execDetached(["kitty", "-e"].concat([...app.command]));
            } else {
                app.execute();
            }
        } catch (e) {
            try { app.execute(); } catch (e2) {}
        }
        appQuery = "";
        appSelectedIndex = 0;
    }

    // Hyprland workspace + fullscreen tracking
    property bool workspaceHudVisible: false
    property bool _workspacePrimed: false
    property bool isFullscreen: false
    readonly property int activeWorkspaceId: Hyprland.focusedMonitor?.activeWorkspace?.id ?? 1
    readonly property var workspaceList: {
        const list = [...(Hyprland.workspaces?.values ?? [])].filter(ws => ws && ws.id > 0);
        list.sort((a, b) => a.id - b.id);
        return list;
    }

    onActiveWorkspaceIdChanged: {
        refreshFullscreen();
        if (!state._workspacePrimed) {
            state._workspacePrimed = true;
            return;
        }
        state.workspaceHudVisible = true;
        wsHudTimer.restart();
    }

    property Timer wsHudTimer: Timer {
        interval: 1400
        repeat: false
        onTriggered: state.workspaceHudVisible = false
    }

    property Process fsProc: Process {
        command: ["sh", "-c", "hyprctl activeworkspace -j 2>/dev/null | grep -q '\"hasfullscreen\": true' && echo 1 || echo 0"]
        stdout: StdioCollector {
            onStreamFinished: state.isFullscreen = (text.trim() === "1")
        }
    }

    function refreshFullscreen() {
        if (!fsProc.running) fsProc.running = true;
    }

    property Connections hyprEvents: Connections {
        target: Hyprland
        function onRawEvent(ev) {
            const n = ev.name || "";
            if (n === "fullscreen" || n === "workspace" || n === "focusedmon" || n === "activewindow" || n === "closewindow") {
                state.refreshFullscreen();
            }
        }
    }

    // Notifications (built-in Wayland org.freedesktop.Notifications daemon)
    property bool dnd: false
    property var activePopup: null
    property var notifHistory: []

    property Timer notifTimer: Timer {
        interval: 5000
        repeat: false
        onTriggered: state.activePopup = null
    }

    function dismissPopup() {
        if (activePopup) {
            try { activePopup.dismiss(); } catch (e) {}
            activePopup = null;
        }
        notifTimer.stop();
    }

    function clearHistory() {
        notifHistory = [];
        activePopup = null;
    }

    property NotificationServer notifServer: NotificationServer {
        keepOnReload: true
        bodySupported: true
        actionsSupported: true
        imageSupported: true

        onNotification: function(n) {
            n.tracked = true;
            const entry = {
                id: n.id,
                appName: n.appName || "Notification",
                summary: n.summary || "",
                body: n.body || "",
                timeStr: Qt.formatTime(new Date(), "HH:mm"),
                urgency: n.urgency,
                actions: n.actions || [],
                raw: n
            };
            state.notifHistory = [entry].concat(state.notifHistory).slice(0, 20);
            const isCritical = n.urgency === NotificationUrgency.Critical;
            if (!state.dnd || isCritical) {
                state.activePopup = entry;
                state.notifTimer.interval = isCritical ? 8000 : 5000;
                state.notifTimer.restart();
            }
        }
    }

    // Audio (PipeWire)
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property string audioDeviceName: sink?.nickname || sink?.description || "Audio"
    property bool _audioPrimed: false

    property PwObjectTracker pwTracker: PwObjectTracker {
        objects: [state.sink]
    }

    property Connections sinkAudioConn: Connections {
        target: state.sink?.audio ?? null
        ignoreUnknownSignals: true
        function onVolumeChanged() { state.triggerOsd("volume"); }
        function onMutedChanged() { state.triggerOsd("volume"); }
    }

    function toggleMute() {
        if (sink?.audio) sink.audio.muted = !sink.audio.muted;
    }

    function setVolume(val) {
        if (sink?.audio) sink.audio.volume = Math.max(0, Math.min(1.0, val));
    }

    // Brightness (sysfs + brightnessctl)
    property string backlightDir: ""
    property int brightnessMax: 100
    property real brightness: 0.5
    property bool _brightnessPrimed: false

    property Process blProbe: Process {
        running: true
        command: ["sh", "-c", "for d in /sys/class/backlight/*; do [ -r \"$d/brightness\" ] && [ -r \"$d/max_brightness\" ] && { echo \"$d\"; cat \"$d/max_brightness\"; cat \"$d/brightness\"; break; }; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                if (lines.length >= 3 && lines[0]) {
                    state.backlightDir = lines[0];
                    state.brightnessMax = Math.max(1, parseInt(lines[1]) || 100);
                    state.brightness = Math.max(0, Math.min(1, (parseInt(lines[2]) || 0) / state.brightnessMax));
                    state._brightnessPrimed = true;
                }
            }
        }
    }

    property Process blPoll: Process {
        command: state.backlightDir ? ["cat", state.backlightDir + "/brightness"] : ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!state.backlightDir) return;
                const raw = parseInt(text.trim());
                if (isNaN(raw)) return;
                const next = Math.max(0, Math.min(1, raw / state.brightnessMax));
                if (Math.abs(next - state.brightness) > 0.005) {
                    state.brightness = next;
                    if (state._brightnessPrimed) state.triggerOsd("brightness");
                }
            }
        }
    }

    property Timer blTimer: Timer {
        interval: 350
        running: state.backlightDir !== ""
        repeat: true
        onTriggered: { if (!state.blPoll.running) state.blPoll.running = true; }
    }

    function setBrightness(val) {
        const pct = Math.max(1, Math.min(100, Math.round(val * 100)));
        brightness = pct / 100.0;
        Quickshell.execDetached(["brightnessctl", "-q", "set", pct + "%"]);
    }

    // OSD overlay state inside notch
    property bool osdVisible: false
    property string osdKind: "volume" // "volume" | "brightness"
    property Timer osdTimer: Timer {
        interval: 1800
        repeat: false
        onTriggered: state.osdVisible = false
    }

    function triggerOsd(kind) {
        if (kind === "volume" && !state._audioPrimed) {
            state._audioPrimed = true;
            return;
        }
        state.osdKind = kind;
        state.osdVisible = true;
        state.osdTimer.restart();
    }

    // Media (MPRIS)
    readonly property var players: Mpris.players?.values ?? []
    readonly property var activePlayer: {
        for (let i = 0; i < players.length; i++) {
            if (players[i]?.playbackState === MprisPlaybackState.Playing) return players[i];
        }
        return players.length > 0 ? players[0] : null;
    }
    readonly property bool isPlaying: activePlayer?.playbackState === MprisPlaybackState.Playing
    property Timer mprisPosTimer: Timer {
        interval: 1000
        running: state.isPlaying
        repeat: true
        onTriggered: state.activePlayer?.positionChanged()
    }

    // Battery (UPower)
    readonly property var batteryDev: UPower.displayDevice
    readonly property bool batteryAvailable: batteryDev !== null && batteryDev.type === UPowerDevice.Battery
    readonly property int batteryPct: batteryAvailable ? Math.round(batteryDev.percentage * 100) : 0
    readonly property bool batteryCharging: batteryAvailable && batteryDev.state === UPowerDevice.Charging
    readonly property bool batteryPlugged: batteryAvailable && (batteryDev.state === UPowerDevice.Charging || batteryDev.state === UPowerDevice.FullyCharged)

    // Wi-Fi (NetworkManager via nmcli)
    property bool wifiEnabled: true
    property string wifiSsid: ""
    property int wifiSignal: 0
    property var wifiNetworks: []

    property Process wifiRadioProc: Process {
        command: ["nmcli", "-t", "-f", "WIFI", "general"]
        stdout: StdioCollector {
            onStreamFinished: state.wifiEnabled = (text.trim().toLowerCase() === "enabled")
        }
    }

    property Process wifiListProc: Process {
        command: ["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const seen = {};
                const list = [];
                let activeSsid = "";
                let activeSig = 0;
                const lines = text.trim().split("\n");
                for (let i = 0; i < lines.length; i++) {
                    if (!lines[i]) continue;
                    const parts = lines[i].split(":");
                    if (parts.length < 3) continue;
                    const inUse = parts[0] === "*";
                    const ssid = parts[1];
                    const sig = parseInt(parts[2]) || 0;
                    const sec = parts[3] || "";
                    if (!ssid || seen[ssid]) continue;
                    seen[ssid] = true;
                    if (inUse) { activeSsid = ssid; activeSig = sig; }
                    list.push({ inUse, ssid, signal: sig, secured: sec !== "" && sec !== "--" });
                }
                list.sort((a, b) => (a.inUse === b.inUse ? b.signal - a.signal : (a.inUse ? -1 : 1)));
                state.wifiSsid = activeSsid;
                state.wifiSignal = activeSig;
                state.wifiNetworks = list.slice(0, 12);
            }
        }
    }

    function refreshWifi() {
        if (!wifiRadioProc.running) wifiRadioProc.running = true;
        if (!wifiListProc.running) wifiListProc.running = true;
    }

    function toggleWifi() {
        const next = state.wifiEnabled ? "off" : "on";
        state.wifiEnabled = !state.wifiEnabled;
        Quickshell.execDetached(["nmcli", "radio", "wifi", next]);
        wifiRefreshDelay.restart();
    }

    function connectWifi(ssid) {
        Quickshell.execDetached(["nmcli", "dev", "wifi", "connect", ssid]);
        wifiRefreshDelay.restart();
    }

    property Timer wifiRefreshDelay: Timer {
        interval: 1500
        repeat: false
        onTriggered: state.refreshWifi()
    }

    property Timer wifiPollTimer: Timer {
        interval: 10000
        running: true
        repeat: true
        onTriggered: state.refreshWifi()
    }

    // Bluetooth (Quickshell.Bluetooth / BlueZ)
    readonly property var btAdapter: Bluetooth.defaultAdapter
    readonly property bool btEnabled: btAdapter?.enabled ?? false
    readonly property var btDevices: {
        const list = [...(Bluetooth.devices?.values ?? [])];
        list.sort((a, b) => {
            if (a.connected !== b.connected) return a.connected ? -1 : 1;
            if (a.paired !== b.paired) return a.paired ? -1 : 1;
            return (a.name || "").localeCompare(b.name || "");
        });
        return list;
    }
    readonly property int btConnectedCount: btDevices.filter(d => d.connected).length

    function toggleBt() {
        if (btAdapter) btAdapter.enabled = !btAdapter.enabled;
    }

    // Google Calendar (.ics) integration
    property string calendarIcsUrl: ""
    property var calendarEvents: []
    property var eventsByDate: ({})
    property bool calendarSyncing: false
    property string calendarError: ""
    property string calendarLastSync: ""
    readonly property string calendarCachePath: Quickshell.statePath("calendar-cache.json")

    function rebuildCalendarIndex(list) {
        const idx = {};
        const arr = Array.isArray(list) ? list : [];
        for (let i = 0; i < arr.length; i++) {
            const ev = arr[i];
            if (!ev || !ev.date) continue;
            if (!idx[ev.date]) idx[ev.date] = [];
            idx[ev.date].push(ev);
        }
        calendarEvents = arr;
        eventsByDate = idx;
    }

    function eventsForDate(dateKey) {
        return eventsByDate[dateKey] || [];
    }

    property FileView calendarCacheFile: FileView {
        path: state.calendarCachePath
        onLoaded: {
            try {
                const c = JSON.parse(text());
                if (Array.isArray(c.events)) state.rebuildCalendarIndex(c.events);
                if (c.updated) state.calendarLastSync = c.updated;
            } catch (e) {}
        }
    }

    property Process calSyncProc: Process {
        command: ["python3", Quickshell.shellDir + "/gcal_sync.py", state.calendarIcsUrl]
        stdout: StdioCollector {
            onStreamFinished: {
                state.calendarSyncing = false;
                try {
                    const res = JSON.parse(text);
                    if (Array.isArray(res.events) && (res.ok || res.events.length > 0)) {
                        state.rebuildCalendarIndex(res.events);
                        state.calendarLastSync = res.updated || Qt.formatTime(new Date(), "HH:mm");
                        state.calendarCacheFile.setText(JSON.stringify({
                            updated: state.calendarLastSync,
                            events: res.events
                        }));
                    }
                    state.calendarError = res.error || "";
                } catch (e) {
                    state.calendarError = "Failed to parse calendar response";
                }
            }
        }
    }

    function syncCalendar() {
        const clean = (calendarIcsUrl || "").trim();
        if (!clean) {
            calendarError = "";
            rebuildCalendarIndex([]);
            return;
        }
        if (calSyncProc.running) return;
        calendarError = "";
        calendarSyncing = true;
        calSyncProc.running = true;
    }

    function setCalendarUrl(url) {
        calendarIcsUrl = (url || "").trim();
        saveSettings();
        if (!calendarIcsUrl) {
            calendarError = "";
            calendarLastSync = "";
            rebuildCalendarIndex([]);
            calendarCacheFile.setText(JSON.stringify({ updated: "", events: [] }));
        } else {
            syncCalendar();
        }
    }

    property Timer calPollTimer: Timer {
        interval: 900000 // 15 minutes
        running: state.calendarIcsUrl.trim() !== ""
        repeat: true
        onTriggered: state.syncCalendar()
    }

    // Settings persistence
    property FileView settingsFile: FileView {
        path: state.settingsPath
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (d.fullscreenMode === "reveal" || d.fullscreenMode === "hide" || d.fullscreenMode === "visible")
                    state.fullscreenMode = d.fullscreenMode;
                state.frostedGlass = d.frostedGlass === true;
                if (typeof d.calendarIcsUrl === "string")
                    state.calendarIcsUrl = d.calendarIcsUrl;
            } catch (e) {}
            state.settingsLoaded = true;
            if (state.calendarIcsUrl.trim() !== "") state.syncCalendar();
        }
        onLoadFailed: state.settingsLoaded = true
    }

    function saveSettings() {
        if (!settingsLoaded) return;
        settingsFile.setText(JSON.stringify({
            fullscreenMode: fullscreenMode,
            frostedGlass: frostedGlass,
            calendarIcsUrl: calendarIcsUrl
        }, null, 2) + "\n");
    }

    function setFullscreenMode(mode) {
        fullscreenMode = mode;
        saveSettings();
    }

    function setFrostedGlass(enabled) {
        frostedGlass = enabled;
        saveSettings();
    }

    // Clipboard History (Quickshell.clipboardText)
    property var clipboardHistory: []
    property string clipboardQuery: ""
    property int clipboardSelectedIndex: 0
    readonly property string clipboardPath: Quickshell.statePath("clipboard.json")

    readonly property var filteredClipboard: {
        const q = (clipboardQuery || "").trim().toLowerCase();
        if (!q) return clipboardHistory;
        return clipboardHistory.filter(item => (item.text || "").toLowerCase().includes(q));
    }

    onClipboardQueryChanged: clipboardSelectedIndex = 0

    property FileView clipboardFile: FileView {
        path: state.clipboardPath
        onLoaded: {
            try {
                const arr = JSON.parse(text());
                if (Array.isArray(arr)) state.clipboardHistory = arr.slice(0, 40);
            } catch (e) {}
        }
    }

    function saveClipboard() {
        clipboardFile.setText(JSON.stringify(clipboardHistory) + "\n");
    }

    function sortAndCapClipboard(list) {
        const pinned = list.filter(i => i.pinned);
        const unpinned = list.filter(i => !i.pinned);
        return pinned.concat(unpinned).slice(0, 40);
    }

    function recordClipboard(txt) {
        if (!txt || txt.trim() === "") return;
        const nowStr = Qt.formatTime(new Date(), "HH:mm");
        let wasPinned = false;
        const rest = [];
        for (let i = 0; i < clipboardHistory.length; i++) {
            const it = clipboardHistory[i];
            if (it.text === txt) {
                wasPinned = it.pinned === true;
            } else {
                rest.push(it);
            }
        }
        const entry = { text: txt, timeStr: nowStr, pinned: wasPinned };
        clipboardHistory = sortAndCapClipboard([entry].concat(rest));
        saveClipboard();
    }

    function copyFromHistory(txt) {
        if (!txt) return;
        Quickshell.clipboardText = txt;
        recordClipboard(txt);
    }

    function togglePinClipboard(txt) {
        const next = [];
        for (let i = 0; i < clipboardHistory.length; i++) {
            const it = clipboardHistory[i];
            if (it.text === txt) {
                next.push({ text: it.text, timeStr: it.timeStr, pinned: !it.pinned });
            } else {
                next.push(it);
            }
        }
        clipboardHistory = sortAndCapClipboard(next);
        saveClipboard();
    }

    function removeClipboardItem(txt) {
        clipboardHistory = clipboardHistory.filter(it => it.text !== txt);
        saveClipboard();
    }

    function clearClipboard() {
        clipboardHistory = clipboardHistory.filter(it => it.pinned === true);
        saveClipboard();
    }

    property Connections clipConn: Connections {
        target: Quickshell
        function onClipboardTextChanged() {
            state.recordClipboard(Quickshell.clipboardText);
        }
    }

    // Dynamic wallpaper-driven accent & dark tint
    property string accentColor: "#74c69d"
    property real accentR: 0.45
    property real accentG: 0.78
    property real accentB: 0.62
    property real bgTintR: 0.025
    property real bgTintG: 0.04
    property real bgTintB: 0.035

    property FileView wallpaperWatchFile: FileView {
        path: "/home/bankai/.config/quickshell/wallpaper/shell.qml"
        watchChanges: true
        onFileChanged: {
            reload();
            state.syncTheme();
        }
    }

    property Process themeSyncProc: Process {
        command: ["python3", Quickshell.shellDir + "/theme_sync.py", "--apply"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const p = JSON.parse(text);
                    if (p.accent) state.accentColor = p.accent;
                    if (Array.isArray(p.accentRgb) && p.accentRgb.length === 3) {
                        state.accentR = p.accentRgb[0] / 255.0;
                        state.accentG = p.accentRgb[1] / 255.0;
                        state.accentB = p.accentRgb[2] / 255.0;
                    }
                    if (Array.isArray(p.bgRgb) && p.bgRgb.length === 3) {
                        state.bgTintR = p.bgRgb[0] / 255.0;
                        state.bgTintG = p.bgRgb[1] / 255.0;
                        state.bgTintB = p.bgRgb[2] / 255.0;
                    }
                } catch (e) {}
            }
        }
    }

    function syncTheme() {
        if (!themeSyncProc.running) themeSyncProc.running = true;
    }

    Component.onCompleted: {
        refreshWifi();
        refreshFullscreen();
        calendarCacheFile.reload();
        clipboardFile.reload();
        settingsFile.reload();
        syncTheme();
        // Prime audio flag after initial binding settle
        audioPrimeTimer.start();
    }

    property Timer audioPrimeTimer: Timer {
        interval: 800
        repeat: false
        onTriggered: state._audioPrimed = true
    }
}
