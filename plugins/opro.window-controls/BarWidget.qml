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

  readonly property bool isPrimaryScreen: {
    var window = root.QsWindow ? root.QsWindow.window : null
    var scr = window ? window.screen : null
    var screens = Quickshell.screens || []
    return !scr || screens.length === 0 || scr === screens[0]
  }

  readonly property var monitor: {
    var _mons = Hyprland.monitors ? Hyprland.monitors.values : []
    var window = root.QsWindow ? root.QsWindow.window : null
    var screen = window ? window.screen : null
    var found = screen ? Hyprland.monitorFor(screen) : null
    if (found) return found
    if (screen && _mons && _mons.length > 0) {
      for (var i = 0; i < _mons.length; i++) {
        if (_mons[i] && _mons[i].name === screen.name) return _mons[i]
      }
    }
    return Hyprland.focusedMonitor
  }
  property string activeSpecialName: ""

  readonly property int activeWorkspaceId: monitor && monitor.activeWorkspace
    ? Number(monitor.activeWorkspace.id)
    : -1

  function syncActiveSpecialName() {
    var mon = root.monitor
    var ipc = mon ? mon.lastIpcObject : null
    var special = ipc && ipc.specialWorkspace ? ipc.specialWorkspace : null
    var specialName = special && special.name ? String(special.name) : ""
    root.activeSpecialName = specialName.indexOf("special:") === 0 ? specialName : ""
  }

  function workspaceByName(name) {
    if (!name) return null
    var list = Hyprland.workspaces && Hyprland.workspaces.values ? Hyprland.workspaces.values : []
    for (var i = 0; i < list.length; i++) {
      if (list[i] && String(list[i].name || "") === name) return list[i]
    }
    return null
  }

  readonly property var activeWorkspaceWindows: {
    var result = []
    var seen = ({})
    function pushList(list) {
      if (!list) return
      for (var i = 0; i < list.length; i++) {
        var tl = list[i]
        if (!tl) continue
        var addr = Model.sanitizeAddress(tl.address)
        if (addr && seen[addr]) continue
        if (addr) seen[addr] = true
        result.push(tl)
      }
    }
    var workspace = root.monitor ? root.monitor.activeWorkspace : null
    if (workspace && workspace.toplevels && workspace.toplevels.values) {
      pushList(workspace.toplevels.values)
    }
    if (root.activeSpecialName !== "") {
      var specialWs = root.workspaceByName(root.activeSpecialName)
      if (specialWs && specialWs.toplevels && specialWs.toplevels.values) {
        pushList(specialWs.toplevels.values)
      }
    }
    var allTls = Hyprland.toplevels && Hyprland.toplevels.values ? Hyprland.toplevels.values : []
    for (var j = 0; j < allTls.length; j++) {
      var item = allTls[j]
      if (!item || !item.workspace) continue
      var wsId = Number(item.workspace.id)
      var wsName = item.workspace.name ? String(item.workspace.name) : ""
      var onActiveWorkspace = root.activeWorkspaceId >= 0 && wsId === root.activeWorkspaceId
      var onActiveSpecial = root.activeSpecialName !== "" && wsName === root.activeSpecialName
      if (!onActiveWorkspace && !onActiveSpecial) continue
      var a = Model.sanitizeAddress(item.address)
      if (a && seen[a]) continue
      if (a) seen[a] = true
      result.push(item)
    }
    return result
  }

  readonly property var hyprToplevel: {
    var active = Hyprland.activeToplevel
    if (active) {
      if (Model.workspaceHasWindowAddress(root.activeWorkspaceWindows, active.address)) return active
      if (active.workspace) {
        var wsId = Number(active.workspace.id)
        var wsName = active.workspace.name ? String(active.workspace.name) : ""
        if (Model.isWindowOnWorkspace(wsId, root.activeWorkspaceId)) return active
        if (root.activeSpecialName !== "" && wsName === root.activeSpecialName) return active
      }
    }
    // Never fall back to Hyprland.activeToplevel when it is not on the active
    // workspace: Quickshell 0.3.2 ignores empty activewindowv2 events, leaving
    // it pointing at the last window after switching to an empty workspace.
    return Model.pickWorkspaceToplevel(null, root.activeWorkspaceWindows)
  }

  Component.onCompleted: root.syncActiveSpecialName()
  onMonitorChanged: root.syncActiveSpecialName()

  Connections {
    target: root.monitor
    function onLastIpcObjectChanged() { root.syncActiveSpecialName() }
  }

  readonly property string activeAppId: {
    if (previewAppId !== "") return previewAppId
    if (hyprToplevel && hyprToplevel.wayland && hyprToplevel.wayland.appId) return String(hyprToplevel.wayland.appId)
    if (hyprToplevel && hyprToplevel.lastIpcObject) {
      var cls = hyprToplevel.lastIpcObject["class"] || hyprToplevel.lastIpcObject.initialClass
      if (cls) return String(cls)
    }
    if (hyprToplevel && hyprToplevel === Hyprland.activeToplevel
      && ToplevelManager.activeToplevel && ToplevelManager.activeToplevel.appId) {
      return String(ToplevelManager.activeToplevel.appId)
    }
    return ""
  }

  readonly property string rawWindowTitle: {
    if (previewTitle !== "") return previewTitle
    if (hyprToplevel && hyprToplevel.title) return String(hyprToplevel.title)
    if (hyprToplevel && hyprToplevel.wayland && hyprToplevel.wayland.title) return String(hyprToplevel.wayland.title)
    if (hyprToplevel && hyprToplevel === Hyprland.activeToplevel
      && ToplevelManager.activeToplevel && ToplevelManager.activeToplevel.title) {
      return String(ToplevelManager.activeToplevel.title)
    }
    return ""
  }

  readonly property bool actionableWindow: previewTitle !== "" || previewAppId !== "" || hyprToplevel !== null
  readonly property bool hasWindow: previewTitle !== "" || previewAppId !== "" || hyprToplevel !== null

  onHasWindowChanged: {
    if (!hasWindow && root.bar && typeof root.bar.hideTooltip === "function") {
      root.bar.hideTooltip(null)
    }
  }

  Timer {
    id: toplevelRefreshTimer
    interval: 60
    repeat: false
    onTriggered: {
      if (typeof Hyprland.refreshToplevels === "function") Hyprland.refreshToplevels()
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!root.isPrimaryScreen || !event) return
      var name = String(event.name || "")
      if (name === "activespecial" || name === "activespecialv2") {
        var parsed = Model.parseActiveSpecial(name, event.data)
        if (parsed.monitor && (!root.monitor || parsed.monitor === String(root.monitor.name))) {
          root.activeSpecialName = parsed.name
        }
        if (typeof Hyprland.refreshMonitors === "function") Hyprland.refreshMonitors()
      }
      if (name === "openwindow" || name === "closewindow" || name === "movewindowv2"
        || name === "workspacev2" || name === "activespecial" || name === "activespecialv2"
        || name === "activewindowv2") {
        toplevelRefreshTimer.restart()
      }
    }
  }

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
    if (!root.actionableWindow) return
    var addr = activeAddress()
    if (addr) {
      Hyprland.dispatch("hl.dsp.window.close({ window = \"address:" + addr + "\" })")
    }
  }

  function minimizeWindow() {
    if (!root.actionableWindow) return
    var addr = activeAddress()
    if (addr) Util.execArgv(["opro-exec", "minimize", addr])
  }

  function maximizeWindow() {
    if (!root.actionableWindow) return
    var addr = activeAddress()
    if (addr) Hyprland.dispatch("hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\", window = \"address:" + addr + "\" })")
  }

  function toggleFloat() {
    if (!root.actionableWindow) return
    var addr = activeAddress()
    if (addr) Hyprland.dispatch("hl.dsp.window.float({ action = \"toggle\", window = \"address:" + addr + "\" })")
  }

  TextMetrics {
    id: hybridAppMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    font.bold: true
    text: root.appDisplayName
  }

  TextMetrics {
    id: macAppMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.bold: true
    text: root.appDisplayName
  }

  readonly property real hybridChromeWithApp: Style.space(6) + Style.space(70) + Style.space(6) + 1 + Style.space(6) + Style.space(19) + Style.space(10)
  readonly property real hybridBudgetLabelMax: root.maxSlotWidth >= 0
    ? Math.max(0, Math.floor(root.maxSlotWidth - hybridChromeWithApp))
    : 9999
  readonly property real hybridAppLabelW: root.hasWindow
    ? Math.max(0, Math.min(Math.ceil(hybridAppMetrics.advanceWidth) + 2, Style.space(150), hybridBudgetLabelMax))
    : 0
  readonly property bool showHybridApp: root.hasWindow && hybridAppLabelW >= Style.space(12)

  readonly property real macChrome: Style.space(50) + Style.space(10) + (root.hasWindow ? Style.space(19) : 0) + Style.space(6)
  readonly property real macBudgetLabelMax: root.maxSlotWidth >= 0
    ? Math.max(0, Math.floor(root.maxSlotWidth - macChrome))
    : 9999
  readonly property real macAppLabelW: Math.max(0, Math.min(Math.ceil(macAppMetrics.advanceWidth) + 2, Style.space(170), macBudgetLabelMax))
  readonly property bool showMacApp: root.hasWindow && macAppLabelW >= Style.space(12)

  visible: root.hasWindow && !root.vertical
  implicitWidth: visible ? (root.isMacos ? macRow.implicitWidth : hybridCapsule.implicitWidth) : 0
  implicitHeight: visible ? root.barSize : 0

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

    width: Style.space(16)
    height: Style.space(16)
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
      visible: root.hasWindow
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
    implicitWidth: Style.space(6) + hybridContent.implicitWidth + (root.showHybridApp ? Style.space(10) : Style.space(6))
    width: implicitWidth
    radius: root.isWindows ? Style.space(6) : height / 2
    color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.08)
    border.width: 1
    border.color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.13)

    Row {
      id: hybridContent
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.leftMargin: Style.space(6)
      spacing: Style.space(6)

      Row {
        id: controlsRow
        visible: root.actionableWindow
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
