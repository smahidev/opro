import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "OverviewModel.js" as Model

Item {
  id: root

  property bool opened: false
  property var shell: null
  property var manifest: null
  property int workspaceFilterId: 0
  property string searchText: ""

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function fallbackGlyphFor(appId, title) {
    var hay = (String(appId || "") + " " + String(title || "")).toLowerCase()
    if (/term|ghostty|kitty|alacritty|foot|wezterm|console/.test(hay)) return "\u{F018D}"
    if (/chrom|firefox|brave|zen|browser|web/.test(hay)) return "\u{F059F}"
    if (/folio|nautilus|dolphin|thunar|files/.test(hay)) return "\u{F024B}"
    if (/opro-settings|settings/.test(hay)) return "\ue615"
    if (/code|vscode|editor|nvim|omawrite/.test(hay)) return "\u{F0A1E}"
    return "\u{F05AF}"
  }

  function resolveIconForWindow(appId, title) {
    var rev = DesktopEntries.applications && DesktopEntries.applications.values
      ? DesktopEntries.applications.values.length
      : 0
    if (rev < 0) return ""
    var candidates = [String(appId || ""), String(appId || "").toLowerCase()]
    var lastPart = String(title || "").split(" - ").pop().trim().toLowerCase()
    if (lastPart) candidates.push(lastPart)
    for (var i = 0; i < candidates.length; i++) {
      var c = candidates[i]
      if (!c) continue
      var entry = DesktopEntries.byId(c)
      if (!entry && typeof DesktopEntries.heuristicLookup === "function") {
        entry = DesktopEntries.heuristicLookup(c)
      }
      if (entry && entry.icon) {
        var resolved = Quickshell.iconPath(entry.icon, true)
        if (resolved) return resolved
      }
    }
    return ""
  }

  readonly property int activeWorkspaceId: {
    var mon = Hyprland.focusedMonitor
    return (mon && mon.activeWorkspace && mon.activeWorkspace.id >= 1) ? mon.activeWorkspace.id : 1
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
      var wsId = (wsObj && typeof wsObj.id === "number" && wsObj.id >= 1) ? wsObj.id : root.activeWorkspaceId
      out.push({
        toplevel: tl,
        waylandToplevel: tl.wayland || null,
        address: String(tl.address || ""),
        appId: appId,
        title: title,
        workspaceId: wsId,
        active: !!(tl.wayland && tl.wayland.activated),
        iconSource: resolveIconForWindow(appId, title),
        fallbackGlyph: fallbackGlyphFor(appId, title)
      })
    }
    return out
  }

  readonly property var workspaceBundle: Model.buildWorkspaces(
    Hyprland.workspaces && Hyprland.workspaces.values ? Hyprland.workspaces.values : [],
    root.liveWindows,
    root.activeWorkspaceId
  )

  readonly property var filteredWindows: Model.filterWindows(
    root.liveWindows,
    root.workspaceFilterId,
    root.searchText
  )

  function sanitizeAddress(addr) {
    return String(addr || "").replace(/^0x/i, "").replace(/[^0-9a-fA-F]/g, "")
  }

  function focusWindow(item) {
    root.close()
    if (!item) return
    if (item.waylandToplevel && typeof item.waylandToplevel.activate === "function") {
      item.waylandToplevel.activate()
      return
    }
    var cleanAddr = sanitizeAddress(item.address)
    if (cleanAddr) Hyprland.dispatch("hl.dsp.focus({ window = \"address:0x" + cleanAddr + "\" })")
  }

  function switchWorkspace(wsId) {
    root.close()
    var target = Math.max(1, Number(wsId) || 1)
    Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + target + "\" })")
  }

  function moveWindowByDelta(item, delta) {
    if (!item) return
    var cur = Math.max(1, Math.min(10, item.workspaceId || 1))
    var target = Math.max(1, Math.min(10, cur + (delta || 1)))
    if (target === cur) return
    var cleanAddr = sanitizeAddress(item.address)
    if (cleanAddr) {
      Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + target + "\", follow = false, window = \"address:0x" + cleanAddr + "\" })")
    }
  }

  function closeWindow(item) {
    if (!item) return
    var cleanAddr = sanitizeAddress(item.address)
    if (cleanAddr) Hyprland.dispatch("hl.dsp.window.close({ window = \"address:0x" + cleanAddr + "\" })")
  }

  function openLauncher() {
    root.close()
    if (root.shell && typeof root.shell.toggle === "function" && root.shell.toggle("opro.launcher", "{}")) {
      return
    }
    Util.execArgv(["opro-shell-ipc", "shell", "toggle", "opro.launcher"])
  }

  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) { payload = ({}) }
    root.workspaceFilterId = typeof payload.workspace === "number" ? payload.workspace : 0
    root.searchText = ""
    overviewSurface.resetState()
    root.opened = true
    Qt.callLater(function() { overviewSurface.focusSurface() })
  }

  function close() {
    root.opened = false
  }

  function toggle() {
    if (root.opened) close()
    else open("{}")
  }

  function ping() {
    return "ok"
  }

  ShellIpc {
    target: "overview"
    function toggle(): string { root.toggle(); return "ok" }
    function open(payloadJson: string): string { root.open(payloadJson); return "ok" }
    function close(): string { root.close(); return "ok" }
    function state(): string { return root.opened ? "open" : "closed" }
    function ping(): string { return "ok" }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "opro-overview"

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0.04, 0.06, 0.11, 0.56)
      opacity: root.opened ? 1 : 0
      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 170 : 110)
          easing.type: Easing.OutCubic
        }
      }
    }

    OverviewSurface {
      id: overviewSurface
      anchors.fill: parent
      workspacesList: root.workspaceBundle.list
      nextFreeWorkspaceId: root.workspaceBundle.nextFreeId
      windowItems: root.filteredWindows
      workspaceFilterId: root.workspaceFilterId
      searchText: root.searchText

      titleText: strings.t("ov.title")
      allWorkspacesText: strings.t("ov.allWorkspaces")
      desktopPattern: strings.t("ov.desktopLabel")
      newWorkspaceText: strings.t("ov.newWorkspace")
      searchPlaceholderText: strings.t("ov.searchPlaceholder")
      countLabelText: strings.t("ov.windowCount").replace("%1", String(root.filteredWindows.length))
      emptyTitleText: strings.t("ov.emptyTitle")
      emptySubText: strings.t("ov.emptySub")
      openLauncherText: strings.t("ov.openLauncher")
      activeText: strings.t("ov.active")
      wsTagPattern: strings.t("ov.workspaceTag")
      hintNavText: strings.t("ov.hintNav")
      hintFocusText: strings.t("ov.hintFocus")
      hintDesktopText: strings.t("ov.hintDesktop")
      hintMoveText: strings.t("ov.hintMove")
      hintCloseText: strings.t("ov.hintClose")
      hintDoneText: strings.t("ov.hintDone")

      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1.0 : 0.97

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 170 : 110)
          easing.type: Easing.OutCubic
        }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(root.opened ? 170 : 110)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      onWorkspaceFilterSelected: function(wsId) { root.workspaceFilterId = wsId }
      onWorkspaceActivateRequested: function(wsId) { root.switchWorkspace(wsId) }
      onNewWorkspaceRequested: function(wsId) { root.switchWorkspace(wsId) }
      onSearchEdited: function(nextQ) { root.searchText = nextQ }
      onFocusWindowRequested: function(item) { root.focusWindow(item) }
      onMoveWindowRequested: function(item, delta) { root.moveWindowByDelta(item, delta) }
      onCloseWindowRequested: function(item) { root.closeWindow(item) }
      onLauncherRequested: root.openLauncher()
      onCloseRequested: root.close()
    }
  }
}
