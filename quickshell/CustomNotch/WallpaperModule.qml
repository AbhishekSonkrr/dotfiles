import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root

    readonly property string defaultWallpaper: "/home/bankai/Pictures/Wallpapers/cold-dark-green.jpg"
    property string currentPath: defaultWallpaper

    FileView {
        id: wallpaperStateFile
        path: Quickshell.env("HOME") + "/.cache/quickshell_wallpaper"
        watchChanges: true

        onFileChanged: reload()
        onLoaded: {
            const p = text().trim();
            if (p.length > 0 && p !== root.currentPath) {
                root.currentPath = p;
            }
        }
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

            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.namespace: "quickshell:wallpaper"
            exclusionMode: ExclusionMode.Ignore
            color: "#07110d"

            readonly property string targetSource: "file://" + root.currentPath
            readonly property string maskDir: Quickshell.env("HOME") + "/.cache/quickshell_wall_masks"
            property bool transitionActive: false

            function maskSourceFor(path) {
                if (!path) return "";
                const slash = path.lastIndexOf("/");
                const file = slash >= 0 ? path.slice(slash + 1) : path;
                const dot = file.lastIndexOf(".");
                const stem = dot > 0 ? file.slice(0, dot) : file;
                return "file://" + maskDir + "/" + stem + ".png";
            }

            function triggerTransition() {
                if (transitionActive) {
                    shaderAnim.stop();
                    if (incomingImg.status === Image.Ready && incomingImg.source.toString().length > 0) {
                        baseImg.source = incomingImg.source;
                    }
                    transitionActive = false;
                }
                if (incomingImg.source.toString() === targetSource && incomingImg.status === Image.Ready) {
                    startShaderFx();
                    return;
                }
                incomingImg.source = targetSource;
                maskImg.source = maskSourceFor(root.currentPath);
            }

            function startShaderFx() {
                shaderAnim.stop();
                transitionActive = true;
                fxShader.progress = 0.0;
                shaderAnim.start();
            }

            onTargetSourceChanged: {
                if (!baseImg.source.toString()) {
                    baseImg.source = targetSource;
                } else if (baseImg.source.toString() !== targetSource) {
                    triggerTransition();
                }
            }

            Image {
                id: baseImg
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: true
                Component.onCompleted: source = win.targetSource
            }

            Image {
                id: incomingImg
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: true
                opacity: 1.0

                onStatusChanged: {
                    if (status === Image.Ready && win.targetSource === source.toString() && baseImg.source.toString() !== win.targetSource) {
                        win.startShaderFx();
                    }
                }
            }

            Image {
                id: maskImg
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: false
                visible: true
                opacity: 1.0
            }

            ShaderEffectSource {
                id: texA
                sourceItem: baseImg
                live: true
                hideSource: false
            }

            ShaderEffectSource {
                id: texB
                sourceItem: incomingImg
                live: true
                hideSource: true
            }

            ShaderEffectSource {
                id: texMask
                sourceItem: maskImg
                live: true
                hideSource: true
            }

            ShaderEffect {
                id: fxShader
                anchors.fill: parent
                z: 10
                visible: win.transitionActive

                property variant srcA: texA
                property variant srcB: texB
                property variant maskTex: texMask
                property real progress: 0.0
                property real aspect: win.height > 0 ? (win.width / win.height) : 1.777
                property real useMask: maskImg.status === Image.Ready ? 1.0 : 0.0

                fragmentShader: Qt.resolvedUrl("transition.frag.qsb")
            }

            NumberAnimation {
                id: shaderAnim
                target: fxShader
                property: "progress"
                from: 0.0
                to: 1.0
                duration: 2200
                easing.type: Easing.InOutCubic

                onFinished: {
                    baseImg.source = incomingImg.source;
                    win.transitionActive = false;
                }
            }
        }
    }
}
