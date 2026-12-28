import QtQuick
import Quickshell.Wayland

Item {
  id: thumbRoot
  property var captureObj: null
  readonly property bool hasFrame: scView.hasContent

  ScreencopyView {
    id: scView
    anchors.fill: parent
    captureSource: thumbRoot.captureObj
    live: !thumbRoot.hasFrame
    paintCursor: false
    constraintSize: Qt.size(Math.max(160, Math.round(thumbRoot.width)), Math.max(90, Math.round(thumbRoot.height)))
    visible: hasContent
  }
}
