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
    var envDir = Quickshell.env("OPRO_CONFIG_DIR")
    if (envDir && envDir.length > 0) return envDir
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
      var cats = []
      if (ent.categories) {
        for (var c = 0; c < ent.categories.length; c++) {
          var cat = String(ent.categories[c] || "").trim()
          if (cat) cats.push(cat)
        }
      }
      out.push({
        id: String(ent.id),
        name: String(ent.name || ent.id),
        iconSource: resolved || "",
        startupClass: String(ent.startupClass || ""),
        categories: cats,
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
    layoutProc.command = ["bash", "-lc", "if command -v omarchy-hyprland-workspace-layout-current >/dev/null 2>&1; then exec omarchy-hyprland-workspace-layout-current \"$1\"; elif [ -x \"$HOME/.local/bin/opro-exec\" ]; then exec \"$HOME/.local/bin/opro-exec\" layout-current \"$1\"; else echo tile; fi", "_", String(wsId)]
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
      Util.execArgv(["omarchy-launch-terminal"])
      return
    }
    if (id === "omarchy-browser") {
      Util.execArgv(["omarchy-launch-browser"])
      return
    }
    if (id === "omarchy-files" || id === "folio" || id === "opro-files") {
      Util.execArgv(["bash", "-c", "if command -v opro-files >/dev/null 2>&1; then exec opro-files; elif command -v omarchy-launch-files >/dev/null 2>&1; then exec omarchy-launch-files; else exec xdg-open \"$HOME\"; fi"])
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
    if (!ent) return
    if (ent.runInTerminal && ent.command) {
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
    var desktopBase = String(ent.id || id).replace(/\.desktop$/i, "")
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
    Util.execArgv([
      "bash", "-c",
      "dl_dir=\"$HOME/Downloads\"; mkdir -p \"$dl_dir\"; if command -v opro-files >/dev/null 2>&1; then exec setsid opro-files \"$dl_dir\"; elif command -v folio >/dev/null 2>&1; then exec setsid uwsm-app -- folio \"$dl_dir\"; else exec xdg-open \"$dl_dir\"; fi"
    ])
  }

  function openTrash() {
    Util.execArgv([
      "bash", "-c",
      "trash_dir=\"${XDG_DATA_HOME:-$HOME/.local/share}/Trash/files\"; mkdir -p \"$trash_dir\"; if command -v opro-files >/dev/null 2>&1; then exec setsid opro-files \"$trash_dir\"; elif command -v folio >/dev/null 2>&1; then exec setsid uwsm-app -- folio \"$trash_dir\"; else exec xdg-open \"$trash_dir\"; fi"
    ])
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
      readonly property int fullscreenMode: {
        var mode = 0
        var list = Hyprland.toplevels && Hyprland.toplevels.values ? Hyprland.toplevels.values : []
        for (var i = 0; i < list.length; i++) {
          var tl = list[i]
          if (!tl || !tl.workspace || tl.workspace.id !== workspaceId) continue
          var ipc = tl.lastIpcObject
          var fs = ipc && ipc.fullscreen ? ipc.fullscreen : 0
          if (fs > mode) mode = fs
        }
        return mode
      }
      readonly property bool hasFullscreen: !!(monitor && monitor.lastIpcObject && monitor.lastIpcObject.hasFullscreen) || fullscreenMode >= 2
      readonly property bool workspaceEmpty: {
        for (var i = 0; i < root.liveWindows.length; i++) {
          var w = root.liveWindows[i]
          if (!w.minimized && w.workspaceId === workspaceId) return false
        }
        return true
      }
      readonly property bool workspaceFloating: root.workspaceModes[workspaceId] === "floating"
      readonly property bool autohideActive: root.dockVisibility === "autohide"
        || fullscreenMode === 1
        || (root.dockVisibility === "first-app" && !workspaceEmpty && !workspaceFloating)

      property bool hovered: false
      property bool popoverOpen: false

      readonly property bool dockVisible: {
        if (hasFullscreen) return false
        if (fullscreenMode === 1 || root.dockVisibility === "autohide") return hovered || popoverOpen
        if (root.dockVisibility === "always") return true
        // "first-app": show when workspace is empty, floating, or revealed at edge
        return workspaceEmpty || workspaceFloating || hovered || popoverOpen
      }

      readonly property int fixedDockDepth: Style.space(76)
      readonly property int popupRoom: Style.space(340)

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

      implicitWidth: isVertical ? Math.round(fixedDockDepth + shelf.popoverGap + Style.space(380)) : 0
      implicitHeight: isVertical ? 0 : Math.round(fixedDockDepth + shelf.popoverGap + popupRoom)

      mask: Region {
        item: win.dockVisible ? dockHitMask : null

        Region { item: (win.autohideActive && !win.hasFullscreen) ? edgeTrigger : null }
        Region { item: win.dockVisible && shelf.activePopover !== "" ? shelf.popoverMaskBox : null }
      }

      HyprlandFocusGrab {
        active: win.popoverOpen && shelf.activePopover !== "preview"
        windows: [win]
        onCleared: shelf.closePopovers()
      }

      Timer {
        id: hideDelayTimer
        interval: 260
        repeat: false
        onTriggered: {
          if (!win.popoverOpen && !edgeTriggerHover.hovered && !shelf.pointerActive) {
            win.hovered = false
          }
        }
      }

      // Stationary interactive hitbox tracking the resting dock region (independent of shelf slide animation)
      Item {
        id: dockHitMask
        readonly property int pillW: shelf.pillRect.width + Style.space(24)
        readonly property int pillH: shelf.pillRect.height + Style.space(24)
        x: win.isVertical
          ? (root.dockPosition === "left" ? 0 : Math.max(0, win.width - pillW))
          : Math.max(0, Math.round((win.width - pillW) / 2))
        y: win.isVertical
          ? Math.max(0, Math.round((win.height - pillH) / 2))
          : (root.dockPosition === "top" ? 0 : Math.max(0, win.height - pillH))
        width: Math.min(win.width - x, pillW)
        height: Math.min(win.height - y, pillH)
      }

      // Stationary edge reveal sensor using HoverHandler (never steals clicks from dock icons)
      Item {
        id: edgeTrigger
        readonly property int edgeDepth: win.dockVisible
          ? Math.round((win.isVertical ? shelf.pillRect.width : shelf.pillRect.height) + Style.space(28))
          : Style.space(8)
        readonly property int edgeSpan: win.isVertical
          ? Math.min(win.height, Math.round(shelf.pillRect.height + Style.space(96)))
          : Math.min(win.width, Math.round(shelf.pillRect.width + Style.space(96)))

        x: win.isVertical
          ? (root.dockPosition === "left" ? 0 : Math.max(0, win.width - edgeDepth))
          : Math.max(0, Math.round((win.width - edgeSpan) / 2))
        y: win.isVertical
          ? Math.max(0, Math.round((win.height - edgeSpan) / 2))
          : (root.dockPosition === "top" ? 0 : Math.max(0, win.height - edgeDepth))
        width: win.isVertical ? edgeDepth : edgeSpan
        height: win.isVertical ? edgeSpan : edgeDepth

        HoverHandler {
          id: edgeTriggerHover
          onHoveredChanged: {
            if (hovered) {
              hideDelayTimer.stop()
              win.hovered = true
            } else {
              hideDelayTimer.restart()
            }
          }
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
        closeWindowTipText: strings.t("pd.closeWindowTip")
        newWindowTipText: strings.t("pd.newWindowTip")
        refreshTipText: strings.t("pd.refreshTip")
        openFolderTipText: strings.t("pd.openFolderTip")
        closePopoverTipText: strings.t("pd.closePopoverTip")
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
