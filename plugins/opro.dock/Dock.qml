import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DockModel.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null
  property var omarchyPath: ""

  property string dockPosition: "bottom"
  property string dockVisibility: "first-app"
  property string dockBackground: "glassy"
  property real dockMagnification: 1.36
  property var pinnedIds: ["omarchy-files", "omarchy-browser", "omarchy-terminal", "opro-settings"]
  property var pendingPins: null
  property var workspaceModes: ({})
  property var recentFiles: []
  property bool edgeRevealed: false

  readonly property string configDir: {
    var cfg = Quickshell.env("XDG_CONFIG_HOME")
    if (cfg && cfg.length > 0) return cfg + "/omarchy"
    return (Quickshell.env("HOME") || "") + "/.config/omarchy"
  }

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function applyShellJsonText(rawText) {
    try {
      var parsed = JSON.parse(String(rawText || "{}") || "{}")
      var dockCfg = parsed && parsed.dock ? parsed.dock : {}
      var nextPos = Model.normalizePosition(dockCfg.position)
      var barPos = parsed && parsed.bar ? String(parsed.bar.position || "top").toLowerCase() : "top"
      if (nextPos === barPos && barPos === "bottom") {
        // Keep dock off bar edge if both happen to overlap on bottom
      }
      root.dockPosition = nextPos
      root.dockVisibility = Model.normalizeVisibility(dockCfg.visibility)
      root.dockBackground = Model.normalizeBackground(dockCfg.background)
      if (Array.isArray(dockCfg.pinned) && dockCfg.pinned.length > 0) {
        var clean = []
        for (var i = 0; i < dockCfg.pinned.length; i++) {
          var id = Model.sanitizeId(dockCfg.pinned[i])
          if (id && clean.indexOf(id) < 0) clean.push(id)
        }
        if (clean.length > 0) {
          root.pinnedIds = clean
          root.pendingPins = null
        }
      }
    } catch (e) {
    }
  }

  FileView {
    id: shellConfigFile
    path: root.configDir + "/shell.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.applyShellJsonText(text())
  }

  FileView {
    id: featuresFile
    path: root.configDir + "/opro-features.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var f = JSON.parse(String(text() || "{}") || "{}")
        if (f && typeof f.dockMagnification === "number" && isFinite(f.dockMagnification)) {
          root.dockMagnification = Math.max(1.0, Math.min(1.5, Math.round(f.dockMagnification * 100) / 100))
        }
      } catch (e) {
      }
    }
  }

  readonly property var activePinnedIds: root.pendingPins || root.pinnedIds

  readonly property var desktopEntriesList: {
    var raw = DesktopEntries.applications && DesktopEntries.applications.values
      ? DesktopEntries.applications.values
      : []
    var out = []
    for (var i = 0; i < raw.length; i++) {
      var ent = raw[i]
      if (!ent || !ent.id) continue
      var resolved = ent.icon ? Quickshell.iconPath(ent.icon, true) : ""
      out.push({
        id: String(ent.id),
        name: String(ent.name || ent.id),
        iconSource: resolved || "",
        startupClass: String(ent.startupClass || ""),
        runInTerminal: !!ent.runInTerminal,
        glyph: Model.fallbackGlyphFor(ent.id, ent.name),
        hasEntry: true
      })
    }
    return out
  }

  readonly property var liveWindows: {
    var list = Hyprland.toplevels && Hyprland.toplevels.values ? Hyprland.toplevels.values : []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var tl = list[i]
      if (!tl) continue
      var title = String(tl.title || "").trim()
      if (!title) continue
      var appId = String((tl.wayland && tl.wayland.appId) || tl.appId || "")
      var wsObj = tl.workspace
      var wsId = (wsObj && typeof wsObj.id === "number") ? wsObj.id : -1
      var minimized = wsId < 0 || String((wsObj && wsObj.name) || "").indexOf("special:") === 0
      var iconSrc = ""
      var cand = DesktopEntries.byId(appId) || (typeof DesktopEntries.heuristicLookup === "function" ? DesktopEntries.heuristicLookup(appId) : null)
      if (cand && cand.icon) iconSrc = Quickshell.iconPath(cand.icon, true) || ""
      out.push({
        toplevel: tl,
        waylandToplevel: tl.wayland || null,
        address: String(tl.address || ""),
        appId: appId,
        title: title,
        workspaceId: wsId,
        minimized: minimized,
        active: !!(tl.wayland && tl.wayland.activated),
        iconSource: iconSrc,
        fallbackGlyph: Model.fallbackGlyphFor(appId, title)
      })
    }
    return out
  }

  readonly property var dockItems: Model.buildDockItems(root.activePinnedIds, root.desktopEntriesList, root.liveWindows)

  // Lazy workspace mode detection (called only on demand)
  Process {
    id: layoutProc
    running: false
    stdout: StdioCollector {
      id: layoutOut
      onStreamFinished: {
        var mode = String(text || "").trim()
        if (!mode) return
        var mon = Hyprland.focusedMonitor
        var wsId = (mon && mon.activeWorkspace && mon.activeWorkspace.id >= 1) ? mon.activeWorkspace.id : 1
        var next = Object.assign({}, root.workspaceModes)
        next[wsId] = mode
        root.workspaceModes = next
      }
    }
  }

  function refreshLayoutModes() {
    var mon = Hyprland.focusedMonitor
    var wsId = (mon && mon.activeWorkspace && mon.activeWorkspace.id >= 1) ? mon.activeWorkspace.id : 1
    if (layoutProc.running || root.dockVisibility === "off") return
    layoutProc.command = ["omarchy-hyprland-workspace-layout-current", String(wsId)]
    layoutProc.running = true
  }

  // Lazy recent Downloads & Screenshots loader (starts ONLY when Downloads stack opens)
  Process {
    id: recentsProc
    running: false
    command: [
      "bash", "-c",
      "find \"$HOME/Downloads\" \"$HOME/Pictures/Screenshots\" -maxdepth 2 -type f -printf '%T@\\t%p\\n' 2>/dev/null | sort -rn | head -n 12"
    ]
    stdout: StdioCollector {
      onStreamFinished: {
        root.recentFiles = Model.parseRecentFiles(String(text || ""), Date.now())
      }
    }
  }

  function refreshRecentFiles() {
    if (!recentsProc.running) recentsProc.running = true
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (root.dockVisibility === "off") return
      var name = event ? String(event.name || "") : ""
      if (name === "configreloaded") root.refreshLayoutModes()
      else if (name === "fullscreen") {
        Hyprland.refreshWorkspaces()
        Hyprland.refreshToplevels()
      }
    }
  }

  function launchApp(item) {
    if (!item || !item.key) return
    var id = Model.sanitizeId(item.key)
    if (!id) return
    if (id === "omarchy-terminal") {
      Util.execArgv(["xdg-terminal-exec"])
      return
    }
    if (id === "omarchy-browser") {
      Util.execArgv(["omarchy-launch-browser"])
      return
    }
    if (id === "omarchy-files") {
      Util.execArgv(["omarchy-launch-files"])
      return
    }
    if (id === "opro-settings") {
      Util.execArgv(["opro-settings"])
      return
    }
    if (id === "opro-store") {
      Util.execArgv(["opro-store"])
      return
    }
    if (id === "opro-devices") {
      Util.execArgv(["opro-devices"])
      return
    }
    if (id === "opro-monitor") {
      Util.execArgv(["opro-monitor"])
      return
    }
    if (id === "opro-backup") {
      Util.execArgv(["opro-backup"])
      return
    }
    if (id === "opro-network") {
      Util.execArgv(["opro-network"])
      return
    }
    if (id === "opro-disks") {
      Util.execArgv(["opro-disks"])
      return
    }
    if (id === "opro-audio") {
      Util.execArgv(["opro-audio"])
      return
    }
    var ent = DesktopEntries.byId(id)
    if (!ent && typeof DesktopEntries.heuristicLookup === "function") ent = DesktopEntries.heuristicLookup(id)
    if (ent && ent.runInTerminal && ent.command) {
      var cmdArr = []
      for (var c = 0; c < ent.command.length; c++) {
        var word = String(ent.command[c] || "")
        if (word && !/^%[a-zA-Z]$/.test(word)) cmdArr.push(word)
      }
      if (cmdArr.length > 0) {
        Util.execArgv(["omarchy-launch-tui"].concat(cmdArr))
        return
      }
    }
    var desktopBase = (ent && ent.id ? String(ent.id) : id).replace(/\.desktop$/i, "")
    Util.execArgv(["uwsm-app", "--", "gtk-launch", "--", desktopBase + ".desktop"])
  }

  function focusWindow(winObj) {
    if (!winObj) return
    var addr = Model.sanitizeAddress(winObj.address)
    if (addr) {
      if (winObj.minimized) {
        var mon = Hyprland.focusedMonitor
        var ws = (mon && mon.activeWorkspace && mon.activeWorkspace.id >= 1) ? mon.activeWorkspace.id : 1
        Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + ws + "\", window = \"address:" + addr + "\" })")
      }
      Hyprland.dispatch("hl.dsp.focus({ window = \"address:" + addr + "\" })")
    } else if (winObj.toplevel && typeof winObj.toplevel.activate === "function") {
      winObj.toplevel.activate()
    }
  }

  function closeWindow(winObj) {
    if (!winObj) return
    if (winObj.toplevel && typeof winObj.toplevel.close === "function") {
      winObj.toplevel.close()
    } else {
      var addr = Model.sanitizeAddress(winObj.address)
      if (addr) Hyprland.dispatch("hl.dsp.window.close({ window = \"address:" + addr + "\" })")
    }
  }

  function quitApp(item) {
    if (!item || !item.windows) return
    var wins = item.windows.slice()
    for (var i = 0; i < wins.length; i++) closeWindow(wins[i])
  }

  function togglePin(item) {
    if (!item || !item.key) return
    var id = Model.sanitizeId(item.key)
    if (!id) return
    if (item.pinned) {
      root.pendingPins = root.activePinnedIds.filter(function(other) { return other !== id })
      Util.execDetached("omarchy-dock unpin " + Util.shellQuote(id))
    } else {
      var next = root.activePinnedIds.slice()
      if (next.indexOf(id) < 0) next.push(id)
      root.pendingPins = next
      Util.execDetached("omarchy-dock pinned " + next.map(function(x) { return Util.shellQuote(x) }).join(" "))
    }
  }

  function formatAge(item) {
    if (!item) return ""
    if (item.ageKey === "pd.justNow") return strings.t("pd.justNow")
    return strings.t(item.ageKey).replace("%1", Commons.I18n.formatNumber(item.ageN || 0))
  }

  function openPath(path) {
    var clean = String(path || "").trim()
    if (!clean) return
    Util.execArgv(["xdg-open", clean])
  }

  function openDownloadsFolder() {
    var home = Quickshell.env("HOME") || ""
    Util.execArgv(["xdg-open", home + "/Downloads"])
  }

  function openTrash() {
    Util.execArgv(["xdg-open", "trash:///"])
  }

  function openSettings() {
    Util.execArgv(["opro-settings"])
  }

  function openLauncher() {
    if (root.shell && typeof root.shell.toggle === "function") {
      if (!root.shell.toggle("opro.launcher", "{}")) {
        Util.execArgv(["omarchy-shell", "shell", "toggle", "opro.launcher"])
      }
      return
    }
    Util.execArgv(["omarchy-shell", "shell", "toggle", "opro.launcher"])
  }

  ShellIpc {
    target: "omarchy.dock"
    function refresh(): void { root.refreshLayoutModes() }
    function apps(): void { root.openLauncher() }
  }

  ShellIpc {
    target: "dock"
    function refresh(): void { root.refreshLayoutModes() }
    function apps(): void { root.openLauncher() }
  }

  Component.onCompleted: {
    if (root.dockVisibility !== "off") refreshLayoutModes()
  }

  Variants {
    id: dockWindows
    model: root.dockVisibility === "off" ? [] : Quickshell.screens

    delegate: PanelWindow {
      id: win
      required property var modelData
      screen: modelData

      readonly property bool isVertical: root.dockPosition === "left" || root.dockPosition === "right"
      readonly property var monitor: Hyprland.monitorFor(screen)
      readonly property int workspaceId: (monitor && monitor.activeWorkspace) ? monitor.activeWorkspace.id : 1
      readonly property bool hasFullscreen: !!(monitor && monitor.lastIpcObject && monitor.lastIpcObject.hasFullscreen)
      readonly property bool workspaceEmpty: {
        for (var i = 0; i < root.liveWindows.length; i++) {
          var w = root.liveWindows[i]
          if (!w.minimized && w.workspaceId === workspaceId) return false
        }
        return true
      }
      readonly property bool workspaceFloating: root.workspaceModes[workspaceId] === "floating"

      property bool hovered: false
      property bool popoverOpen: false

      readonly property bool dockVisible: {
        if (hasFullscreen) return false
        if (root.dockVisibility === "always") return true
        if (root.dockVisibility === "autohide") return hovered || popoverOpen
        // "first-app": show when workspace is empty, floating, or revealed at edge
        return workspaceEmpty || workspaceFloating || hovered || popoverOpen
      }

      readonly property int popupRoom: Style.space(340)
      readonly property int magPad: Style.space(24)

      color: "transparent"
      WlrLayershell.namespace: "omarchy-dock"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Normal
      exclusiveZone: 0

      anchors {
        top: root.dockPosition !== "bottom"
        bottom: root.dockPosition !== "top"
        left: root.dockPosition !== "right"
        right: root.dockPosition !== "left"
      }

      implicitWidth: isVertical ? Math.round(shelf.pillRect.width + shelf.popoverGap + Style.space(380)) : 0
      implicitHeight: isVertical ? 0 : Math.round(shelf.pillRect.height + shelf.popoverGap + popupRoom)

      readonly property bool sensorActive: !win.dockVisible && !win.hasFullscreen
      readonly property int maskPillX: win.dockVisible
        ? Math.max(0, Math.round(shelf.x + shelf.pillRect.x - (root.dockPosition === "right" ? win.magPad : 0)))
        : 0
      readonly property int maskPillY: win.dockVisible
        ? Math.max(0, Math.round(shelf.y + shelf.pillRect.y - (root.dockPosition === "bottom" ? win.magPad : 0)))
        : 0
      readonly property int maskPillW: win.dockVisible
        ? Math.round(shelf.pillRect.width + (win.isVertical ? win.magPad : 0))
        : 0
      readonly property int maskPillH: win.dockVisible
        ? Math.round(shelf.pillRect.height + (win.isVertical ? 0 : win.magPad))
        : 0

      readonly property bool maskPopoverActive: win.dockVisible && shelf.activePopover !== ""
      readonly property int maskPopoverX: maskPopoverActive
        ? Math.max(0, Math.round(shelf.x + shelf.popoverCardItem.x - (root.dockPosition === "left" ? shelf.popoverGap : 0)))
        : 0
      readonly property int maskPopoverY: maskPopoverActive
        ? Math.max(0, Math.round(shelf.y + shelf.popoverCardItem.y - (root.dockPosition === "top" ? shelf.popoverGap : 0)))
        : 0
      readonly property int maskPopoverW: maskPopoverActive
        ? Math.round(shelf.popoverCardItem.width + (win.isVertical ? shelf.popoverGap : 0))
        : 0
      readonly property int maskPopoverH: maskPopoverActive
        ? Math.round(shelf.popoverCardItem.height + (win.isVertical ? 0 : shelf.popoverGap))
        : 0

      mask: Region {
        x: win.maskPillX
        y: win.maskPillY
        width: win.maskPillW
        height: win.maskPillH

        Region {
          x: win.sensorActive ? Math.round(edgeSensor.x) : 0
          y: win.sensorActive ? Math.round(edgeSensor.y) : 0
          width: win.sensorActive ? Math.round(edgeSensor.width) : 0
          height: win.sensorActive ? Math.round(edgeSensor.height) : 0
        }

        Region {
          x: win.maskPopoverX
          y: win.maskPopoverY
          width: win.maskPopoverW
          height: win.maskPopoverH
        }
      }

      Timer {
        id: hideDelayTimer
        interval: 420
        repeat: false
        onTriggered: {
          if (!win.popoverOpen && !edgeSensorMa.containsMouse && !shelf.pointerActive) {
            win.hovered = false
          }
        }
      }

      // 5px edge reveal sensor anchored directly to PanelWindow along the active screen edge
      Item {
        id: edgeSensor
        x: root.dockPosition === "right" ? Math.max(0, win.width - Style.space(5)) : 0
        y: root.dockPosition === "bottom" ? Math.max(0, win.height - Style.space(5)) : 0
        width: win.isVertical ? Style.space(5) : win.width
        height: win.isVertical ? win.height : Style.space(5)

        MouseArea {
          id: edgeSensorMa
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.NoButton
          onEntered: {
            hideDelayTimer.stop()
            win.hovered = true
          }
          onExited: hideDelayTimer.restart()
        }
      }

      Connections {
        target: shelf
        function onPointerActiveChanged() {
          if (shelf.pointerActive) {
            hideDelayTimer.stop()
            win.hovered = true
          } else {
            hideDelayTimer.restart()
          }
        }
      }

      DockShelf {
        id: shelf
        width: win.width
        height: win.height
        x: win.isVertical
          ? (win.dockVisible ? 0 : (root.dockPosition === "left" ? -Math.round(shelf.pillRect.width + Style.space(24)) : Math.round(shelf.pillRect.width + Style.space(24))))
          : 0
        y: win.isVertical
          ? 0
          : (win.dockVisible ? 0 : (root.dockPosition === "top" ? -Math.round(shelf.pillRect.height + Style.space(24)) : Math.round(shelf.pillRect.height + Style.space(24))))
        opacity: win.dockVisible ? 1.0 : 0.0

        Behavior on x {
          NumberAnimation { duration: Style.duration(170); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }
        Behavior on y {
          NumberAnimation { duration: Style.duration(170); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }
        Behavior on opacity {
          NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic }
        }

        dockItems: root.dockItems
        recentFiles: root.recentFiles
        position: root.dockPosition
        glassy: root.dockBackground !== "clear"
        maxMagScale: root.dockMagnification
        enableLiveCapture: true

        downloadsLabel: strings.t("pd.downloadsTitle")
        appsTooltipText: strings.t("pd.appsTooltip")
        downloadsTooltipText: strings.t("pd.downloadsTooltip")
        settingsTooltipText: strings.t("pd.settingsTooltip")
        trashTooltipText: strings.t("pd.trashTooltip")
        openFolderText: strings.t("pd.openFolder")
        refreshFilesText: strings.t("pd.refreshFiles")
        emptyFilesText: strings.t("pd.emptyFiles")
        previewHintText: strings.t("pd.previewHint")
        notRunningText: strings.t("pd.notRunning")
        launchNewText: strings.t("pd.launchNew")
        focusWindowText: strings.t("pd.focusWindow")
        closeAllText: strings.t("pd.closeAll")
        pinAppText: strings.t("pd.pinApp")
        unpinAppText: strings.t("pd.unpinApp")
        windowCountFormatter: function(n) {
          return strings.tn("pd.windowCount", n).arg(Commons.I18n.formatNumber(n))
        }
        ageFormatter: function(it) { return root.formatAge(it) }

        onLaunchAppRequested: function(it) { root.launchApp(it) }
        onFocusWindowRequested: function(w) { root.focusWindow(w) }
        onCloseWindowRequested: function(w) { root.closeWindow(w) }
        onQuitAppRequested: function(it) { root.quitApp(it) }
        onTogglePinRequested: function(it) { root.togglePin(it) }
        onLauncherRequested: root.openLauncher()
        onSettingsRequested: root.openSettings()
        onTrashRequested: root.openTrash()
        onOpenDownloadsFolderRequested: root.openDownloadsFolder()
        onRefreshDownloadsRequested: root.refreshRecentFiles()
        onOpenFileRequested: function(p) { root.openPath(p) }
        onPopoverInteracted: function(open) {
          win.popoverOpen = open
          if (!open) hideDelayTimer.restart()
        }
      }
    }
  }
}
