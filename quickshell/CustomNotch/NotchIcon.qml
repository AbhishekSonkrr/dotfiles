import QtQuick

Text {
    property string glyph: ""
    property real size: 16
    property bool filled: false

    text: glyph
    font.family: "Material Symbols Rounded"
    font.pixelSize: size
    font.weight: Font.Normal
    font.variableAxes: ({ "FILL": filled ? 1 : 0, "GRAD": 0, "opsz": Math.round(size), "wght": 400 })
    verticalAlignment: Text.AlignVCenter
    horizontalAlignment: Text.AlignHCenter
    renderType: Text.NativeRendering
}
