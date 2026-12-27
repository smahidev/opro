import QtQuick
import QtQuick.Controls

Rectangle {
    id: badge

    property string labelText: ""
    property color badgeColor: Qt.alpha(theme.foreground, 0.10)
    property color textColor: theme.foreground
    property color borderColor: "transparent"
    property int borderWidth: 0

    implicitHeight: 24
    implicitWidth: pillLbl.implicitWidth + 16
    radius: Math.min(12, theme.radius > 0 ? theme.radius : 12)
    color: badge.badgeColor
    border.width: badge.borderWidth
    border.color: badge.borderColor

    Label {
        id: pillLbl
        anchors.centerIn: parent
        text: badge.labelText
        textFormat: Text.PlainText
        color: badge.textColor
        font.pixelSize: 11
        font.weight: Font.Medium
    }
}
