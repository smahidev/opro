import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PickerModel.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null
  property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  property string stateHome: Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")

  property bool opened: false
  property string mode: "themes"
  property string activeThemeSlug: ""
  property string activeWallpaperPath: ""
  property var themeItems: []
  property var themeFamilyItems: []
  property var wallpaperItems: []
  property var genericItems: []

  // Generic IPC file round-trip support (for omarchy-menu-images callers)
  property string selectionFile: ""
  property string doneFile: ""
  property string selectedImage: ""
  property bool requestActive: false
  property int requestSerial: 0
  property int applySerial: 0
  property var doneFilesToRelease: []
  property string lastGenericRows: ""

  // Custom theme delete confirmation state
  property bool deleteConfirmOpen: false
  property string pendingDeleteSlug: ""
  property string pendingDeleteName: ""
  property bool awaitingDeleteRefresh: false

  readonly property string scanScriptPath: Qt.resolvedUrl("scan-themes.py").toString().replace(/^file:\/\//, "")

  Translations {
    id: pickerStrings
    directory: Qt.resolvedUrl("i18n")
  }

  function refreshThemes() {
    if (themesScanProc.running) { themesScanProc.queued = true; return }
    themesScanProc.command = ["python3", root.scanScriptPath, "--mode", "themes"]
    themesScanProc.running = true
  }

  function refreshWallpapers() {
    if (wallpapersScanProc.running) { wallpapersScanProc.queued = true; return }
    wallpapersScanProc.command = ["python3", root.scanScriptPath, "--mode", "wallpapers"]
    wallpapersScanProc.running = true
  }

  function releaseNextDoneFile() {
    if (releaseProc.running || doneFilesToRelease.length === 0) return
    var path = doneFilesToRelease.shift()
    releaseProc.command = ["bash", "-c", ": > \"$1\"", "bash", path]
    releaseProc.running = true
  }

  function finishDoneFile(path) {
    if (!path) return
    doneFilesToRelease.push(path)
    releaseNextDoneFile()
  }

  function openThemes() {
    if (requestActive && doneFile) {
      finishDoneFile(doneFile)
      requestActive = false
      selectionFile = ""
      doneFile = ""
    }
    deleteConfirmOpen = false
    pendingDeleteSlug = ""
    pendingDeleteName = ""
    requestSerial += 1
    mode = "themes"
    opened = true
    pickerCard.resetForOpen("themes", "")
    refreshThemes()
  }

  function openBackgrounds() {
    if (requestActive && doneFile) {
      finishDoneFile(doneFile)
      requestActive = false
      selectionFile = ""
      doneFile = ""
    }
    deleteConfirmOpen = false
    pendingDeleteSlug = ""
    pendingDeleteName = ""
    requestSerial += 1
    mode = "backgrounds"
    opened = true
    pickerCard.resetForOpen("backgrounds", activeWallpaperPath)
    refreshWallpapers()
  }

  function openGeneric(dirs, rows, sel, selFile, nextDoneFile) {
    if (requestActive && doneFile && doneFile !== nextDoneFile)
      finishDoneFile(doneFile)

    requestSerial += 1
    deleteConfirmOpen = false
    pendingDeleteSlug = ""
    pendingDeleteName = ""
    mode = "generic"
    selectionFile = selFile
    doneFile = nextDoneFile
    selectedImage = sel
    requestActive = !!nextDoneFile

    if (rows) {
      lastGenericRows = rows
      genericItems = Model.parseGenericRows(rows, sel)
      opened = true
      pickerCard.resetForOpen("generic", sel)
    } else if (dirs) {
      genericItems = []
      genericScanProc.scanSerial = requestSerial
      genericScanProc.command = [root.omarchyPath + "/shell/plugins/image-picker/list.sh", dirs]
      genericScanProc.running = true
      opened = true
      pickerCard.resetForOpen("generic", sel)
    } else {
      cancel()
    }
  }

  function open(payload) {
    var args = {}
    if (payload) {
      try { args = JSON.parse(payload) || {} } catch (e) { args = {} }
    }
    if (args.source === "themes") {
      openThemes()
      return
    }
    if (args.source === "backgrounds") {
      openBackgrounds()
      return
    }
    if (args.imageRows !== undefined || args.imageDirs || args.selectionFile || args.doneFile) {
      openGeneric(
        String(args.imageDirs || ""),
        String(args.imageRows || ""),
        String(args.selectedImage || ""),
        String(args.selectionFile || ""),
        String(args.doneFile || "")
      )
      return
    }
    openThemes()
  }

  function cancel() {
    if (requestActive) finishDoneFile(doneFile)
    requestActive = false
    selectionFile = ""
    doneFile = ""
    deleteConfirmOpen = false
    pendingDeleteSlug = ""
    pendingDeleteName = ""
    opened = false
  }

  function close() {
    cancel()
  }

  function toggle(payload) {
    if (opened) close()
    else open(payload || "{}")
  }

  function closeSelector(nextDoneFile) {
    requestSerial += 1
    if (requestActive) finishDoneFile(doneFile)
    if (nextDoneFile && nextDoneFile !== doneFile) finishDoneFile(nextDoneFile)
    requestActive = false
    selectionFile = ""
    doneFile = ""
    deleteConfirmOpen = false
    opened = false
  }

  function preloadRows(nextImageRows, nextSelectedImage, _nextShowLabels, _nextFilterable) {
    if (opened || requestActive) return
    if (nextImageRows && nextImageRows !== lastGenericRows) {
      lastGenericRows = nextImageRows
      genericItems = Model.parseGenericRows(nextImageRows, nextSelectedImage || "")
    }
  }

  function applyItem(item, requestedMode) {
    if (!item || deleteThemeProc.running || awaitingDeleteRefresh) return
    if (mode === "themes") {
      if (item.dark && item.light) {
        var targetMode = (requestedMode === "light" || requestedMode === "dark")
          ? requestedMode
          : (item.activeMode === "light" || item.activeMode === "dark"
              ? item.activeMode
              : (item.dark.exists ? "dark" : "light"))
        var variant = targetMode === "light" ? item.light : item.dark
        if (variant && variant.exists && variant.slug) {
          var vSlug = String(variant.slug)
          activeThemeSlug = vSlug
          opened = false
          Util.execArgv(["omarchy-theme-set", vSlug])
          return
        }
        var sourceSlug = String(item.sourceSlug || (item.dark.exists ? item.dark.slug : item.light.slug) || "")
        if (!sourceSlug) return
        opened = false
        Util.execArgv([
          "bash", "-c",
          "helper=\"$HOME/.local/bin/opro-theme-helper\"; [ -x \"$helper\" ] || helper=opro-theme-helper; slug=\"$(\"$helper\" ensure-mode \"$1\" \"$2\")\" && [ -n \"$slug\" ] && { if command -v omarchy-theme-set >/dev/null 2>&1; then exec omarchy-theme-set \"$slug\"; else exec \"$HOME/.local/bin/opro-theme\" set \"$slug\" --standalone; fi; }",
          "bash", sourceSlug, targetMode
        ])
        return
      }
      var slug = String(item.slug || "")
      if (!slug) return
      activeThemeSlug = slug
      opened = false
      Util.execArgv(["omarchy-theme-set", slug])
      return
    }
    if (mode === "backgrounds") {
      var bgPath = String(item.filePath || "")
      if (!bgPath) return
      activeWallpaperPath = bgPath
      opened = false
      Util.execArgv(["omarchy-theme-bg-set", bgPath])
      return
    }

    var chosenPath = String(item.filePath || "")
    if (!chosenPath || !selectionFile) {
      cancel()
      return
    }
    var activeSelFile = selectionFile
    var activeDoneFile = doneFile
    applySerial = requestSerial
    requestActive = false
    selectionFile = ""
    doneFile = ""
    applyProc.command = [
      "bash", "-c",
      "printf '%s\\n' \"$1\" > \"$2\" && : > \"$3\"",
      "bash", chosenPath, activeSelFile, activeDoneFile
    ]
    applyProc.running = true
  }

  function requestDeleteTheme(item) {
    if (mode !== "themes" || !Model.canDeleteTheme(item) || deleteThemeProc.running || awaitingDeleteRefresh) return
    pendingDeleteSlug = String(item.deleteSlug || item.slug || "")
    pendingDeleteName = String(item.name || pendingDeleteSlug || "")
    deleteConfirmOpen = true
  }

  function confirmDeleteTheme() {
    var slug = pendingDeleteSlug
    deleteConfirmOpen = false
    pendingDeleteSlug = ""
    pendingDeleteName = ""
    if (!slug || deleteThemeProc.running) return
    awaitingDeleteRefresh = true
    deleteThemeProc.command = [
      "bash", "-c",
      "if command -v omarchy-theme-remove >/dev/null 2>&1; then exec omarchy-theme-remove \"$1\"; fi; slug=\"$1\"; case \"$slug\" in \"\"|*/*|*..*) exit 1 ;; esac; rm -rf \"${OPRO_CONFIG_DIR:-$HOME/.config/opro}/themes/$slug\"",
      "bash", slug
    ]
    deleteThemeProc.running = true
  }

  function cancelDeleteTheme() {
    deleteConfirmOpen = false
    pendingDeleteSlug = ""
    pendingDeleteName = ""
    pickerCard.focusSearch()
  }

  FileView {
    id: themeNameFile
    path: (Quickshell.env("OPRO_STATE_DIR") || (root.stateHome + "/omarchy")) + "/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: {
      reload()
      root.refreshThemes()
      root.refreshWallpapers()
    }
    onLoaded: {
      var txt = String(text() || "").trim()
      if (txt) root.activeThemeSlug = txt
    }
  }

  // Pre-warm boot intro when browsing themes so switch transitions stay smooth
  Timer {
    id: introPrepareTimer
    interval: 120
    onTriggered: {
      if (root.opened && root.mode === "themes" && pickerCard.selectedItem && !introPrepareProc.running) {
        var variant = pickerCard.activeInspectorVariant
        var slug = variant && variant.exists && variant.slug
          ? String(variant.slug)
          : String(pickerCard.selectedItem.sourceSlug || pickerCard.selectedItem.slug || "")
        if (slug) {
          introPrepareProc.theme = slug
          introPrepareProc.command = ["bash", "-c", "command -v omarchy-theme-bg-boot-intro >/dev/null 2>&1 && exec omarchy-theme-bg-boot-intro --prepare-theme \"$1\" || exit 0", "bash", slug]
          introPrepareProc.running = true
        }
      }
    }
  }

  Process {
    id: introPrepareProc
    property string theme: ""
    onExited: {
      if (root.opened && root.mode === "themes" && pickerCard.selectedItem) {
        var variant = pickerCard.activeInspectorVariant
        var nextSlug = variant && variant.exists && variant.slug
          ? String(variant.slug)
          : String(pickerCard.selectedItem.sourceSlug || pickerCard.selectedItem.slug || "")
        if (nextSlug !== theme) introPrepareTimer.restart()
      }
    }
  }

  Timer {
    id: nextBgRefreshTimer
    interval: 260
    repeat: false
    onTriggered: root.refreshWallpapers()
  }

  Process {
    id: themesScanProc
    property bool queued: false
    stdout: StdioCollector { id: themesScanOut }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        try {
          var parsed = JSON.parse(String(themesScanOut.text || "{}"))
          if (parsed && Array.isArray(parsed.themes)) {
            root.themeItems = parsed.themes
            root.themeFamilyItems = Array.isArray(parsed.themeFamilies) ? parsed.themeFamilies : []
            if (parsed.activeTheme) root.activeThemeSlug = String(parsed.activeTheme)
            if (root.opened && root.mode === "themes")
              pickerCard.syncActiveSelection("")
          }
        } catch (e) {
        }
      }
      root.awaitingDeleteRefresh = false
      if (queued) {
        queued = false
        root.refreshThemes()
      }
    }
  }

  Process {
    id: wallpapersScanProc
    property bool queued: false
    stdout: StdioCollector { id: wallpapersScanOut }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        try {
          var parsed = JSON.parse(String(wallpapersScanOut.text || "{}"))
          if (parsed && Array.isArray(parsed.wallpapers)) {
            root.wallpaperItems = parsed.wallpapers
            if (parsed.activeTheme) root.activeThemeSlug = String(parsed.activeTheme)
            if (parsed.activeWallpaper !== undefined) root.activeWallpaperPath = String(parsed.activeWallpaper || "")
            if (root.opened && root.mode === "backgrounds")
              pickerCard.syncActiveSelection(root.activeWallpaperPath)
          }
        } catch (e) {
        }
      }
      if (queued) {
        queued = false
        root.refreshWallpapers()
      }
    }
  }

  Process {
    id: genericScanProc
    property int scanSerial: 0
    stdout: StdioCollector { id: genericScanOut }
    onExited: function(exitCode) {
      if (exitCode === 0 && scanSerial === root.requestSerial) {
        var rows = String(genericScanOut.text || "")
        root.lastGenericRows = rows
        root.genericItems = Model.parseGenericRows(rows, root.selectedImage)
        if (root.opened && root.mode === "generic")
          pickerCard.syncActiveSelection(root.selectedImage)
      }
    }
  }

  Process {
    id: deleteThemeProc
    onExited: {
      root.refreshThemes()
      root.refreshWallpapers()
    }
  }

  Process {
    id: applyProc
    onExited: {
      if (root.applySerial === root.requestSerial)
        root.opened = false
    }
  }

  Process {
    id: releaseProc
    onExited: root.releaseNextDoneFile()
  }

  Component.onCompleted: {
    refreshThemes()
    refreshWallpapers()
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "omarchy-image-selector"

    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Commons.Color.menu.scrim, 0.56)
      opacity: root.opened ? 1 : 0
      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 180 : 120)
          easing.type: Easing.OutCubic
        }
      }

      MouseArea {
        anchors.fill: parent
        onClicked: root.cancel()
      }
    }

    PickerCard {
      id: pickerCard
      anchors.centerIn: parent
      width: Math.min(Math.max(Style.space(520), parent.width - Style.space(80)), Style.space(1080))
      height: Math.min(Math.max(Style.space(420), parent.height - Style.space(80)), Style.space(690))

      strings: pickerStrings
      mode: root.mode
      themeItems: root.themeItems
      themeFamilyItems: root.themeFamilyItems
      wallpaperItems: root.wallpaperItems
      genericItems: root.genericItems
      activeThemeSlug: root.activeThemeSlug
      activeWallpaperPath: root.activeWallpaperPath
      overlayOpen: root.opened
      deleteConfirmOpen: root.deleteConfirmOpen
      pendingDeleteName: root.pendingDeleteName

      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1.0 : 0.965

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 180 : 120)
          easing.type: Easing.OutCubic
        }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(root.opened ? 180 : 120)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      onSelectedItemChanged: {
        if (root.opened && root.mode === "themes") introPrepareTimer.restart()
      }

      onModeSwitchRequested: function(nextMode) {
        if (nextMode === "themes") root.openThemes()
        else if (nextMode === "backgrounds") root.openBackgrounds()
      }
      onApplyRequested: function(item) { root.applyItem(item, "") }
      onApplyThemeVariantRequested: function(item, variantMode) { root.applyItem(item, variantMode) }
      onNextWallpaperRequested: {
        Util.execArgv(["omarchy-theme-bg-next"])
        nextBgRefreshTimer.restart()
      }
      onDeleteRequested: function(item) { root.requestDeleteTheme(item) }
      onDeleteConfirmed: root.confirmDeleteTheme()
      onDeleteCanceled: root.cancelDeleteTheme()
      onSettingsRequested: {
        root.cancel()
        Util.execArgv(["opro-settings", "--section", "appearance"])
      }
      onCloseRequested: root.cancel()
    }
  }
}
