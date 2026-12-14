import QtQuick

Rectangle {
    id: sw

    property var theme: null
    property bool checked: false
    property bool busy: false
    signal toggled()

    readonly property bool _isNeo: theme ? theme.isNeo : false
    readonly property color _accent: theme ? theme.accentColor : "#3b82f6"
    readonly property color _surfaceHover: theme ? theme.surfaceHover : "#27272a"
    readonly property color _border: theme ? theme.borderColor : "#3f3f46"
    readonly property int _borderWidth: theme ? theme.cardBorderWidth : 1
    readonly property color _knobOn: theme ? theme.textOnAccent : "#ffffff"
    readonly property color _knobOff: theme ? theme.textSecondary : "#a1a1aa"

    implicitWidth: 44
    implicitHeight: 24
    radius: _isNeo ? 0 : 12
    color: checked ? _accent : _surfaceHover
    border.width: _borderWidth
    border.color: checked ? _accent : _border
    opacity: busy ? 0.65 : 1.0

    Behavior on color { ColorAnimation { duration: 150 } }

    Rectangle {
        width: 18
        height: 18
        radius: sw._isNeo ? 0 : 9
        y: (parent.height - height) / 2
        x: sw.checked ? (parent.width - width - 3) : 3
        color: sw.checked ? sw._knobOn : sw._knobOff
        Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: sw.busy ? Qt.WaitCursor : Qt.PointingHandCursor
        enabled: !sw.busy
        onClicked: sw.toggled()
    }
}
