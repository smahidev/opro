import QtQuick
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "pro.window-controls"

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isMacos: styleMode === "macos"
  readonly property bool isWindows: styleMode === "windows"

  // Injected by pro.bar's WidgetSlot so a long window title truncates cleanly before reaching centerIsland.
  property real maxSlotWidth: -1
  // Optional mock title for offscreen bar verification.
  property string previewTitle: ""

  readonly property var hyprToplevel: Hyprland.activeToplevel
  readonly property var waylandToplevel: ToplevelManager.activeToplevel
  readonly property bool hasWindow: previewTitle !== ""
    || !!(hyprToplevel && String(hyprToplevel.title || "") !== "")
    || !!(waylandToplevel && String(waylandToplevel.title || waylandToplevel.appId || "") !== "")

  readonly property string windowTitle: {
    if (previewTitle !== "") return previewTitle
    if (hyprToplevel && String(hyprToplevel.title || "") !== "") return String(hyprToplevel.title)
    if (waylandToplevel && String(waylandToplevel.title || waylandToplevel.appId || "") !== "") {
      return String(waylandToplevel.title || waylandToplevel.appId)
    }
    return strings.t("win.desktop")
  }

  function activeAddress() {
    var raw = hyprToplevel && hyprToplevel.address !== undefined ? String(hyprToplevel.address || "").trim() : ""
    if (!raw) return ""
    var hex = raw.replace(/^0x/i, "").replace(/[^0-9a-fA-F]/g, "")
    return hex ? ("0x" + hex.toLowerCase()) : ""
  }

  function closeWindow() {
    var addr = activeAddress()
    if (addr) {
      Hyprland.dispatch("hl.dsp.window.close({ window = \"address:" + addr + "\" })")
    } else if (waylandToplevel && typeof waylandToplevel.close === "function") {
      waylandToplevel.close()
    } else {
      Hyprland.dispatch("hl.dsp.window.close()")
    }
  }

  function minimizeWindow() {
    var addr = activeAddress()
    if (addr) Util.execArgv(["omarchy-hyprland-window-minimize", addr])
    else Util.execArgv(["omarchy-hyprland-window-minimize"])
  }

  function maximizeWindow() {
    var addr = activeAddress()
    if (addr) {
      Hyprland.dispatch("hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\", window = \"address:" + addr + "\" })")
    } else {
      Hyprland.dispatch("hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\" })")
    }
  }

  function toggleFloat() {
    var addr = activeAddress()
    if (addr) {
      Hyprland.dispatch("hl.dsp.window.float({ action = \"toggle\", window = \"address:" + addr + "\" })")
    } else {
      Hyprland.dispatch("hl.dsp.window.float({ action = \"toggle\" })")
    }
  }

  TextMetrics {
    id: hybridTitleMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    font.bold: true
    text: root.windowTitle
  }

  TextMetrics {
    id: desktopMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    text: strings.t("win.desktop")
  }

  TextMetrics {
    id: macTitleMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.bold: true
    text: root.windowTitle
  }

  readonly property real hybridChromeWithTitle: Style.space(6) + Style.space(86) + Style.space(6) + 1 + Style.space(6) + Style.space(10)
  readonly property real hybridBudgetTitleMax: root.maxSlotWidth > 0
    ? Math.max(0, Math.floor(root.maxSlotWidth - hybridChromeWithTitle))
    : 9999
  readonly property real hybridTitleW: root.hasWindow
    ? Math.max(0, Math.min(Math.ceil(hybridTitleMetrics.advanceWidth) + 2, Style.space(220), hybridBudgetTitleMax))
    : 0
  readonly property bool showHybridTitle: root.hasWindow && hybridTitleW >= Style.space(28)

  readonly property real desktopTextW: Math.max(
    Style.space(24),
    Math.min(
      Math.ceil(desktopMetrics.advanceWidth) + 2,
      root.maxSlotWidth > 0 ? Math.max(Style.space(24), Math.floor(root.maxSlotWidth - Style.space(18))) : Style.space(160)
    )
  )

  readonly property real macBudgetTitleMax: root.maxSlotWidth > 0
    ? Math.max(0, Math.floor(root.maxSlotWidth - Style.space(50) - Style.space(16)))
    : 9999
  readonly property real macTitleW: Math.max(0, Math.min(Math.ceil(macTitleMetrics.advanceWidth) + 2, Style.space(260), macBudgetTitleMax))
  readonly property bool showMacTitle: macTitleW >= Style.space(28)

  implicitWidth: root.vertical ? root.barSize : (root.isMacos ? macRow.implicitWidth : hybridCapsule.implicitWidth)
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
    property color hoverTint: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.16)
    property color hoverIconColor: root.bar ? root.bar.barForeground : Commons.Color.bar.text
    signal clicked()

    width: Style.space(20)
    height: Style.space(20)
    radius: height / 2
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
      color: btnMouse.containsMouse
        ? btn.hoverIconColor
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.80)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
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

  // macOS: fixed left traffic lights + bold title bounded to side budget
  Row {
    id: macRow
    visible: !root.vertical && root.isMacos
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(10)

    Item {
      id: trafficWrap
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(50)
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
          onClicked: if (root.hasWindow) root.closeWindow()
        }
        TrafficDot {
          dotColor: root.hasWindow ? "#febc2e" : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.25)
          hoverGlyph: "\u2212"
          tip: strings.t("win.minimize")
          groupHovered: root.hasWindow && trafficHover.hovered
          onClicked: if (root.hasWindow) root.minimizeWindow()
        }
        TrafficDot {
          dotColor: root.hasWindow ? "#28c840" : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.25)
          hoverGlyph: "+"
          tip: strings.t("win.maximize")
          groupHovered: root.hasWindow && trafficHover.hovered
          onClicked: if (root.hasWindow) root.maximizeWindow()
        }
      }
    }

    Item {
      id: macTitleWrap
      visible: root.showMacTitle
      anchors.verticalCenter: parent.verticalCenter
      width: root.showMacTitle ? root.macTitleW : 0
      height: Style.space(20)

      Text {
        anchors.fill: parent
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        text: root.windowTitle
        color: root.hasWindow
          ? (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
          : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.58)
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
        elide: Text.ElideRight
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function" && root.hasWindow) root.bar.showTooltip(macTitleWrap, root.windowTitle)
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(macTitleWrap)
      }
    }
  }

  // Hybrid / Windows: unified frosted capsule with fixed action cluster on left + truncated title on right
  Rectangle {
    id: hybridCapsule
    visible: !root.vertical && !root.isMacos
    anchors.verticalCenter: parent.verticalCenter
    height: root.isWindows
      ? Style.space(32)
      : Math.max(Style.space(26), root.barSize - Style.space(8))
    implicitWidth: root.hasWindow
      ? (Style.space(6) + hybridContent.implicitWidth + (root.showHybridTitle ? Style.space(10) : Style.space(6)))
      : (root.desktopTextW + Style.space(18))
    width: implicitWidth
    radius: root.isWindows ? Style.space(6) : height / 2
    color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, root.hasWindow ? 0.08 : 0.05)
    border.width: 1
    border.color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, root.hasWindow ? 0.13 : 0.09)

    Text {
      visible: !root.hasWindow
      anchors.centerIn: parent
      width: root.desktopTextW
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: strings.t("win.desktop")
      color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.56)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Row {
      id: hybridContent
      visible: root.hasWindow
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.leftMargin: Style.space(6)
      spacing: Style.space(6)

      Row {
        id: controlsRow
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        WinBtn {
          glyph: "\u{F0374}"
          tip: strings.t("win.minimize")
          onClicked: root.minimizeWindow()
        }
        WinBtn {
          glyph: "\u{F05AF}"
          tip: strings.t("win.maximize")
          onClicked: root.maximizeWindow()
        }
        WinBtn {
          glyph: "\u{F05B2}"
          tip: strings.t("win.float")
          onClicked: root.toggleFloat()
        }
        WinBtn {
          glyph: "\u{F0156}"
          tip: strings.t("win.close")
          hoverTint: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.85)
          hoverIconColor: "#ffffff"
          onClicked: root.closeWindow()
        }
      }

      Rectangle {
        visible: root.showHybridTitle
        anchors.verticalCenter: parent.verticalCenter
        width: 1
        height: Style.space(14)
        color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.16)
      }

      Item {
        id: hybridTitleWrap
        visible: root.showHybridTitle
        anchors.verticalCenter: parent.verticalCenter
        width: root.showHybridTitle ? root.hybridTitleW : 0
        height: Style.space(20)

        Text {
          id: titleText
          anchors.fill: parent
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: root.windowTitle
          color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: true
          elide: Text.ElideRight
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.NoButton
          onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(hybridTitleWrap, root.windowTitle)
          onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(hybridTitleWrap)
        }
      }
    }
  }
}
