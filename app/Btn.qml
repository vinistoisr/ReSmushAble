import QtQuick

Rectangle {
    id: b
    property int w: 300
    property int h: 104
    property int fontSize: 44
    property string label: ""
    property bool dark: false
    property bool active: true
    signal hit()
    width: w; height: h; radius: 14
    color: dark ? "black" : "white"
    border.width: 4; border.color: "black"
    opacity: active ? 1 : 0.3
    Text { font.family: "Noto Sans";
        anchors.centerIn: parent
        text: b.label; font.pixelSize: b.fontSize; font.bold: true
        color: b.dark ? "white" : "black"
    }
    MouseArea { anchors.fill: parent; enabled: b.active; onPressed: b.hit() }
}
