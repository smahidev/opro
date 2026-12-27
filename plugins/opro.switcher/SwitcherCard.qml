import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: cardRoot

  property var windowItems: []
  property int selectedIndex: 0
  property int maxContainerWidth: 1120
  property bool enableLiveCapture: true

  property string activeBadgeText: "Active"
  property string emptyText: "No open windows"
  property string hintCycleText: "Cycle"
  property string hintSelectText: "Focus"
  property string hintCloseText: "Close"
  property string hintCancelText: "Cancel"

  signal indexSelected(int nextIndex)
  signal confirmed(var item)
  signal closeWindowRequested(var item)
  signal cancelRequested()

  readonly property int cardWidth: Style.space(224)
  readonly property int cardHeight: Style.space(168)
  readonly property int cardGap: Style.space(12)
  readonly property int visibleSlots: Math.max(1, Math.min(5, Math.max(1, windowItems.length)))
  readonly property int desiredCarouselWidth: visibleSlots * cardWidth + (visibleSlots - 1) * cardGap
  readonly property int innerWidth: Math.min(
    Math.max(Style.space(480), maxContainerWidth),
    Math.max(Style.space(460), desiredCarouselWidth + Style.space(32))
  )
  readonly property int carouselWidth: innerWidth - Style.space(32)
  readonly property int innerHeight: Style.space(20) + cardHeight + Style.space(16) + 1 + Style.space(40)

  readonly property var currentItem: (windowItems.length > 0 && selectedIndex >= 0 && selectedIndex < windowItems.length)
    ? windowItems[selectedIndex]
    : null

  implicitWidth: innerWidth + Style.space(24)
  implicitHeight: innerHeight + Style.space(24)
  width: implicitWidth
  height: implicitHeight

  onSelectedIndexChanged: {
    if (selectedIndex >= 0 && selectedIndex < windowItems.length) {
      carouselList.positionViewAtIndex(selectedIndex, ListView.Contain)
    }
  }

  function focusKeys() {
    keyRoot.forceActiveFocus()
  }

  function stepSelection(delta) {
    if (windowItems.length === 0) return
    var next = ((selectedIndex + delta) % windowItems.length + windowItems.length) % windowItems.length
    indexSelected(next)
  }

  component HintKeycap: Rectangle {
    id: hk
    required property string labelText
    width: Math.max(Style.space(20), hkTxt.implicitWidth + Style.space(10))
    height: Style.space(19)
    radius: Style.space(5)
    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.09)
    border.width: 1
    border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)

    Text {
      id: hkTxt
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: hk.labelText
      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.74)
      font.family: Style.font.family
      font.pixelSize: Math.max(9, Style.font.caption - 1)
      font.bold: true
    }
  }

  Item {
    id: keyRoot
    anchors.fill: parent
    focus: true

    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape) {
        event.accepted = true
        cardRoot.cancelRequested()
      } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
        event.accepted = true
        cardRoot.stepSelection(1)
      } else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
        event.accepted = true
        cardRoot.stepSelection(-1)
      } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        event.accepted = true
        if (cardRoot.currentItem) cardRoot.confirmed(cardRoot.currentItem)
      } else if (event.key === Qt.Key_Q || event.key === Qt.Key_Delete) {
        event.accepted = true
        if (cardRoot.currentItem) cardRoot.closeWindowRequested(cardRoot.currentItem)
      }
    }

    Keys.onReleased: function(event) {
      if (event.key === Qt.Key_Alt) {
        event.accepted = true
        if (cardRoot.currentItem) cardRoot.confirmed(cardRoot.currentItem)
        else cardRoot.cancelRequested()
      }
    }
  }

  // Outer shadow halo
  Rectangle {
    anchors.centerIn: modal
    width: modal.width + Style.space(12)
    height: modal.height + Style.space(12)
    radius: modal.radius + Style.space(4)
    color: Qt.rgba(0, 0, 0, 0.30)
  }

  // Main frosted-glass switcher modal
  Rectangle {
    id: modal
    anchors.centerIn: parent
    width: cardRoot.innerWidth
    height: cardRoot.innerHeight
    radius: Style.space(20)
    color: Util.alpha(Commons.Color.background, 0.88)
    border.width: 1
    border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)

    MouseArea {
      anchors.fill: parent
    }

    // Inset top inner glass sheen
    Rectangle {
      anchors.top: parent.top
      anchors.topMargin: 1
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(Style.space(48), parent.width - Math.round(parent.radius * 2.2))
      height: 1
      radius: 0.5
      color: "#ffffff"
      opacity: 0.16
    }

    Column {
      anchors.fill: parent
      spacing: 0

      // Cards carousel area
      Item {
        width: parent.width
        height: Style.space(20) + cardRoot.cardHeight + Style.space(16)

        Text {
          visible: cardRoot.windowItems.length === 0
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: cardRoot.emptyText
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.60)
          font.family: Style.font.family
          font.pixelSize: Style.font.title
        }

        ListView {
          id: carouselList
          visible: cardRoot.windowItems.length > 0
          width: Math.min(cardRoot.carouselWidth, contentWidth)
          height: cardRoot.cardHeight + Style.space(12)
          anchors.centerIn: parent
          orientation: ListView.Horizontal
          spacing: cardRoot.cardGap
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentWidth > cardRoot.carouselWidth
          model: cardRoot.windowItems

          delegate: Rectangle {
            id: winCard
            required property var modelData
            required property int index
            readonly property bool selected: index === cardRoot.selectedIndex

            anchors.verticalCenter: parent.verticalCenter
            width: cardRoot.cardWidth
            height: cardRoot.cardHeight
            radius: Style.space(12)
            scale: selected ? 1.02 : 1.0
            color: selected
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
              : (cardMouse.containsMouse
                  ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06))
            border.width: selected ? 2 : 1
            border.color: selected
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

            Behavior on scale {
              NumberAnimation { duration: Style.duration(120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
            }
            Behavior on color {
              ColorAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic }
            }

            MouseArea {
              id: cardMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: cardRoot.indexSelected(winCard.index)
              onClicked: cardRoot.confirmed(winCard.modelData)
            }

            Column {
              anchors.fill: parent
              anchors.margins: Style.space(8)
              spacing: Style.space(8)

              // Preview viewport (live ScreencopyView over crisp glass fallback)
              Rectangle {
                id: previewBox
                width: parent.width
                height: Style.space(114)
                radius: Style.space(8)
                clip: true
                gradient: Gradient {
                  GradientStop { position: 0.0; color: Qt.rgba(0.11, 0.15, 0.24, 0.85) }
                  GradientStop { position: 1.0; color: Qt.rgba(0.07, 0.09, 0.15, 0.92) }
                }
                border.width: 1
                border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

                // Decorative mini window chrome bar on fallback card (hidden when close button shows)
                Row {
                  visible: !(winCard.selected || cardMouse.containsMouse || closeMouse.containsMouse)
                  anchors.top: parent.top
                  anchors.topMargin: Style.space(7)
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(9)
                  spacing: Style.space(4)
                  opacity: 0.55
                  Rectangle { width: 5; height: 5; radius: 2.5; color: "#ff5f57" }
                  Rectangle { width: 5; height: 5; radius: 2.5; color: "#febc2e" }
                  Rectangle { width: 5; height: 5; radius: 2.5; color: "#28c840" }
                }

                // Fallback centered app badge + class caption
                Column {
                  anchors.centerIn: parent
                  spacing: Style.space(5)
                  opacity: liveLoader.item && liveLoader.item.hasFrame ? 0 : 1

                  Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Style.space(42)
                    height: Style.space(42)
                    radius: Style.space(10)
                    color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
                    border.width: 1
                    border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.36)

                    Image {
                      id: heroImg
                      anchors.centerIn: parent
                      width: Style.space(26)
                      height: Style.space(26)
                      source: winCard.modelData.iconSource || ""
                      sourceSize: Qt.size(52, 52)
                      fillMode: Image.PreserveAspectFit
                      smooth: true
                      asynchronous: true
                      visible: source !== "" && status === Image.Ready
                    }

                    Text {
                      anchors.centerIn: parent
                      visible: heroImg.status !== Image.Ready
                      textFormat: Text.PlainText
                      text: winCard.modelData.fallbackGlyph || "\u{F05AF}"
                      color: Commons.Color.accent
                      font.family: Style.font.family
                      font.pixelSize: Style.font.displayLarge
                    }
                  }

                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: previewBox.width - Style.space(24)
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    text: String(winCard.modelData.appId || "")
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    elide: Text.ElideRight
                  }
                }

                // Live Wayland window thumbnail when running on compositor
                Loader {
                  id: liveLoader
                  anchors.fill: parent
                  active: cardRoot.enableLiveCapture && !!winCard.modelData.waylandToplevel
                  source: active ? Qt.resolvedUrl("LiveThumbnail.qml") : ""
                  onLoaded: {
                    if (item) item.captureObj = winCard.modelData.waylandToplevel
                  }
                }

                // Workspace badge top-left
                Rectangle {
                  anchors.top: parent.top
                  anchors.left: parent.left
                  anchors.margins: Style.space(6)
                  width: wsBadgeText.implicitWidth + Style.space(12)
                  height: Style.space(18)
                  radius: height / 2
                  color: Qt.rgba(0.05, 0.07, 0.12, 0.78)
                  border.width: 1
                  border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.22)

                  Text {
                    id: wsBadgeText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: String(winCard.modelData.workspaceLabel || "WS 1")
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    font.bold: true
                  }
                }

                // Top-right close button on selected / hovered card
                Rectangle {
                  visible: winCard.selected || cardMouse.containsMouse || closeMouse.containsMouse
                  anchors.top: parent.top
                  anchors.right: parent.right
                  anchors.margins: Style.space(6)
                  width: Style.space(20)
                  height: Style.space(20)
                  radius: width / 2
                  color: closeMouse.containsMouse
                    ? Commons.Color.urgent
                    : Qt.rgba(0.06, 0.08, 0.14, 0.82)
                  border.width: 1
                  border.color: closeMouse.containsMouse
                    ? Commons.Color.urgent
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.26)

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "\u00D7"
                    color: "#ffffff"
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                  }

                  MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: cardRoot.closeWindowRequested(winCard.modelData)
                  }
                }
              }

              // Bottom window title & app id
              Row {
                width: parent.width
                height: Style.space(32)
                spacing: Style.space(8)

                Item {
                  width: Style.space(20)
                  height: Style.space(20)
                  anchors.verticalCenter: parent.verticalCenter

                  Image {
                    id: smallImg
                    anchors.fill: parent
                    source: winCard.modelData.iconSource || ""
                    sourceSize: Qt.size(40, 40)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    asynchronous: true
                    visible: source !== "" && status === Image.Ready
                  }

                  Text {
                    anchors.centerIn: parent
                    visible: smallImg.status !== Image.Ready
                    textFormat: Text.PlainText
                    text: winCard.modelData.fallbackGlyph || "\u{F05AF}"
                    color: winCard.selected ? Commons.Color.accent : Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                  }
                }

                Column {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width - Style.space(28)
                  spacing: 0

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: String(winCard.modelData.title || "")
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                    elide: Text.ElideRight
                  }

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: String(winCard.modelData.appId || "")
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    elide: Text.ElideRight
                  }
                }
              }
            }
          }
        }
      }

      // Hairline divider
      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
      }

      // Bottom status & keycap hints bar
      Item {
        width: parent.width
        height: Style.space(40)

        Row {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(18)
          anchors.right: hintsRow.left
          anchors.rightMargin: Style.space(12)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Rectangle {
            visible: !!(cardRoot.currentItem && cardRoot.currentItem.active)
            anchors.verticalCenter: parent.verticalCenter
            width: activeTxt.implicitWidth + Style.space(12)
            height: Style.space(19)
            radius: height / 2
            color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)

            Text {
              id: activeTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: cardRoot.activeBadgeText
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
              font.bold: true
            }
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(Style.space(40), parent.width - (cardRoot.currentItem && cardRoot.currentItem.active ? Style.space(64) : 0))
            textFormat: Text.PlainText
            text: cardRoot.currentItem ? String(cardRoot.currentItem.title || "") : ""
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
            elide: Text.ElideRight
          }
        }

        Row {
          id: hintsRow
          anchors.right: parent.right
          anchors.rightMargin: Style.space(18)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(12)

          Row {
            spacing: Style.space(5)
            HintKeycap { labelText: "Tab" }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: cardRoot.hintCycleText
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
            }
          }

          Row {
            spacing: Style.space(5)
            HintKeycap { labelText: "\u21B5" }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: cardRoot.hintSelectText
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
            }
          }

          Row {
            spacing: Style.space(5)
            HintKeycap { labelText: "Q" }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: cardRoot.hintCloseText
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
            }
          }

          Row {
            spacing: Style.space(5)
            HintKeycap { labelText: "Esc" }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: cardRoot.hintCancelText
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
            }
          }
        }
      }
    }
  }
}
