import QtQuick
import qs.Commons as Commons

Rectangle {
  id: root

  property string text: ""
  property bool active: false
  property bool primary: false
  signal clicked()

  implicitWidth: label.implicitWidth + 24
  implicitHeight: 30
  radius: Commons.Style.cornerRadius - 4
  color: primary
    ? Commons.Color.accent
    : (active || mouse.containsMouse ? Commons.Color.bar.hover : Commons.Color.bar.pill)
  border.width: primary ? 0 : 1
  border.color: Commons.Color.popups.border

  Text {
    id: label
    anchors.centerIn: parent
    text: root.text
    color: root.primary ? "#0b1019" : Commons.Color.popups.text
    font.family: Commons.Style.font.family
    font.pixelSize: Commons.Style.font.size
    font.weight: root.primary ? Font.DemiBold : Font.Medium
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
