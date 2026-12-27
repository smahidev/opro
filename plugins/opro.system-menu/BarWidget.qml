import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "opro.system-menu"

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isWindows: styleMode === "windows"
  readonly property bool isMacos: styleMode === "macos"

  property bool popupOpen: false
  property string activePreset: "hybrid"

  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/opro-preset"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var val = String(text() || "").trim().toLowerCase()
      if (val === "hybrid" || val === "macos" || val === "windows") root.activePreset = val
    }
  }

  function close() {
    popupOpen = false
  }

  function runAndClose(command) {
    popupOpen = false
    if (root.bar) root.bar.run(command)
  }

  function openSearch() {
    popupOpen = false
    if (root.bar && root.bar.shell && typeof root.bar.shell.toggle === "function"
        && root.bar.shell.toggle("opro.launcher", "{}")) {
      return
    }
    if (root.bar) root.bar.run("omarchy-shell shell toggle opro.launcher")
  }

  implicitWidth: root.isWindows ? winStartBtn.implicitWidth : emblemTrigger.implicitWidth
  implicitHeight: root.barSize

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  component MenuActionRow: Rectangle {
    id: row
    required property string iconGlyph
    required property string labelText
    property string shortcutHint: ""
    property bool destructive: false
    signal triggered()

    width: parent ? parent.width : Style.space(220)
    height: Style.space(32)
    radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
    color: rowMouse.containsMouse
      ? (row.destructive
          ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10))
      : "transparent"

    Behavior on color {
      ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
    }
    scale: rowMouse.pressed ? 0.97 : 1.0
    Behavior on scale {
      NumberAnimation { duration: Style.duration(120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Row {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(10)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(18)
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: row.iconGlyph
        color: row.destructive ? Commons.Color.urgent : Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: row.labelText
        color: row.destructive ? Commons.Color.urgent : Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
      }
    }

    Text {
      visible: row.shortcutHint !== ""
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: row.shortcutHint
      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.48)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: row.triggered()
    }
  }

  component PresetChip: Rectangle {
    id: chip
    required property string labelText
    required property string presetId
    readonly property bool selected: root.activePreset === presetId
    width: Math.floor(((parent ? parent.width : Style.space(220)) - Style.space(8)) / 3)
    height: Style.space(28)
    radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
    color: chip.selected
      ? Commons.Color.accent
      : (chipMouse.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06))
    border.width: 1
    border.color: chip.selected || chipMouse.containsMouse
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.55)
      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
    scale: chipMouse.pressed ? 0.96 : 1.0
    Behavior on scale {
      NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: chip.labelText
      color: chip.selected
        ? (Commons.Color.accent.hslLightness > 0.55 ? "#11131a" : "#ffffff")
        : Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: true
      elide: Text.ElideRight
    }

    MouseArea {
      id: chipMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        root.activePreset = chip.presetId
        root.runAndClose("opro-preset apply " + Util.shellQuote(chip.presetId))
      }
    }
  }

  // Windows 11 crisp 4-square Start button (vector Grid, works in every font)
  Rectangle {
    id: winStartBtn
    visible: root.isWindows
    anchors.centerIn: parent
    implicitWidth: Style.space(36)
    implicitHeight: Style.space(34)
    radius: Style.space(6)
    color: root.popupOpen
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
      : (startMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14) : "transparent")
    scale: startMouse.pressed ? 0.90 : 1.0
    Behavior on scale {
      NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Grid {
      anchors.centerIn: parent
      columns: 2
      spacing: 2
      Repeater {
        model: 4
        Rectangle {
          width: Style.space(7)
          height: Style.space(7)
          radius: 1.5
          color: Commons.Color.accent
        }
      }
    }

    MouseArea {
      id: startMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(winStartBtn, strings.t("menu.start"))
      onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(winStartBtn)
      onClicked: root.popupOpen = !root.popupOpen
    }
  }

  // Hybrid frosted-glass emblem pill & macOS clean emblem trigger
  Rectangle {
    id: emblemTrigger
    visible: !root.isWindows
    anchors.centerIn: parent
    implicitWidth: root.isMacos ? Style.space(28) : Style.space(32)
    implicitHeight: root.isMacos
      ? Style.space(22)
      : Math.max(Style.space(26), root.barSize - Style.space(8))
    width: implicitWidth
    height: implicitHeight
    radius: root.isMacos ? Style.space(6) : height / 2
    color: {
      if (root.popupOpen) return Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
      if (root.isMacos) return emblemMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14) : "transparent"
      return emblemMouse.containsMouse
        ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.15)
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.08)
    }
    border.width: root.isMacos ? 0 : 1
    border.color: root.popupOpen
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.50)
      : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.13)
    scale: emblemMouse.pressed ? 0.92 : 1.0

    Behavior on color {
      ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
    }
    Behavior on scale {
      NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "\ue900"
      color: root.popupOpen
        ? Commons.Color.accent
        : (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
      font.family: "omarchy"
      font.pixelSize: Style.space(14)
    }

    MouseArea {
      id: emblemMouse
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(emblemTrigger, strings.t("menu.tooltip"))
      onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(emblemTrigger)
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) root.runAndClose("xdg-terminal-exec")
        else root.popupOpen = !root.popupOpen
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(root.isWindows ? Style.space(348) : Style.space(264))
    contentHeight: popup.fittedContentHeight(root.isWindows ? winStartCol.implicitHeight : standardCol.implicitHeight)

    // Windows 11 Start Menu layout
    Column {
      id: winStartCol
      visible: root.isWindows
      width: parent.width
      spacing: Style.space(12)

      // Search box button
      Rectangle {
        width: parent.width
        height: Style.space(34)
        radius: height / 2
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

        Row {
          anchors.verticalCenter: parent.verticalCenter
          anchors.left: parent.left
          anchors.leftMargin: Style.space(14)
          spacing: Style.space(8)
          Text {
            textFormat: Text.PlainText
            text: "\u{F0349}"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          Text {
            textFormat: Text.PlainText
            text: strings.t("menu.searchHint")
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.openSearch()
        }
      }

      Text {
        textFormat: Text.PlainText
        text: strings.t("menu.pinned")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
        leftPadding: Style.space(4)
      }

      // 4x2 Pinned App Tile Grid
      Grid {
        width: parent.width
        columns: 4
        spacing: Style.space(8)

        Repeater {
          model: [
            { icon: "\u{F024B}", label: strings.t("menu.files"), cmd: "omarchy-launch-files" },
            { icon: "\u{F059F}", label: strings.t("menu.browser"), cmd: "omarchy-launch-browser" },
            { icon: "\u{F018D}", label: strings.t("menu.terminal"), cmd: "xdg-terminal-exec" },
            { icon: "\ue615", label: strings.t("menu.settings"), cmd: "opro-settings" },
            { icon: "\u{F03D7}", label: strings.t("menu.store"), cmd: "opro-store" },
            { icon: "\u{F00EC}", label: strings.t("menu.calc"), cmd: "omacalc" },
            { icon: "\u{F04C5}", label: strings.t("menu.monitor"), cmd: "opro-monitor" },
            { icon: "\u{F003B}", label: strings.t("menu.apps"), cmd: "omarchy-shell omarchy.dock apps" }
          ]

          delegate: Rectangle {
            required property var modelData
            width: Math.floor((winStartCol.width - Style.space(24)) / 4)
            height: Style.space(62)
            radius: Style.space(8)
            color: tileM.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12) : "transparent"

            Column {
              anchors.centerIn: parent
              spacing: Style.space(5)
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                text: parent.parent.modelData.icon
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.heading
              }
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                text: parent.parent.modelData.label
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }

            MouseArea {
              id: tileM
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.runAndClose(parent.modelData.cmd)
            }
          }
        }
      }

      // Preset switcher strip
      Row {
        width: parent.width
        spacing: Style.space(4)
        PresetChip { labelText: strings.t("menu.presetHybrid"); presetId: "hybrid" }
        PresetChip { labelText: strings.t("menu.presetMacos"); presetId: "macos" }
        PresetChip { labelText: strings.t("menu.presetWindows"); presetId: "windows" }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
      }

      // Windows 11 Power Footer
      Item {
        width: parent.width
        height: Style.space(32)

        Row {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(6)
          Text {
            textFormat: Text.PlainText
            text: "\uea74"
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
          Text {
            textFormat: Text.PlainText
            text: strings.t("menu.about")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.runAndClose("omarchy-launch-about")
          }
        }

        Row {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(4)
          Repeater {
            model: [
              { icon: "\uf023", cmd: "omarchy-system-lock", urgent: false },
              { icon: "\u{F04B2}", cmd: "systemctl suspend", urgent: false },
              { icon: "\u{F0709}", cmd: "omarchy-system reboot", urgent: false },
              { icon: "\u{F0425}", cmd: "omarchy-system shutdown", urgent: true }
            ]
            delegate: Rectangle {
              required property var modelData
              width: Style.space(28)
              height: Style.space(28)
              radius: Style.space(6)
              color: pM.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14) : "transparent"
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: parent.modelData.icon
                color: parent.modelData.urgent ? Commons.Color.urgent : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }
              MouseArea {
                id: pM
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.runAndClose(parent.modelData.cmd)
              }
            }
          }
        }
      }
    }

    // Hybrid & macOS Apple-style vertical menu
    Column {
      id: standardCol
      visible: !root.isWindows
      width: parent.width
      spacing: Style.space(4)

      Text {
        textFormat: Text.PlainText
        text: strings.t("menu.title")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
        leftPadding: Style.space(10)
        bottomPadding: Style.space(2)
      }

      MenuActionRow { iconGlyph: "\uea74"; labelText: strings.t("menu.about"); onTriggered: root.runAndClose("omarchy-launch-about") }
      MenuActionRow { iconGlyph: "\ue615"; labelText: strings.t("menu.settings"); shortcutHint: root.isMacos ? "Super+," : "Super+I"; onTriggered: root.runAndClose("opro-settings") }
      MenuActionRow { iconGlyph: "\u{F03D7}"; labelText: strings.t("menu.store"); onTriggered: root.runAndClose("opro-store") }
      MenuActionRow { iconGlyph: "\u{F0322}"; labelText: strings.t("menu.devices"); onTriggered: root.runAndClose("opro-devices") }
      MenuActionRow { iconGlyph: "\u{F006F}"; labelText: strings.t("menu.backup"); onTriggered: root.runAndClose("opro-backup") }
      MenuActionRow { iconGlyph: "\u{F05A9}"; labelText: strings.t("menu.network"); onTriggered: root.runAndClose("opro-network") }
      MenuActionRow { iconGlyph: "\u{F02CA}"; labelText: strings.t("menu.disks"); onTriggered: root.runAndClose("opro-disks") }
      MenuActionRow { iconGlyph: "\u{F057E}"; labelText: strings.t("menu.audio"); onTriggered: root.runAndClose("opro-audio") }
      MenuActionRow { iconGlyph: "\u{F003B}"; labelText: strings.t("menu.apps"); shortcutHint: "Super+Space"; onTriggered: root.runAndClose("omarchy-shell omarchy.dock apps") }

      Rectangle { width: parent.width; height: 1; color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12) }

      Text {
        textFormat: Text.PlainText
        text: strings.t("menu.presets")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
        leftPadding: Style.space(10)
        topPadding: Style.space(4)
        bottomPadding: Style.space(2)
      }

      Row {
        width: parent.width
        spacing: Style.space(4)
        PresetChip { labelText: strings.t("menu.presetHybrid"); presetId: "hybrid" }
        PresetChip { labelText: strings.t("menu.presetMacos"); presetId: "macos" }
        PresetChip { labelText: strings.t("menu.presetWindows"); presetId: "windows" }
      }

      Text {
        textFormat: Text.PlainText
        text: strings.t("menu.appearance")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
        leftPadding: Style.space(10)
        topPadding: Style.space(4)
        bottomPadding: Style.space(2)
      }

      Row {
        width: parent.width
        spacing: Style.space(4)
        Repeater {
          model: [
            { label: strings.t("menu.dark"), theme: "opro-glass-dark" },
            { label: strings.t("menu.light"), theme: "opro-glass-light" }
          ]
          delegate: Rectangle {
            required property var modelData
            width: Math.floor((standardCol.width - Style.space(4)) / 2)
            height: Style.space(28)
            radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
            color: apMouse.containsMouse
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
            border.width: 1
            border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
            Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: parent.modelData.label; color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: true }
            MouseArea { id: apMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runAndClose("omarchy theme set " + Util.shellQuote(parent.modelData.theme)) }
          }
        }
      }

      Rectangle { width: parent.width; height: 1; color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12) }

      MenuActionRow { iconGlyph: "\uf023"; labelText: strings.t("menu.lock"); shortcutHint: "Super+L"; onTriggered: root.runAndClose("omarchy-system-lock") }
      MenuActionRow { iconGlyph: "\u{F04B2}"; labelText: strings.t("menu.sleep"); onTriggered: root.runAndClose("systemctl suspend") }
      MenuActionRow { iconGlyph: "\u{F0709}"; labelText: strings.t("menu.restart"); onTriggered: root.runAndClose("omarchy-system reboot") }
      MenuActionRow { iconGlyph: "\u{F0425}"; labelText: strings.t("menu.shutdown"); destructive: true; onTriggered: root.runAndClose("omarchy-system shutdown") }
    }
  }
}
