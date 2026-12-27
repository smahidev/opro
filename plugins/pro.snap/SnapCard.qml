import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SnapModel.js" as Model

Item {
  id: cardRoot

  property var layouts: Model.getLayouts()
  property var flatZones: Model.flattenZones(layouts)
  property int selectedFlatIndex: 0
  property int hoveredFlatIndex: -1
  property string barPosition: "top"

  property string targetAppName: ""
  property string targetWindowTitle: ""
  property bool hasTargetWindow: false

  Translations {
    id: snapStrings
    directory: Qt.resolvedUrl("i18n")
  }

  property string titleText: snapStrings.t("sn.title")
  property string noWindowText: snapStrings.t("sn.noWindow")
  property string hintDigitsText: snapStrings.t("sn.hintDigits")
  property string hintArrowsText: snapStrings.t("sn.hintArrows")
  property string hintEnterText: snapStrings.t("sn.hintEnter")
  property string hintEscText: snapStrings.t("sn.hintEsc")

  signal zoneActivated(var layoutObj, var zoneObj)
  signal closeRequested()

  function focusCard() {
    keyCatcher.forceActiveFocus()
  }

  function resetSelection() {
    selectedFlatIndex = 0
    hoveredFlatIndex = -1
  }

  function flatIndexOf(layoutIdx, zoneIdx) {
    for (var i = 0; i < flatZones.length; i++) {
      if (flatZones[i].layoutIndex === layoutIdx && flatZones[i].zoneIndex === zoneIdx) {
        return i
      }
    }
    return 0
  }

  function activateCurrentZone() {
    if (flatZones.length === 0) return
    var idx = Math.max(0, Math.min(flatZones.length - 1, selectedFlatIndex))
    var entry = flatZones[idx]
    if (!entry) return
    zoneActivated(layouts[entry.layoutIndex], entry.zone)
  }

  implicitWidth: Style.space(660)
  implicitHeight: contentCol.implicitHeight + Style.space(32)
  width: implicitWidth
  height: implicitHeight

  Rectangle {
    id: surface
    anchors.fill: parent
    radius: Style.cornerRadius + Style.space(6)
    color: Util.alpha(Commons.Color.popups.background, 0.92)
    border.width: Style.normalBorderWidth
    border.color: Util.alpha(Commons.Color.popups.border, 0.58)

    // Top inner frosted sheen
    Rectangle {
      anchors.top: parent.top
      anchors.topMargin: 1
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(Style.space(48), parent.width - Math.round(parent.radius * 2.2))
      height: 1
      color: Qt.rgba(1, 1, 1, 0.28)
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true

      Keys.onPressed: function(event) {
        var rk = Util.readingKey(event)
        if (event.key === Qt.Key_Escape) {
          cardRoot.closeRequested()
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
          cardRoot.activateCurrentZone()
          event.accepted = true
        } else if (rk === "right" || event.key === Qt.Key_Tab) {
          if (cardRoot.flatZones.length > 0) {
            cardRoot.selectedFlatIndex = (cardRoot.selectedFlatIndex + 1) % cardRoot.flatZones.length
          }
          event.accepted = true
        } else if (rk === "left" || event.key === Qt.Key_Backtab) {
          if (cardRoot.flatZones.length > 0) {
            cardRoot.selectedFlatIndex = (cardRoot.selectedFlatIndex - 1 + cardRoot.flatZones.length) % cardRoot.flatZones.length
          }
          event.accepted = true
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
          if (cardRoot.flatZones.length > 0) {
            var cur = cardRoot.flatZones[cardRoot.selectedFlatIndex]
            var targetLay = cur ? (event.key === Qt.Key_Down ? (cur.layoutIndex + 3) % cardRoot.layouts.length : (cur.layoutIndex - 3 + cardRoot.layouts.length) % cardRoot.layouts.length) : 0
            cardRoot.selectedFlatIndex = cardRoot.flatIndexOf(targetLay, 0)
          }
          event.accepted = true
        } else if (event.text >= "1" && event.text <= "6") {
          cardRoot.selectedFlatIndex = Model.findFlatIndexForDigit(cardRoot.flatZones, event.text, cardRoot.selectedFlatIndex)
          event.accepted = true
        }
      }
    }

    Column {
      id: contentCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.space(16)
      spacing: Style.space(14)

      // ── HEADER ──────────────────────────────────────────────────────────────
      Row {
        id: headerRow
        width: parent.width
        spacing: Style.space(10)

        Rectangle {
          id: hdrIconBox
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(34)
          height: Style.space(34)
          radius: Style.cornerRadius
          color: Util.alpha(Commons.Color.accent, 0.20)
          border.width: 1
          border.color: Util.alpha(Commons.Color.accent, 0.50)

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{F0570}"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.iconLarge
          }
        }

        Column {
          width: Math.max(Style.space(120), headerRow.width - hdrIconBox.width - shortcutBadge.width - closeHdrBtn.width - Style.space(30))
          anchors.verticalCenter: parent.verticalCenter
          spacing: 2

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: cardRoot.titleText
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
            elide: Text.ElideRight
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: cardRoot.hasTargetWindow
              ? (cardRoot.targetAppName ? (cardRoot.targetAppName + " — " + cardRoot.targetWindowTitle) : cardRoot.targetWindowTitle)
              : cardRoot.noWindowText
            color: Util.alpha(Commons.Color.popups.text, 0.70)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }
        }

        // Shortcut badge
        Rectangle {
          id: shortcutBadge
          anchors.verticalCenter: parent.verticalCenter
          width: Math.round(shortcutTxt.implicitWidth) + Style.space(14)
          height: Style.space(24)
          radius: Math.round(height / 2)
          color: Util.alpha(Commons.Color.popups.text, 0.08)
          border.width: 1
          border.color: Util.alpha(Commons.Color.popups.border, 0.42)

          Text {
            id: shortcutTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "Super + Z"
            color: Util.alpha(Commons.Color.popups.text, 0.88)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
        }

        // Close X pill (aligned strictly inside headerRow)
        Item {
          id: closeHdrBtn
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(26)
          height: Style.space(26)

          Rectangle {
            anchors.fill: parent
            radius: Math.round(height / 2)
            color: closeBtnMa.containsMouse ? Util.alpha(Commons.Color.urgent, 0.24) : Util.alpha(Commons.Color.popups.text, 0.10)
            border.width: 1
            border.color: Util.alpha(Commons.Color.popups.border, 0.35)
          }

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "×"
            color: closeBtnMa.containsMouse ? Commons.Color.urgent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          MouseArea {
            id: closeBtnMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: cardRoot.closeRequested()
          }
        }
      }

      // ── 3x2 VISUAL MONITOR-FRAME SNAP GRID ──────────────────────────────────
      Grid {
        id: layoutsGrid
        width: parent.width
        columns: 3
        spacing: Style.space(12)

        Repeater {
          model: cardRoot.layouts

          delegate: Rectangle {
            id: layoutCard
            required property var modelData
            required property int index

            readonly property int cardIdx: index
            readonly property var layoutObj: modelData
            readonly property int cardWidth: Math.floor((layoutsGrid.width - layoutsGrid.spacing * 2) / 3)

            width: cardWidth
            height: Style.space(134)
            radius: Style.cornerRadius + 2
            color: Util.alpha(Commons.Color.background, 0.65)
            border.width: 1
            border.color: {
              var sel = cardRoot.flatZones[cardRoot.selectedFlatIndex]
              var isLayoutFocused = sel && sel.layoutIndex === cardIdx
              return isLayoutFocused
                ? Util.alpha(Commons.Color.accent, 0.72)
                : Util.alpha(Commons.Color.popups.border, 0.38)
            }

            Column {
              anchors.fill: parent
              anchors.margins: Style.space(10)
              spacing: Style.space(8)

              // Title row with layout number pill
              Row {
                width: parent.width
                spacing: Style.space(6)

                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(18)
                  height: Style.space(18)
                  radius: Math.round(height / 2)
                  color: Util.alpha(Commons.Color.accent, 0.22)

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: Commons.I18n.formatNumber(Number(layoutObj.digit || (cardIdx + 1)))
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                Text {
                  width: parent.width - Style.space(26)
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: snapStrings.t(layoutObj.titleKey)
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                  elide: Text.ElideRight
                }
              }

              // Mini-monitor frame showing interactive snap zones
              Rectangle {
                id: monitorFrame
                width: parent.width
                height: parent.height - Style.space(26)
                radius: Math.max(4, Style.cornerRadius - 2)
                color: Util.alpha(Commons.Color.foreground, 0.05)
                border.width: 1
                border.color: Util.alpha(Commons.Color.popups.border, 0.32)

                // Mini status bar strip indicator matching configured bar edge
                Rectangle {
                  visible: cardRoot.barPosition === "top" || cardRoot.barPosition === "bottom"
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.top: cardRoot.barPosition === "top" ? parent.top : undefined
                  anchors.bottom: cardRoot.barPosition === "bottom" ? parent.bottom : undefined
                  anchors.margins: 3
                  height: 3
                  radius: 1
                  color: Util.alpha(Commons.Color.foreground, 0.22)
                }

                Item {
                  id: zonesContainer
                  LayoutMirroring.enabled: false
                  LayoutMirroring.childrenInherit: true
                  anchors.fill: parent
                  anchors.topMargin: cardRoot.barPosition === "top" ? Style.space(9) : Style.space(5)
                  anchors.bottomMargin: cardRoot.barPosition === "bottom" ? Style.space(9) : Style.space(5)
                  anchors.leftMargin: Style.space(5)
                  anchors.rightMargin: Style.space(5)

                  Repeater {
                    model: layoutObj.zones

                    delegate: Item {
                      id: zoneBox
                      required property var modelData
                      required property int index

                      readonly property int flatIdx: cardRoot.flatIndexOf(layoutCard.cardIdx, index)
                      readonly property bool isHighlighted: zoneMa.containsMouse
                        || cardRoot.hoveredFlatIndex === flatIdx
                        || (cardRoot.hoveredFlatIndex < 0 && cardRoot.selectedFlatIndex === flatIdx)

                      readonly property int gapPx: Style.space(4)
                      x: Math.round(modelData.x * zonesContainer.width + (modelData.x > 0.001 ? gapPx / 2 : 0))
                      y: Math.round(modelData.y * zonesContainer.height + (modelData.y > 0.001 ? gapPx / 2 : 0))
                      width: Math.max(Style.space(22), Math.round(modelData.w * zonesContainer.width
                        - (modelData.x > 0.001 ? gapPx / 2 : 0)
                        - ((modelData.x + modelData.w) < 0.999 ? gapPx / 2 : 0)))
                      height: Math.max(Style.space(20), Math.round(modelData.h * zonesContainer.height
                        - (modelData.y > 0.001 ? gapPx / 2 : 0)
                        - ((modelData.y + modelData.h) < 0.999 ? gapPx / 2 : 0)))

                      Rectangle {
                        anchors.fill: parent
                        radius: Math.max(3, Style.cornerRadius - 4)
                        color: zoneBox.isHighlighted
                          ? Util.alpha(Commons.Color.accent, 0.34)
                          : Util.alpha(Commons.Color.popups.text, 0.11)
                        border.width: zoneBox.isHighlighted ? 2 : 1
                        border.color: zoneBox.isHighlighted
                          ? Commons.Color.accent
                          : Util.alpha(Commons.Color.popups.border, 0.42)

                        Behavior on color {
                          ColorAnimation { duration: Style.duration(100) }
                        }

                        Text {
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: snapStrings.t(modelData.labelKey)
                          color: zoneBox.isHighlighted ? Commons.Color.popups.text : Util.alpha(Commons.Color.popups.text, 0.80)
                          font.family: Style.font.family
                          font.pixelSize: Style.font.caption
                          font.bold: zoneBox.isHighlighted
                        }
                      }

                      MouseArea {
                        id: zoneMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: {
                          cardRoot.hoveredFlatIndex = zoneBox.flatIdx
                          cardRoot.selectedFlatIndex = zoneBox.flatIdx
                        }
                        onExited: {
                          if (cardRoot.hoveredFlatIndex === zoneBox.flatIdx) cardRoot.hoveredFlatIndex = -1
                        }
                        onClicked: {
                          cardRoot.zoneActivated(layoutCard.layoutObj, modelData)
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }

      // ── FOOTER KEYBOARD HINTS ───────────────────────────────────────────────
      Row {
        width: parent.width
        spacing: Style.space(16)

        Repeater {
          model: [cardRoot.hintDigitsText, cardRoot.hintArrowsText, cardRoot.hintEnterText, cardRoot.hintEscText]

          delegate: Text {
            required property string modelData
            textFormat: Text.PlainText
            text: modelData
            color: Util.alpha(Commons.Color.popups.text, 0.64)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }
      }
    }
  }
}
