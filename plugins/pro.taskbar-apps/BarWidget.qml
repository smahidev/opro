import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "pro.taskbar-apps"

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isWindows: styleMode === "windows"
  readonly property bool isMacos: styleMode === "macos"

  readonly property var pinnedApps: [
    { glyph: "\u{F024B}", tip: strings.t("tb.files"), cmd: "omarchy-launch-files" },
    { glyph: "\u{F059F}", tip: strings.t("tb.browser"), cmd: "omarchy-launch-browser" },
    { glyph: "\u{F018D}", tip: strings.t("tb.terminal"), cmd: "xdg-terminal-exec" },
    { glyph: "\ue615", tip: strings.t("tb.settings"), cmd: "prosettings" }
  ]

  readonly property var openWindows: {
    var out = []
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    if (!list) return out
    for (var i = 0; i < list.length && out.length < 6; i++) {
      var tl = list[i]
      if (!tl) continue
      var title = String(tl.title || "")
      if (!title) continue
      var label = title.split(" - ").pop()
      if (label.length > 14) label = label.slice(0, 13) + "\u2026"
      out.push({
        toplevel: tl,
        address: String(tl.address || ""),
        title: title,
        shortLabel: label,
        active: !!(tl.wayland && tl.wayland.activated)
      })
    }
    return out
  }

  function openLauncher() {
    if (!root.bar) return
    if (root.bar.shell && typeof root.bar.shell.toggle === "function"
        && root.bar.shell.toggle("omarchy.menu", JSON.stringify({ menu: "apps" }))) {
      return
    }
    root.bar.run("omarchy-shell shell toggle omarchy.menu '{\"menu\":\"apps\"}'")
  }

  function launchCmd(cmd) {
    if (root.bar) root.bar.run(cmd)
  }

  function focusWindow(entry) {
    if (!entry) return
    if (entry.toplevel && entry.toplevel.wayland && typeof entry.toplevel.wayland.activate === "function") {
      entry.toplevel.wayland.activate()
      return
    }
    if (entry.address) {
      Hyprland.dispatch("focuswindow address:0x" + entry.address.replace(/^0x/, ""))
    }
  }

  implicitWidth: root.vertical ? root.barSize : contentRow.implicitWidth
  implicitHeight: root.vertical ? Style.space(28) : root.barSize

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  Row {
    id: contentRow
    visible: !root.vertical
    anchors.verticalCenter: parent.verticalCenter
    spacing: root.isWindows ? Style.space(6) : Style.space(4)

    // Search pill (Win11 Search bar / macOS Spotlight pill / compact Hybrid icon)
    Rectangle {
      id: searchPill
      anchors.verticalCenter: parent.verticalCenter
      height: root.isWindows ? Style.space(30) : (root.isMacos ? Style.space(21) : Style.space(24))
      width: root.isWindows ? Style.space(146) : (root.isMacos ? spotlightRow.implicitWidth + Style.space(18) : Style.space(26))
      radius: height / 2
      color: searchMouse.containsMouse
        ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.16)
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, root.isWindows ? 0.10 : 0.08)
      border.width: root.isWindows || root.isMacos ? 1 : 0
      border.color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.16)
      scale: searchMouse.pressed ? 0.96 : 1.0

      Behavior on color {
        ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }

      Row {
        id: spotlightRow
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: root.isWindows ? parent.left : undefined
        anchors.leftMargin: root.isWindows ? Style.space(12) : 0
        anchors.horizontalCenter: root.isWindows ? undefined : parent.horizontalCenter
        spacing: Style.space(6)

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "\u{F0349}"
          color: Commons.Color.bar.text
          font.family: Style.font.family
          font.pixelSize: root.isMacos ? Style.font.caption : Style.font.bodySmall
        }

        Text {
          visible: root.isWindows || root.isMacos
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.isWindows ? strings.t("tb.search") : strings.t("tb.spotlight")
          color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.72)
          font.family: Style.font.family
          font.pixelSize: root.isMacos ? Style.font.caption : Style.font.bodySmall
        }
      }

      MouseArea {
        id: searchMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(searchPill, root.isMacos ? strings.t("tb.spotlight") : strings.t("tb.search"))
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(searchPill)
        onClicked: root.openLauncher()
      }
    }

    // Windows 11 pinned quick-launch icons
    Row {
      visible: root.isWindows
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(3)

      Repeater {
        model: root.pinnedApps

        delegate: Rectangle {
          id: pinTile
          required property var modelData
          width: Style.space(34)
          height: Style.space(34)
          radius: Style.space(6)
          color: pinMouse.containsMouse
            ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
            : "transparent"
          scale: pinMouse.pressed ? 0.90 : 1.0

          Behavior on color {
            ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
          }
          Behavior on scale {
            NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
          }

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: pinTile.modelData.glyph
            color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
          }

          MouseArea {
            id: pinMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(pinTile, pinTile.modelData.tip)
            onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(pinTile)
            onClicked: root.launchCmd(pinTile.modelData.cmd)
          }
        }
      }
    }

    // Divider before live running windows
    Rectangle {
      visible: root.isWindows && root.openWindows.length > 0
      anchors.verticalCenter: parent.verticalCenter
      width: 1
      height: Style.space(20)
      color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.18)
    }

    // Windows 11 live running windows with active accent underline indicator
    Row {
      visible: root.isWindows && root.openWindows.length > 0
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(4)

      Repeater {
        model: root.openWindows

        delegate: Rectangle {
          id: winTile
          required property var modelData
          width: Math.min(Style.space(124), winLabel.implicitWidth + Style.space(18))
          height: Style.space(34)
          radius: Style.space(6)
          color: winTile.modelData.active
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
            : (winMouse.containsMouse
                ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.12)
                : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.05))
          border.width: 1
          border.color: winTile.modelData.active
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.35)
            : "transparent"

          Text {
            id: winLabel
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -1
            width: parent.width - Style.space(14)
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: winTile.modelData.shortLabel
            color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: winTile.modelData.active
            elide: Text.ElideRight
          }

          // Windows 11 bottom accent underline pill
          Rectangle {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Style.space(3)
            anchors.horizontalCenter: parent.horizontalCenter
            width: winTile.modelData.active ? Style.space(18) : Style.space(8)
            height: 3
            radius: 1.5
            color: winTile.modelData.active
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.45)

            Behavior on width {
              NumberAnimation { duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
            }
          }

          MouseArea {
            id: winMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(winTile, winTile.modelData.title)
            onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(winTile)
            onClicked: root.focusWindow(winTile.modelData)
          }
        }
      }
    }
  }
}
