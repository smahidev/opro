import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PowerModel.js" as Model

Item {
  id: cardRoot

  property var actions: Model.getActions()
  property int selectedIndex: 0
  property int hoveredIndex: -1
  property string userLabel: "user"
  property string uptimeFormatted: "0m"
  property bool batteryPresent: false
  property int batteryPercent: 0
  property bool batteryCharging: false

  property var pendingAction: null
  property int confirmDurationSeconds: 5
  property int confirmSecondsLeft: 5

  Translations {
    id: powerStrings
    directory: Qt.resolvedUrl("i18n")
  }

  signal actionTriggered(var actionObj)
  signal closeRequested()

  function focusCard() {
    keyCatcher.forceActiveFocus()
  }

  function resetState() {
    confirmTimer.stop()
    pendingAction = null
    confirmSecondsLeft = confirmDurationSeconds
    selectedIndex = 0
    hoveredIndex = -1
  }

  function beginOrExecute(actionObj) {
    if (!actionObj) return
    if (actionObj.confirm && confirmDurationSeconds > 0) {
      pendingAction = actionObj
      confirmSecondsLeft = confirmDurationSeconds
      confirmTimer.restart()
    } else {
      confirmTimer.stop()
      pendingAction = null
      actionTriggered(actionObj)
    }
  }

  function cancelPending() {
    confirmTimer.stop()
    pendingAction = null
    confirmSecondsLeft = confirmDurationSeconds
  }

  function confirmNow() {
    if (!pendingAction) return
    var target = pendingAction
    confirmTimer.stop()
    pendingAction = null
    actionTriggered(target)
  }

  function beginConfirmById(actionId) {
    for (var i = 0; i < actions.length; i++) {
      if (actions[i].id === actionId) {
        selectedIndex = i
        pendingAction = actions[i]
        confirmSecondsLeft = 5
        return
      }
    }
  }

  Timer {
    id: confirmTimer
    interval: 1000
    repeat: true
    onTriggered: {
      if (!cardRoot.pendingAction) {
        stop()
        return
      }
      if (cardRoot.confirmSecondsLeft <= 1) {
        stop()
        cardRoot.confirmNow()
      } else {
        cardRoot.confirmSecondsLeft -= 1
      }
    }
  }

  implicitWidth: Style.space(660)
  implicitHeight: Math.round(contentCol.implicitHeight) + Style.space(32)
  width: implicitWidth
  height: implicitHeight

  Rectangle {
    id: surface
    anchors.fill: parent
    radius: Style.cornerRadius + Style.space(6)
    color: Util.alpha(Commons.Color.popups.background, 0.92)
    border.width: Style.normalBorderWidth
    border.color: Util.alpha(Commons.Color.popups.border, 0.58)
    Accessible.role: Accessible.Dialog
    Accessible.name: powerStrings.t("pw.title")

    // Top inner white sheen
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
        if (event.key === Qt.Key_Escape) {
          if (cardRoot.pendingAction) cardRoot.cancelPending()
          else cardRoot.closeRequested()
          event.accepted = true
          return
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
          if (cardRoot.pendingAction) cardRoot.confirmNow()
          else cardRoot.beginOrExecute(cardRoot.actions[cardRoot.selectedIndex])
          event.accepted = true
          return
        }
        var rk = Util.readingKey(event)
        if (rk === "right" || event.key === Qt.Key_Tab) {
          cardRoot.selectedIndex = Model.stepIndex(cardRoot.selectedIndex, cardRoot.actions.length, 1)
          event.accepted = true
          return
        }
        if (rk === "left" || event.key === Qt.Key_Backtab) {
          cardRoot.selectedIndex = Model.stepIndex(cardRoot.selectedIndex, cardRoot.actions.length, -1)
          event.accepted = true
          return
        }
        var quick = Model.actionByKey(event.text)
        if (quick) {
          for (var i = 0; i < cardRoot.actions.length; i++) {
            if (cardRoot.actions[i].id === quick.id) { cardRoot.selectedIndex = i; break }
          }
          cardRoot.beginOrExecute(quick)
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
          color: Util.alpha(Commons.Color.urgent, 0.16)
          border.width: 1
          border.color: Util.alpha(Commons.Color.urgent, 0.48)

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{F0425}"
            color: Commons.Color.urgent
            font.family: Style.font.family
            font.pixelSize: Style.font.iconLarge
          }
        }

        Column {
          readonly property int rightClusterW: (batChip.visible ? batChip.width + Style.space(10) : 0)
            + shortcutBadge.width + closeBtn.width + Style.space(30)
          width: Math.max(Style.space(120), headerRow.width - hdrIconBox.width - rightClusterW)
          anchors.verticalCenter: parent.verticalCenter
          spacing: 2

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignLeft
            textFormat: Text.PlainText
            text: powerStrings.t("pw.title")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
            elide: Text.ElideRight
          }

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignLeft
            textFormat: Text.PlainText
            text: "\u2066" + cardRoot.userLabel + "\u2069 · " + powerStrings.t("pw.uptime").replace("%1", "\u2066" + cardRoot.uptimeFormatted + "\u2069")
            color: Util.alpha(Commons.Color.popups.text, 0.70)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }
        }

        Rectangle {
          id: batChip
          visible: cardRoot.batteryPresent
          anchors.verticalCenter: parent.verticalCenter
          width: Math.round(batChipTxt.implicitWidth) + Style.space(14)
          height: Style.space(24)
          radius: Math.round(height / 2)
          color: Util.alpha(Commons.Color.popups.text, 0.08)
          border.width: 1
          border.color: Util.alpha(Commons.Color.popups.border, 0.38)

          Text {
            id: batChipTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: (cardRoot.batteryCharging ? "\u{F0084} " : "\u{F0079} ")
              + powerStrings.t("pw.battery").replace("%1", Commons.I18n.formatNumber(cardRoot.batteryPercent))
            color: cardRoot.batteryCharging ? Commons.Color.accent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
        }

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
            text: "Super + Esc"
            color: Util.alpha(Commons.Color.popups.text, 0.88)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
        }

        Item {
          id: closeBtn
          anchors.verticalCenter: parent.verticalCenter
          activeFocusOnTab: true
          width: Style.space(26)
          height: Style.space(26)
          Accessible.role: Accessible.Button
          Accessible.name: powerStrings.t("pw.cancel")
          Accessible.focusable: true
          Keys.onReturnPressed: cardRoot.closeRequested()
          Keys.onEnterPressed: cardRoot.closeRequested()
          Keys.onSpacePressed: cardRoot.closeRequested()

          Rectangle {
            anchors.fill: parent
            radius: Math.round(height / 2)
            color: closeMa.containsMouse ? Util.alpha(Commons.Color.urgent, 0.24) : Util.alpha(Commons.Color.popups.text, 0.10)
            border.width: closeBtn.activeFocus ? 2 : 1
            border.color: closeBtn.activeFocus ? Commons.Color.accent : Util.alpha(Commons.Color.popups.border, 0.35)
          }

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "×"
            color: closeMa.containsMouse ? Commons.Color.urgent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          MouseArea {
            id: closeMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: cardRoot.closeRequested()
          }
        }
      }

      // ── 5 ACTION TILES ──────────────────────────────────────────────────────
      Row {
        id: tilesRow
        width: parent.width
        spacing: Style.space(10)

        Repeater {
          model: cardRoot.actions

          delegate: Item {
            id: tileItem
            required property var modelData
            required property int index

            readonly property bool isPendingTarget: !!(cardRoot.pendingAction && cardRoot.pendingAction.id === modelData.id)
            readonly property bool isActive: isPendingTarget || tileMa.containsMouse
              || cardRoot.hoveredIndex === index
              || (cardRoot.hoveredIndex < 0 && cardRoot.selectedIndex === index)
            readonly property color tileTone: modelData.destructive ? Commons.Color.urgent : Commons.Color.accent

            width: Math.floor((tilesRow.width - tilesRow.spacing * 4) / 5)
            height: Style.space(132)
            Accessible.role: Accessible.Button
            Accessible.name: powerStrings.t(modelData.labelKey)
            Accessible.description: powerStrings.t(modelData.subKey)
            Accessible.selectable: true
            Accessible.selected: tileItem.isActive

            Rectangle {
              anchors.fill: parent
              radius: Style.cornerRadius + 4
              color: tileItem.isActive
                ? Util.alpha(tileItem.tileTone, 0.20)
                : Util.alpha(Commons.Color.background, 0.62)
              border.width: tileItem.isActive ? 2 : 1
              border.color: tileItem.isActive
                ? tileItem.tileTone
                : Util.alpha(Commons.Color.popups.border, 0.40)

              Behavior on color {
                ColorAnimation { duration: Style.duration(120) }
              }

              // Keycap shortcut badge
              Rectangle {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: Style.space(8)
                width: Style.space(22)
                height: Style.space(22)
                radius: Math.max(4, Style.cornerRadius - 2)
                color: tileItem.isActive ? Util.alpha(tileItem.tileTone, 0.28) : Util.alpha(Commons.Color.popups.text, 0.10)

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData.key
                  color: tileItem.isActive ? tileItem.tileTone : Util.alpha(Commons.Color.popups.text, 0.72)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }

              Column {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: Style.space(6)
                width: parent.width - Style.space(12)
                spacing: Style.space(8)

                Rectangle {
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: Style.space(44)
                  height: Style.space(44)
                  radius: Math.round(width / 2)
                  color: tileItem.isActive
                    ? Util.alpha(tileItem.tileTone, 0.28)
                    : Util.alpha(Commons.Color.popups.text, 0.08)
                  border.width: 1
                  border.color: tileItem.isActive ? Util.alpha(tileItem.tileTone, 0.75) : Util.alpha(Commons.Color.popups.border, 0.30)

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: modelData.glyph
                    color: tileItem.isActive || modelData.destructive ? tileItem.tileTone : Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.iconLarge
                  }
                }

                Column {
                  width: parent.width
                  spacing: 2

                  Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    text: powerStrings.t(modelData.labelKey)
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    font.bold: true
                    elide: Text.ElideRight
                  }

                  Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    text: powerStrings.t(modelData.subKey)
                    color: Util.alpha(Commons.Color.popups.text, 0.62)
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }
              }

              MouseArea {
                id: tileMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: {
                  cardRoot.hoveredIndex = index
                  cardRoot.selectedIndex = index
                }
                onExited: {
                  if (cardRoot.hoveredIndex === index) cardRoot.hoveredIndex = -1
                }
                onClicked: cardRoot.beginOrExecute(modelData)
              }
            }
          }
        }
      }

      // ── DESTRUCTIVE CONFIRMATION BANNER ─────────────────────────────────────
      Rectangle {
        visible: !!cardRoot.pendingAction
        width: parent.width
        height: Style.space(52)
        radius: Style.cornerRadius + 2
        color: Util.alpha(Commons.Color.urgent, 0.14)
        border.width: 1
        border.color: Util.alpha(Commons.Color.urgent, 0.58)
        clip: true
        Accessible.role: Accessible.AlertMessage
        Accessible.name: cardRoot.pendingAction
          ? powerStrings.t("pw.confirmBanner")
              .replace("%1", powerStrings.t(cardRoot.pendingAction.labelKey))
              .replace("%2", Commons.I18n.formatNumber(cardRoot.confirmSecondsLeft))
          : ""

        // Countdown progress bar at bottom edge
        Rectangle {
          anchors.left: parent.left
          anchors.bottom: parent.bottom
          height: 3
          width: Math.max(0, Math.round(parent.width * Math.max(0, cardRoot.confirmSecondsLeft) / Math.max(1, cardRoot.confirmDurationSeconds)))
          color: Commons.Color.urgent

          Behavior on width {
            NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic }
          }
        }

        Row {
          id: confirmRow
          anchors.fill: parent
          anchors.leftMargin: Style.space(12)
          anchors.rightMargin: Style.space(12)
          spacing: Style.space(10)

          Text {
            id: confirmIcon
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{F0028}"
            color: Commons.Color.urgent
            font.family: Style.font.family
            font.pixelSize: Style.font.iconLarge
          }

          Text {
            width: Math.max(Style.space(120), confirmRow.width - confirmIcon.width - nowBtn.width - cancelBtn.width - Style.space(32))
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: cardRoot.pendingAction
              ? powerStrings.t("pw.confirmBanner")
                  .replace("%1", powerStrings.t(cardRoot.pendingAction.labelKey))
                  .replace("%2", Commons.I18n.formatNumber(cardRoot.confirmSecondsLeft))
              : ""
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
            elide: Text.ElideRight
          }

          Item {
            id: nowBtn
            anchors.verticalCenter: parent.verticalCenter
            activeFocusOnTab: true
            width: Math.round(nowTxt.implicitWidth) + Style.space(16)
            height: Style.space(30)
            Accessible.role: Accessible.Button
            Accessible.name: powerStrings.t("pw.confirmNow")
            Accessible.focusable: true
            Keys.onReturnPressed: cardRoot.confirmNow()
            Keys.onEnterPressed: cardRoot.confirmNow()
            Keys.onSpacePressed: cardRoot.confirmNow()

            Rectangle {
              anchors.fill: parent
              radius: Math.round(height / 2)
              color: nowMa.containsMouse ? Commons.Color.urgent : Util.alpha(Commons.Color.urgent, 0.86)
              border.width: nowBtn.activeFocus ? 2 : 0
              border.color: Commons.Color.popups.text
            }

            Text {
              id: nowTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: powerStrings.t("pw.confirmNow")
              color: "#ffffff"
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            MouseArea {
              id: nowMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: cardRoot.confirmNow()
            }
          }

          Item {
            id: cancelBtn
            anchors.verticalCenter: parent.verticalCenter
            activeFocusOnTab: true
            width: Math.round(cancelTxt.implicitWidth) + Style.space(16)
            height: Style.space(30)
            Accessible.role: Accessible.Button
            Accessible.name: powerStrings.t("pw.cancel")
            Accessible.focusable: true
            Keys.onReturnPressed: cardRoot.cancelPending()
            Keys.onEnterPressed: cardRoot.cancelPending()
            Keys.onSpacePressed: cardRoot.cancelPending()

            Rectangle {
              anchors.fill: parent
              radius: Math.round(height / 2)
              color: cancelMa.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.18) : Util.alpha(Commons.Color.popups.text, 0.10)
              border.width: cancelBtn.activeFocus ? 2 : 1
              border.color: cancelBtn.activeFocus ? Commons.Color.accent : Util.alpha(Commons.Color.popups.border, 0.42)
            }

            Text {
              id: cancelTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: powerStrings.t("pw.cancel")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            MouseArea {
              id: cancelMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: cardRoot.cancelPending()
            }
          }
        }
      }

      // ── FOOTER HINTS ────────────────────────────────────────────────────────
      Row {
        width: parent.width
        spacing: Style.space(16)

        Repeater {
          model: [
            powerStrings.t("pw.hintKeys"),
            powerStrings.t("pw.hintNav"),
            powerStrings.t("pw.hintEnter"),
            powerStrings.t("pw.hintEsc")
          ]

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
