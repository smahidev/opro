import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "LauncherModel.js" as Model

Item {
  id: root

  property bool opened: false
  property var shell: null
  property var manifest: null
  property string queryText: ""
  property string activeCategory: "all"
  property var recentIds: []
  property int selectedIndex: 0
  property var fileResults: []
  property string pendingFileTerm: ""

  readonly property string homeDirPath: Quickshell.env("HOME") || "/home"
  readonly property var parsedQuery: Model.parseQuery(root.queryText, root.activeCategory)
  readonly property string activeFileTerm: (root.opened && parsedQuery.category === "files")
    ? String(parsedQuery.term || "").trim()
    : ""

  onActiveFileTermChanged: {
    fileDebounce.stop()
    if (root.activeFileTerm.length < 2) {
      if (fileSearchProc.running) fileSearchProc.running = false
      root.fileResults = []
      root.pendingFileTerm = ""
      return
    }
    root.pendingFileTerm = root.activeFileTerm
    fileDebounce.restart()
  }

  readonly property string stateDir: {
    var envDir = Quickshell.env("OPRO_STATE_DIR")
    if (envDir && envDir.length > 0) return envDir
    var st = Quickshell.env("XDG_STATE_HOME")
    if (st && st.length > 0) return st + "/omarchy"
    return (Quickshell.env("HOME") || "") + "/.local/state/omarchy"
  }
  readonly property string recentsPath: stateDir + "/opro-launcher-recents.json"

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  FileView {
    id: recentsFile
    path: root.recentsPath
    printErrors: false
    onLoaded: {
      try {
        var parsed = JSON.parse(text() || "[]")
        if (Array.isArray(parsed)) {
          var clean = []
          for (var i = 0; i < parsed.length && clean.length < 24; i++) {
            var id = String(parsed[i] || "").trim()
            if (id && clean.indexOf(id) < 0) clean.push(id)
          }
          root.recentIds = clean
        }
      } catch (e) {
      }
    }
  }

  Process {
    id: saveRecentsProc
    running: false
  }

  Process {
    id: fileSearchProc
    running: false
    stdout: StdioCollector { id: fileSearchOut }
    onExited: {
      if (!root.opened || root.activeFileTerm.length < 2) {
        root.fileResults = []
        return
      }
      root.fileResults = Model.parseFileResults(fileSearchOut.text, root.homeDirPath, {
        badgeFile: strings.t("pl.badgeFile")
      })
    }
  }

  Timer {
    id: fileDebounce
    interval: 140
    repeat: false
    onTriggered: {
      if (!root.opened || root.pendingFileTerm.length < 2) return
      if (fileSearchProc.running) fileSearchProc.running = false
      fileSearchProc.command = [
        "bash", "-c",
        "if command -v fd >/dev/null 2>&1; then " +
        "  exec fd --max-depth 5 --max-results 20 --ignore-case --exclude .git --exclude node_modules --exclude build --exclude .cache --exclude CMakeFiles --fixed-strings -- \"$1\" \"$2\"; " +
        "else " +
        "  find \"$2\" -maxdepth 5 \\( -name .git -o -name node_modules -o -name build -o -name .cache \\) -prune -o -print 2>/dev/null | grep -iF -m 20 -- \"$1\" || true; " +
        "fi",
        "bash", root.pendingFileTerm, root.homeDirPath
      ]
      fileSearchProc.running = true
    }
  }

  function persistRecents(nextList) {
    var json = JSON.stringify(nextList)
    saveRecentsProc.command = [
      "bash", "-c",
      "mkdir -p \"$1\" && tmp=\"$1/.opro-launcher-recents.tmp\" && printf '%s' \"$2\" > \"$tmp\" && mv \"$tmp\" \"$1/opro-launcher-recents.json\"",
      "bash", root.stateDir, json
    ]
    saveRecentsProc.running = true
  }

  function recordRecent(appId) {
    var id = String(appId || "").trim()
    if (!id) return
    var next = [id]
    for (var i = 0; i < root.recentIds.length && next.length < 24; i++) {
      var cur = String(root.recentIds[i] || "")
      if (cur && cur !== id) next.push(cur)
    }
    root.recentIds = next
    persistRecents(next)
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

  readonly property var liveApps: {
    var list = DesktopEntries.applications && DesktopEntries.applications.values
      ? DesktopEntries.applications.values
      : []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var e = list[i]
      if (!e || e.noDisplay === true) continue
      var id = String(e.id || "")
      var name = String(e.name || id)
      if (!id || !name) continue
      var iconSrc = e.icon ? String(Quickshell.iconPath(e.icon, true) || "") : ""
      var cmdArr = []
      if (e.runInTerminal && e.command) {
        for (var c = 0; c < e.command.length; c++) {
          var word = String(e.command[c] || "")
          if (word && !/^%[a-zA-Z]$/.test(word)) cmdArr.push(word)
        }
      }
      out.push({
        id: id,
        name: name,
        genericName: String(e.genericName || ""),
        comment: String(e.comment || ""),
        subtitle: String(e.genericName || e.comment || ""),
        keywords: e.keywords || "",
        iconSource: iconSrc,
        glyph: fallbackGlyphFor(id, name),
        runInTerminal: !!e.runInTerminal,
        terminalCommand: cmdArr
      })
    }
    return out
  }

  readonly property var liveWindows: {
    var list = Hyprland.toplevels && Hyprland.toplevels.values
      ? Hyprland.toplevels.values
      : []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var tl = list[i]
      if (!tl) continue
      var title = String(tl.title || "")
      if (!title) continue
      var appId = String((tl.wayland && tl.wayland.appId) || tl.appId || "")
      out.push({
        toplevel: tl,
        address: String(tl.address || ""),
        appId: appId,
        title: title,
        active: !!(tl.wayland && tl.wayland.activated),
        iconSource: resolveIconForWindow(appId, title),
        fallbackGlyph: fallbackGlyphFor(appId, title)
      })
    }
    return out
  }

  readonly property var builtinCmds: Model.builtinCommands(function(k, fb) {
    var v = strings.t(k)
    return (v && v !== k) ? v : (fb || k)
  })

  readonly property var searchBundle: Model.buildResults({
    query: root.queryText,
    category: root.activeCategory,
    apps: root.liveApps,
    windows: root.liveWindows,
    commands: root.builtinCmds,
    files: root.fileResults,
    recentIds: root.recentIds,
    labels: {
      badgeApp: strings.t("pl.badgeApp"),
      badgeWindow: strings.t("pl.badgeWindow"),
      badgeActive: strings.t("pl.badgeActive"),
      badgeCommand: strings.t("pl.badgeCommand"),
      badgeCalc: strings.t("pl.badgeCalc"),
      badgeConvert: strings.t("pl.badgeConvert"),
      badgeFile: strings.t("pl.badgeFile"),
      badgeWeb: strings.t("pl.badgeWeb"),
      calcSubtitle: strings.t("pl.calcSubtitle"),
      webTitle: strings.t("pl.webTitle"),
      webSubtitle: strings.t("pl.webSubtitle")
    }
  })

  function sanitizeAddress(addr) {
    return String(addr || "").replace(/^0x/i, "").replace(/[^0-9a-fA-F]/g, "")
  }

  function executeItem(item) {
    if (!item) return
    root.close()

    if (item.kind === "app" && item.payload) {
      var app = item.payload
      recordRecent(app.id)
      if (app.runInTerminal && app.terminalCommand && app.terminalCommand.length > 0) {
        Util.execArgv(["omarchy-launch-tui"].concat(app.terminalCommand))
      } else {
        Util.execArgv(["uwsm-app", "--", "gtk-launch", "--", String(app.id) + ".desktop"])
      }
      return
    }

    if (item.kind === "window" && item.payload) {
      var win = item.payload
      if (win.toplevel && win.toplevel.wayland && typeof win.toplevel.wayland.activate === "function") {
        win.toplevel.wayland.activate()
        return
      }
      var cleanAddr = sanitizeAddress(win.address)
      if (cleanAddr) Hyprland.dispatch("hl.dsp.focus({ window = \"address:0x" + cleanAddr + "\" })")
      return
    }

    if (item.kind === "command" && item.payload && item.payload.command) {
      // Built-in fixed command strings only (never user-supplied text).
      Util.execArgv(["bash", "-c", String(item.payload.command)])
      return
    }

    if (item.kind === "calc" && item.payload) {
      var val = String(item.payload.value || "")
      if (val) {
        Util.execArgv(["wl-copy", "--", val])
        var toastMsg = strings.t("pl.copiedToast").replace("%1", val)
        Util.execArgv([
          "omarchy-shell", "osd", "show",
          JSON.stringify({ icon: "\u{F00EC}", message: toastMsg, duration: 1100 })
        ])
      }
      return
    }

    if (item.kind === "file" && item.payload && item.payload.path) {
      Util.execArgv(["xdg-open", String(item.payload.path)])
      return
    }

    if (item.kind === "web" && item.payload && item.payload.url) {
      Util.execArgv(["omarchy-launch-browser", String(item.payload.url)])
    }
  }

  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) { payload = ({}) }

    var cat = String(payload.category || "all")
    if (cat !== "all" && cat !== "apps" && cat !== "windows" && cat !== "commands" && cat !== "files") cat = "all"
    root.fileResults = []
    root.activeCategory = cat
    root.queryText = String(payload.query || "")
    root.selectedIndex = 0
    launcherCard.resetInput()
    launcherCard.queryText = root.queryText
    root.opened = true
    Qt.callLater(function() {
      launcherCard.focusSearch()
    })
  }

  function close() {
    fileDebounce.stop()
    if (fileSearchProc.running) fileSearchProc.running = false
    root.fileResults = []
    root.opened = false
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open("{}")
  }

  function ping() {
    return "ok"
  }

  ShellIpc {
    target: "launcher"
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
    WlrLayershell.namespace: "omarchy-launcher"

    // Fullscreen dimmed backdrop — clicking outside closes the launcher.
    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.36)
      opacity: root.opened ? 1 : 0

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 160 : 110)
          easing.type: Easing.OutCubic
        }
      }

      MouseArea {
        anchors.fill: parent
        onClicked: root.close()
      }
    }

    // Anchored at fixed top offset so the search bar never jumps vertically as results resize.
    LauncherCard {
      id: launcherCard
      anchors.horizontalCenter: parent.horizontalCenter
      y: Math.max(Style.space(48), Math.round(panel.height * 0.16))
      maxCardWidth: Math.max(Style.space(320), panel.width - Style.space(48))

      queryText: root.queryText
      activeCategory: root.activeCategory
      calcResult: root.searchBundle.calcResult
      resultItems: root.searchBundle.items
      selectedIndex: root.selectedIndex

      placeholderText: strings.t("pl.placeholder")
      tabAllText: strings.t("pl.tabAll")
      tabAppsText: strings.t("pl.tabApps")
      tabWindowsText: strings.t("pl.tabWindows")
      tabCommandsText: strings.t("pl.tabCommands")
      tabFilesText: strings.t("pl.tabFiles")
      tabHintText: strings.t("pl.tabHint")
      escHintText: strings.t("pl.escHint")
      calcCopyHintText: strings.t("pl.calcCopyHint")
      emptyTitleText: strings.t("pl.emptyTitle")
      emptySubtitleText: strings.t("pl.emptySubtitle")
      footerNavigateText: strings.t("pl.footerNavigate")
      footerOpenText: strings.t("pl.footerOpen")
      footerFilterText: strings.t("pl.footerFilter")
      footerMathText: strings.t("pl.footerMath")
      footerCommandsText: strings.t("pl.footerCommands")
      footerFilesText: strings.t("pl.footerFiles")
      footerCloseText: strings.t("pl.footerClose")

      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1.0 : 0.96

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 160 : 110)
          easing.type: Easing.OutCubic
        }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(root.opened ? 160 : 110)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      onQueryEdited: function(nextQuery) {
        root.queryText = nextQuery
        root.selectedIndex = 0
      }
      onCategorySelected: function(nextCategory) {
        root.activeCategory = nextCategory
        root.selectedIndex = 0
      }
      onActivated: function(item) {
        root.executeItem(item)
      }
      onCloseRequested: root.close()
    }
  }
}
