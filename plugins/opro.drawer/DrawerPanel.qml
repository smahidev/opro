import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: panelRoot

  property string greetingText: "Good evening"
  property string dateText: ""
  property bool dndEnabled: false
  property int cpuPercent: 18
  property int memPercent: 42
  property string memSubText: "6.7 / 16.0 GB"
  property bool batteryPresent: false
  property int batteryPercent: 85
  property bool batteryCharging: false
  property int diskPercent: 34
  property var sparklinePoints: [14, 18, 22, 19, 28, 34, 26, 21, 18, 24, 30, 27, 20, 18]
  property string notesText: ""
  property bool notesSavedBadge: false
  property var remindersList: []
  property var notificationItems: []
  property int maxPanelWidth: 400

  property string dndLabel: "Do Not Disturb"
  property string focusLabel: "Focus 25m"
  property string vitalsTitle: "System Vitals"
  property string cpuLabel: "CPU"
  property string memoryLabel: "Memory"
  property string batteryLabel: "Battery"
  property string diskLabel: "Disk"
  property string notesTitle: "Quick Scratchpad"
  property string notesPlaceholder: "Jot down a thought, command, or link…"
  property string notesCopyLabel: "Copy"
  property string notesClearLabel: "Clear"
  property string notesSavedLabel: "Saved"
  property string remindersTitle: "Active Reminders"
  property string clearAllLabel: "Clear All"
  property string clearLabel: "Clear"
  property string notificationsTitle: "Notifications"
  property string emptyTitle: "All caught up"
  property string emptySub: "No recent notifications right now"
  property string storeBadgeText: "Store"
  property bool storeHighlight: false
  property string backupBadgeText: "No backups"
  property string serialBadgeText: "Devices"
  property bool serialHighlight: false
  property string diskBadgeText: "Disk 0%"
  property bool diskHighlight: false
  property bool diskUrgent: false
  property string networkBadgeText: "Network"
  property string networkGlyph: "\u{F0498}"
  property bool networkHighlight: false
  property bool networkUrgent: false
  property string audioBadgeText: "Audio"
  property string audioGlyph: "\u{F057E}"
  property bool audioUrgent: false

  property string closeTipText: "Close drawer"
  property string dndTipText: "Silence notification toasts"
  property string focusTipText: "Start a 25-minute focus timer"
  property string storeTipText: "Open Opro Store"
  property string backupTipText: "Open Opro Backup"
  property string devicesTipText: "Open Opro Devices"
  property string diskTipText: "Open Opro Disks"
  property string networkTipText: "Open Opro Network"
  property string audioTipText: "Open Opro Audio"
  property string notesCopyTipText: "Copy scratchpad to clipboard"
  property string notesClearTipText: "Clear scratchpad text"
  property string clearRemindersTipText: "Clear all active reminders"
  property string clearNotifsTipText: "Dismiss all notifications"

  property string tipText: ""
  property string tipShortcut: ""
  property var tipTarget: null
  property real tipX: 0
  property real tipY: 0
  property real tipH: 0

  signal toggleDndRequested()
  signal startFocusRequested()
  signal openStoreRequested()
  signal openBackupRequested()
  signal openDevicesRequested()
  signal openDisksRequested()
  signal openNetworkRequested()
  signal openAudioRequested()
  signal notesEdited(string nextText)
  signal copyNotesRequested()
  signal clearNotesRequested()
  signal clearRemindersRequested()
  signal clearNotificationsRequested()
  signal closeRequested()

  readonly property int panelWidth: Math.min(Style.space(396), Math.max(Style.space(320), maxPanelWidth))

  onNotesTextChanged: {
    if (notesEdit.text !== notesText) notesEdit.text = notesText
  }

  function focusDrawer() {
    keyRoot.forceActiveFocus()
  }

  function resetFocus() {
    clearInlineTip(null)
    keyRoot.forceActiveFocus()
  }

  function splitKeys(shortcut) {
    var raw = String(shortcut || "").trim()
    if (!raw) return []
    var parts = raw.split(/\s*\+\s*/)
    var out = []
    for (var i = 0; i < parts.length; i++) {
      var tok = String(parts[i] || "").trim()
      if (tok) out.push(tok)
    }
    return out.slice(0, 4)
  }

  function showInlineTip(target, text, shortcut) {
    var clean = String(text || "").trim()
    if (!target || !clean) {
      clearInlineTip(target)
      return
    }
    tipTarget = target
    tipText = clean
    tipShortcut = String(shortcut || "").trim()
    var pt = target.mapToItem(modal, target.width / 2, 0)
    tipX = pt.x
    tipY = pt.y
    tipH = target.height
    inlineTipTimer.restart()
  }

  function clearInlineTip(target) {
    if (target && tipTarget && target !== tipTarget) return
    inlineTipTimer.stop()
    tipTarget = null
    tipText = ""
    tipShortcut = ""
  }

  Timer {
    id: inlineTipTimer
    interval: 220
    repeat: false
  }

  component MicroChip: Rectangle {
    id: mc
    required property string labelText
    property string tipText: ""
    property bool urgentStyle: false
    signal clicked()

    width: mcLbl.implicitWidth + Style.space(14)
    height: Style.space(22)
    radius: height / 2
    color: mcMouse.containsMouse
      ? (mc.urgentStyle
          ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.24)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16))
      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

    Text {
      id: mcLbl
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: mc.labelText
      color: mc.urgentStyle ? Commons.Color.urgent : Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Math.max(9, Style.font.caption - 1)
      font.bold: true
    }

    MouseArea {
      id: mcMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (mc.tipText) panelRoot.showInlineTip(mc, mc.tipText, "")
      onExited: panelRoot.clearInlineTip(mc)
      onClicked: {
        panelRoot.clearInlineTip(mc)
        mc.clicked()
      }
    }
  }

  component VitalMeter: Column {
    id: vm
    required property string titleText
    required property int percentValue
    property string subValue: ""
    property color fillColor: Commons.Color.accent

    width: parent ? Math.floor((parent.width - Style.space(16)) / 3) : Style.space(96)
    spacing: Style.space(4)

    Row {
      width: parent.width
      Text {
        width: parent.width - vmPct.implicitWidth
        textFormat: Text.PlainText
        text: vm.titleText
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.68)
        font.family: Style.font.family
        font.pixelSize: Math.max(9, Style.font.caption - 1)
        elide: Text.ElideRight
      }
      Text {
        id: vmPct
        textFormat: Text.PlainText
        text: String(Math.max(0, Math.min(100, vm.percentValue))) + "%"
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
      }
    }

    Rectangle {
      width: parent.width
      height: Style.space(6)
      radius: height / 2
      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

      Rectangle {
        width: Math.max(height, parent.width * Math.max(0, Math.min(100, vm.percentValue)) / 100)
        height: parent.height
        radius: height / 2
        color: vm.fillColor
        Behavior on width {
          NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
        }
      }
    }

    Text {
      visible: vm.subValue !== ""
      width: parent.width
      textFormat: Text.PlainText
      text: vm.subValue
      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.50)
      font.family: Style.font.family
      font.pixelSize: Math.max(9, Style.font.caption - 1)
      elide: Text.ElideRight
    }
  }

  Item {
    id: keyRoot
    anchors.fill: parent
    focus: true
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape) {
        event.accepted = true
        panelRoot.closeRequested()
      }
    }
  }

  // Outer shadow halo
  Rectangle {
    anchors.centerIn: modal
    width: modal.width + Style.space(10)
    height: modal.height + Style.space(10)
    radius: modal.radius + Style.space(4)
    color: Qt.rgba(0, 0, 0, 0.30)
  }

  Rectangle {
    id: modal
    anchors.fill: parent
    radius: Style.space(20)
    color: Util.alpha(Commons.Color.background, 0.90)
    border.width: 1
    border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)

    MouseArea { anchors.fill: parent }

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

    // Floating frosted inline tooltip inside drawer modal
    TextMetrics {
      id: drTipMetrics
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.weight: Font.Medium
      text: panelRoot.tipText
    }

    Rectangle {
      id: drawerInlineTip
      readonly property var keys: panelRoot.splitKeys(panelRoot.tipShortcut)
      readonly property bool shown: panelRoot.tipText !== "" && !inlineTipTimer.running
      visible: opacity > 0
      opacity: shown ? 1 : 0
      scale: shown ? 1.0 : 0.96
      z: 100
      width: Math.min(modal.width - Style.space(16), drTipRow.implicitWidth + Style.space(18))
      height: Math.max(Style.space(26), drTipRow.implicitHeight + Style.space(10))
      radius: Style.space(7)
      color: Commons.Color.tooltip.background
      border.width: 1
      border.color: Commons.Color.tooltip.border
      x: Math.max(Style.space(8), Math.min(modal.width - width - Style.space(8), Math.round(panelRoot.tipX - width / 2)))
      y: panelRoot.tipY < height + Style.space(12)
        ? Math.min(modal.height - height - Style.space(8), Math.round(panelRoot.tipY + panelRoot.tipH + Style.space(6)))
        : Math.max(Style.space(8), Math.round(panelRoot.tipY - height - Style.space(6)))

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }

      Row {
        id: drTipRow
        anchors.centerIn: parent
        spacing: Style.space(6)

        Text {
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(
            Math.ceil(drTipMetrics.advanceWidth) + 2,
            modal.width - Style.space(38) - (drInlineKeys.visible ? drInlineKeys.implicitWidth + Style.space(12) : 0)
          )
          textFormat: Text.PlainText
          text: panelRoot.tipText
          color: Commons.Color.tooltip.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.weight: Font.Medium
          elide: Text.ElideRight
        }

        Row {
          id: drInlineKeys
          visible: drawerInlineTip.keys.length > 0
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(2)

          Repeater {
            model: drawerInlineTip.keys
            delegate: Rectangle {
              required property string modelData
              anchors.verticalCenter: parent.verticalCenter
              height: Style.space(17)
              width: Math.max(Style.space(17), drKbdLbl.implicitWidth + Style.space(8))
              radius: Style.space(4)
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
              border.width: 1
              border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)

              Text {
                id: drKbdLbl
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData
                color: Commons.Color.tooltip.text
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
                font.bold: true
              }
            }
          }
        }
      }
    }

    Flickable {
      anchors.fill: parent
      anchors.margins: Style.space(16)
      contentWidth: width
      contentHeight: drawerCol.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      Column {
        id: drawerCol
        width: parent.width
        spacing: Style.space(12)

        // 1. Header: Greeting + Date + Super+N badge & Esc close pill
        Item {
          width: parent.width
          height: greetCol.implicitHeight

          Column {
            id: greetCol
            anchors.left: parent.left
            anchors.right: headerRightRow.left
            anchors.rightMargin: Style.space(8)
            spacing: Style.space(2)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: panelRoot.greetingText
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: panelRoot.dateText
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          Row {
            id: headerRightRow
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: Style.space(6)

            Row {
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              Repeater {
                model: ["Super", "N"]
                delegate: Rectangle {
                  required property string modelData
                  anchors.verticalCenter: parent.verticalCenter
                  height: Style.space(18)
                  width: Math.max(Style.space(18), hdrKbdTxt.implicitWidth + Style.space(8))
                  radius: Style.space(4)
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.07)
                  border.width: 1
                  border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

                  Text {
                    id: hdrKbdTxt
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: modelData
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
                    font.family: Style.font.family
                    font.pixelSize: Math.max(8, Style.font.caption - 2)
                    font.bold: true
                  }
                }
              }
            }

            Rectangle {
              id: closeBtn
              width: Style.space(28)
              height: Style.space(28)
              radius: width / 2
              color: closeMouse.containsMouse
                ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
              scale: closeMouse.pressed ? 0.90 : 1.0
              Behavior on scale {
                NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
              }

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u00D7"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.title
              }

              MouseArea {
                id: closeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: panelRoot.showInlineTip(closeBtn, panelRoot.closeTipText, "Esc")
                onExited: panelRoot.clearInlineTip(closeBtn)
                onClicked: {
                  panelRoot.clearInlineTip(closeBtn)
                  panelRoot.closeRequested()
                }
              }
            }
          }
        }

        // 2. Quick Mode Pills (Do Not Disturb + Focus 25m)
        Row {
          width: parent.width
          spacing: Style.space(8)

          Rectangle {
            id: dndModeBtn
            width: Math.floor((parent.width - Style.space(8)) / 2)
            height: Style.space(36)
            radius: Style.space(10)
            color: panelRoot.dndEnabled
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
              : (dndMouse.containsMouse
                  ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06))
            border.width: 1
            border.color: panelRoot.dndEnabled
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
            scale: dndMouse.pressed ? 0.96 : 1.0
            Behavior on scale {
              NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
            }

            Row {
              anchors.centerIn: parent
              spacing: Style.space(6)
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "\u{F009B}"
                color: panelRoot.dndEnabled ? Commons.Color.accent : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: panelRoot.dndLabel
                color: panelRoot.dndEnabled ? Commons.Color.accent : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: panelRoot.dndEnabled
              }
            }

            MouseArea {
              id: dndMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: panelRoot.showInlineTip(dndModeBtn, panelRoot.dndTipText, "")
              onExited: panelRoot.clearInlineTip(dndModeBtn)
              onClicked: panelRoot.toggleDndRequested()
            }
          }

          Rectangle {
            id: focusModeBtn
            width: Math.floor((parent.width - Style.space(8)) / 2)
            height: Style.space(36)
            radius: Style.space(10)
            color: focusMouse.containsMouse
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
            border.width: 1
            border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
            scale: focusMouse.pressed ? 0.96 : 1.0
            Behavior on scale {
              NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
            }

            Row {
              anchors.centerIn: parent
              spacing: Style.space(6)
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "\u{F051F}"
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: panelRoot.focusLabel
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }

            MouseArea {
              id: focusMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: panelRoot.showInlineTip(focusModeBtn, panelRoot.focusTipText, "")
              onExited: panelRoot.clearInlineTip(focusModeBtn)
              onClicked: panelRoot.startFocusRequested()
            }
          }
        }

        // 3. System Vitals Card + Live Sparkline
        Rectangle {
          width: parent.width
          implicitHeight: vitalsCol.implicitHeight + Style.space(22)
          radius: Style.space(14)
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.11)

          Column {
            id: vitalsCol
            anchors.fill: parent
            anchors.margins: Style.space(12)
            spacing: Style.space(10)

            Item {
              width: parent.width
              height: Style.space(24)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: panelRoot.vitalsTitle
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }

              // Sparkline strip of slim rounded bars
              Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: Style.space(22)
                spacing: 3

                Repeater {
                  model: panelRoot.sparklinePoints
                  delegate: Item {
                    required property int modelData
                    width: Style.space(4)
                    height: Style.space(22)
                    Rectangle {
                      anchors.bottom: parent.bottom
                      width: parent.width
                      height: Math.max(Style.space(3), Math.round(parent.height * Math.max(6, Math.min(100, modelData)) / 100))
                      radius: 2
                      color: modelData >= 80
                        ? Commons.Color.urgent
                        : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.35 + (modelData / 100) * 0.65)
                    }
                  }
                }
              }
            }

            Row {
              width: parent.width
              spacing: Style.space(8)

              VitalMeter {
                titleText: panelRoot.cpuLabel
                percentValue: panelRoot.cpuPercent
                fillColor: panelRoot.cpuPercent >= 85 ? Commons.Color.urgent : Commons.Color.accent
              }

              VitalMeter {
                titleText: panelRoot.memoryLabel
                percentValue: panelRoot.memPercent
                subValue: panelRoot.memSubText
              }

              VitalMeter {
                titleText: panelRoot.batteryPresent ? panelRoot.batteryLabel : panelRoot.diskLabel
                percentValue: panelRoot.batteryPresent ? panelRoot.batteryPercent : panelRoot.diskPercent
                fillColor: (panelRoot.batteryPresent && !panelRoot.batteryCharging && panelRoot.batteryPercent <= 15)
                  ? Commons.Color.urgent
                  : Commons.Color.accent
              }
            }
          }
        }

        // 3b. Opro Suite Live Status Strip (Store, Backup, Devices, Disk, VPN/UFW, Audio)
        Grid {
          width: parent.width
          columns: 3
          columnSpacing: Style.space(6)
          rowSpacing: Style.space(6)

          Repeater {
            model: [
              { glyph: "\u{F03D7}", label: panelRoot.storeBadgeText, tip: panelRoot.storeTipText, active: panelRoot.storeHighlight, urgent: false, action: 0 },
              { glyph: "\u{F006F}", label: panelRoot.backupBadgeText, tip: panelRoot.backupTipText, active: false, urgent: false, action: 1 },
              { glyph: "\u{F0322}", label: panelRoot.serialBadgeText, tip: panelRoot.devicesTipText, active: panelRoot.serialHighlight, urgent: false, action: 2 },
              { glyph: "\u{F02CA}", label: panelRoot.diskBadgeText, tip: panelRoot.diskTipText, active: panelRoot.diskHighlight, urgent: panelRoot.diskUrgent, action: 3 },
              { glyph: panelRoot.networkGlyph, label: panelRoot.networkBadgeText, tip: panelRoot.networkTipText, active: panelRoot.networkHighlight, urgent: panelRoot.networkUrgent, action: 4 },
              { glyph: panelRoot.audioGlyph, label: panelRoot.audioBadgeText, tip: panelRoot.audioTipText, active: false, urgent: panelRoot.audioUrgent, action: 5 }
            ]
            delegate: Rectangle {
              id: suitePill
              required property var modelData
              readonly property color pillAccent: suitePill.modelData.urgent ? Commons.Color.urgent : Commons.Color.accent
              readonly property bool pillEmphasized: !!(suitePill.modelData.urgent || suitePill.modelData.active)
              width: Math.floor((parent.width - Style.space(12)) / 3)
              height: Style.space(32)
              radius: Style.space(10)
              color: suiteMouse.containsMouse
                ? Qt.rgba(pillAccent.r, pillAccent.g, pillAccent.b, 0.16)
                : (pillEmphasized
                    ? Qt.rgba(pillAccent.r, pillAccent.g, pillAccent.b, 0.12)
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05))
              border.width: 1
              border.color: pillEmphasized
                ? Qt.rgba(pillAccent.r, pillAccent.g, pillAccent.b, 0.45)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.11)
              scale: suiteMouse.pressed ? 0.96 : 1.0
              Behavior on scale {
                NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
              }

              Row {
                anchors.fill: parent
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                spacing: Style.space(5)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: suitePill.modelData.glyph
                  color: pillEmphasized ? pillAccent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }

                Text {
                  width: parent.width - Style.space(18)
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: suitePill.modelData.label
                  color: pillEmphasized ? pillAccent : Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  font.bold: pillEmphasized
                  elide: Text.ElideRight
                }
              }

              MouseArea {
                id: suiteMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: panelRoot.showInlineTip(suitePill, suitePill.modelData.tip, "")
                onExited: panelRoot.clearInlineTip(suitePill)
                onClicked: {
                  panelRoot.clearInlineTip(suitePill)
                  if (suitePill.modelData.action === 0) panelRoot.openStoreRequested()
                  else if (suitePill.modelData.action === 1) panelRoot.openBackupRequested()
                  else if (suitePill.modelData.action === 2) panelRoot.openDevicesRequested()
                  else if (suitePill.modelData.action === 3) panelRoot.openDisksRequested()
                  else if (suitePill.modelData.action === 4) panelRoot.openNetworkRequested()
                  else panelRoot.openAudioRequested()
                }
              }
            }
          }
        }

        // 4. Quick Scratchpad Card
        Rectangle {
          width: parent.width
          implicitHeight: notesCol.implicitHeight + Style.space(20)
          radius: Style.space(14)
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
          border.width: 1
          border.color: notesEdit.activeFocus
            ? Commons.Color.accent
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.11)

          Column {
            id: notesCol
            anchors.fill: parent
            anchors.margins: Style.space(12)
            spacing: Style.space(8)

            Item {
              width: parent.width
              height: Style.space(22)

              Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: panelRoot.notesTitle
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                }

                Text {
                  visible: panelRoot.notesSavedBadge
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "\u2022 " + panelRoot.notesSavedLabel
                  color: Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                }
              }

              Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(5)

                MicroChip {
                  labelText: panelRoot.notesCopyLabel
                  tipText: panelRoot.notesCopyTipText
                  onClicked: panelRoot.copyNotesRequested()
                }
                MicroChip {
                  labelText: panelRoot.notesClearLabel
                  tipText: panelRoot.notesClearTipText
                  onClicked: {
                    notesEdit.text = ""
                    panelRoot.clearNotesRequested()
                  }
                }
              }
            }

            Rectangle {
              width: parent.width
              height: Style.space(66)
              radius: Style.space(8)
              color: Qt.rgba(0, 0, 0, 0.18)

              Flickable {
                anchors.fill: parent
                anchors.margins: Style.space(8)
                contentWidth: width
                contentHeight: Math.max(height, notesEdit.implicitHeight)
                clip: true

                Text {
                  visible: notesEdit.text.length === 0
                  width: parent.width
                  textFormat: Text.PlainText
                  text: panelRoot.notesPlaceholder
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.42)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  wrapMode: Text.Wrap
                }

                TextEdit {
                  id: notesEdit
                  width: parent.width
                  height: Math.max(parent.height, implicitHeight)
                  color: Commons.Color.popups.text
                  selectionColor: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.36)
                  selectedTextColor: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  wrapMode: TextEdit.Wrap
                  selectByMouse: true
                  onTextChanged: {
                    if (text !== panelRoot.notesText) {
                      panelRoot.notesEdited(text)
                    }
                  }
                  Keys.onEscapePressed: panelRoot.closeRequested()
                }
              }
            }
          }
        }

        // 5. Active Reminders Card (shown when reminders exist)
        Rectangle {
          visible: panelRoot.remindersList.length > 0
          width: parent.width
          implicitHeight: visible ? remCol.implicitHeight + Style.space(20) : 0
          radius: Style.space(14)
          color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.08)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.28)

          Column {
            id: remCol
            anchors.fill: parent
            anchors.margins: Style.space(12)
            spacing: Style.space(6)

            Item {
              width: parent.width
              height: Style.space(22)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: panelRoot.remindersTitle
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }

              MicroChip {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                labelText: panelRoot.clearLabel
                tipText: panelRoot.clearRemindersTipText
                onClicked: panelRoot.clearRemindersRequested()
              }
            }

            Repeater {
              model: panelRoot.remindersList
              delegate: Rectangle {
                required property var modelData
                width: remCol.width
                height: Style.space(32)
                radius: Style.space(8)
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)

                Row {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(10)
                  anchors.rightMargin: Style.space(10)
                  spacing: Style.space(8)

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: "\u{F051F}"
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                  }

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - remTimeTxt.implicitWidth - Style.space(28)
                    textFormat: Text.PlainText
                    text: String(modelData.label || "")
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }

                  Text {
                    id: remTimeTxt
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: String(modelData.remaining || modelData.atTime || "")
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    font.bold: true
                  }
                }
              }
            }
          }
        }

        // 6. Notifications Feed Header
        Item {
          width: parent.width
          height: Style.space(24)

          Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(8)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: panelRoot.notificationsTitle
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            Rectangle {
              visible: panelRoot.notificationItems.length > 0
              anchors.verticalCenter: parent.verticalCenter
              width: notifCntTxt.implicitWidth + Style.space(12)
              height: Style.space(18)
              radius: height / 2
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)

              Text {
                id: notifCntTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: String(panelRoot.notificationItems.length)
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
                font.bold: true
              }
            }
          }

          MicroChip {
            visible: panelRoot.notificationItems.length > 0
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            labelText: panelRoot.clearAllLabel
            tipText: panelRoot.clearNotifsTipText
            urgentStyle: true
            onClicked: panelRoot.clearNotificationsRequested()
          }
        }

        // Empty notifications card
        Rectangle {
          visible: panelRoot.notificationItems.length === 0
          width: parent.width
          height: Style.space(94)
          radius: Style.space(14)
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.04)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

          Column {
            anchors.centerIn: parent
            width: parent.width - Style.space(32)
            spacing: Style.space(4)

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              text: "\u{F009A}"
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.34)
              font.family: Style.font.family
              font.pixelSize: Style.font.title
            }
            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              text: panelRoot.emptyTitle
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }
            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              text: panelRoot.emptySub
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.54)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
            }
          }
        }

        // Notification rows
        Repeater {
          model: panelRoot.notificationItems

          delegate: Rectangle {
            id: nCard
            required property var modelData
            width: drawerCol.width
            implicitHeight: nRow.implicitHeight + Style.space(18)
            radius: Style.space(12)
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
            border.width: 1
            border.color: modelData.urgency === 2
              ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.55)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.11)

            Row {
              id: nRow
              anchors.fill: parent
              anchors.margins: Style.space(9)
              spacing: Style.space(10)

              Rectangle {
                anchors.top: parent.top
                anchors.topMargin: Style.space(2)
                width: Style.space(28)
                height: Style.space(28)
                radius: width / 2
                color: modelData.urgency === 2
                  ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.20)
                  : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: String(modelData.glyph || "\u{F009A}")
                  color: modelData.urgency === 2 ? Commons.Color.urgent : Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }
              }

              Column {
                width: parent.width - Style.space(38)
                spacing: Style.space(2)

                Item {
                  width: parent.width
                  height: Style.space(15)

                  Text {
                    anchors.left: parent.left
                    anchors.right: ageTxt.left
                    anchors.rightMargin: Style.space(6)
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: String(modelData.app || "")
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.62)
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    font.bold: true
                    elide: Text.ElideRight
                  }

                  Text {
                    id: ageTxt
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: String(modelData.relativeTime || "")
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.48)
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                  }
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: String(modelData.summary || "")
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                  elide: Text.ElideRight
                }

                Text {
                  visible: String(modelData.body || "") !== ""
                  width: parent.width
                  textFormat: Text.PlainText
                  text: String(modelData.body || "")
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  wrapMode: Text.WordWrap
                  maximumLineCount: 2
                  elide: Text.ElideRight
                }
              }
            }
          }
        }
      }
    }
  }
}
