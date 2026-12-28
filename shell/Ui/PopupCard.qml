import QtQuick
import Quickshell
import qs.Commons as Commons

PopupWindow {
  id: root

  property Item anchorItem: null
  property var bar: null
  property var owner: null
  property bool open: false
  property real contentWidth: 320
  property real contentHeight: 240
  default property alias contentData: body.data

  visible: open
  color: "transparent"
  implicitWidth: Math.max(40, contentWidth + 24)
  implicitHeight: Math.max(40, contentHeight + 24)

  anchor {
    item: root.anchorItem
    edges: (root.bar && root.bar.position === "bottom") ? Edges.Top : Edges.Bottom
    gravity: (root.bar && root.bar.position === "bottom") ? Edges.Top : Edges.Bottom
  }

  function fittedContentWidth(w) {
    const maxW = (anchorItem && anchorItem.QsWindow && anchorItem.QsWindow.screen)
      ? Math.max(240, anchorItem.QsWindow.screen.width - 32)
      : 1200
    return Math.min(Number(w || 320), maxW)
  }

  function fittedContentHeight(h) {
    const maxH = (anchorItem && anchorItem.QsWindow && anchorItem.QsWindow.screen)
      ? Math.max(200, anchorItem.QsWindow.screen.height - 96)
      : 720
    return Math.min(Number(h || 240), maxH)
  }

  Rectangle {
    anchors.fill: parent
    anchors.margins: 4
    radius: Commons.Style.cornerRadius + 2
    color: Commons.Color.popups.background
    border.width: 1
    border.color: Commons.Color.popups.border

    Item {
      id: body
      anchors.fill: parent
      anchors.margins: 10
    }
  }
}
