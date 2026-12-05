import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    Variants {
        model: Quickshell.screens

        PanelWindow {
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

            Image {
                anchors.fill: parent
                source: "file:///home/bankai/Pictures/Wallpapers/cold-dark-green.jpg"
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
        }
    }
}
