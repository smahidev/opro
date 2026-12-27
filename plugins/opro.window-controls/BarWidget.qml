import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "WindowControlsModel.js" as Model

BarWidget {
  id: root
  moduleName: "opro.window-controls"

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isMacos: styleMode === "macos"
  readonly property bool isWindows: styleMode === "windows"

  // Injected by opro.bar's WidgetSlot so the merged badge never collides with centerIsland.
  property real maxSlotWidth: -1
  // Optional overrides for offscreen visual verification.
  property string previewAppId: ""
  property string previewTitle: ""

  readonly property var hyprToplevel: Hyprland.activeToplevel
  readonly property var waylandToplevel: ToplevelManager.activeToplevel

  readonly property string activeAppId: {
    if (previewAppId !== "") return previewAppId
    if (hyprToplevel && hyprToplevel.wayland && hyprToplevel.wayland.appId) return String(hyprToplevel.wayland.appId)
    if (hyprToplevel && hyprToplevel.appId) return String(hyprToplevel.appId)
    if (waylandToplevel && waylandToplevel.appId) return String(waylandToplevel.appId)
    return ""
  }

  readonly property string rawWindowTitle: {
    if (previewTitle !== "") return previewTitle
    if (hyprToplevel && hyprToplevel.title) return String(hyprToplevel.title)
    if (waylandToplevel && waylandToplevel.title) return String(waylandToplevel.title)
    return ""
  }

  readonly property bool hasWindow: previewTitle !== ""
    || previewAppId !== ""
    || rawWindowTitle !== ""
    || activeAppId !== ""

  function resolveDesktopEntry(appId) {
    var rev = DesktopEntries.applications && DesktopEntries.applications.values
      ? DesktopEntries.applications.values.length
      : 0
    if (rev < 0) return null
    var raw = String(appId || "").trim()
    if (!raw) return null
    var candidates = [raw, raw.toLowerCase()]
    for (var i = 0; i < candidates.length; i++) {
      var c = candidates[i]
      var ent = DesktopEntries.byId(c)
      if (!ent && typeof DesktopEntries.heuristicLookup === "function") {
        ent = DesktopEntries.heuristicLookup(c)
      }
      if (ent) return ent
    }
    return null
  }

  readonly property var desktopEntry: hasWindow ? resolveDesktopEntry(activeAppId) : null
  readonly property string appIconSource: desktopEntry && desktopEntry.icon
    ? (Quickshell.iconPath(desktopEntry.icon, true) || "")
    : ""
  readonly property string appDisplayName: hasWindow
    ? ((desktopEntry && desktopEntry.name)
        ? String(desktopEntry.name).trim()
        : Model.formatAppName(activeAppId, rawWindowTitle, strings.t("win.desktop")))
    : strings.t("win.desktop")
  readonly property string appFallbackGlyph: Model.fallbackGlyphFor(activeAppId, rawWindowTitle)
  readonly property string fullTooltip: hasWindow ? Model.tooltipSummary(appDisplayName, rawWindowTitle) : ""

  function activeAddress() {
    return Model.sanitizeAddress(hyprToplevel ? hyprToplevel.address : "")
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
    id: hybridAppMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    font.bold: true
    text: root.appDisplayName
  }

  TextMetrics {
    id: desktopMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    text: strings.t("win.desktop")
  }

  TextMetrics {
    id: macAppMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.bold: true
    text: root.appDisplayName
  }

  readonly property real hybridChromeWithApp: Style.space(6) + Style.space(86) + Style.space(6) + 1 + Style.space(6) + Style.space(19) + Style.space(10)
  readonly property real hybridBudgetLabelMax: root.maxSlotWidth > 0
    ? Math.max(0, Math.floor(root.maxSlotWidth - hybridChromeWithApp))
    : 9999
  readonly property real hybridAppLabelW: root.hasWindow
    ? Math.max(0, Math.min(Math.ceil(hybridAppMetrics.advanceWidth) + 2, Style.space(150), hybridBudgetLabelMax))
    : 0
  readonly property bool showHybridApp: root.hasWindow && hybridAppLabelW >= Style.space(22)

  readonly property real desktopTextW: Math.max(
    Style.space(24),
    Math.min(
      Math.ceil(desktopMetrics.advanceWidth) + 2,
      root.maxSlotWidth > 0 ? Math.max(Style.space(24), Math.floor(root.maxSlotWidth - Style.space(18))) : Style.space(140)
    )
  )

  readonly property real macChrome: Style.space(50) + Style.space(10) + (root.hasWindow ? Style.space(19) : 0) + Style.space(6)
  readonly property real macBudgetLabelMax: root.maxSlotWidth > 0
    ? Math.max(0, Math.floor(root.maxSlotWidth - macChrome))
    : 9999
  readonly property real macAppLabelW: Math.max(0, Math.min(Math.ceil(macAppMetrics.advanceWidth) + 2, Style.space(170), macBudgetLabelMax))
  readonly property bool showMacApp: macAppLabelW >= Style.space(22)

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
    property string shortcut: ""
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
      onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(dot, dot.tip, dot.shortcut)
      onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(dot)
      onClicked: dot.clicked()
    }
  }

  component WinBtn: Rectangle {
    id: btn
    required property string glyph
    required property string tip
    property string shortcut: ""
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
      onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(btn, btn.tip, btn.shortcut)
      onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(btn)
      onClicked: btn.clicked()
    }
  }

  // macOS: fixed left traffic lights + compact app icon & short name (full title on hover, double-click to maximize)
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
          shortcut: root.hasWindow ? "Super + Q" : ""
          groupHovered: root.hasWindow && trafficHover.hovered
          onClicked: if (root.hasWindow) root.closeWindow()
        }
        TrafficDot {
          dotColor: root.hasWindow ? "#febc2e" : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.25)
          hoverGlyph: "\u2212"
          tip: strings.t("win.minimize")
          shortcut: root.hasWindow ? "Super + M" : ""
          groupHovered: root.hasWindow && trafficHover.hovered
          onClicked: if (root.hasWindow) root.minimizeWindow()
        }
        TrafficDot {
          dotColor: root.hasWindow ? "#28c840" : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.25)
          hoverGlyph: "+"
          tip: strings.t("win.maximize")
          shortcut: root.hasWindow ? (root.isWindows ? "Super + Up" : "Super + Alt + F") : ""
          groupHovered: root.hasWindow && trafficHover.hovered
          onClicked: if (root.hasWindow) root.maximizeWindow()
        }
      }
    }

    Item {
      id: macAppWrap
      visible: root.showMacApp
      anchors.verticalCenter: parent.verticalCenter
      width: root.showMacApp ? ((root.hasWindow ? Style.space(19) : 0) + root.macAppLabelW) : 0
      height: Style.space(20)

      Row {
        anchors.fill: parent
        spacing: Style.space(5)

        Item {
          visible: root.hasWindow
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(14)
          height: Style.space(14)

          Image {
            id: macAppImg
            anchors.fill: parent
            source: root.appIconSource
            sourceSize: Qt.size(28, 28)
            fillMode: Image.PreserveAspectFit
            smooth: true
            asynchronous: true
            visible: source !== "" && status === Image.Ready
          }

          Text {
            anchors.centerIn: parent
            visible: macAppImg.status !== Image.Ready
            textFormat: Text.PlainText
            text: root.appFallbackGlyph
            color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          width: root.macAppLabelW
          textFormat: Text.PlainText
          text: root.appDisplayName
          color: root.hasWindow
            ? (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
            : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.58)
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
          elide: Text.ElideRight
        }
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: root.hasWindow ? Qt.PointingHandCursor : Qt.ArrowCursor
        onEntered: {
          if (root.bar && typeof root.bar.showTooltip === "function") {
            if (root.hasWindow) root.bar.showTooltip(macAppWrap, root.fullTooltip + " \u00b7 " + strings.t("win.dblClickMax"), "")
            else root.bar.showTooltip(macAppWrap, strings.t("win.desktopTip"), "")
          }
        }
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(macAppWrap)
        onDoubleClicked: if (root.hasWindow) root.maximizeWindow()
      }
    }
  }

  // Hybrid / Windows: unified frosted capsule with fixed action cluster on left + app icon & short name
  Rectangle {
    id: hybridCapsule
    visible: !root.vertical && !root.isMacos
    anchors.verticalCenter: parent.verticalCenter
    height: root.isWindows
      ? Style.space(32)
      : Math.max(Style.space(26), root.barSize - Style.space(8))
    implicitWidth: root.hasWindow
      ? (Style.space(6) + hybridContent.implicitWidth + (root.showHybridApp ? Style.space(10) : Style.space(6)))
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

    MouseArea {
      id: desktopHoverMa
      visible: !root.hasWindow
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
      onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(hybridCapsule, strings.t("win.desktopTip"), "")
      onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(hybridCapsule)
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
          shortcut: "Super + M"
          onClicked: root.minimizeWindow()
        }
        WinBtn {
          glyph: "\u{F05AF}"
          tip: strings.t("win.maximize")
          shortcut: root.isWindows ? "Super + Up" : "Super + Alt + F"
          onClicked: root.maximizeWindow()
        }
        WinBtn {
          glyph: "\u{F05B2}"
          tip: strings.t("win.float")
          shortcut: "Super + T"
          onClicked: root.toggleFloat()
        }
        WinBtn {
          glyph: "\u{F0156}"
          tip: strings.t("win.close")
          shortcut: "Super + Q"
          hoverTint: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.85)
          hoverIconColor: "#ffffff"
          onClicked: root.closeWindow()
        }
      }

      Rectangle {
        visible: root.showHybridApp
        anchors.verticalCenter: parent.verticalCenter
        width: 1
        height: Style.space(14)
        color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.16)
      }

      Item {
        id: hybridAppWrap
        visible: root.showHybridApp
        anchors.verticalCenter: parent.verticalCenter
        width: root.showHybridApp ? (Style.space(19) + root.hybridAppLabelW) : 0
        height: Style.space(20)

        Row {
          anchors.fill: parent
          spacing: Style.space(5)

          Item {
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(14)
            height: Style.space(14)

            Image {
              id: hybridAppImg
              anchors.fill: parent
              source: root.appIconSource
              sourceSize: Qt.size(28, 28)
              fillMode: Image.PreserveAspectFit
              smooth: true
              asynchronous: true
              visible: source !== "" && status === Image.Ready
            }

            Text {
              anchors.centerIn: parent
              visible: hybridAppImg.status !== Image.Ready
              textFormat: Text.PlainText
              text: root.appFallbackGlyph
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          Text {
            id: appNameText
            anchors.verticalCenter: parent.verticalCenter
            width: root.hybridAppLabelW
            textFormat: Text.PlainText
            text: root.appDisplayName
            color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
            elide: Text.ElideRight
          }
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton
          cursorShape: Qt.PointingHandCursor
          onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(hybridAppWrap, root.fullTooltip + " \u00b7 " + strings.t("win.dblClickMax"), "")
          onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(hybridAppWrap)
          onDoubleClicked: root.maximizeWindow()
        }
      }
    }
  }
}
