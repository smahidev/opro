import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "pro.control-center"

  property bool popupOpen: false
  property bool nightLightOn: false
  property bool stayAwakeOn: false
  property bool dndOn: false
  property real volumeLevel: 0.65
  property bool audioMuted: false
  property real brightnessLevel: 0.80
  property string activeProfile: "balanced"

  function close() {
    popupOpen = false
  }

  function runCmd(cmd) {
    if (root.bar) root.bar.run(cmd)
  }

  function openPanel(panelId) {
    popupOpen = false
    runCmd("omarchy-shell shell toggle " + Util.shellQuote(panelId))
  }

  function refreshStatus() {
    if (!statusProc.running) statusProc.running = true
  }

  onPopupOpenChanged: {
    if (popupOpen) refreshStatus()
  }

  Process {
    id: statusProc
    command: [
      "bash", "-c",
      "printf 'nl=%s\\n' \"$(omarchy toggle nightlight --status 2>/dev/null || echo off)\"; " +
      "printf 'sa=%s\\n' \"$(omarchy toggle idle status 2>/dev/null || echo allow-idle)\"; " +
      "printf 'vol=%s\\n' \"$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || echo 'Volume: 0.65')\"; " +
      "printf 'bri=%s\\n' \"$(omarchy brightness display 2>/dev/null | tr -dc '0-9' | head -c 3 || echo 80)\"; " +
      "printf 'prf=%s\\n' \"$(powerprofilesctl get 2>/dev/null || echo balanced)\""
    ]
    stdout: StdioCollector { id: statusOut }
    onExited: {
      var lines = String(statusOut.text || "").split("\n")
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim()
        if (line.indexOf("nl=") === 0) {
          root.nightLightOn = /on|active|true|enabled/i.test(line.slice(3))
        } else if (line.indexOf("sa=") === 0) {
          root.stayAwakeOn = /stay|awake|on|disabled/i.test(line.slice(3))
        } else if (line.indexOf("vol=") === 0) {
          var vLine = line.slice(4)
          root.audioMuted = /MUTED/i.test(vLine)
          var m = vLine.match(/([0-9]*\.?[0-9]+)/)
          if (m) {
            var v = parseFloat(m[1])
            if (!isNaN(v)) root.volumeLevel = Math.max(0, Math.min(1, v))
          }
        } else if (line.indexOf("bri=") === 0) {
          var b = parseInt(line.slice(4), 10)
          if (!isNaN(b) && b >= 0 && b <= 100) root.brightnessLevel = b / 100
        } else if (line.indexOf("prf=") === 0) {
          var p = line.slice(4).trim()
          if (p) root.activeProfile = p
        }
      }
    }
  }

  implicitWidth: triggerPill.implicitWidth
  implicitHeight: triggerPill.implicitHeight

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  component QuickTile: Rectangle {
    id: tile
    required property string glyph
    required property string labelText
    property bool tileActive: false
    signal toggled()

    width: Math.floor(((parent ? parent.width : Style.space(288)) - Style.space(8)) / 2)
    height: Style.space(48)
    radius: Math.max(Style.space(8), Math.min(Style.cornerRadius, Style.space(12)))
    color: tile.tileActive
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, tileMouse.containsMouse ? 0.30 : 0.22)
      : (tileMouse.containsMouse
          ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06))
    border.width: 1
    border.color: tile.tileActive
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.55)
      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

    Behavior on color {
      ColorAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic }
    }
    scale: tileMouse.pressed ? 0.96 : 1.0
    Behavior on scale {
      NumberAnimation { duration: Style.duration(120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Row {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(28)
        height: Style.space(28)
        radius: width / 2
        color: tile.tileActive
          ? Commons.Color.accent
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: tile.glyph
          color: tile.tileActive
            ? (Commons.Color.accent.hslLightness > 0.55 ? "#11131a" : "#ffffff")
            : Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - Style.space(36)
        textFormat: Text.PlainText
        text: tile.labelText
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.bold: tile.tileActive
        elide: Text.ElideRight
      }
    }

    MouseArea {
      id: tileMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: tile.toggled()
    }
  }

  component ProSlider: Column {
    id: sliderRoot
    required property string titleText
    required property string glyph
    property real value: 0.5
    property bool muted: false
    property bool showMuteButton: false
    signal userChanged(real nextValue)
    signal muteToggled()

    width: parent ? parent.width : Style.space(288)
    spacing: Style.space(4)

    Row {
      width: parent.width
      spacing: Style.space(6)

      Text {
        width: parent.width - pctText.implicitWidth - (sliderRoot.showMuteButton ? muteBtn.width + Style.space(12) : Style.space(6))
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: sliderRoot.glyph + "  " + sliderRoot.titleText
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.85)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
        elide: Text.ElideRight
      }

      Rectangle {
        id: muteBtn
        visible: sliderRoot.showMuteButton
        width: Style.space(20)
        height: Style.space(18)
        radius: Style.space(5)
        color: sliderRoot.muted
          ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.25)
          : (muteMouse.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14) : "transparent")

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: sliderRoot.muted ? "\u{F0581}" : "\u{F057E}"
          color: sliderRoot.muted ? Commons.Color.urgent : Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        MouseArea {
          id: muteMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: sliderRoot.muteToggled()
        }
      }

      Text {
        id: pctText
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: sliderRoot.muted ? strings.t("cc.muted") : Commons.I18n.formatNumber(Math.round(sliderRoot.value * 100), 0) + "%"
        color: sliderRoot.muted
          ? Commons.Color.urgent
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }

    Rectangle {
      id: track
      width: parent.width
      height: Style.space(18)
      radius: height / 2
      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

      Rectangle {
        width: Math.max(height, parent.width * Math.max(0, Math.min(1, sliderRoot.value)))
        height: parent.height
        radius: height / 2
        color: sliderRoot.muted ? Commons.Color.urgent : Commons.Color.accent
        opacity: sliderRoot.muted ? 0.45 : 1.0
        Behavior on width {
          NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic }
        }
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        function updateFromX(px) {
          var v = Math.max(0, Math.min(1, px / track.width))
          sliderRoot.value = v
          sliderRoot.userChanged(v)
        }
        onPressed: function(mouse) { updateFromX(mouse.x) }
        onPositionChanged: function(mouse) { if (pressed) updateFromX(mouse.x) }
      }
    }
  }

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isMacos: styleMode === "macos"
  readonly property bool isWindows: styleMode === "windows"

  // Preset-aware status cluster in the bar.
  Rectangle {
    id: triggerPill
    anchors.centerIn: parent
    implicitWidth: root.vertical ? root.barSize : pillRow.implicitWidth + (root.isMacos ? Style.space(10) : Style.space(16))
    implicitHeight: root.vertical ? Style.space(32) : (root.isWindows ? Style.space(34) : (root.isMacos ? Style.space(24) : Math.max(Style.space(24), root.barSize - Style.space(8))))
    radius: root.isWindows ? Style.space(6) : height / 2
    color: {
      if (root.popupOpen) return Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
      if (root.isMacos) return pillMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.12) : "transparent"
      if (root.isWindows) return pillMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14) : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.06)
      return pillMouse.containsMouse
        ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.08)
    }
    border.width: root.isMacos ? 0 : 1
    border.color: root.popupOpen
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
      : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, root.isWindows ? 0.10 : 0.12)

    Row {
      id: pillRow
      anchors.centerIn: parent
      spacing: Style.space(6)
      visible: !root.vertical

      Text {
        textFormat: Text.PlainText
        text: "\u{F05A9}"
        color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        textFormat: Text.PlainText
        text: root.audioMuted ? "\u{F0581}" : "\u{F057E}"
        color: root.audioMuted ? Commons.Color.urgent : (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        textFormat: Text.PlainText
        text: "\u{F0079}"
        color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        textFormat: Text.PlainText
        text: "\u{F062E}"
        color: Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }

    Text {
      anchors.centerIn: parent
      visible: root.vertical
      textFormat: Text.PlainText
      text: "\u{F062E}"
      color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    MouseArea {
      id: pillMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(triggerPill, strings.t("cc.tooltip"))
      onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(triggerPill)
      onClicked: root.popupOpen = !root.popupOpen
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(316))
    contentHeight: popup.fittedContentHeight(contentCol.implicitHeight)

    Column {
      id: contentCol
      width: parent.width
      spacing: Style.space(10)

      // Header
      Text {
        textFormat: Text.PlainText
        text: strings.t("cc.title")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      // 2x3 Quick Toggle Tile Grid
      Grid {
        width: parent.width
        columns: 2
        spacing: Style.space(8)

        QuickTile {
          glyph: "\u{F05A9}"
          labelText: strings.t("cc.wifi")
          tileActive: true
          onToggled: root.openPanel("omarchy.network")
        }

        QuickTile {
          glyph: "\u{F00AF}"
          labelText: strings.t("cc.bluetooth")
          tileActive: false
          onToggled: root.openPanel("omarchy.bluetooth")
        }

        QuickTile {
          glyph: "\u{F050E}"
          labelText: strings.t("cc.nightLight")
          tileActive: root.nightLightOn
          onToggled: {
            root.nightLightOn = !root.nightLightOn
            root.runCmd("omarchy toggle nightlight")
          }
        }

        QuickTile {
          glyph: "\u{F009B}"
          labelText: strings.t("cc.dnd")
          tileActive: root.dndOn
          onToggled: {
            root.dndOn = !root.dndOn
            root.runCmd("omarchy toggle notification silencing")
          }
        }

        QuickTile {
          glyph: "\uef59"
          labelText: strings.t("cc.stayAwake")
          tileActive: root.stayAwakeOn
          onToggled: {
            root.stayAwakeOn = !root.stayAwakeOn
            root.runCmd("omarchy toggle idle")
          }
        }

        QuickTile {
          glyph: "\u{F0570}"
          labelText: strings.t("cc.layout")
          tileActive: false
          onToggled: root.runCmd("omarchy-hyprland-workspace-layout-toggle")
        }
      }

      // Sliders card
      Rectangle {
        width: parent.width
        implicitHeight: sliderCol.implicitHeight + Style.space(18)
        radius: Math.max(Style.space(8), Math.min(Style.cornerRadius, Style.space(12)))
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

        Column {
          id: sliderCol
          anchors.fill: parent
          anchors.margins: Style.space(10)
          spacing: Style.space(10)

          ProSlider {
            titleText: strings.t("cc.volume")
            glyph: root.audioMuted ? "\u{F0581}" : "\u{F057E}"
            value: root.volumeLevel
            muted: root.audioMuted
            showMuteButton: true
            onMuteToggled: {
              root.audioMuted = !root.audioMuted
              root.runCmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle")
            }
            onUserChanged: function(v) {
              root.audioMuted = false
              var pct = Math.round(v * 100)
              root.runCmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ " + String(pct) + "%")
            }
          }

          ProSlider {
            titleText: strings.t("cc.brightness")
            glyph: "\u{F00DF}"
            value: root.brightnessLevel
            onUserChanged: function(v) {
              var pct = Math.max(5, Math.round(v * 100))
              root.runCmd("omarchy brightness display --no-osd " + String(pct) + "%")
            }
          }
        }
      }

      // Power profile selector
      Column {
        width: parent.width
        spacing: Style.space(4)

        Text {
          textFormat: Text.PlainText
          text: strings.t("cc.powerProfile")
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        Row {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: [
              { id: "power-saver", label: strings.t("cc.powerSaver") },
              { id: "balanced", label: strings.t("cc.balanced") },
              { id: "performance", label: strings.t("cc.performance") }
            ]

            delegate: Rectangle {
              required property var modelData
              readonly property bool selected: root.activeProfile === modelData.id
              width: Math.floor((contentCol.width - Style.space(12)) / 3)
              height: Style.space(28)
              radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
              color: selected
                ? Commons.Color.accent
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: parent.modelData.label
                color: parent.selected
                  ? (Commons.Color.accent.hslLightness > 0.55 ? "#11131a" : "#ffffff")
                  : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: parent.selected
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.activeProfile = parent.modelData.id
                  root.runCmd("omarchy powerprofiles set autodetect " + Util.shellQuote(parent.modelData.id))
                }
              }
            }
          }
        }
      }

      // Footer quick actions
      Row {
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: [
            { icon: "\ue615", label: strings.t("cc.settings"), cmd: "prosettings", panel: "" },
            { icon: "\u{F0100}", label: strings.t("cc.screenshot"), cmd: "omarchy capture screenshot", panel: "" },
            { icon: "\uf023", label: strings.t("cc.lock"), cmd: "omarchy-system-lock", panel: "" },
            { icon: "\u{F0425}", label: strings.t("cc.power"), cmd: "", panel: "omarchy.power" }
          ]

          delegate: Rectangle {
            required property var modelData
            width: Math.floor((contentCol.width - Style.space(18)) / 4)
            height: Style.space(30)
            radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
            color: footMouse.containsMouse
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: parent.modelData.icon + " " + parent.modelData.label
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            MouseArea {
              id: footMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (parent.modelData.panel) root.openPanel(parent.modelData.panel)
                else {
                  root.popupOpen = false
                  root.runCmd(parent.modelData.cmd)
                }
              }
            }
          }
        }
      }
    }
  }
}
