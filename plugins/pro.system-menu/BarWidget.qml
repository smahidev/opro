import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "pro.system-menu"

  property bool popupOpen: false
  property string activePreset: "hybrid"

  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/pro-preset"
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

  implicitWidth: trigger.implicitWidth
  implicitHeight: trigger.implicitHeight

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
        root.runAndClose("omarchy-pro-preset apply " + Util.shellQuote(chip.presetId))
      }
    }
  }

  BarIconButton {
    id: trigger
    anchors.fill: parent
    bar: root.bar
    text: "\ue900"
    fontFamily: "omarchy"
    tooltipText: strings.t("menu.tooltip")
    onPressed: function(button) {
      if (button === Qt.RightButton) {
        root.runAndClose("xdg-terminal-exec")
      } else {
        root.popupOpen = !root.popupOpen
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(264))
    contentHeight: popup.fittedContentHeight(contentCol.implicitHeight)

    Column {
      id: contentCol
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

      MenuActionRow {
        iconGlyph: "\uea74"
        labelText: strings.t("menu.about")
        onTriggered: root.runAndClose("omarchy-launch-about")
      }

      MenuActionRow {
        iconGlyph: "\ue615"
        labelText: strings.t("menu.settings")
        shortcutHint: "Super+I"
        onTriggered: root.runAndClose("prosettings")
      }

      MenuActionRow {
        iconGlyph: "\u{F003B}"
        labelText: strings.t("menu.apps")
        shortcutHint: "Super+Space"
        onTriggered: root.runAndClose("omarchy-shell omarchy.dock apps")
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
      }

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

        PresetChip {
          labelText: strings.t("menu.presetHybrid")
          presetId: "hybrid"
        }
        PresetChip {
          labelText: strings.t("menu.presetMacos")
          presetId: "macos"
        }
        PresetChip {
          labelText: strings.t("menu.presetWindows")
          presetId: "windows"
        }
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
            { label: strings.t("menu.dark"), theme: "pro-glass-dark" },
            { label: strings.t("menu.light"), theme: "pro-glass-light" }
          ]
          delegate: Rectangle {
            required property var modelData
            width: Math.floor((contentCol.width - Style.space(4)) / 2)
            height: Style.space(28)
            radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
            color: apMouse.containsMouse
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
            border.width: 1
            border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
            scale: apMouse.pressed ? 0.96 : 1.0
            Behavior on scale {
              NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
            }

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: parent.modelData.label
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            MouseArea {
              id: apMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.runAndClose("omarchy theme set " + Util.shellQuote(parent.modelData.theme))
            }
          }
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
      }

      MenuActionRow {
        iconGlyph: "\uf023"
        labelText: strings.t("menu.lock")
        shortcutHint: "Super+L"
        onTriggered: root.runAndClose("omarchy-system-lock")
      }

      MenuActionRow {
        iconGlyph: "\u{F04B2}"
        labelText: strings.t("menu.sleep")
        onTriggered: root.runAndClose("systemctl suspend")
      }

      MenuActionRow {
        iconGlyph: "\u{F0709}"
        labelText: strings.t("menu.restart")
        onTriggered: root.runAndClose("omarchy-system reboot")
      }

      MenuActionRow {
        iconGlyph: "\u{F0425}"
        labelText: strings.t("menu.shutdown")
        destructive: true
        onTriggered: root.runAndClose("omarchy-system shutdown")
      }
    }
  }
}
