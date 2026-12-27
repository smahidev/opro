import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SwitcherModel.js" as Model

Item {
  id: root

  property bool opened: false
  property var shell: null
  property var manifest: null
  property var mruAddresses: []
  property var windowSnapshot: []
  property int selectedIndex: 0

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  Connections {
    target: Hyprland
    function onActiveToplevelChanged() {
      var tl = Hyprland.activeToplevel
      if (!tl) return
      var addr = String(tl.address || "")
      if (!addr) return
      var next = [addr]
      for (var i = 0; i < root.mruAddresses.length && next.length < 32; i++) {
        var cur = String(root.mruAddresses[i] || "")
        if (cur && cur !== addr) next.push(cur)
      }
      root.mruAddresses = next
    }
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

  function captureSnapshot() {
    var list = Hyprland.toplevels && Hyprland.toplevels.values ? Hyprland.toplevels.values : []
    var raw = []
    for (var i = 0; i < list.length; i++) {
      var tl = list[i]
      if (!tl) continue
      var title = String(tl.title || "").trim()
      if (!title) continue
      var appId = String((tl.wayland && tl.wayland.appId) || tl.appId || "")
      var wsObj = tl.workspace
      var wsId = wsObj && typeof wsObj.id === "number" ? wsObj.id : 1
      var wsName = wsObj && wsObj.name ? String(wsObj.name) : ""
      var wsLabel = (wsName.indexOf("special:minimized") === 0)
        ? strings.t("sw.minimized")
        : strings.t("sw.workspace").replace("%1", String(Math.max(1, wsId)))
      raw.push({
        toplevel: tl,
        waylandToplevel: tl.wayland || null,
        address: String(tl.address || ""),
        appId: appId,
        title: title,
        workspaceId: wsId,
        workspaceLabel: wsLabel,
        active: !!(tl.wayland && tl.wayland.activated),
        iconSource: resolveIconForWindow(appId, title),
        fallbackGlyph: fallbackGlyphFor(appId, title)
      })
    }
    return Model.orderWindows(raw, root.mruAddresses)
  }

  function sanitizeAddress(addr) {
    return String(addr || "").replace(/^0x/i, "").replace(/[^0-9a-fA-F]/g, "")
  }

  function step(delta) {
    if (root.opened) {
      if (root.windowSnapshot.length === 0) {
        root.close()
        return
      }
      root.selectedIndex = Model.stepIndex(root.selectedIndex, root.windowSnapshot.length, delta)
      Qt.callLater(function() { switcherCard.focusKeys() })
      return
    }
    var ordered = captureSnapshot()
    root.windowSnapshot = ordered
    root.selectedIndex = Model.initialIndex(ordered.length, delta)
    root.opened = true
    Qt.callLater(function() { switcherCard.focusKeys() })
  }

  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) { payload = ({}) }
    var d = payload.direction === "prev" ? -1 : 1
    step(d)
  }

  function close() {
    root.opened = false
  }

  function toggle() {
    if (root.opened) close()
    else step(1)
  }

  function ping() {
    return "ok"
  }

  function activateWindow(item) {
    root.close()
    if (!item) return
    if (item.waylandToplevel && typeof item.waylandToplevel.activate === "function") {
      item.waylandToplevel.activate()
      return
    }
    var cleanAddr = sanitizeAddress(item.address)
    if (cleanAddr) Hyprland.dispatch("hl.dsp.focus({ window = \"address:0x" + cleanAddr + "\" })")
  }

  function closeWindow(item) {
    if (!item) return
    var cleanAddr = sanitizeAddress(item.address)
    if (cleanAddr) Hyprland.dispatch("hl.dsp.window.close({ window = \"address:0x" + cleanAddr + "\" })")
    var next = []
    for (var i = 0; i < root.windowSnapshot.length; i++) {
      if (String(root.windowSnapshot[i].address) !== String(item.address)) {
        next.push(root.windowSnapshot[i])
      }
    }
    root.windowSnapshot = next
    if (next.length === 0) root.close()
    else root.selectedIndex = Math.min(root.selectedIndex, next.length - 1)
  }

  ShellIpc {
    target: "switcher"
    function next(): string { root.step(1); return "ok" }
    function prev(): string { root.step(-1); return "ok" }
    function toggle(): string { root.toggle(); return "ok" }
    function close(): string { root.close(); return "ok" }
    function state(): string { return root.opened ? "open" : "closed" }
    function ping(): string { return "ok" }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "omarchy-switcher"

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.34)
      opacity: root.opened ? 1 : 0

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 150 : 100)
          easing.type: Easing.OutCubic
        }
      }

      MouseArea {
        anchors.fill: parent
        onClicked: root.close()
      }
    }

    SwitcherCard {
      id: switcherCard
      anchors.centerIn: parent
      maxContainerWidth: Math.max(Style.space(480), panel.width - Style.space(64))
      windowItems: root.windowSnapshot
      selectedIndex: root.selectedIndex

      activeBadgeText: strings.t("sw.active")
      emptyText: strings.t("sw.empty")
      hintCycleText: strings.t("sw.hintCycle")
      hintSelectText: strings.t("sw.hintSelect")
      hintCloseText: strings.t("sw.hintClose")
      hintCancelText: strings.t("sw.hintCancel")

      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1.0 : 0.96

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 150 : 100)
          easing.type: Easing.OutCubic
        }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(root.opened ? 150 : 100)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      onIndexSelected: function(idx) { root.selectedIndex = idx }
      onConfirmed: function(item) { root.activateWindow(item) }
      onCloseWindowRequested: function(item) { root.closeWindow(item) }
      onCancelRequested: root.close()
    }
  }
}
