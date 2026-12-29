import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "CaptureModel.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  property bool isRecording: false
  property int selectedIndex: 0
  property string shotOutput: "default"
  property bool recordFullscreen: false
  property bool desktopAudio: true
  property bool micAudio: false
  property bool webcam: false
  property var pendingArgv: []

  // Floating inline frosted tooltip state
  property string tipText: ""
  property real tipX: 0
  property real tipY: 0
  property var tipTarget: null

  readonly property var modes: Model.getModes(root.isRecording)

  Translations {
    id: capStrings
    directory: Qt.resolvedUrl("i18n")
  }

  function showInlineTip(item, label) {
    if (!item || !label) { clearInlineTip(null); return }
    tipTarget = item
    tipText = String(label)
    const pt = item.mapToItem(toolbarCard, item.width / 2, 0)
    tipX = pt.x
    tipY = pt.y
    tipDelayTimer.restart()
  }

  function clearInlineTip(item) {
    if (item && tipTarget !== item) return
    tipDelayTimer.stop()
    tipTarget = null
    tipText = ""
  }

  function open(_payload) {
    clearInlineTip(null)
    if (!recStatusProc.running) recStatusProc.running = true
    opened = true
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    clearInlineTip(null)
    opened = false
  }

  function toggle() {
    if (opened) close()
    else open("{}")
  }

  function launchMode(index) {
    if (index < 0 || index >= modes.length) return
    const mode = modes[index]
    const argv = Model.buildCommand(mode.id, {
      shotOutput: root.shotOutput,
      isRecording: root.isRecording,
      recordFullscreen: root.recordFullscreen,
      desktopAudio: root.desktopAudio,
      micAudio: root.micAudio,
      webcam: root.webcam
    })
    if (!argv || argv.length === 0) return
    root.pendingArgv = argv
    root.close()
    // Launch after HUD fade-out so the toolbar is never captured inside screenshots.
    launchTimer.restart()
  }

  Timer {
    id: launchTimer
    interval: 185
    repeat: false
    onTriggered: {
      if (root.pendingArgv && root.pendingArgv.length > 0) {
        const argv = root.pendingArgv
        root.pendingArgv = []
        Util.execArgv(argv)
      }
    }
  }

  Timer {
    id: tipDelayTimer
    interval: 320
    repeat: false
  }

  Process {
    id: recStatusProc
    command: [
      "bash", "-c",
      "if command -v omarchy-capture-screenrecording >/dev/null 2>&1; then exec omarchy-capture-screenrecording --status; fi; " +
      "pgrep -x wf-recorder >/dev/null 2>&1 || pgrep -x gpu-screen-recorder >/dev/null 2>&1"
    ]
    onExited: function(exitCode) {
      root.isRecording = (exitCode === 0)
    }
  }

  component ToggleChip: Rectangle {
    id: tChip
    property string labelText: ""
    property bool activeChip: false
    signal toggled()

    height: Style.space(26)
    width: chipText.implicitWidth + Style.space(18)
    radius: Math.round(height / 2)
    color: tChip.activeChip
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
      : (tChipMa.containsMouse
          ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05))
    border.width: 1
    border.color: tChip.activeChip
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.52)
      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

    Behavior on color {
      ColorAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
    }

    Text {
      id: chipText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: tChip.labelText
      color: tChip.activeChip ? Commons.Color.accent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.85)
      font.family: Style.font.family
      font.pixelSize: Math.max(9, Style.font.caption - 1)
      font.bold: tChip.activeChip
    }

    MouseArea {
      id: tChipMa
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: tChip.toggled()
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "omarchy-capture"

    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Commons.Color.menu.scrim, 0.26)
      opacity: root.opened ? 1 : 0
      Behavior on opacity {
        NumberAnimation { duration: Style.duration(root.opened ? 150 : 100); easing.type: Easing.OutCubic }
      }

      MouseArea {
        anchors.fill: parent
        onClicked: root.close()
      }
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true

      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) {
        if (!root.opened) return
        if (event.key === Qt.Key_Escape) {
          root.close()
          event.accepted = true
        } else if (Util.readingKey(event) === Qt.Key_Left) {
          root.selectedIndex = Model.stepIndex(root.selectedIndex, root.modes.length, -1)
          event.accepted = true
        } else if (Util.readingKey(event) === Qt.Key_Right || event.key === Qt.Key_Tab) {
          root.selectedIndex = Model.stepIndex(root.selectedIndex, root.modes.length, 1)
          event.accepted = true
        } else if (event.key === Qt.Key_Backtab) {
          root.selectedIndex = Model.stepIndex(root.selectedIndex, root.modes.length, -1)
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          root.launchMode(root.selectedIndex)
          event.accepted = true
        } else if (event.text) {
          const idx = Model.indexForKey(event.text)
          if (idx >= 0) {
            root.selectedIndex = idx
            root.launchMode(idx)
            event.accepted = true
          }
        }
      }
    }

    // Soft outer halo
    Rectangle {
      anchors.centerIn: toolbarCard
      width: toolbarCard.width + Style.space(12)
      height: toolbarCard.height + Style.space(12)
      radius: toolbarCard.radius + Style.space(4)
      color: Qt.rgba(0, 0, 0, 0.28)
      opacity: toolbarCard.opacity
      scale: toolbarCard.scale
    }

    // Main frosted-glass Capture Studio Toolbar (bottom-center)
    Rectangle {
      id: toolbarCard
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(52)
      width: Math.min(parent.width - Style.space(48), mainCol.implicitWidth + Style.space(32))
      height: mainCol.implicitHeight + Style.space(26)
      radius: Style.space(18)
      color: Util.alpha(Commons.Color.popups.background, 0.93)
      border.width: 1
      border.color: Util.alpha(Commons.Color.popups.border, 0.56)

      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1.0 : 0.96

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(root.opened ? 160 : 110); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(root.opened ? 160 : 110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }

      MouseArea { anchors.fill: parent }

      // Top glass specular sheen
      Rectangle {
        anchors.top: parent.top
        anchors.topMargin: 1
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(Style.space(48), parent.width - Math.round(parent.radius * 2.2))
        height: 1
        color: "#ffffff"
        opacity: 0.24
      }

      Column {
        id: mainCol
        anchors.centerIn: parent
        spacing: Style.space(10)

        // 1. Header Micro-Strip
        Item {
          width: modesRow.implicitWidth
          height: Style.space(24)

          Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(8)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: capStrings.t("cap.title")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              height: Style.space(20)
              width: scTxt.implicitWidth + Style.space(12)
              radius: Style.space(5)
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
              border.width: 1
              border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.40)

              Text {
                id: scTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "Super + Shift + S"
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 2)
                font.bold: true
              }
            }

            Rectangle {
              visible: root.isRecording
              anchors.verticalCenter: parent.verticalCenter
              height: Style.space(20)
              width: recRow.implicitWidth + Style.space(12)
              radius: Math.round(height / 2)
              color: Util.alpha(Commons.Color.urgent, 0.24)
              border.width: 1
              border.color: Util.alpha(Commons.Color.urgent, 0.65)

              Row {
                id: recRow
                anchors.centerIn: parent
                spacing: Style.space(5)
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: 6
                  height: 6
                  radius: 3
                  color: Commons.Color.urgent
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: capStrings.t("cap.recordingLive")
                  color: Commons.Color.urgent
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 2)
                  font.bold: true
                }
              }
            }
          }

          Rectangle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(24)
            height: Style.space(24)
            radius: Math.round(height / 2)
            color: closeMa.containsMouse
              ? Util.alpha(Commons.Color.urgent, 0.24)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "×"
              color: closeMa.containsMouse ? Commons.Color.urgent : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            MouseArea {
              id: closeMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.close()
            }
          }
        }

        // 2. Main Row of 7 Capture Tiles
        Row {
          id: modesRow
          spacing: Style.space(8)

          Repeater {
            model: root.modes
            delegate: Rectangle {
              id: modeTile
              required property var modelData
              required property int index
              readonly property bool selected: index === root.selectedIndex
              readonly property bool isUrgent: Boolean(modelData.urgent)

              width: Style.space(92)
              height: Style.space(82)
              radius: Style.space(12)
              color: {
                if (isUrgent) return Util.alpha(Commons.Color.urgent, tileMa.containsMouse ? 0.30 : 0.22)
                if (selected) return Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
                if (tileMa.containsMouse) return Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.11)
                return Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
              }
              border.width: selected || isUrgent ? 1.5 : 1
              border.color: {
                if (isUrgent) return Commons.Color.urgent
                if (selected) return Commons.Color.accent
                return Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
              }
              scale: tileMa.pressed ? 0.95 : 1.0

              Behavior on color {
                ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
              }
              Behavior on scale {
                NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
              }

              // Micro number badge
              Rectangle {
                anchors.top: parent.top
                anchors.topMargin: Style.space(6)
                anchors.right: parent.right
                anchors.rightMargin: Style.space(6)
                width: Style.space(16)
                height: Style.space(16)
                radius: Style.space(4)
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modeTile.modelData.key
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 2)
                  font.bold: true
                }
              }

              Column {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: Style.space(4)
                spacing: Style.space(6)
                width: parent.width - Style.space(12)

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: modeTile.modelData.glyph
                  color: modeTile.isUrgent
                    ? Commons.Color.urgent
                    : (modeTile.selected ? Commons.Color.accent : Commons.Color.popups.text)
                  font.family: Style.font.family
                  font.pixelSize: Style.space(22)
                }

                Text {
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  textFormat: Text.PlainText
                  text: capStrings.t(modeTile.modelData.labelKey)
                  color: modeTile.isUrgent
                    ? Commons.Color.urgent
                    : (modeTile.selected ? Commons.Color.accent : Commons.Color.popups.text)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: modeTile.selected || modeTile.isUrgent
                  elide: Text.ElideRight
                }
              }

              MouseArea {
                id: tileMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: {
                  root.selectedIndex = modeTile.index
                  root.showInlineTip(modeTile, capStrings.t(modeTile.modelData.tipKey))
                }
                onExited: root.clearInlineTip(modeTile)
                onClicked: root.launchMode(modeTile.index)
              }
            }
          }
        }

        // 3. Bottom Output & Recording Options Strip
        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          height: Style.space(28)
          spacing: Style.space(6)
          readonly property bool shotModeActive: root.selectedIndex >= 0 && root.selectedIndex <= 2
          readonly property bool recordModeActive: root.selectedIndex === 3

          Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)
            opacity: parent.shotModeActive ? 1.0 : 0.45
            Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

            ToggleChip {
              anchors.verticalCenter: parent.verticalCenter
              labelText: capStrings.t("cap.outDefault")
              activeChip: root.shotOutput === "default"
              onToggled: root.shotOutput = "default"
            }
            ToggleChip {
              anchors.verticalCenter: parent.verticalCenter
              labelText: capStrings.t("cap.outCopy")
              activeChip: root.shotOutput === "copy"
              onToggled: root.shotOutput = "copy"
            }
            ToggleChip {
              anchors.verticalCenter: parent.verticalCenter
              labelText: capStrings.t("cap.outSave")
              activeChip: root.shotOutput === "save"
              onToggled: root.shotOutput = "save"
            }
          }

          Item {
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(14)
            height: Style.space(18)
            Rectangle {
              anchors.centerIn: parent
              width: 1
              height: parent.height
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.30)
            }
          }

          Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)
            opacity: parent.recordModeActive ? 1.0 : 0.45
            Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

            ToggleChip {
              anchors.verticalCenter: parent.verticalCenter
              labelText: capStrings.t("cap.optFullscreen")
              activeChip: root.recordFullscreen
              onToggled: root.recordFullscreen = !root.recordFullscreen
            }
            ToggleChip {
              anchors.verticalCenter: parent.verticalCenter
              labelText: capStrings.t("cap.optSysAudio")
              activeChip: root.desktopAudio
              onToggled: root.desktopAudio = !root.desktopAudio
            }
            ToggleChip {
              anchors.verticalCenter: parent.verticalCenter
              labelText: capStrings.t("cap.optMic")
              activeChip: root.micAudio
              onToggled: root.micAudio = !root.micAudio
            }
            ToggleChip {
              anchors.verticalCenter: parent.verticalCenter
              labelText: capStrings.t("cap.optWebcam")
              activeChip: root.webcam
              onToggled: root.webcam = !root.webcam
            }
          }
        }

        // 4. Centered Footer Key Hint Line
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: capStrings.t("cap.hintBar")
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
          font.family: Style.font.family
          font.pixelSize: Math.max(9, Style.font.caption - 2)
        }
      }

      // Inline Floating Tooltip
      Rectangle {
        readonly property bool tipVisible: root.opened && root.tipText !== "" && !tipDelayTimer.running
        visible: opacity > 0
        opacity: tipVisible ? 1 : 0
        scale: tipVisible ? 1.0 : 0.96
        z: 50
        width: Math.min(toolbarCard.width - Style.space(16), tipLbl.implicitWidth + Style.space(20))
        height: Style.space(26)
        radius: Style.space(7)
        color: Commons.Color.tooltip.background
        border.width: 1
        border.color: Commons.Color.tooltip.border
        x: Math.max(Style.space(8), Math.min(toolbarCard.width - width - Style.space(8), Math.round(root.tipX - width / 2)))
        y: -height - Style.space(8)

        Behavior on opacity {
          NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
        }
        Behavior on scale {
          NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }

        Text {
          id: tipLbl
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.tipText
          color: Commons.Color.tooltip.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.weight: Font.Medium
        }
      }
    }
  }
}
