import QtQuick
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "pro.window-controls"

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isMacos: styleMode === "macos"
  readonly property bool isWindows: styleMode === "windows"

  readonly property var activeWindow: Hyprland.activeToplevel
  readonly property bool hasWindow: !!activeWindow && String(activeWindow.title || "") !== ""
  readonly property string windowTitle: hasWindow ? String(activeWindow.title) : strings.t("win.desktop")

  function dispatch(cmd) {
    if (root.bar) root.bar.run(cmd)
  }

  implicitWidth: root.vertical ? root.barSize : row.implicitWidth
  implicitHeight: root.vertical ? Style.space(28) : root.barSize

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  component TrafficDot: Rectangle {
    id: dot
    required property color dotColor
    required property string hoverGlyph
    required property string tip
    required property bool groupHovered
    signal clicked()

    width: Style.space(12)
    height: Style.space(12)
    radius: width / 2
    color: dot.dotColor
    border.width: 0.5
    border.color: Qt.rgba(0, 0, 0, 0.25)
    scale: dotMouse.pressed ? 0.86 : 1.0

    Behavior on scale {
      NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Text {
      anchors.centerIn: parent
      anchors.verticalCenterOffset: -0.5
      visible: dot.groupHovered
      textFormat: Text.PlainText
      text: dot.hoverGlyph
      color: "#2a120c"
      font.family: Style.font.family
      font.pixelSize: Math.max(8, Style.space(9))
      font.bold: true
    }

    MouseArea {
      id: dotMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(dot, dot.tip)
      onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(dot)
      onClicked: dot.clicked()
    }
  }

  component WinBtn: Rectangle {
    id: btn
    required property string glyph
    required property string tip
    property color hoverTint: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
    property color hoverIconColor: root.bar ? root.bar.barForeground : Commons.Color.bar.text
    signal clicked()

    width: Style.space(22)
    height: Style.space(22)
    radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(11)))
    color: btnMouse.containsMouse ? btn.hoverTint : "transparent"

    Behavior on color {
      ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
    }
    scale: btnMouse.pressed ? 0.90 : 1.0
    Behavior on scale {
      NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: btn.glyph
      color: btnMouse.containsMouse ? btn.hoverIconColor : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.78)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }

    MouseArea {
      id: btnMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(btn, btn.tip)
      onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(btn)
      onClicked: btn.clicked()
    }
  }

  Row {
    id: row
    visible: !root.vertical
    anchors.verticalCenter: parent.verticalCenter
    spacing: root.isMacos ? Style.space(10) : Style.space(6)

    // macOS authentic Red / Yellow / Green traffic light controls
    Item {
      id: trafficWrap
      visible: root.isMacos
      anchors.verticalCenter: parent.verticalCenter
      width: trafficRow.implicitWidth
      height: Style.space(16)

      HoverHandler { id: trafficHover }

      Row {
        id: trafficRow
        anchors.centerIn: parent
        spacing: Style.space(7)

        TrafficDot {
          dotColor: root.hasWindow ? "#ff5f57" : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.25)
          hoverGlyph: "\u00d7"
          tip: strings.t("win.close")
          groupHovered: root.hasWindow && trafficHover.hovered
          onClicked: if (root.hasWindow) root.dispatch("hyprctl dispatch killactive")
        }
        TrafficDot {
          dotColor: root.hasWindow ? "#febc2e" : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.25)
          hoverGlyph: "\u2212"
          tip: strings.t("win.minimize")
          groupHovered: root.hasWindow && trafficHover.hovered
          onClicked: if (root.hasWindow) root.dispatch("omarchy-hyprland-window-minimize")
        }
        TrafficDot {
          dotColor: root.hasWindow ? "#28c840" : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.25)
          hoverGlyph: "+"
          tip: strings.t("win.maximize")
          groupHovered: root.hasWindow && trafficHover.hovered
          onClicked: if (root.hasWindow) root.dispatch("hyprctl dispatch fullscreen 1")
        }
      }
    }

    // Subtle separator before active window title in Hybrid mode.
    Rectangle {
      visible: !root.isMacos
      anchors.verticalCenter: parent.verticalCenter
      width: 1
      height: Style.space(14)
      color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.18)
    }

    Text {
      id: titleText
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, root.isMacos ? Style.space(260) : Style.space(210))
      textFormat: Text.PlainText
      text: root.windowTitle
      color: root.isMacos || root.hasWindow
        ? (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.56)
      font.family: Style.font.family
      font.pixelSize: root.isMacos ? Style.font.body : Style.font.bodySmall
      font.bold: root.isMacos || root.hasWindow
      elide: Text.ElideRight
    }

    // Hybrid & Windows monochrome window action buttons
    Row {
      anchors.verticalCenter: parent.verticalCenter
      visible: !root.isMacos && root.hasWindow
      spacing: Style.space(2)

      WinBtn {
        glyph: "\u2014"
        tip: strings.t("win.minimize")
        onClicked: root.dispatch("omarchy-hyprland-window-minimize")
      }
      WinBtn {
        glyph: "\u25a1"
        tip: strings.t("win.maximize")
        onClicked: root.dispatch("hyprctl dispatch fullscreen 1")
      }
      WinBtn {
        glyph: "\u29c9"
        tip: strings.t("win.float")
        onClicked: root.dispatch("hyprctl dispatch togglefloating")
      }
      WinBtn {
        glyph: "\u00d7"
        tip: strings.t("win.close")
        hoverTint: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.85)
        hoverIconColor: "#ffffff"
        onClicked: root.dispatch("hyprctl dispatch killactive")
      }
    }
  }
}
