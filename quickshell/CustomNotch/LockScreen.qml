import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pam
import Quickshell.Wayland
import Dotfiles.CustomNotchLogic 1.0 as LockLogic

Scope {
    id: lockScope
    required property var state

    property string errorText: ""
    property bool authenticating: false
    property string _pendingPassword: ""
    property string currentPassword: ""

    readonly property bool isNeoLight: state.isNeoLight
    readonly property color accentColor: state.accentColor
    readonly property color bgColor: isNeoLight
        ? Qt.rgba(state.bgTintR, state.bgTintG, state.bgTintB, 0.94)
        : Qt.rgba(0.03, 0.04, 0.05, 0.88)
    readonly property color textPrimary: isNeoLight ? state.fgColor : "#eef5f0"
    readonly property color textMuted: isNeoLight ? state.fgMutedColor : "#8ea096"
    readonly property string uiFont: isNeoLight ? "Miracode" : "DejaVu Sans"
    readonly property string monoFont: isNeoLight ? "Miracode" : "JetBrainsMono Nerd Font Mono"

    function submitPassword() {
        if (authenticating || currentPassword.length === 0) return;
        errorText = "";
        authenticating = true;
        _pendingPassword = currentPassword;
        if (!pam.start()) {
            authenticating = false;
            _pendingPassword = "";
            errorText = "PAM failed to start";
        } else {
            pamTimeout.restart();
        }
    }

    Connections {
        target: lockScope.state
        function onLockedChanged() {
            if (lockScope.state.locked) {
                pamTimeout.stop();
                lockScope.authenticating = false;
                lockScope._pendingPassword = "";
                lockScope.currentPassword = "";
                lockScope.errorText = "";
            }
        }
    }

    Timer {
        id: pamTimeout
        interval: 10000
        repeat: false
        onTriggered: {
            if (lockScope.authenticating) {
                pam.abort();
                lockScope.authenticating = false;
                lockScope._pendingPassword = "";
                lockScope.errorText = "Authentication timed out";
            }
        }
    }

    PamContext {
        id: pam
        config: "hyprlock"
        user: Quickshell.env("USER")

        onResponseRequiredChanged: {
            if (responseRequired && lockScope.authenticating) {
                pam.respond(lockScope._pendingPassword);
            }
        }

        onCompleted: result => {
            pamTimeout.stop();
            lockScope.authenticating = false;
            lockScope._pendingPassword = "";
            if (result === PamResult.Success) {
                lockScope.currentPassword = "";
                lockScope.errorText = "";
                lockScope.state.locked = false;
            } else {
                lockScope.currentPassword = "";
                lockScope.errorText = pam.message || "Wrong password";
                shakeTrigger.restart();
            }
        }

        onError: err => {
            pamTimeout.stop();
            lockScope.authenticating = false;
            lockScope._pendingPassword = "";
            lockScope.errorText = PamError.toString(err) || "Authentication error";
            shakeTrigger.restart();
        }
    }

    Timer {
        id: shakeTrigger
        interval: 10
        repeat: false
        onTriggered: lockScope.shakeCount++
    }
    property int shakeCount: 0

    WlSessionLock {
        id: sessionLock
        locked: lockScope.state.locked

        WlSessionLockSurface {
            id: lockSurface

            Rectangle {
                anchors.fill: parent
                color: "#06080a"

                TapHandler {
                    onTapped: pwInput.forceActiveFocus()
                }

                Image {
                    id: lockWallImg
                    anchors.fill: parent
                    source: lockScope.state.activeWallpaper ? ("file://" + lockScope.state.activeWallpaper) : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: false
                    visible: lockNotch.expandProgress < 0.01
                }

                // Frosted wallpaper blur when lock notch glides to center
                MultiEffect {
                    anchors.fill: lockWallImg
                    source: lockWallImg
                    visible: lockNotch.expandProgress >= 0.01
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blurMax: 48
                    blur: 0.85 * lockNotch.expandProgress
                }

                // Frosted dark glass scrim (prevents white washout)
                Rectangle {
                    anchors.fill: parent
                    color: Qt.rgba(0.03, 0.04, 0.05, 0.12 + 0.34 * lockNotch.expandProgress)
                }

                // Minimal Borderless Lock Notch (top-center pill -> glides & grows continuously to screen center)
                Rectangle {
                    id: lockNotch
                    readonly property bool notchExpanded: lockState.expanded

                    property real expandProgress: notchExpanded ? 1.0 : 0.0
                    Behavior on expandProgress { NumberAnimation { duration: 700; easing.type: Easing.InOutCubic } }

                    readonly property real expandedH: notchCol.implicitHeight + 20
                    readonly property real centerY: Math.round((parent.height - expandedH) / 2)

                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.horizontalCenterOffset: shakeX
                    y: lockSurface.visible ? (6 + (centerY - 6) * expandProgress) : -height
                    width: 108 + (300 - 108) * expandProgress
                    height: 22 + (expandedH - 22) * expandProgress
                    radius: 11 + (18 - 11) * expandProgress
                    color: lockScope.bgColor
                    border.width: 0
                    clip: true

                    property real shakeX: 0

                    HoverHandler { id: lockNotchHover }

                    LockLogic.LockNotchState {
                        id: lockState
                        hovered: lockNotchHover.hovered
                        hasPassword: lockScope.currentPassword.length > 0
                        authenticating: lockScope.authenticating
                        errorText: lockScope.errorText
                    }

                    // Minimal idle pill
                    Row {
                        anchors.centerIn: parent
                        spacing: 5
                        visible: !lockNotch.notchExpanded && lockNotch.width < 160

                        NotchIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            glyph: "lock"
                            size: 12
                            color: lockScope.accentColor
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Qt.formatTime(lockScope.state.now, "h:mm")
                            font.family: lockScope.monoFont
                            font.pixelSize: 10
                            font.bold: true
                            color: lockScope.textPrimary
                        }
                    }

                    Connections {
                        target: lockScope
                        function onShakeCountChanged() {
                            notchShake.restart();
                        }
                    }

                    SequentialAnimation {
                        id: notchShake
                        NumberAnimation { target: lockNotch; property: "shakeX"; to: -10; duration: 55 }
                        NumberAnimation { target: lockNotch; property: "shakeX"; to: 10; duration: 55 }
                        NumberAnimation { target: lockNotch; property: "shakeX"; to: -7; duration: 55 }
                        NumberAnimation { target: lockNotch; property: "shakeX"; to: 7; duration: 55 }
                        NumberAnimation { target: lockNotch; property: "shakeX"; to: 0; duration: 55 }
                    }

                    ColumnLayout {
                        id: notchCol
                        opacity: lockNotch.notchExpanded ? 1 : 0
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 6
                        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }

                        // Minimal Password Input Row (no inner box, no arrow)
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            spacing: 8

                            NotchIcon {
                                glyph: lockScope.authenticating ? "lock_open" : "lock"
                                size: 15
                                color: lockScope.errorText !== "" ? "#ef4444" : lockScope.accentColor
                            }

                            TextInput {
                                id: pwInput
                                Layout.fillWidth: true
                                echoMode: TextInput.Password
                                passwordCharacter: "•"
                                font.family: lockScope.monoFont
                                font.pixelSize: 13
                                color: lockScope.textPrimary
                                focus: true
                                enabled: !lockScope.authenticating
                                text: lockScope.currentPassword
                                onTextChanged: {
                                    lockScope.currentPassword = text;
                                    if (lockScope.errorText !== "" && text.length > 0) {
                                        lockScope.errorText = "";
                                    }
                                }
                                Keys.onReturnPressed: lockScope.submitPassword()
                                Keys.onEnterPressed: lockScope.submitPassword()
                                Keys.onEscapePressed: {
                                    text = "";
                                    lockScope.currentPassword = "";
                                    lockScope.errorText = "";
                                }

                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: lockScope.authenticating ? "Checking..." : "Password..."
                                    font.family: lockScope.uiFont
                                    font.pixelSize: 11
                                    color: lockScope.textMuted
                                    visible: pwInput.text.length === 0
                                }
                            }
                        }

                        // Error message (if wrong password)
                        Text {
                            visible: lockScope.errorText !== ""
                            text: lockScope.errorText
                            font.family: lockScope.uiFont
                            font.pixelSize: 10
                            font.bold: true
                            color: "#ef4444"
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }
                }

                // Keep focus on password input when surface becomes visible or lock activates
                Connections {
                    target: lockSurface
                    function onVisibleChanged() {
                        if (lockSurface.visible) {
                            pwInput.forceActiveFocus();
                        }
                    }
                }

                Connections {
                    target: lockScope.state
                    function onLockedChanged() {
                        if (lockScope.state.locked && lockSurface.visible) {
                            pwInput.forceActiveFocus();
                        }
                    }
                }
            }
        }
    }
}
