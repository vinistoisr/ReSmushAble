import QtQuick

// One letter tile: letter, points in the corner, a row of use squares.
// bonus = the x2 letter (drawn black). pending = times it is in the current word
// (picked tiles get a thick double ring).
Rectangle {
    id: t
    property var tile
    property bool bonus: false
    property int uses: 0
    property int pending: 0
    signal hit()
    readonly property bool picked: pending > 0
    readonly property int remaining: uses - pending
    readonly property bool inverted: bonus
    readonly property int totalUses: t.tile ? t.tile.u : 0
    readonly property int sqSize: totalUses > 9 ? 20 : 26
    readonly property int sqSpace: totalUses > 9 ? 6 : 10

    width: 400; height: 240; radius: 16
    color: inverted ? "black" : "white"
    border.width: picked ? 10 : 4
    border.color: inverted ? "white" : "black"
    opacity: uses <= 0 ? 0.35 : 1

    // picked tiles get a black outer ring so they stand out either way
    Rectangle {
        visible: t.picked
        anchors.fill: parent; anchors.margins: -12
        radius: 22; color: "transparent"; border.width: 6; border.color: "black"
    }
    Text { font.family: "Noto Sans";
        anchors.centerIn: parent; anchors.verticalCenterOffset: -16
        text: t.tile ? t.tile.t : ""
        font.pixelSize: 120; font.bold: true
        color: t.inverted ? "white" : "black"
    }
    Text { font.family: "Noto Sans";
        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 16
        text: t.tile ? t.tile.p : ""
        font.pixelSize: 36; font.bold: true
        color: t.inverted ? "white" : "black"
    }
    Text { font.family: "Noto Sans";
        visible: t.bonus
        anchors.left: parent.left; anchors.top: parent.top; anchors.margins: 16
        text: "x2"; font.pixelSize: 40; font.bold: true
        color: t.inverted ? "white" : "black"
    }
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 18
        spacing: t.sqSpace
        Repeater {
            model: t.totalUses
            Rectangle {
                required property int index
                width: t.sqSize; height: t.sqSize
                border.width: 3; border.color: t.inverted ? "white" : "black"
                color: index < t.remaining ? (t.inverted ? "white" : "black") : "transparent"
            }
        }
    }
    MouseArea { anchors.fill: parent; onPressed: t.hit() }
}
