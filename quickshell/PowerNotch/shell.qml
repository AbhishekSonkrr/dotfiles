//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland

ShellRoot {
    id: root

    // Theme & palette (synced from ~/.cache/quickshell_theme & ~/.cache/quickshell_palette.json)
    property string themeMode: "neobrutalism-light"
    readonly property bool isNeoLight: themeMode === "neobrutalism-light"
    readonly property bool isNeo: isNeoLight

    property color accentColor: "#36a9f7"
    property color fgColor: "#111111"
    property color fgMutedColor: "#52525b"
    property real bgTintR: 0.90
    property real bgTintG: 0.91
    property real bgTintB: 0.89

    readonly property color accentAlt: isNeoLight
        ? Qt.hsla((accentColor.hslHue + 0.14) % 1.0, 0.78, 0.64, 1.0)
        : accentAlpha(0.24)
    readonly property color accentText: isNeoLight ? fgColor : accentColor
    readonly property color bgColor: isNeoLight
        ? Qt.rgba(bgTintR, bgTintG, bgTintB, 1.0)
        : Qt.rgba(0.025, 0.03, 0.035, 0.90)
    readonly property color borderColor: isNeoLight ? "#000000" : Qt.rgba(1, 1, 1, 0.14)
    readonly property color surfaceCard: isNeoLight
        ? Qt.tint(bgColor, Qt.rgba(0.92, 0.89, 0.82, 0.22))
        : Qt.rgba(1, 1, 1, 0.05)
    readonly property color surfaceHover: isNeo ? accentAlpha(0.24) : Qt.rgba(1, 1, 1, 0.10)
    readonly property color textPrimary: isNeoLight ? fgColor : "#eef5f0"
    readonly property color textSecondary: isNeoLight ? Qt.lighter(fgColor, 1.3) : "#b7c4bd"
    readonly property color textMuted: isNeoLight ? fgMutedColor : "#7f9288"
    readonly property color textOnAccent: isNeoLight
        ? (((accentColor.r * 0.299 + accentColor.g * 0.587 + accentColor.b * 0.114) > 0.45) ? "#0a0e0d" : "#ffffff")
        : "#050706"
    readonly property int cardBorderWidth: isNeoLight ? 2 : 0
    readonly property string uiFont: isNeoLight ? "Miracode" : "DejaVu Sans"
    readonly property string monoFont: isNeoLight ? "Miracode" : "JetBrainsMono Nerd Font Mono"

    function accentAlpha(a) {
        return Qt.rgba(accentColor.r, accentColor.g, accentColor.b, a);
    }

    // Open / hover / pin state
    property bool hoverOpen: false
    property bool pinnedOpen: false
    readonly property bool isOpen: hoverOpen || pinnedOpen
    property string pendingPowerAction: ""

    Timer {
        id: openDelay
        interval: 90
        repeat: false
        onTriggered: {
            layerCollapseTimer.stop();
            root.hoverOpen = true;
        }
    }

    Timer {
        id: layerCollapseTimer
        interval: 430
        repeat: false
        onTriggered: {
            root.pinnedOpen = false;
            root.hoverOpen = false;
        }
    }

    function beginClose(unpin) {
        if (unpin) root.pinnedOpen = false;
        if (win.activeCategory !== "") {
            win.activeCategory = "";
            win.hoveredSliceId = "";
            innerCanvas.requestPaint();
            outerCanvas.requestPaint();
            layerCollapseTimer.restart();
        } else {
            layerCollapseTimer.stop();
            if (unpin) root.pinnedOpen = false;
            root.hoverOpen = false;
        }
    }

    Timer {
        id: closeDelay
        interval: 300
        repeat: false
        onTriggered: {
            if (!root.pinnedOpen) root.beginClose(false);
        }
    }

    Timer {
        id: powerConfirmTimer
        interval: 3500
        repeat: false
        onTriggered: root.pendingPowerAction = ""
    }

    function triggerPower(action, needsConfirm) {
        if (needsConfirm && pendingPowerAction !== action) {
            pendingPowerAction = action;
            powerConfirmTimer.restart();
            return;
        }
        pendingPowerAction = "";
        powerConfirmTimer.stop();
        pinnedOpen = false;
        hoverOpen = false;
        runPowerAction(action);
    }

    // Battery (UPower) & Power Profile (tlpctl) & GPU (supergfxctl)
    readonly property var batteryDev: UPower.displayDevice
    readonly property bool batteryAvailable: batteryDev !== null && batteryDev.type === UPowerDevice.Battery
    readonly property int batteryPct: batteryAvailable ? Math.round(batteryDev.percentage * 100) : 0
    readonly property bool batteryCharging: batteryAvailable && batteryDev.state === UPowerDevice.Charging
    readonly property bool batteryPlugged: batteryAvailable && (batteryDev.state === UPowerDevice.Charging || batteryDev.state === UPowerDevice.FullyCharged)

    property bool showPowerUsage: true
    property bool settingsLoaded: false
    readonly property string settingsPath: Quickshell.statePath("settings.json")

    property string powerProfile: "balanced"
    property bool batterySaver: false
    property string _preSaverProfile: "balanced"
    property real _preSaverBrightness: -1
    property var _preSaverHypr: []
    property string _preSaverGpuMode: ""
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
    property string _powerProfileSetError: ""

    // Brightness
    property string backlightDir: ""
    property int brightnessMax: 100
    property real brightness: 0.5
    property bool _brightnessPrimed: false

    Process {
        id: blProbe
        running: true
        command: ["sh", "-c", "for d in /sys/class/backlight/*; do [ -r \"$d/brightness\" ] && [ -r \"$d/max_brightness\" ] && { echo \"$d\"; cat \"$d/max_brightness\"; cat \"$d/brightness\"; break; }; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                if (lines.length >= 3 && lines[0]) {
                    root.backlightDir = lines[0];
                    root.brightnessMax = Math.max(1, parseInt(lines[1]) || 100);
                    root.brightness = Math.max(0, Math.min(1, (parseInt(lines[2]) || 0) / root.brightnessMax));
                    root._brightnessPrimed = true;
                    if (root.settingsLoaded && root.batterySaver && root.brightness > 0.35)
                        root.setBrightness(0.35);
                }
            }
        }
    }

    Process {
        id: blPoll
        command: root.backlightDir ? ["cat", root.backlightDir + "/brightness"] : ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.backlightDir) return;
                const raw = parseInt(text.trim());
                if (isNaN(raw)) return;
                root.brightness = Math.max(0, Math.min(1, raw / root.brightnessMax));
            }
        }
    }

    Timer {
        interval: 2000
        running: root.backlightDir !== ""
        repeat: true
        onTriggered: { if (!blPoll.running) blPoll.running = true; }
    }

    function setBrightness(val) {
        const clamped = Math.max(0.05, Math.min(1.0, val));
        brightness = clamped;
        Quickshell.execDetached(["brightnessctl", "set", Math.round(clamped * 100) + "%"]);
    }

    Timer {
        id: gpuConfirmTimer
        interval: 8000
        repeat: false
        onTriggered: {
            root._pendingGpuAction = "";
            root._pendingGpuMode = "";
            root.gpuSwitchMessage = "";
        }
    }

    Process {
        id: powerDrawProc
        command: ["sh", "-c", "cat /sys/class/power_supply/BAT0/status /sys/class/power_supply/BAT0/power_now 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                if (lines.length >= 2) {
                    root.batteryStatusText = (lines[0] || "").trim();
                    const uw = parseFloat(lines[1]);
                    root.powerDrawWatts = isNaN(uw) ? 0.0 : (uw / 1000000.0);
                }
            }
        }
    }

    Timer {
        interval: 1000
        running: root.batteryAvailable
        repeat: true
        onTriggered: root.refreshPowerDraw()
    }

    function refreshPowerDraw() {
        if (batteryAvailable && !powerDrawProc.running) powerDrawProc.running = true;
    }

    Process {
        id: gpuReadProc
        command: ["sh", "-c", "command -v supergfxctl >/dev/null 2>&1 || exit 0; echo \"MODE=$(supergfxctl -g 2>/dev/null)\"; echo \"STAT=$(supergfxctl -S 2>/dev/null)\"; echo \"PEND=$(supergfxctl -p 2>/dev/null)\"; echo \"PMODE=$(supergfxctl -P 2>/dev/null)\"; echo \"DM=$(systemctl is-active display-manager.service 2>/dev/null || true)\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                let hasMode = false;
                root.gpuPendingMode = "";
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i].trim();
                    if (line.startsWith("MODE=")) {
                        const m = line.slice(5).trim();
                        if (m) { root.gpuMode = m; hasMode = true; }
                    } else if (line.startsWith("STAT=")) {
                        root.gpuPowerStatus = line.slice(5).trim();
                    } else if (line.startsWith("PEND=")) {
                        const p = line.slice(5).trim();
                        root.gpuPendingAction = (p === "No action required") ? "" : p;
                    } else if (line.startsWith("PMODE=")) {
                        const p = line.slice(6).trim();
                        root.gpuPendingMode = (p === "Unknown" || p === "No action required") ? "" : p;
                    } else if (line.startsWith("DM=")) {
                        root.gpuSwitchServiceReady = line.slice(3).trim() === "active";
                    }
                }
                if (hasMode) root.gpuAvailable = true;
                if (root._requestedGpuMode && root.gpuPendingMode === root._requestedGpuMode && !root._gpuLogoutRequested) {
                    root._gpuLogoutRequested = true;
                    root.gpuSwitchMessage = "GPU change queued. Wait for Ly to restart before logging in again.";
                    root.runPowerAction("logout");
                }
            }
        }
    }

    Process {
        id: gpuSetProc
        stderr: StdioCollector {
            onStreamFinished: root._gpuSetError = text.trim()
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0 && !root._gpuLogoutRequested) {
                root.gpuSwitchError = root._gpuSetError || ("supergfxctl failed with exit code " + exitCode);
                root._requestedGpuMode = "";
                root.gpuSwitchMessage = "";
            } else {
                root.refreshGpuStatus();
            }
        }
    }

    Timer {
        interval: 500
        running: root._requestedGpuMode !== ""
        repeat: true
        onTriggered: root.refreshGpuStatus()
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

    Process {
        id: powerProfileReadProc
        command: ["tlpctl", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                if (p === "performance" || p === "balanced" || p === "power-saver") {
                    root.powerProfile = p;
                }
            }
        }
    }

    Timer {
        id: powerProfileRefreshDelay
        interval: 1200
        repeat: false
        onTriggered: root.refreshPowerProfile()
    }

    Process {
        id: powerProfileSetProc
        stderr: StdioCollector {
            onStreamFinished: root._powerProfileSetError = text.trim()
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                root.powerActionError = root._powerProfileSetError || ("tlpctl failed with exit code " + exitCode);
            } else {
                root.powerActionError = "";
                powerProfileRefreshDelay.restart();
            }
        }
    }

    Process {
        id: hyprSaverCaptureProc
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
                if (opts.length > 0 && (!Array.isArray(root._preSaverHypr) || root._preSaverHypr.length === 0)) {
                    root._preSaverHypr = opts;
                    root.saveSettings();
                }
                if (root.batterySaver) {
                    Quickshell.execDetached([
                        "hyprctl", "--batch",
                        "keyword animations:enabled 0; keyword decoration:blur:enabled 0; keyword decoration:shadow:enabled 0"
                    ]);
                }
            }
        }
    }

    Timer {
        interval: 15000
        running: true
        repeat: true
        onTriggered: {
            root.refreshPowerProfile();
            root.refreshGpuStatus();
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

    function setShowPowerUsage(enabled) {
        showPowerUsage = enabled;
        saveSettings();
    }

    Process { id: powerProc }

    function runPowerAction(action) {
        if (action === "lock") {
            powerProc.command = ["sh", "-c", "qs -c CustomNotch ipc call customNotch lock || pidof hyprlock || hyprlock"];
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

    // Settings persistence
    FileView {
        id: settingsFile
        path: root.settingsPath
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (typeof d.showPowerUsage === "boolean")
                    root.showPowerUsage = d.showPowerUsage;
                if (typeof d.batterySaver === "boolean")
                    root.batterySaver = d.batterySaver;
                if (d.preSaverProfile === "performance" || d.preSaverProfile === "balanced")
                    root._preSaverProfile = d.preSaverProfile;
                if (typeof d.preSaverBrightness === "number" && d.preSaverBrightness >= 0 && d.preSaverBrightness <= 1)
                    root._preSaverBrightness = d.preSaverBrightness;
                if (d.preSaverGpuMode === "Integrated" || d.preSaverGpuMode === "Hybrid")
                    root._preSaverGpuMode = d.preSaverGpuMode;
                if (Array.isArray(d.preSaverHypr))
                    root._preSaverHypr = d.preSaverHypr;
            } catch (e) {}
            root.settingsLoaded = true;
            root.applySavedBatterySaver();
        }
        onLoadFailed: root.settingsLoaded = true
    }

    function saveSettings() {
        if (!settingsLoaded) return;
        settingsFile.setText(JSON.stringify({
            showPowerUsage: showPowerUsage,
            batterySaver: batterySaver,
            preSaverProfile: _preSaverProfile,
            preSaverBrightness: _preSaverBrightness,
            preSaverGpuMode: _preSaverGpuMode,
            preSaverHypr: _preSaverHypr
        }, null, 2) + "\n");
    }

    // Theme watchers
    FileView {
        id: themeWatchFile
        path: Quickshell.env("HOME") + "/.cache/quickshell_theme"
        watchChanges: true
        onLoaded: {
            const t = text().trim();
            if (t === "dark-frost" || t === "neobrutalism-light") {
                root.themeMode = t;
            }
        }
        onFileChanged: reload()
    }

    FileView {
        id: paletteWatchFile
        path: Quickshell.env("HOME") + "/.cache/quickshell_palette.json"
        watchChanges: true
        onLoaded: {
            try {
                const p = JSON.parse(text());
                if (p.theme === "dark-frost" || p.theme === "neobrutalism-light")
                    root.themeMode = p.theme;
                if (p.accent) root.accentColor = p.accent;
                if (p.fgHex) root.fgColor = p.fgHex;
                if (p.fgMutedHex) root.fgMutedColor = p.fgMutedHex;
                if (Array.isArray(p.bgRgb) && p.bgRgb.length === 3) {
                    root.bgTintR = p.bgRgb[0] / 255.0;
                    root.bgTintG = p.bgRgb[1] / 255.0;
                    root.bgTintB = p.bgRgb[2] / 255.0;
                }
            } catch (e) {}
        }
        onFileChanged: reload()
    }

    Component.onCompleted: {
        refreshPowerProfile();
        refreshPowerDraw();
        refreshGpuStatus();
        settingsFile.reload();
        themeWatchFile.reload();
        paletteWatchFile.reload();
    }

    IpcHandler {
        target: "powerNotch"
        function toggle(): void {
            if (root.isOpen) {
                root.beginClose(true);
            } else {
                layerCollapseTimer.stop();
                root.pinnedOpen = true;
            }
        }
        function open(): void {
            layerCollapseTimer.stop();
            root.pinnedOpen = true;
        }
        function close(): void { root.beginClose(true); }
        function batterySaver(): void {
            root.pinnedOpen = true;
            root.toggleBatterySaver();
        }
    }

    PanelWindow {
        id: win
        anchors {
            top: true
            right: true
        }
        implicitWidth: 340
        implicitHeight: 340
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:power-notch"
        WlrLayershell.keyboardFocus: root.pinnedOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        readonly property real cx: width - 4
        readonly property real cy: 4
        property string hoveredSliceId: ""
        property string activeCategory: ""
        property string _renderedCategory: ""
        onActiveCategoryChanged: {
            if (activeCategory !== "") {
                _renderedCategory = activeCategory;
                outerCanvas.requestPaint();
            }
        }

        readonly property var innerSlices: {
            const list = [
                {
                    id: "bat_saver",
                    label: root._pendingGpuAction.startsWith("battery:") ? "Confirm?" : "Saver+",
                    icon: "battery_saver",
                    active: root.batterySaver,
                    pending: root._pendingGpuAction.startsWith("battery:"),
                    colorType: "saver",
                    hasSub: false
                },
                {
                    id: "cat_profile",
                    label: root.powerProfile === "power-saver" ? "Eco" : (root.powerProfile === "performance" ? "Perf" : "Bal"),
                    icon: "tune",
                    active: win.activeCategory === "cat_profile",
                    pending: false,
                    colorType: "cat",
                    hasSub: true
                }
            ];
            if (root.gpuAvailable) {
                list.push({
                    id: "cat_gpu",
                    label: root.gpuMode === "Integrated" ? "iGPU" : "Hybrid",
                    icon: "memory",
                    active: win.activeCategory === "cat_gpu",
                    pending: root._pendingGpuAction.startsWith("gpu:"),
                    colorType: "cat",
                    hasSub: true
                });
            }
            list.push({
                id: "cat_power",
                label: "Power",
                icon: "power_settings_new",
                active: win.activeCategory === "cat_power",
                pending: root.pendingPowerAction !== "",
                colorType: "cat",
                hasSub: true
            });
            return list;
        }

        readonly property var outerSlices: {
            if (_renderedCategory === "cat_profile") {
                return [
                    { id: "prof_saver", label: "Eco",  icon: "battery_saver", active: root.powerProfile === "power-saver", pending: false, danger: false, kind: "profile", key: "power-saver" },
                    { id: "prof_bal",   label: root._pendingGpuAction.startsWith("battery:off:") ? "Confirm?" : "Bal",  icon: "balance",       active: root.powerProfile === "balanced",    pending: root._pendingGpuAction.startsWith("battery:off:"), danger: false, kind: "profile", key: "balanced" },
                    { id: "prof_perf",  label: root._pendingGpuAction.startsWith("battery:off:") ? "Confirm?" : "Perf", icon: "bolt",          active: root.powerProfile === "performance", pending: root._pendingGpuAction.startsWith("battery:off:"), danger: false, kind: "profile", key: "performance" }
                ];
            }
            if (_renderedCategory === "cat_gpu" && root.gpuAvailable) {
                return [
                    { id: "gpu_igpu",   label: root._pendingGpuAction === "gpu:Integrated" ? "Confirm?" : "iGPU",   icon: "eco",    active: root.gpuMode === "Integrated", pending: root._pendingGpuAction === "gpu:Integrated", danger: false, kind: "gpu", key: "Integrated" },
                    { id: "gpu_hybrid", label: root._pendingGpuAction === "gpu:Hybrid" ? "Confirm?" : "Hybrid",     icon: "memory", active: root.gpuMode === "Hybrid",     pending: root._pendingGpuAction === "gpu:Hybrid",     danger: false, kind: "gpu", key: "Hybrid" }
                ];
            }
            if (_renderedCategory === "cat_power") {
                return [
                    { id: "pwr_lock",     label: "Lock",   icon: "lock",               active: false, pending: false, danger: false, kind: "power", key: "lock",     confirm: false },
                    { id: "pwr_suspend",  label: "Sleep",  icon: "bedtime",            active: false, pending: false, danger: false, kind: "power", key: "suspend",  confirm: false },
                    { id: "pwr_logout",   label: root.pendingPowerAction === "logout" ? "Sure?" : "LogOut",  icon: "logout",             active: false, pending: root.pendingPowerAction === "logout",   danger: false, kind: "power", key: "logout",   confirm: true },
                    { id: "pwr_reboot",   label: root.pendingPowerAction === "reboot" ? "Sure?" : "Reboot",  icon: "restart_alt",        active: false, pending: root.pendingPowerAction === "reboot",   danger: false, kind: "power", key: "reboot",   confirm: true },
                    { id: "pwr_poweroff", label: root.pendingPowerAction === "poweroff" ? "Sure?" : "Off",   icon: "power_settings_new", active: false, pending: root.pendingPowerAction === "poweroff", danger: true,  kind: "power", key: "poweroff", confirm: true }
                ];
            }
            return [];
        }

        function sliceGeometry(ringIndex, idx, count) {
            const rIn = ringIndex === 0 ? 90 : 198;
            const rOut = ringIndex === 0 ? 190 : 306;
            const gap = 0.024;
            const totalSpan = Math.PI / 2;
            const step = totalSpan / Math.max(1, count);
            const a0 = Math.PI / 2 + idx * step + gap / 2;
            const a1 = Math.PI / 2 + (idx + 1) * step - gap / 2;
            const aMid = (a0 + a1) / 2;
            const rMid = (rIn + rOut) / 2;
            return { rIn: rIn, rOut: rOut, a0: a0, a1: a1, aMid: aMid, rMid: rMid };
        }

        function hitTest(mx, my) {
            const dx = mx - cx;
            const dy = my - cy;
            const r = Math.sqrt(dx * dx + dy * dy);
            if (r < 86) return { id: "hub", ring: -1 };
            const a = Math.atan2(dy, dx);
            if (a < Math.PI / 2 - 0.02 || a > Math.PI + 0.02) return { id: "", ring: -1 };
            if (r >= 90 && r <= 192) {
                const count = innerSlices.length;
                const step = (Math.PI / 2) / count;
                const idx = Math.max(0, Math.min(count - 1, Math.floor((a - Math.PI / 2) / step)));
                return { id: innerSlices[idx].id, ring: 0, item: innerSlices[idx] };
            }
            if (activeCategory !== "" && outerSlices.length > 0 && r >= 196 && r <= 308) {
                const count = outerSlices.length;
                const step = (Math.PI / 2) / count;
                const idx = Math.max(0, Math.min(count - 1, Math.floor((a - Math.PI / 2) / step)));
                return { id: outerSlices[idx].id, ring: 1, item: outerSlices[idx] };
            }
            return { id: "", ring: -1 };
        }

        function activateHit(hit) {
            if (!hit || !hit.id) return;
            if (hit.id === "hub") {
                root.pinnedOpen = !root.pinnedOpen;
                return;
            }
            if (hit.ring === 0 && hit.item) {
                if (hit.item.id === "bat_saver") {
                    root.toggleBatterySaver();
                } else if (hit.item.hasSub) {
                    activeCategory = (activeCategory === hit.item.id) ? "" : hit.item.id;
                    innerCanvas.requestPaint();
                    outerCanvas.requestPaint();
                }
                return;
            }
            if (hit.ring === 1 && hit.item) {
                const s = hit.item;
                if (s.kind === "profile") root.setPowerProfile(s.key);
                else if (s.kind === "gpu") root.setGpuMode(s.key);
                else if (s.kind === "power") root.triggerPower(s.key, s.confirm);
            }
        }

        mask: Region {
            item: notchMaskItem
        }

        Item {
            id: notchMaskItem
            anchors.top: parent.top
            anchors.right: parent.right
            width: (root.isOpen || wheelRoot.visible) ? ((win.activeCategory !== "" || outerRingItem.visible) ? 340 : 210) : 24
            height: (root.isOpen || wheelRoot.visible) ? ((win.activeCategory !== "" || outerRingItem.visible) ? 340 : 210) : 24
        }

        Connections {
            target: root
            function onBatterySaverChanged() { innerCanvas.requestPaint(); outerCanvas.requestPaint(); }
            function onPowerProfileChanged() { innerCanvas.requestPaint(); outerCanvas.requestPaint(); }
            function onGpuModeChanged() { innerCanvas.requestPaint(); outerCanvas.requestPaint(); }
            function on_PendingGpuActionChanged() { innerCanvas.requestPaint(); outerCanvas.requestPaint(); }
            function onPendingPowerActionChanged() { innerCanvas.requestPaint(); outerCanvas.requestPaint(); }
            function onThemeModeChanged() { innerCanvas.requestPaint(); outerCanvas.requestPaint(); }
            function onAccentColorChanged() { innerCanvas.requestPaint(); outerCanvas.requestPaint(); }
            function onPinnedOpenChanged() { innerCanvas.requestPaint(); }
            function onIsOpenChanged() {
                if (root.isOpen) {
                    root.refreshPowerDraw();
                } else {
                    win.activeCategory = "";
                    win.hoveredSliceId = "";
                }
                innerCanvas.requestPaint();
                outerCanvas.requestPaint();
            }
        }

        // Invisible flush corner hover trigger (no visible dot when collapsed)
        Item {
            id: cornerHitZone
            visible: !root.isOpen
            anchors.top: parent.top
            anchors.right: parent.right
            width: 24
            height: 24

            HoverHandler {
                id: dotHover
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

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    closeDelay.stop();
                    layerCollapseTimer.stop();
                    root.hoverOpen = true;
                }
            }
        }

        // Layered Radial Color-Wheel Palette (pure scale stacking, no fade)
        Item {
            id: wheelRoot
            anchors.fill: parent
            opacity: 1.0
            scale: root.isOpen ? 1.0 : 0.02
            visible: root.isOpen || scale > 0.03
            transformOrigin: Item.TopRight

            Behavior on scale { NumberAnimation { duration: 480; easing.type: Easing.InOutCubic } }

            // Layer 2: Outer Ring (stacks underneath Layer 1 with no fade)
            Item {
                id: outerRingItem
                anchors.fill: parent
                opacity: 1.0
                scale: win.activeCategory !== "" ? 1.0 : 0.34
                transformOrigin: Item.TopRight
                visible: win.activeCategory !== "" || scale > 0.36
                onVisibleChanged: {
                    if (!visible && win.activeCategory === "") {
                        win._renderedCategory = "";
                    }
                }

                Behavior on scale { NumberAnimation { duration: 460; easing.type: Easing.InOutCubic } }

                Canvas {
                    id: outerCanvas
                    anchors.fill: parent
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        const outList = win.outerSlices;
                        if (!outList || outList.length === 0) return;

                        const cx = win.cx;
                        const cy = win.cy;

                        // Outer ring backdrop arc
                        ctx.beginPath();
                        ctx.arc(cx, cy, 310, Math.PI / 2, Math.PI, false);
                        ctx.arc(cx, cy, 194, Math.PI, Math.PI / 2, true);
                        ctx.closePath();
                        ctx.fillStyle = root.bgColor.toString();
                        ctx.fill();
                        ctx.lineWidth = root.isNeoLight ? 2 : 1;
                        ctx.strokeStyle = root.borderColor.toString();
                        ctx.stroke();

                        for (let i = 0; i < outList.length; i++) {
                            const s = outList[i];
                            const g = win.sliceGeometry(1, i, outList.length);
                            const hov = win.hoveredSliceId === s.id;

                            ctx.beginPath();
                            ctx.arc(cx, cy, g.rOut, g.a0, g.a1, false);
                            ctx.arc(cx, cy, g.rIn, g.a1, g.a0, true);
                            ctx.closePath();

                            if (s.pending) {
                                ctx.fillStyle = s.danger ? "#66ef4444" : (root.isNeoLight ? "#fef3c7" : "#78350f");
                            } else if (s.active) {
                                ctx.fillStyle = root.accentColor.toString();
                            } else if (hov) {
                                ctx.fillStyle = s.danger ? "#33ef4444" : root.surfaceHover.toString();
                            } else {
                                ctx.fillStyle = root.surfaceCard.toString();
                            }
                            ctx.fill();
                            ctx.lineWidth = root.isNeoLight ? 2 : 1;
                            ctx.strokeStyle = s.pending
                                ? (s.danger ? "#ef4444" : (root.isNeoLight ? "#b45309" : "#fbbf24"))
                                : root.borderColor.toString();
                            ctx.stroke();
                        }
                    }
                }

                Repeater {
                    model: win.outerSlices
                    Item {
                        required property var modelData
                        required property int index
                        readonly property var geom: win.sliceGeometry(1, index, win.outerSlices.length)
                        x: win.cx + geom.rMid * Math.cos(geom.aMid) - width / 2
                        y: win.cy + geom.rMid * Math.sin(geom.aMid) - height / 2
                        width: 56
                        height: 40

                        Column {
                            anchors.centerIn: parent
                            spacing: 2
                            NotchIcon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                glyph: modelData.icon
                                size: 17
                                color: modelData.pending
                                    ? (modelData.danger ? (root.isNeoLight ? "#dc2626" : "#f87171") : (root.isNeoLight ? "#92400e" : "#fcd34d"))
                                    : (modelData.active
                                        ? root.textOnAccent
                                        : (modelData.danger ? (root.isNeoLight ? "#dc2626" : "#f87171") : root.accentText))
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.label
                                font.family: root.uiFont
                                font.pixelSize: 9
                                font.bold: modelData.active || modelData.pending || root.isNeo
                                color: modelData.pending
                                    ? (modelData.danger ? (root.isNeoLight ? "#991b1b" : "#fecaca") : (root.isNeoLight ? "#92400e" : "#fcd34d"))
                                    : (modelData.active ? root.textOnAccent : root.textPrimary)
                            }
                        }
                    }
                }
            }

            // Layer 1: Hub + Category Ring
            Canvas {
                id: innerCanvas
                anchors.fill: parent
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);

                    const cx = win.cx;
                    const cy = win.cy;

                    // Layer 1 backdrop arc
                    ctx.beginPath();
                    ctx.moveTo(cx, cy);
                    ctx.arc(cx, cy, 194, Math.PI / 2, Math.PI, false);
                    ctx.closePath();
                    ctx.fillStyle = root.bgColor.toString();
                    ctx.fill();
                    ctx.lineWidth = root.isNeoLight ? 2.5 : 1.2;
                    ctx.strokeStyle = root.borderColor.toString();
                    ctx.stroke();

                    // Inner hub
                    const hubHov = win.hoveredSliceId === "hub";
                    ctx.beginPath();
                    ctx.moveTo(cx, cy);
                    ctx.arc(cx, cy, 84, Math.PI / 2, Math.PI, false);
                    ctx.closePath();
                    ctx.fillStyle = root.pinnedOpen
                        ? root.accentAlpha(0.22).toString()
                        : (hubHov ? root.surfaceHover.toString() : root.surfaceCard.toString());
                    ctx.fill();
                    ctx.lineWidth = root.isNeoLight ? 2 : 1;
                    ctx.strokeStyle = root.borderColor.toString();
                    ctx.stroke();

                    // Category slices
                    const inList = win.innerSlices;
                    for (let i = 0; i < inList.length; i++) {
                        const s = inList[i];
                        const g = win.sliceGeometry(0, i, inList.length);
                        const hov = win.hoveredSliceId === s.id;

                        ctx.beginPath();
                        ctx.arc(cx, cy, g.rOut, g.a0, g.a1, false);
                        ctx.arc(cx, cy, g.rIn, g.a1, g.a0, true);
                        ctx.closePath();

                        if (s.pending) {
                            ctx.fillStyle = root.isNeoLight ? "#fef3c7" : "#78350f";
                        } else if (s.active) {
                            ctx.fillStyle = (s.colorType === "saver")
                                ? (root.isNeoLight ? "#86efac" : "#166534")
                                : root.accentColor.toString();
                        } else {
                            ctx.fillStyle = hov ? root.surfaceHover.toString() : root.surfaceCard.toString();
                        }
                        ctx.fill();
                        ctx.lineWidth = root.isNeoLight ? 2 : 1;
                        ctx.strokeStyle = s.pending
                            ? (root.isNeoLight ? "#b45309" : "#fbbf24")
                            : root.borderColor.toString();
                        ctx.stroke();
                    }
                }
            }

            // Hub content (Battery % + W + Pin indicator)
            Column {
                x: win.cx - 68
                y: win.cy + 12
                width: 60
                spacing: 2

                NotchIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    glyph: root.batterySaver
                        ? "battery_saver"
                        : (root.batteryCharging ? "battery_charging_full" : "battery_std")
                    size: 16
                    color: root.batterySaver
                        ? (root.isNeoLight ? "#15803d" : "#4ade80")
                        : root.accentText
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.batteryAvailable ? (root.batteryPct + "%") : "PWR"
                    font.family: root.monoFont
                    font.pixelSize: 12
                    font.bold: true
                    color: root.textPrimary
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: root.batteryAvailable && root.showPowerUsage
                    text: root.powerDrawWatts > 0.1
                        ? ((root.batteryCharging ? "+" : "-") + root.powerDrawWatts.toFixed(1) + "W")
                        : ("0.0W " + (root.batteryStatusText === "Charging" ? "CHG" : "AC"))
                    font.family: root.monoFont
                    font.pixelSize: 9
                    font.bold: true
                    color: root.batteryCharging
                        ? (root.isNeoLight ? "#15803d" : "#4ade80")
                        : (root.powerDrawWatts > 18 ? (root.isNeoLight ? "#dc2626" : "#f87171") : root.accentText)
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.pinnedOpen ? "PINNED" : "PIN"
                    font.family: root.uiFont
                    font.pixelSize: 7
                    font.bold: true
                    color: root.pinnedOpen ? root.accentText : root.textMuted
                }
            }

            // Category Ring icons & labels
            Repeater {
                model: win.innerSlices
                Item {
                    required property var modelData
                    required property int index
                    readonly property var geom: win.sliceGeometry(0, index, win.innerSlices.length)
                    x: win.cx + geom.rMid * Math.cos(geom.aMid) - width / 2
                    y: win.cy + geom.rMid * Math.sin(geom.aMid) - height / 2
                    width: 48
                    height: 36

                    Column {
                        anchors.centerIn: parent
                        spacing: 1
                        NotchIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            glyph: modelData.icon
                            size: 15
                            color: modelData.pending
                                ? (root.isNeoLight ? "#92400e" : "#fcd34d")
                                : (modelData.active
                                    ? (modelData.colorType === "saver" ? (root.isNeoLight ? "#14532d" : "#4ade80") : root.textOnAccent)
                                    : root.textPrimary)
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.label
                            font.family: root.uiFont
                            font.pixelSize: 8
                            font.bold: modelData.active || modelData.pending || root.isNeo
                            color: modelData.pending
                                ? (root.isNeoLight ? "#92400e" : "#fcd34d")
                                : (modelData.active
                                    ? (modelData.colorType === "saver" ? (root.isNeoLight ? "#14532d" : "#4ade80") : root.textOnAccent)
                                    : root.textPrimary)
                        }
                    }
                }
            }

            // Status / error banner tucked along left edge when active
            Rectangle {
                visible: root.gpuSwitchMessage !== "" || root.gpuSwitchError !== "" || root.powerActionError !== ""
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.topMargin: 8
                anchors.leftMargin: 6
                width: 190
                height: msgTxt.implicitHeight + 8
                radius: root.isNeo ? 0 : 6
                color: root.bgColor
                border.width: 1
                border.color: (root.gpuSwitchError !== "" || root.powerActionError !== "")
                    ? (root.isNeoLight ? "#b91c1c" : "#f87171")
                    : (root.isNeoLight ? "#b45309" : "#fbbf24")
                Text {
                    id: msgTxt
                    anchors.fill: parent
                    anchors.margins: 4
                    text: root.gpuSwitchError !== "" ? root.gpuSwitchError
                        : (root.powerActionError !== "" ? root.powerActionError : root.gpuSwitchMessage)
                    font.family: root.uiFont
                    font.pixelSize: 8
                    color: (root.gpuSwitchError !== "" || root.powerActionError !== "")
                        ? (root.isNeoLight ? "#b91c1c" : "#f87171")
                        : (root.isNeoLight ? "#b45309" : "#fbbf24")
                    wrapMode: Text.Wrap
                }
            }

            // Polar MouseArea for progressive hover + click
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: win.hoveredSliceId !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
                onEntered: {
                    // Let onPositionChanged decide based on actual wheel hit-testing
                }
                onExited: {
                    win.hoveredSliceId = "";
                    innerCanvas.requestPaint();
                    outerCanvas.requestPaint();
                    openDelay.stop();
                    if (!root.pinnedOpen) closeDelay.restart();
                }
                onPositionChanged: mouse => {
                    const hit = win.hitTest(mouse.x, mouse.y);
                    if (hit.id !== win.hoveredSliceId) {
                        win.hoveredSliceId = hit.id;
                        if (hit.ring === 0 && hit.item) {
                            if (hit.item.hasSub && win.activeCategory !== hit.item.id) {
                                win.activeCategory = hit.item.id;
                            } else if (!hit.item.hasSub && win.activeCategory !== "") {
                                win.activeCategory = "";
                            }
                        }
                        innerCanvas.requestPaint();
                        outerCanvas.requestPaint();
                    }
                    if (hit.id !== "") {
                        closeDelay.stop();
                        layerCollapseTimer.stop();
                    } else if (!root.pinnedOpen) {
                        openDelay.stop();
                        if (!closeDelay.running && !layerCollapseTimer.running)
                            closeDelay.restart();
                    }
                }
                onClicked: mouse => {
                    const hit = win.hitTest(mouse.x, mouse.y);
                    if (hit.id !== "") win.activateHit(hit);
                }
            }
        }
    }
}
