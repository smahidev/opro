import QtQuick
import qs.Commons as Commons

Rectangle {
  id: root

  property bool checked: false
  signal toggled(bool checked)

  implicitWidth: 38
  implicitHeight: 22
  radius: height / 2
  color: checked ? Commons.Color.accent : Commons.Color.bar.pill
  border.width: checked ? 0 : 1
  border.color: Commons.Color.popups.border

  Rectangle {
    width: 16
    height: 16
    radius: 8
    y: 3
    x: root.checked ? (parent.width - width - 3) : 3
    color: root.checked ? "#0b1019" : Commons.Color.popups.text
    Behavior on x {
      NumberAnimation { duration: Commons.Style.duration(140); easing.type: Easing.OutCubic }
    }
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: {
      root.checked = !root.checked
      root.toggled(root.checked)
    }
  }
}
