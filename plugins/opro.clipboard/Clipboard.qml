import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ClipboardModel.js" as Model

Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  property bool opened: false
  property var shell: null
  property var manifest: null

  property var history: []
  property var pinnedMap: ({})
  property bool historyReady: false
  property bool historyLoaded: false
  property bool pinsLoaded: false
  property var pendingEntries: []
  property var persistableEntry: null
  property string expectingPersistedKey: ""
  property bool textWatcherEmpty: false
  property bool imageWatcherEmpty: false
  property int historyLimit: 500

  readonly property string stateDir: Quickshell.env("OPRO_STATE_DIR") || ((Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy")
  readonly property string historyPath: stateDir + "/clipboard-history.json"
  readonly property string pinsPath: stateDir + "/opro-clipboard-pins.json"
  readonly property string imageDir: stateDir + "/clipboard-images"
  readonly property string pluginDir: (manifest && manifest._dir)
    ? String(manifest._dir)
    : Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property string omarchyCaptureScript: root.omarchyPath + "/shell/plugins/clipboard/capture.sh"
  readonly property string omarchyPersistScript: root.omarchyPath + "/shell/plugins/clipboard/persist.sh"
  readonly property string omarchySweepScript: root.omarchyPath + "/shell/plugins/clipboard/sweep.sh"
  property string captureScript: pluginDir + "/capture.sh"
  property string persistScript: pluginDir + "/persist.sh"
  property string sweepScript: pluginDir + "/sweep.sh"
  readonly property string bundledPasteScript: pluginDir + "/paste.sh"
  property bool usingOmarchyScripts: false

  function open(payloadJson) {
    clipCard.resetState()
    root.opened = true
    Qt.callLater(function() { clipCard.focusSearch() })
  }

  function close() {
    root.opened = false
  }

  function toggle() {
    if (root.opened) close()
    else open("{}")
  }

  function pruneRemovedImages(previousHistory, nextHistory) {
    var removed = Model.removedImageEntries(previousHistory, nextHistory, root.imageDir)
    if (removed.length === 0) return

    var args = []
    for (var i = 0; i < removed.length; i++) {
      args.push(removed[i].path, removed[i].inode)
    }

    Quickshell.execDetached([
      "bash", "-c",
      "dir=$1; shift\n" +
      "[[ -d $dir ]] || exit 0\n" +
      "(\n" +
      "  flock 9 || exit 0\n" +
      "  while (( $# >= 2 )); do\n" +
      "    path=$1; expected_inode=$2; shift 2\n" +
      "    [[ -f $path && ! -L $path ]] || continue\n" +
      "    if [[ -n $expected_inode && $(stat -c '%i' -- \"$path\" 2>/dev/null) == \"$expected_inode\" ]]; then\n" +
      "      rm -f -- \"$path\"\n" +
      "    fi\n" +
      "  done\n" +
      ") 9>\"$dir/.lock\"\n",
      "omarchy-clipboard-prune",
      root.imageDir
    ].concat(args))
  }

  function loadHistory(raw) {
    if (root.historyLoaded) return
    root.historyLoaded = true

    var loaded = Model.parseHistory(raw)
    var pending = root.pendingEntries
    root.pendingEntries = []

    var next = loaded
    for (var i = 0; i < pending.length; i++) {
      next = Model.addEntry(next, pending[i], root.historyLimit)
    }

    root.history = next
    if (pending.length > 0) {
      root.pruneRemovedImages(loaded, next)
      root.saveHistory()
    }
  }

  function saveHistory() {
    if (!root.historyLoaded) return
    historyFile.setText(JSON.stringify(root.history.slice(0, root.historyLimit), null, 2) + "\n")
  }

  function loadPins(raw) {
    if (root.pinsLoaded) return
    root.pinsLoaded = true
    try {
      var parsed = JSON.parse(String(raw || "{}") || "{}")
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
        root.pinnedMap = parsed
      }
    } catch (e) {
      root.pinnedMap = ({})
    }
  }

  function savePins() {
    if (!root.pinsLoaded) return
    pinsFile.setText(JSON.stringify(root.pinnedMap, null, 2) + "\n")
  }

  function addClipboardEntry(entry) {
    var normalized = Model.normalizeEntry(entry)
    if (!normalized) return

    if (!root.historyLoaded) {
      root.pendingEntries = root.pendingEntries.concat([normalized])
      return
    }

    var previous = root.history
    var next = Model.addEntry(previous, normalized, root.historyLimit)
    root.history = next
    root.pruneRemovedImages(previous, next)
    root.saveHistory()
  }

  function inHistory(key) {
    return root.history.some(function(entry) { return Model.entryKey(entry) === key })
  }

  function persistEntry(entry) {
    var isText = entry.type === "text"
    root.expectingPersistedKey = Model.entryKey(entry)
    persistProc.payload = isText ? JSON.stringify(entry.text) : ""
    persistProc.stdinEnabled = isText
    persistProc.command = isText ? [root.persistScript, "text"] : [root.persistScript, "image", entry.mime, entry.path]
    persistProc.running = true
  }

  function handleWatcherEmpty(source) {
    if (source === "text") root.textWatcherEmpty = true
    else if (source === "image") root.imageWatcherEmpty = true
    else return

    if ((textWatchProc.running && !root.textWatcherEmpty) ||
        (imageWatchProc.running && !root.imageWatcherEmpty)) {
      return
    }

    root.textWatcherEmpty = false
    root.imageWatcherEmpty = false

    var entry = root.persistableEntry
    root.persistableEntry = null
    if (entry && !persistProc.running && root.inHistory(Model.entryKey(entry))) {
      root.persistEntry(entry)
    }
  }

  function addClipboardJson(line) {
    var raw = String(line || "").trim()
    if (!raw) return

    var parsed
    try { parsed = JSON.parse(raw) } catch (e) { return }
    if (!parsed || typeof parsed !== "object") return

    if (parsed.type === "empty") {
      root.handleWatcherEmpty(parsed.source)
      return
    }

    var normalized = Model.normalizeEntry(parsed)
    if (!normalized) {
      root.persistableEntry = null
      return
    }

    var key = Model.entryKey(normalized)
    if (normalized.type === "text") root.textWatcherEmpty = false
    else if (normalized.type === "image") root.imageWatcherEmpty = false

    var isPersistedEcho = key === root.expectingPersistedKey
    root.expectingPersistedKey = ""

    if (!isPersistedEcho) {
      root.persistableEntry = normalized
    } else if (!root.inHistory(key)) {
      root.pruneRemovedImages([normalized], root.history)
      return
    }

    root.addClipboardEntry(normalized)
  }

  function pasteRow(row) {
    if (!row) return
    root.close()
    if (root.usingOmarchyScripts) {
      if (row.type === "image") {
        Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-clipboard-paste-file", row.mime, row.path])
      } else if (row.fullText) {
        Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-clipboard-paste-text", "--shift-insert", "--history-index", String(row.historyIndex)])
      }
      return
    }
    if (row.type === "image") {
      Quickshell.execDetached([root.bundledPasteScript, "image", row.mime, row.path])
    } else if (row.fullText) {
      Quickshell.execDetached([root.bundledPasteScript, "text", "--history-index", String(row.historyIndex)])
    }
  }

  function copyRow(row) {
    if (!row) return
    root.close()
    if (root.usingOmarchyScripts) {
      if (row.type === "image") {
        Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-clipboard-paste-file", "--copy-only", row.mime, row.path])
      } else if (row.fullText) {
        Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-clipboard-paste-text", "--copy-only", "--history-index", String(row.historyIndex)])
      }
      return
    }
    if (row.type === "image") {
      Quickshell.execDetached([root.bundledPasteScript, "--copy-only", "image", row.mime, row.path])
    } else if (row.fullText) {
      Quickshell.execDetached([root.bundledPasteScript, "--copy-only", "text", "--history-index", String(row.historyIndex)])
    }
  }

  function openRow(row) {
    if (!row) return
    root.close()
    if (row.kind === "link" && row.path) {
      Util.execArgv(["xdg-open", row.path])
    } else if (root.usingOmarchyScripts) {
      Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-clipboard-open", "--history-index", String(row.historyIndex)])
    } else if (row.type === "image" && row.path) {
      Util.execArgv(["xdg-open", row.path])
    } else {
      Quickshell.execDetached([root.bundledPasteScript, "--copy-only", "text", "--history-index", String(row.historyIndex)])
    }
  }

  function togglePinRow(row) {
    if (!row || !row.key) return
    var next = Object.assign({}, root.pinnedMap)
    if (next[row.key]) delete next[row.key]
    else next[row.key] = true
    root.pinnedMap = next
    root.savePins()
  }

  function deleteRow(row) {
    if (!row) return
    var prev = root.history
    var next = Model.removeEntryAt(prev, row.historyIndex)
    root.history = next
    root.pruneRemovedImages(prev, next)
    root.saveHistory()
    if (row.key && root.pinnedMap[row.key]) {
      var nextPins = Object.assign({}, root.pinnedMap)
      delete nextPins[row.key]
      root.pinnedMap = nextPins
      root.savePins()
    }
  }

  function clearUnpinnedItems() {
    var prev = root.history
    var next = Model.clearUnpinned(prev, root.pinnedMap)
    root.history = next
    root.pruneRemovedImages(prev, next)
    root.saveHistory()
  }

  FileView {
    id: historyFile
    path: root.historyReady ? root.historyPath : ""
    atomicWrites: true
    printErrors: false
    onLoaded: if (root.historyReady) root.loadHistory(text())
    onLoadFailed: if (root.historyReady) root.loadHistory("[]")
  }

  FileView {
    id: pinsFile
    path: root.historyReady ? root.pinsPath : ""
    atomicWrites: true
    printErrors: false
    onLoaded: if (root.historyReady) root.loadPins(text())
    onLoadFailed: if (root.historyReady) root.loadPins("{}")
  }

  Process {
    id: initProc
    command: ["bash", "-c",
      "umask 077\n" +
      "file=$1; dir=$2; om_cap=$3; st_sweep=$4; pins=$5; om_sweep=$6\n" +
      "mkdir -p -- \"$(dirname -- \"$file\")\" || true\n" +
      "for target in \"$file\" \"$pins\"; do\n" +
      "  if [[ -L $target ]]; then rm -f -- \"$target\"; fi\n" +
      "done\n" +
      "had_history=0\n" +
      "if [[ -f $file ]]; then chmod 600 -- \"$file\"; had_history=1; elif [[ ! -e $file ]]; then printf '[]\\n' >\"$file\"; fi\n" +
      "if [[ -f $pins ]]; then chmod 600 -- \"$pins\"; elif [[ ! -e $pins ]]; then printf '{}\\n' >\"$pins\"; fi\n" +
      "pkill -f 'wl-paste .*--watch .*/(shell/plugins/clipboard|opro\\.clipboard)/capture\\.sh' || true\n" +
      "if [[ -x $om_cap && -x $om_sweep ]]; then\n" +
      "  sweep=$om_sweep; mode=omarchy\n" +
      "else\n" +
      "  sweep=$st_sweep; mode=standalone\n" +
      "fi\n" +
      "if (( had_history )) && [[ -d $dir && -x $sweep ]]; then \"$sweep\" \"$file\" \"$dir\" || true; fi\n" +
      "printf '%s\\n' \"$mode\"\n",
      "omarchy-clipboard-init", root.historyPath, root.imageDir, root.omarchyCaptureScript, root.pluginDir + "/sweep.sh", root.pinsPath, root.omarchySweepScript]
    stdout: StdioCollector {
      id: initOut
      waitForEnd: true
    }
    onExited: {
      const mode = String(initOut.text || "").trim()
      if (mode === "omarchy") {
        root.usingOmarchyScripts = true
        root.captureScript = root.omarchyCaptureScript
        root.persistScript = root.omarchyPersistScript
        root.sweepScript = root.omarchySweepScript
      } else {
        root.usingOmarchyScripts = false
        root.captureScript = root.pluginDir + "/capture.sh"
        root.persistScript = root.pluginDir + "/persist.sh"
        root.sweepScript = root.pluginDir + "/sweep.sh"
      }
      root.historyReady = true
      currentProc.running = true
      textWatchProc.running = true
      imageWatchProc.running = true
    }
  }

  Process {
    id: currentProc
    command: [root.captureScript]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.addClipboardJson(text)
    }
  }

  Process {
    id: textWatchProc
    command: ["setpriv", "--pdeathsig", "TERM", "wl-paste", "--type", "text", "--watch", root.captureScript, "text"]
    onExited: {
      root.textWatcherEmpty = false
      watchRestartTimer.restart()
    }
    stdout: SplitParser {
      onRead: function(data) { root.addClipboardJson(data) }
    }
  }

  Process {
    id: imageWatchProc
    command: ["setpriv", "--pdeathsig", "TERM", "wl-paste", "--type", "image/png", "--watch", root.captureScript, "image/png"]
    onExited: {
      root.imageWatcherEmpty = false
      watchRestartTimer.restart()
    }
    stdout: SplitParser {
      onRead: function(data) { root.addClipboardJson(data) }
    }
  }

  Process {
    id: persistProc
    property string payload: ""
    onStarted: {
      if (stdinEnabled) {
        write(payload)
        payload = ""
        stdinEnabled = false
      }
    }
    onExited: function(exitCode) { if (exitCode !== 0) root.expectingPersistedKey = "" }
  }

  Timer {
    id: watchRestartTimer
    interval: 1000
    repeat: false
    onTriggered: {
      if (!textWatchProc.running) textWatchProc.running = true
      if (!imageWatchProc.running) imageWatchProc.running = true
    }
  }

  Component.onCompleted: initProc.running = true

  ShellIpc {
    target: "clipboard"
    function toggle(): string { root.toggle(); return "ok" }
    function open(payloadJson: string): string { root.open(payloadJson); return "ok" }
    function close(): string { root.close(); return "ok" }
    function state(): string { return root.opened ? "open" : "closed" }
    function ping(): string { return "ok" }
  }

  OverlayWindow {
    id: overlay
    shown: root.opened
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "omarchy-clipboard"

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0.03, 0.05, 0.10, 0.48)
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

    ClipboardCard {
      id: clipCard
      anchors.centerIn: parent
      historyItems: root.history
      pinnedMap: root.pinnedMap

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

      onPasteRequested: function(row) { root.pasteRow(row) }
      onCopyRequested: function(row) { root.copyRow(row) }
      onTogglePinRequested: function(row) { root.togglePinRow(row) }
      onOpenRequested: function(row) { root.openRow(row) }
      onDeleteRequested: function(row) { root.deleteRow(row) }
      onClearUnpinnedRequested: root.clearUnpinnedItems()
      onCloseRequested: root.close()
    }
  }
}
