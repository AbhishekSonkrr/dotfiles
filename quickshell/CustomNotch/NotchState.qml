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
    property bool showPowerUsage: true
    property string themeMode: "dark-frost" // "dark-frost" | "neobrutalism-light"
    readonly property bool isNeoLight: themeMode === "neobrutalism-light"
    property bool settingsLoaded: false
    property bool locked: false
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
    property bool notifHoverPaused: false

    property Timer notifTimer: Timer {
        interval: 5000
        repeat: false
        onTriggered: {
            if (state.notifHoverPaused) {
                state.notifTimer.restart();
            } else {
                state.activePopup = null;
            }
        }
    }

    function dismissPopup() {
        if (activePopup) {
            try {
                if (activePopup.raw && typeof activePopup.raw.dismiss === "function") {
                    activePopup.raw.dismiss();
                }
            } catch (e) {}
            activePopup = null;
        }
        notifTimer.stop();
    }

    property var _pendingDismissRaw: null
    property Timer _delayedDismissTimer: Timer {
        interval: 220
        repeat: false
        onTriggered: {
            if (state._pendingDismissRaw) {
                try { state._pendingDismissRaw.dismiss(); } catch (e) {}
                state._pendingDismissRaw = null;
            }
        }
    }

    function invokeNotifAction(entry, action) {
        if (action) {
            try { action.invoke(); } catch (e) {}
        }
        // Focus matching app window in Hyprland if the action opens/brings up the app
        const app = (entry?.appName || "").trim();
        if (app !== "") {
            const safe = app.replace(/["\\]/g, "");
            Hyprland.dispatch('hl.dsp.focus({ class = "' + safe + '" })');
        }
        if (entry && activePopup && entry.id === activePopup.id) {
            activePopup = null;
            notifTimer.stop();
        }
        if (entry?.raw) {
            _pendingDismissRaw = entry.raw;
            _delayedDismissTimer.restart();
        }
    }

    function clearHistory() {
        notifHistory = [];
        activePopup = null;
    }

    function removeHistoryIndices(idxMap) {
        if (!idxMap) return;
        const next = [];
        for (let i = 0; i < notifHistory.length; i++) {
            if (!idxMap[i]) next.push(notifHistory[i]);
        }
        notifHistory = next;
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
                timeStr: Qt.formatTime(new Date(), "h:mm AP"),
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
                    if (state.settingsLoaded && state.batterySaver && state.brightness > 0.35)
                        state.setBrightness(0.35);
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
    readonly property bool isMusicPlaying: {
        if (!isPlaying || !activePlayer) return false;
        const name = ((activePlayer.identity || "") + " " + _playerctlName(activePlayer)).toLowerCase();
        const url = String(activePlayer.metadata?.["xesam:url"] ?? "").toLowerCase();
        const album = String(activePlayer.trackAlbum ?? "").trim();

        // Dedicated music players
        const musicApps = ["spotify", "ncspot", "spotifyd", "mpd", "cmus", "rhythmbox", "audacious", "strawberry", "clementine", "elisa", "lollypop", "amberol", "gapless", "feishin", "musikcube", "ytmusic"];
        for (let i = 0; i < musicApps.length; i++) {
            if (name.includes(musicApps[i])) return true;
        }

        // Audio file extensions
        if (/\.(mp3|flac|ogg|opus|wav|m4a|aac|alac|wma)(\?|$)/.test(url)) return true;

        // Music streaming URLs
        const musicDomains = ["music.youtube.com", "open.spotify.com", "soundcloud.com", "music.apple.com", "bandcamp.com", "tidal.com", "deezer.com", "jiosaavn.com", "gaana.com", "music.amazon."];
        for (let i = 0; i < musicDomains.length; i++) {
            if (url.includes(musicDomains[i])) return true;
        }

        // Explicit video players or video streaming sites -> exclude
        const videoApps = ["mpv", "vlc", "celluloid", "totem", "haruna", "dragon", "kodi", "smplayer"];
        for (let i = 0; i < videoApps.length; i++) {
            if (name.includes(videoApps[i])) return false;
        }
        const videoDomains = ["youtube.com", "youtu.be", "twitch.tv", "netflix.com", "primevideo.com", "hotstar.com", "vimeo.com", "dailymotion.com", "bilibili.com", "crunchyroll.com", "kick.com", "disneyplus.com"];
        for (let i = 0; i < videoDomains.length; i++) {
            if (url.includes(videoDomains[i])) return false;
        }

        // Browser/other fallback: only treat as music if trackAlbum metadata is present
        return album !== "";
    }

    property FileView playingStateFile: FileView {
        path: Quickshell.env("HOME") + "/.cache/quickshell_playing.json"
    }

    function publishPlayingState() {
        if (!playingStateFile.path || playingStateFile.path === "") return;
        playingStateFile.setText(JSON.stringify({
            playing: state.isMusicPlaying,
            player: (state.activePlayer?.identity || state._playerctlName(state.activePlayer) || "").toLowerCase()
        }) + "\n");
    }

    onIsMusicPlayingChanged: publishPlayingState()
    onIsPlayingChanged: publishPlayingState()
    onActivePlayerChanged: publishPlayingState()
    readonly property string activeTrackArt: {
        const p = activePlayer;
        if (!p) return "";
        if ((p.trackArtUrl || "") !== "") return p.trackArtUrl;
        const url = String(p.metadata?.["xesam:url"] ?? "");
        const m = url.match(/(?:youtube\.com\/watch\?[^#]*v=|youtu\.be\/)([A-Za-z0-9_-]{6,})/);
        if (m && m[1]) return "https://i.ytimg.com/vi/" + m[1] + "/hqdefault.jpg";
        return "";
    }

    function _playerctlName(p) {
        if (!p || !p.dbusName) return "";
        return String(p.dbusName).replace(/^org\.mpris\.MediaPlayer2\./, "");
    }

    function playerToggle() {
        const p = activePlayer;
        if (!p) return;
        try {
            p.togglePlaying();
        } catch (e) {
            const name = _playerctlName(p);
            Quickshell.execDetached(name ? ["playerctl", "-p", name, "play-pause"] : ["playerctl", "play-pause"]);
        }
    }

    function playerPrev() {
        const p = activePlayer;
        if (!p) return;
        if (p.canGoPrevious) {
            p.previous();
            fallbackPos = 0;
            fallbackLen = 0;
            ytLenDelay.restart();
        } else {
            const name = _playerctlName(p);
            Quickshell.execDetached(name ? ["playerctl", "-p", name, "position", "10-"] : ["playerctl", "position", "10-"]);
            fallbackPos = Math.max(0, fallbackPos - 10);
        }
    }

    function playerNext() {
        const p = activePlayer;
        if (!p) return;
        if (p.canGoNext) {
            p.next();
            fallbackPos = 0;
            fallbackLen = 0;
            ytLenDelay.restart();
        } else {
            const name = _playerctlName(p);
            Quickshell.execDetached(name ? ["playerctl", "-p", name, "position", "10+"] : ["playerctl", "position", "10+"]);
            fallbackPos += 10;
        }
    }

    function playerSeekTo(targetSec) {
        const p = activePlayer;
        if (!p || !(displayLen > 0)) return;
        const clamped = Math.max(0, Math.min(displayLen, targetSec));
        if (hasRealMediaLen) {
            p.position = clamped;
            return;
        }
        const delta = clamped - displayPos;
        fallbackPos = clamped;
        if (typeof p.seek === "function") {
            try {
                p.seek(delta);
                return;
            } catch (e) {}
        }
        const bus = p.dbusName ? String(p.dbusName) : "";
        const us = Math.round(delta * 1000000);
        if (bus) {
            Quickshell.execDetached([
                "dbus-send", "--type=method_call",
                "--dest=" + bus,
                "/org/mpris/MediaPlayer2",
                "org.mpris.MediaPlayer2.Player.Seek",
                "int64:" + us
            ]);
        } else {
            const name = _playerctlName(p);
            const arg = (delta >= 0 ? delta.toFixed(2) + "+" : Math.abs(delta).toFixed(2) + "-");
            Quickshell.execDetached(name ? ["playerctl", "-p", name, "position", arg] : ["playerctl", "position", arg]);
        }
    }
    property int fallbackPos: 0
    property int fallbackLen: 0
    property color mediaArtAccent: "#448aff"
    property bool hasMediaArtAccent: false
    property string _artColorPending: ""
    property string _artColorLast: ""

    function extractArtAccent() {
        const src = activeTrackArt;
        if (!src) {
            hasMediaArtAccent = false;
            _artColorLast = "";
            return;
        }
        if (src === _artColorLast && hasMediaArtAccent) return;
        if (artColorProc.running) {
            _artColorPending = src;
            return;
        }
        _artColorPending = "";
        _artColorLast = src;
        artColorProc.command = [
            "python3", "-c",
            "import sys,io,urllib.request,colorsys\nfrom PIL import Image\ns=sys.argv[1]\nif s.startswith('file://'): s=urllib.request.unquote(s[7:])\nif s.startswith('http://') or s.startswith('https://'):\n    img=Image.open(io.BytesIO(urllib.request.urlopen(urllib.request.Request(s,headers={'User-Agent':'Mozilla/5.0'}),timeout=4).read()))\nelse:\n    img=Image.open(s)\nimg=img.convert('RGB').resize((24,24))\nbest=None;best_score=-1;rs=gs=bs=n=0\nfor r,g,b in img.getdata():\n    rs+=r;gs+=g;bs+=b;n+=1\n    h,l,sat=colorsys.rgb_to_hls(r/255,g/255,b/255)\n    if 0.16<=l<=0.82:\n        score=sat*(1.0-abs(l-0.5)*0.7)\n        if score>best_score: best_score=score;best=(r,g,b)\nif not best or best_score<0.08: best=(rs//max(1,n),gs//max(1,n),bs//max(1,n))\nh,l,sat=colorsys.rgb_to_hls(best[0]/255,best[1]/255,best[2]/255)\nl=max(0.38,min(0.66,l))\nsat=max(0.45,sat) if sat>0.12 else sat\nr,g,b=colorsys.hls_to_rgb(h,l,sat)\nprint('#%02x%02x%02x'%(int(r*255),int(g*255),int(b*255)))",
            src
        ];
        artColorProc.running = true;
    }

    onActiveTrackArtChanged: extractArtAccent()

    property Process artColorProc: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                const c = text.trim();
                if (/^#[0-9a-fA-F]{6}$/.test(c)) {
                    state.mediaArtAccent = c;
                    state.hasMediaArtAccent = true;
                } else {
                    state.hasMediaArtAccent = false;
                }
                if (state._artColorPending !== "" && state._artColorPending !== state._artColorLast) {
                    state.extractArtAccent();
                }
            }
        }
    }
    readonly property string _currentTrackKey: (activePlayer?.trackTitle ?? "") + "|" + activeTrackArt
    readonly property string _currentTrackUrl: String(activePlayer?.metadata?.["xesam:url"] ?? "")

    readonly property bool hasRealMediaLen: activePlayer !== null && Number(activePlayer.metadata?.["mpris:length"] ?? 0) > 0 && activePlayer.length > 0
    property string _ytFetchedVid: ""
    property string _ytPendingVid: ""

    function checkYtLen() {
        const p = activePlayer;
        if (!p || hasRealMediaLen) return;
        const url = _currentTrackUrl;
        const m = url.match(/(?:v=|youtu\.be\/|\/shorts\/)([A-Za-z0-9_-]{11})/);
        if (m && (url.indexOf("youtube.com/") !== -1 || url.indexOf("youtu.be/") !== -1)) {
            const vid = m[1];
            if (vid === _ytFetchedVid && fallbackLen > 0) return;
            if (ytLenProc.running) {
                _ytPendingVid = vid;
                return;
            }
            _ytPendingVid = "";
            _ytFetchedVid = vid;
            ytLenProc.command = [
                "python3", "-c",
                "import sys,urllib.request,json;b=json.dumps({'videoId':sys.argv[1],'context':{'client':{'clientName':'WEB','clientVersion':'2.20241126.01.00'}}}).encode();req=urllib.request.Request('https://www.youtube.com/youtubei/v1/player',data=b,headers={'Content-Type':'application/json','User-Agent':'Mozilla/5.0'});d=json.loads(urllib.request.urlopen(req,timeout=5).read().decode('utf-8','ignore'));print(d.get('videoDetails',{}).get('lengthSeconds','0'))",
                vid
            ];
            ytLenProc.running = true;
        }
    }

    property Timer ytLenDelay: Timer {
        interval: 600
        repeat: false
        onTriggered: state.checkYtLen()
    }

    on_CurrentTrackKeyChanged: {
        fallbackPos = 0;
        fallbackLen = 0;
        _ytFetchedVid = "";
        ytLenDelay.restart();
    }
    on_CurrentTrackUrlChanged: {
        fallbackPos = 0;
        fallbackLen = 0;
        _ytFetchedVid = "";
        ytLenDelay.restart();
    }

    property Process ytLenProc: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                const n = parseInt(text.trim(), 10);
                state.fallbackLen = (!isNaN(n) && n > 0) ? n : 0;
                if (state._ytPendingVid !== "" && state._ytPendingVid !== state._ytFetchedVid) {
                    state.checkYtLen();
                }
            }
        }
    }

    readonly property real displayPos: activePlayer ? ((activePlayer.position > 0) ? activePlayer.position : fallbackPos) : 0
    readonly property real displayLen: hasRealMediaLen ? activePlayer.length : fallbackLen

    property var audioBars: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property bool vizActive: false

    property Process audioVizProc: Process {
        command: ["python3", Quickshell.shellDir + "/audio_viz.py"]
        running: state.vizActive
        stdout: SplitParser {
            onRead: data => {
                try {
                    const arr = JSON.parse(data);
                    if (Array.isArray(arr) && arr.length === 12) {
                        state.audioBars = arr;
                    }
                } catch (e) {}
            }
        }
    }

    onVizActiveChanged: {
        if (!vizActive) audioBars = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    }

    property Timer mprisPosTimer: Timer {
        interval: 1000
        running: state.isPlaying
        repeat: true
        onTriggered: {
            state.activePlayer?.positionChanged();
            if (!state.activePlayer || !(state.activePlayer.position > 0)) {
                state.fallbackPos += 1;
            }
        }
    }

    // Battery (UPower) & Power Profile (tlp-pd / tlpctl)
    readonly property var batteryDev: UPower.displayDevice
    readonly property bool batteryAvailable: batteryDev !== null && batteryDev.type === UPowerDevice.Battery
    readonly property int batteryPct: batteryAvailable ? Math.round(batteryDev.percentage * 100) : 0
    readonly property bool batteryCharging: batteryAvailable && batteryDev.state === UPowerDevice.Charging
    readonly property bool batteryPlugged: batteryAvailable && (batteryDev.state === UPowerDevice.Charging || batteryDev.state === UPowerDevice.FullyCharged)

    property string powerProfile: "balanced"
    property bool batterySaver: false
    property string _preSaverProfile: "balanced"
    property real _preSaverBrightness: -1
    property var _preSaverHypr: []
    property string powerActionError: ""

    property real powerDrawWatts: 0.0
    property string batteryStatusText: ""

    property bool gpuAvailable: false
    property bool gpuSwitchServiceReady: false
    property string gpuMode: ""         // "Integrated" | "Hybrid"
    property string gpuPowerStatus: ""  // "suspended" | "active" | "off" | ...
    property string gpuPendingAction: ""
    property string gpuPendingMode: ""
    property string gpuSwitchMessage: ""
    property string gpuSwitchError: ""
    property string _pendingGpuAction: ""
    property string _pendingGpuMode: ""
    property string _requestedGpuMode: ""
    property string _gpuSetError: ""
    property bool _gpuLogoutRequested: false
    property string _preSaverGpuMode: ""

    property Timer gpuConfirmTimer: Timer {
        interval: 8000
        repeat: false
        onTriggered: {
            state._pendingGpuAction = "";
            state._pendingGpuMode = "";
            state.gpuSwitchMessage = "";
        }
    }

    property Process powerDrawProc: Process {
        command: ["sh", "-c", "cat /sys/class/power_supply/BAT0/status /sys/class/power_supply/BAT0/power_now 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                if (lines.length >= 2) {
                    state.batteryStatusText = (lines[0] || "").trim();
                    const uw = parseFloat(lines[1]);
                    state.powerDrawWatts = isNaN(uw) ? 0.0 : (uw / 1000000.0);
                }
            }
        }
    }

    property Timer powerDrawPollTimer: Timer {
        interval: 3000
        running: state.batteryAvailable
        repeat: true
        onTriggered: state.refreshPowerDraw()
    }

    function refreshPowerDraw() {
        if (batteryAvailable && !powerDrawProc.running) powerDrawProc.running = true;
    }

    property Process gpuReadProc: Process {
        command: ["sh", "-c", "command -v supergfxctl >/dev/null 2>&1 || exit 0; echo \"MODE=$(supergfxctl -g 2>/dev/null)\"; echo \"STAT=$(supergfxctl -S 2>/dev/null)\"; echo \"PEND=$(supergfxctl -p 2>/dev/null)\"; echo \"PMODE=$(supergfxctl -P 2>/dev/null)\"; echo \"DM=$(systemctl is-active display-manager.service 2>/dev/null || true)\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                let hasMode = false;
                state.gpuPendingMode = "";
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i].trim();
                    if (line.startsWith("MODE=")) {
                        const m = line.slice(5).trim();
                        if (m) { state.gpuMode = m; hasMode = true; }
                    } else if (line.startsWith("STAT=")) {
                        state.gpuPowerStatus = line.slice(5).trim();
                    } else if (line.startsWith("PEND=")) {
                        const p = line.slice(5).trim();
                        state.gpuPendingAction = (p === "No action required") ? "" : p;
                    } else if (line.startsWith("PMODE=")) {
                        const p = line.slice(6).trim();
                        state.gpuPendingMode = (p === "Unknown" || p === "No action required") ? "" : p;
                    } else if (line.startsWith("DM=")) {
                        state.gpuSwitchServiceReady = line.slice(3).trim() === "active";
                    }
                }
                if (hasMode) state.gpuAvailable = true;
                if (state._requestedGpuMode && state.gpuPendingMode === state._requestedGpuMode && !state._gpuLogoutRequested) {
                    state._gpuLogoutRequested = true;
                    state.gpuSwitchMessage = "GPU change queued. Wait for Ly to restart before logging in again.";
                    state.runPowerAction("logout");
                }
            }
        }
    }

    property Process gpuSetProc: Process {
        stderr: StdioCollector {
            onStreamFinished: state._gpuSetError = text.trim()
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0 && !state._gpuLogoutRequested) {
                state.gpuSwitchError = state._gpuSetError || ("supergfxctl failed with exit code " + exitCode);
                state._requestedGpuMode = "";
                state.gpuSwitchMessage = "";
            } else {
                state.refreshGpuStatus();
            }
        }
    }

    property Timer gpuRequestPollTimer: Timer {
        interval: 500
        running: state._requestedGpuMode !== ""
        repeat: true
        onTriggered: state.refreshGpuStatus()
    }

    function refreshGpuStatus() {
        if (!gpuReadProc.running) gpuReadProc.running = true;
    }

    function clearGpuConfirmation() {
        gpuConfirmTimer.stop();
        _pendingGpuAction = "";
        _pendingGpuMode = "";
        gpuSwitchMessage = "";
    }

    function confirmGpuAction(action, mode, message) {
        if (_pendingGpuAction !== action) {
            _pendingGpuAction = action;
            _pendingGpuMode = mode;
            gpuSwitchError = "";
            gpuSwitchMessage = message;
            gpuConfirmTimer.restart();
            return false;
        }
        clearGpuConfirmation();
        return true;
    }

    function beginGpuModeSwitch(mode) {
        if (mode === gpuMode && gpuPendingMode !== mode) return true;
        if (_requestedGpuMode) return false;
        if (!gpuSwitchServiceReady) {
            gpuSwitchError = "Enable the Ly display-manager service before switching GPU modes.";
            return false;
        }
        _requestedGpuMode = mode;
        _gpuLogoutRequested = false;
        _gpuSetError = "";
        gpuSwitchError = "";
        gpuSwitchMessage = "Requesting " + mode + " GPU mode from supergfxd...";
        if (gpuPendingMode === mode) {
            refreshGpuStatus();
            return true;
        }
        gpuSetProc.command = ["supergfxctl", "-m", mode];
        gpuSetProc.running = true;
        refreshGpuStatus();
        return true;
    }

    function setGpuMode(mode) {
        if (mode !== "Integrated" && mode !== "Hybrid") return;
        if (mode === gpuMode && gpuPendingMode !== mode) {
            clearGpuConfirmation();
            return;
        }
        if (!confirmGpuAction("gpu:" + mode, mode, "Click " + mode + " again to confirm. Sign out, then wait for Ly to restart before logging in.")) return;
        beginGpuModeSwitch(mode);
    }

    function applySavedBatterySaver() {
        if (!batterySaver) return;
        powerProfile = "power-saver";
        powerProfileSetProc.command = ["tlpctl", "set", "power-saver"];
        powerProfileSetProc.running = true;
        if (_brightnessPrimed && brightness > 0.35) setBrightness(0.35);
        if (!hyprSaverCaptureProc.running) hyprSaverCaptureProc.running = true;
    }

    function requestBatterySaver(enabled, targetProfile) {
        if (enabled === batterySaver) return;
        const restoreProfile = targetProfile || "";
        const targetMode = enabled
            ? ((gpuAvailable && gpuMode && gpuMode !== "Integrated") ? "Integrated" : "")
            : ((_preSaverGpuMode && gpuAvailable && gpuMode !== _preSaverGpuMode) ? _preSaverGpuMode : "");

        if (targetMode) {
            const action = "battery:" + (enabled ? "on:" : "off:") + targetMode;
            const message = enabled
                ? "Click Battery Saver again to apply savings. Sign out and wait for Ly to restart before logging in."
                : "Click Battery Saver again to restore settings. Sign out and wait for Ly to restart before logging in.";
            if (!confirmGpuAction(action, targetMode, message)) return;
            if (!beginGpuModeSwitch(targetMode)) return;
            setBatterySaver(enabled, restoreProfile);
            return;
        }

        clearGpuConfirmation();
        setBatterySaver(enabled, restoreProfile);
    }

    property Process powerProfileReadProc: Process {
        command: ["tlpctl", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                if (p === "performance" || p === "balanced" || p === "power-saver") {
                    state.powerProfile = p;
                }
            }
        }
    }

    property Process powerProfileSetProc: Process {
        stderr: StdioCollector {
            onStreamFinished: state._powerProfileSetError = text.trim()
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                state.powerActionError = state._powerProfileSetError || ("tlpctl failed with exit code " + exitCode);
            } else {
                state.powerActionError = "";
                state.refreshPowerProfile();
            }
        }
    }

    property string _powerProfileSetError: ""

    property Process hyprSaverCaptureProc: Process {
        command: [
            "sh", "-c",
            "hyprctl getoption animations:enabled -j; hyprctl getoption decoration:blur:enabled -j; hyprctl getoption decoration:shadow:enabled -j"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const opts = [];
                const lines = text.trim().split("\n");
                for (let i = 0; i < lines.length; i++) {
                    try {
                        const obj = JSON.parse(lines[i]);
                        if (obj.option) opts.push({ option: obj.option, val: obj.bool ? 1 : 0 });
                    } catch (e) {}
                }
                state._preSaverHypr = opts;
                if (state.batterySaver) {
                    Quickshell.execDetached([
                        "hyprctl", "--batch",
                        "keyword animations:enabled 0; keyword decoration:blur:enabled 0; keyword decoration:shadow:enabled 0"
                    ]);
                }
            }
        }
    }

    property Timer powerProfilePollTimer: Timer {
        interval: 15000
        running: true
        repeat: true
        onTriggered: {
            state.refreshPowerProfile();
            state.refreshGpuStatus();
        }
    }

    function refreshPowerProfile() {
        if (!powerProfileReadProc.running) powerProfileReadProc.running = true;
    }

    function setPowerProfile(profile) {
        if (profile !== "performance" && profile !== "balanced" && profile !== "power-saver") return;
        if (profile !== "power-saver" && batterySaver) {
            requestBatterySaver(false, profile);
            return;
        }
        powerActionError = "";
        powerProfile = profile;
        powerProfileSetProc.command = ["tlpctl", "set", profile];
        powerProfileSetProc.running = true;
    }

    function setBatterySaver(enabled, targetProfile) {
        if (enabled === batterySaver) return;
        if (enabled) {
            _preSaverProfile = (powerProfile && powerProfile !== "power-saver") ? powerProfile : "balanced";
            _preSaverGpuMode = (gpuAvailable && gpuMode && gpuMode !== "Integrated") ? gpuMode : "";
            batterySaver = true;
            powerProfile = "power-saver";
            powerActionError = "";
            powerProfileSetProc.command = ["tlpctl", "set", "power-saver"];
            powerProfileSetProc.running = true;

            if (brightness > 0.35) {
                _preSaverBrightness = brightness;
                setBrightness(0.35);
            } else {
                _preSaverBrightness = -1;
            }

            if (!hyprSaverCaptureProc.running) hyprSaverCaptureProc.running = true;
        } else {
            const restoreProfile = (targetProfile && targetProfile !== "power-saver")
                ? targetProfile
                : ((_preSaverProfile && _preSaverProfile !== "power-saver") ? _preSaverProfile : "balanced");
            batterySaver = false;
            powerProfile = restoreProfile;
            powerActionError = "";
            powerProfileSetProc.command = ["tlpctl", "set", restoreProfile];
            powerProfileSetProc.running = true;

            if (_preSaverBrightness >= 0) {
                setBrightness(_preSaverBrightness);
                _preSaverBrightness = -1;
            }

            if (Array.isArray(_preSaverHypr) && _preSaverHypr.length > 0) {
                const cmds = _preSaverHypr.map(o => "keyword " + o.option + " " + o.val).join("; ");
                Quickshell.execDetached(["hyprctl", "--batch", cmds]);
                _preSaverHypr = [];
            }
            _preSaverGpuMode = "";
        }
        saveSettings();
    }

    function toggleBatterySaver() {
        requestBatterySaver(!batterySaver);
    }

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

    function rescanWifi() {
        Quickshell.execDetached(["nmcli", "device", "wifi", "rescan"]);
        refreshWifi();
        wifiRefreshDelay.restart();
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

    readonly property bool btScanning: btAdapter?.discovering ?? false

    function toggleBt() {
        if (btAdapter) btAdapter.enabled = !btAdapter.enabled;
    }

    function refreshBt() {
        if (!btAdapter || !btAdapter.enabled) return;
        try {
            btAdapter.discovering = true;
            btScanStopTimer.restart();
        } catch (e) {}
    }

    property Timer btScanStopTimer: Timer {
        interval: 8000
        repeat: false
        onTriggered: {
            if (state.btAdapter) {
                try { state.btAdapter.discovering = false; } catch (e) {}
            }
        }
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
                        state.calendarLastSync = res.updated || Qt.formatTime(new Date(), "h:mm AP");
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
                if (typeof d.showPowerUsage === "boolean")
                    state.showPowerUsage = d.showPowerUsage;
                if (typeof d.autoWallpaper === "boolean")
                    state.autoWallpaper = d.autoWallpaper;
                if (typeof d.autoWallpaperMinutes === "number" && d.autoWallpaperMinutes >= 1)
                    state.autoWallpaperMinutes = Math.round(d.autoWallpaperMinutes);
                if (typeof d.batterySaver === "boolean")
                    state.batterySaver = d.batterySaver;
                if (d.preSaverProfile === "performance" || d.preSaverProfile === "balanced")
                    state._preSaverProfile = d.preSaverProfile;
                if (typeof d.preSaverBrightness === "number" && d.preSaverBrightness >= 0 && d.preSaverBrightness <= 1)
                    state._preSaverBrightness = d.preSaverBrightness;
                if (d.preSaverGpuMode === "Integrated" || d.preSaverGpuMode === "Hybrid")
                    state._preSaverGpuMode = d.preSaverGpuMode;
                if (d.themeMode === "dark-frost" || d.themeMode === "neobrutalism-light")
                    state.themeMode = d.themeMode;
                if (typeof d.calendarIcsUrl === "string")
                    state.calendarIcsUrl = d.calendarIcsUrl;
            } catch (e) {}
            state.settingsLoaded = true;
            state.applySavedBatterySaver();
            if (state.calendarIcsUrl.trim() !== "") state.syncCalendar();
        }
        onLoadFailed: state.settingsLoaded = true
    }

    function saveSettings() {
        if (!settingsLoaded) return;
        settingsFile.setText(JSON.stringify({
            fullscreenMode: fullscreenMode,
            frostedGlass: frostedGlass,
            showPowerUsage: showPowerUsage,
            autoWallpaper: autoWallpaper,
            autoWallpaperMinutes: autoWallpaperMinutes,
            batterySaver: batterySaver,
            preSaverProfile: _preSaverProfile,
            preSaverBrightness: _preSaverBrightness,
            preSaverGpuMode: _preSaverGpuMode,
            themeMode: themeMode,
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

    function setShowPowerUsage(enabled) {
        showPowerUsage = enabled;
        saveSettings();
    }

    function setThemeMode(mode) {
        if (mode !== "dark-frost" && mode !== "neobrutalism-light") return;
        themeMode = mode;
        saveSettings();
        themeSwitchProc.command = ["python3", Quickshell.shellDir + "/theme_sync.py", "--theme", mode, "--apply", "--reload-hypr"];
        if (!themeSwitchProc.running) themeSwitchProc.running = true;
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
        const nowStr = Qt.formatTime(new Date(), "h:mm AP");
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
    property string fgColor: "#000000"
    property string fgMutedColor: "#222222"
    property real accentR: 0.45
    property real accentG: 0.78
    property real accentB: 0.62
    property real bgTintR: 0.025
    property real bgTintG: 0.04
    property real bgTintB: 0.035

    // Wallpaper switcher state
    property bool autoWallpaper: true
    property int autoWallpaperMinutes: 15
    property var wallpapers: []
    property string activeWallpaper: ""
    property int wallpaperIndex: 0
    readonly property string wallpaperStatePath: Quickshell.env("HOME") + "/.cache/quickshell_wallpaper"
    readonly property string wallpaperDir: Quickshell.env("HOME") + "/Pictures/Wallpapers"

    function syncWallpaperIndex() {
        if (!activeWallpaper || wallpapers.length === 0) return;
        const idx = wallpapers.indexOf(activeWallpaper);
        if (idx >= 0) wallpaperIndex = idx;
    }

    function refreshWallpapers() {
        if (!wallpaperScanProc.running) wallpaperScanProc.running = true;
    }

    function applyWallpaper(path) {
        if (!path || path.length === 0) return;
        activeWallpaper = path;
        syncWallpaperIndex();
        wallpaperWatchFile.setText(path + "\n");
        syncTheme();
        checkYtLen();
    }

    function nextWallpaper() {
        if (wallpapers.length === 0) {
            refreshWallpapers();
            return;
        }
        const nextIdx = (wallpaperIndex + 1) % wallpapers.length;
        wallpaperIndex = nextIdx;
        applyWallpaper(wallpapers[nextIdx]);
    }

    function cycleAutoWallpaper() {
        const steps = [5, 15, 30, 60];
        if (!autoWallpaper) {
            autoWallpaper = true;
            autoWallpaperMinutes = 5;
        } else {
            const idx = steps.indexOf(autoWallpaperMinutes);
            if (idx >= 0 && idx < steps.length - 1) {
                autoWallpaperMinutes = steps[idx + 1];
            } else {
                autoWallpaper = false;
            }
        }
        saveSettings();
    }

    property Timer autoWallpaperTimer: Timer {
        interval: Math.max(1, state.autoWallpaperMinutes) * 60000
        running: state.autoWallpaper
        repeat: true
        onTriggered: state.nextWallpaper()
    }

    property Process wallpaperScanProc: Process {
        command: [
            "sh", "-c",
            "find \"$1\" -maxdepth 2 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\) 2>/dev/null | sort",
            "_", state.wallpaperDir
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n").map(s => s.trim()).filter(s => s.length > 0);
                state.wallpapers = lines;
                if (state.wallpaperIndex >= lines.length) {
                    state.wallpaperIndex = Math.max(0, lines.length - 1);
                }
                state.syncWallpaperIndex();
            }
        }
    }

    property Process wallpaperApplyProc: Process {}
    property Process powerProc: Process {}

    function runPowerAction(action) {
        if (action === "lock") {
            powerProc.command = ["sh", "-c", "pidof hyprlock || hyprlock"];
        } else if (action === "suspend") {
            powerProc.command = ["systemctl", "suspend"];
        } else if (action === "logout") {
            powerProc.command = ["sh", "-c", "command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"];
        } else if (action === "reboot") {
            powerProc.command = ["systemctl", "reboot"];
        } else if (action === "poweroff") {
            powerProc.command = ["systemctl", "poweroff"];
        } else {
            return;
        }
        powerProc.running = true;
    }

    property FileView wallpaperWatchFile: FileView {
        path: state.wallpaperStatePath
        watchChanges: true
        onLoaded: {
            const p = text().trim();
            if (p.length > 0) {
                state.activeWallpaper = p;
                state.syncWallpaperIndex();
            }
        }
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
                    if (p.theme === "dark-frost" || p.theme === "neobrutalism-light")
                        state.themeMode = p.theme;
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

    property Process themeSwitchProc: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const p = JSON.parse(text);
                    if (p.theme === "dark-frost" || p.theme === "neobrutalism-light")
                        state.themeMode = p.theme;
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

    property FileView themeWatchFile: FileView {
        path: Quickshell.env("HOME") + "/.cache/quickshell_theme"
        watchChanges: true
        onLoaded: {
            const t = text().trim();
            if (t === "dark-frost" || t === "neobrutalism-light") {
                if (state.themeMode !== t) {
                    state.themeMode = t;
                    state.syncTheme();
                }
            }
        }
        onFileChanged: {
            reload();
        }
    }

    property FileView paletteWatchFile: FileView {
        path: Quickshell.env("HOME") + "/.cache/quickshell_palette.json"
        watchChanges: true
        onLoaded: {
            try {
                const p = JSON.parse(text());
                if (p.theme === "dark-frost" || p.theme === "neobrutalism-light")
                    state.themeMode = p.theme;
                if (p.accent) state.accentColor = p.accent;
                if (p.fgHex) state.fgColor = p.fgHex;
                if (p.fgMutedHex) state.fgMutedColor = p.fgMutedHex;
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
        onFileChanged: reload()
    }

    function syncTheme() {
        if (!themeSyncProc.running) themeSyncProc.running = true;
    }

    Component.onCompleted: {
        refreshWifi();
        refreshFullscreen();
        refreshPowerProfile();
        refreshPowerDraw();
        refreshGpuStatus();
        calendarCacheFile.reload();
        clipboardFile.reload();
        settingsFile.reload();
        themeWatchFile.reload();
        paletteWatchFile.reload();
        wallpaperWatchFile.reload();
        publishPlayingState();
        refreshWallpapers();
        syncTheme();
        checkYtLen();
        // Prime audio flag after initial binding settle
        audioPrimeTimer.start();
    }

    property Timer audioPrimeTimer: Timer {
        interval: 800
        repeat: false
        onTriggered: state._audioPrimed = true
    }
}
