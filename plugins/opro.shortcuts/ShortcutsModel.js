function splitKeys(shortcut) {
  var raw = String(shortcut || "").trim()
  if (!raw) return []
  return raw.split(/\s*\+\s*/).map(function(key) { return key.trim() }).filter(function(key) { return key.length > 0 })
}

function parseCustomShortcuts(raw) {
  var obj = raw
  if (typeof raw === "string") {
    try {
      obj = JSON.parse(raw)
    } catch (e) {
      return []
    }
  }
  if (!obj || !Array.isArray(obj.customShortcuts)) return []
  var out = []
  for (var i = 0; i < obj.customShortcuts.length && out.length < 64; i++) {
    var item = obj.customShortcuts[i]
    if (!item || typeof item !== "object") continue
    var keys = String(item.keys || "").replace(/[\r\n\t<>]/g, " ").trim().slice(0, 100)
    var command = String(item.command || "").replace(/[\r\n\t<>]/g, " ").trim().slice(0, 180)
    var label = String(item.label || keys).replace(/[\r\n\t<>]/g, " ").trim().slice(0, 80)
    if (!keys || !command) continue
    out.push({ id: String(item.id || i).slice(0, 80), keys: keys, command: command, label: label || keys })
  }
  return out
}

function getShortcuts(preset, customShortcuts) {
  var mode = String(preset || "hybrid").toLowerCase().trim()
  if (mode !== "hybrid" && mode !== "macos" && mode !== "windows") mode = "hybrid"

  var items = [
    { id: "sc:launcher", cat: "essentials", keys: "Super + Space", titleKey: "sc.launcher", subKey: "sc.launcherSub", argv: ["opro-shell-ipc", "shell", "toggle", "opro.launcher"] },
    { id: "sc:terminal", cat: "essentials", keys: "Super + Return", titleKey: "sc.terminal", subKey: "sc.terminalSub", argv: ["opro-exec", "terminal"] },
    { id: "sc:files", cat: "essentials", keys: "Super + E", titleKey: "sc.files", subKey: "sc.filesSub", argv: ["opro-exec", "files"] },
    { id: "sc:browser", cat: "essentials", keys: "Super + Shift + B", titleKey: "sc.browser", subKey: "sc.browserSub", argv: ["opro-exec", "browser"] },
    { id: "sc:privateBrowser", cat: "essentials", keys: "Super + Shift + Alt + B", titleKey: "sc.privateBrowser", subKey: "sc.privateBrowserSub", argv: ["opro-exec", "browser", "--private"] },
    { id: "sc:settings", cat: "essentials", keys: mode === "macos" ? "Super + ," : "Super + I", titleKey: "sc.settings", subKey: "sc.settingsSub", argv: ["opro-settings"] },
    { id: "sc:lock", cat: "essentials", keys: "Super + L", titleKey: "sc.lock", subKey: "sc.lockSub", argv: ["opro-exec", "lock"] },
    { id: "sc:power", cat: "essentials", keys: "Super + Esc", titleKey: "sc.power", subKey: "sc.powerSub", argv: ["opro-shell-ipc", "shell", "toggle", "opro.power"] },
    { id: "sc:volumeUp", cat: "essentials", keys: "Volume Up", titleKey: "sc.volumeUp", subKey: "sc.volumeUpSub", argv: ["opro-exec", "osd-volume", "up"] },
    { id: "sc:volumeDown", cat: "essentials", keys: "Volume Down", titleKey: "sc.volumeDown", subKey: "sc.volumeDownSub", argv: ["opro-exec", "osd-volume", "down"] },
    { id: "sc:volumeMute", cat: "essentials", keys: "Mute", titleKey: "sc.volumeMute", subKey: "sc.volumeMuteSub", argv: ["opro-exec", "osd-volume", "mute"] },
    { id: "sc:micMute", cat: "essentials", keys: "Microphone Mute", titleKey: "sc.micMute", subKey: "sc.micMuteSub", argv: ["opro-exec", "osd-volume", "mic-mute"] },
    { id: "sc:brightnessUp", cat: "essentials", keys: "Brightness Up", titleKey: "sc.brightnessUp", subKey: "sc.brightnessUpSub", argv: ["opro-exec", "osd-brightness", "up"] },
    { id: "sc:brightnessDown", cat: "essentials", keys: "Brightness Down", titleKey: "sc.brightnessDown", subKey: "sc.brightnessDownSub", argv: ["opro-exec", "osd-brightness", "down"] },
    { id: "sc:drawer", cat: "essentials", keys: "Super + N", titleKey: "sc.drawer", subKey: "sc.drawerSub", argv: ["opro-shell-ipc", "shell", "toggle", "opro.drawer"] },
    { id: "sc:copy", cat: "essentials", keys: "Super + C", titleKey: "sc.copy", subKey: "sc.copySub", argv: [] },
    { id: "sc:paste", cat: "essentials", keys: "Super + V", titleKey: "sc.paste", subKey: "sc.pasteSub", argv: [] },
    { id: "sc:clipboard", cat: "essentials", keys: "Super + Shift + V", titleKey: "sc.clipboard", subKey: "sc.clipboardSub", argv: ["opro-shell-ipc", "shell", "toggle", "opro.clipboard"] },
    { id: "sc:emojis", cat: "essentials", keys: "Super + .", titleKey: "sc.emojis", subKey: "sc.emojisSub", argv: ["opro-shell-ipc", "shell", "toggle", "opro.emojis"] },

    { id: "sc:switcher", cat: "windows", keys: "Alt + Tab", titleKey: "sc.switcher", subKey: "sc.switcherSub", argv: ["opro-shell-ipc", "switcher", "next"] },
    { id: "sc:switcherPrevious", cat: "windows", keys: "Alt + Shift + Tab", titleKey: "sc.switcherPrevious", subKey: "sc.switcherPreviousSub", argv: [] },
    { id: "sc:snap", cat: "windows", keys: "Super + Z", titleKey: "sc.snap", subKey: "sc.snapSub", argv: ["opro-shell-ipc", "shell", "toggle", "opro.snap"] },
    { id: "sc:closeWin", cat: "windows", keys: "Super + Q", titleKey: "sc.closeWin", subKey: "sc.closeWinSub", argv: [] },
    { id: "sc:fullscreen", cat: "windows", keys: "Super + F", titleKey: "sc.fullscreen", subKey: "sc.fullscreenSub", argv: [] },
    { id: "sc:max", cat: "windows", keys: mode === "windows" ? "Super + Up" : "Super + Alt + F", titleKey: "sc.maximize", subKey: "sc.maximizeSub", argv: [] },
    { id: "sc:minimize", cat: "windows", keys: "Super + M", titleKey: "sc.minimize", subKey: "sc.minimizeSub", argv: [] },
    { id: "sc:float", cat: "windows", keys: "Super + T", titleKey: "sc.floatTile", subKey: "sc.floatTileSub", argv: [] },
    { id: "sc:split", cat: "windows", keys: "Super + J", titleKey: "sc.split", subKey: "sc.splitSub", argv: [] },
    { id: "sc:swap", cat: "windows", keys: "Super + Shift + ←/→/↑/↓", titleKey: "sc.swap", subKey: "sc.swapSub", argv: [] },

    { id: "sc:overview", cat: "workspaces", keys: "Super + Tab", titleKey: "sc.overview", subKey: "sc.overviewSub", argv: ["opro-shell-ipc", "shell", "toggle", "opro.overview"] },
    { id: "sc:wsNums", cat: "workspaces", keys: "Super + 1–0", titleKey: "sc.wsJump", subKey: "sc.wsJumpSub", argv: [] },
    { id: "sc:wsMove", cat: "workspaces", keys: "Super + Shift + 1–0", titleKey: "sc.wsMove", subKey: "sc.wsMoveSub", argv: [] },
    { id: "sc:wsMoveStay", cat: "workspaces", keys: "Super + Shift + Alt + 1–0", titleKey: "sc.wsMoveStay", subKey: "sc.wsMoveStaySub", argv: [] },
    { id: "sc:wsLayout", cat: "workspaces", keys: "Super + Alt + L", titleKey: "sc.wsLayout", subKey: "sc.wsLayoutSub", argv: ["opro-exec", "layout-toggle"] },
    { id: "sc:scratchpad", cat: "workspaces", keys: "Super + S", titleKey: "sc.scratchpad", subKey: "sc.scratchpadSub", argv: [] },
    { id: "sc:scratchpadMove", cat: "workspaces", keys: "Super + Alt + S", titleKey: "sc.scratchpadMove", subKey: "sc.scratchpadMoveSub", argv: [] },
    { id: "sc:quake", cat: "workspaces", keys: "Super + `", titleKey: "sc.quake", subKey: "sc.quakeSub", argv: [] },
    { id: "sc:quakeMove", cat: "workspaces", keys: "Super + Shift + `", titleKey: "sc.quakeMove", subKey: "sc.quakeMoveSub", argv: [] },

    { id: "sc:capture", cat: "capture", keys: "Super + Shift + S", titleKey: "sc.capture", subKey: "sc.captureSub", argv: ["opro-shell-ipc", "shell", "toggle", "opro.capture"] },
    { id: "sc:themes", cat: "capture", keys: "Super + Ctrl + T", titleKey: "sc.themes", subKey: "sc.themesSub", argv: ["opro-shell-ipc", "shell", "summon", "opro.image-picker", "{\"source\":\"themes\"}"] },
    { id: "sc:wallpapers", cat: "capture", keys: "Super + Ctrl + Space", titleKey: "sc.wallpapers", subKey: "sc.wallpapersSub", argv: ["opro-shell-ipc", "shell", "summon", "opro.image-picker", "{\"source\":\"backgrounds\"}"] },
    { id: "sc:screenshotRegion", cat: "capture", keys: "Shift + Print", titleKey: "sc.screenshotRegion", subKey: "sc.screenshotRegionSub", argv: ["opro-exec", "capture", "region"] },
    { id: "sc:screenshotWindow", cat: "capture", keys: "Ctrl + Print", titleKey: "sc.screenshotWindow", subKey: "sc.screenshotWindowSub", argv: ["opro-exec", "capture", "window"] },
    { id: "sc:screenshot", cat: "capture", keys: "Print", titleKey: "sc.screenshot", subKey: "sc.screenshotSub", argv: ["opro-exec", "capture", "fullscreen"] },
    { id: "sc:record", cat: "capture", keys: "4", inStudio: true, titleKey: "sc.record", subKey: "sc.recordSub", argv: ["opro-exec", "capture", "record"] },
    { id: "sc:ocr", cat: "capture", keys: "5", inStudio: true, titleKey: "sc.ocr", subKey: "sc.ocrSub", argv: ["opro-exec", "capture", "ocr"] },
    { id: "sc:qr", cat: "capture", keys: "6", inStudio: true, titleKey: "sc.qr", subKey: "sc.qrSub", argv: ["opro-exec", "capture", "qr"] },
    { id: "sc:colorPicker", cat: "capture", keys: "7", inStudio: true, titleKey: "sc.colorPicker", subKey: "sc.colorPickerSub", argv: ["bash", "-c", "pkill hyprpicker || hyprpicker -a"] },
    { id: "sc:shortcuts", cat: "capture", keys: "Super + K", titleKey: "sc.shortcuts", subKey: "sc.shortcutsSub", argv: [] },
    { id: "sc:transparency", cat: "capture", keys: "Super + Backspace", titleKey: "sc.transparency", subKey: "sc.transparencySub", argv: [] },
    { id: "sc:gaps", cat: "capture", keys: "Super + Shift + Backspace", titleKey: "sc.gaps", subKey: "sc.gapsSub", argv: [] },
    { id: "sc:squareAspect", cat: "capture", keys: "Super + Ctrl + Backspace", titleKey: "sc.squareAspect", subKey: "sc.squareAspectSub", argv: [] },
    { id: "sc:inputMethod", cat: "capture", keys: "Super + Alt + I", titleKey: "sc.inputMethod", subKey: "sc.inputMethodSub", argv: [] },
    { id: "sc:inputMethodPrevious", cat: "capture", keys: "Super + Alt + Shift + I", titleKey: "sc.inputMethodPrevious", subKey: "sc.inputMethodPreviousSub", argv: [] },
    { id: "sc:dismissNotifications", cat: "capture", keys: "Super + Shift + ,", titleKey: "sc.dismissNotifications", subKey: "sc.dismissNotificationsSub", argv: [] },
    { id: "sc:toggleDnd", cat: "capture", keys: "Super + Ctrl + Alt + ,", titleKey: "sc.toggleDnd", subKey: "sc.toggleDndSub", argv: [] },

    { id: "sc:monitor", cat: "suite", keys: "Ctrl + Shift + Esc", titleKey: "sc.monitor", subKey: "sc.monitorSub", argv: ["opro-monitor"] },
    { id: "sc:audio", cat: "suite", keys: "Super + Ctrl + A", titleKey: "sc.audio", subKey: "sc.audioSub", argv: ["opro-audio"] },
    { id: "sc:bluetooth", cat: "suite", keys: "Super + Ctrl + B", titleKey: "sc.bluetooth", subKey: "sc.bluetoothSub", argv: ["opro-devices", "--bluetooth"] },
    { id: "sc:displays", cat: "suite", keys: "Super + Ctrl + D", titleKey: "sc.displays", subKey: "sc.displaysSub", argv: ["opro-settings", "--displays"] },
    { id: "sc:network", cat: "suite", keys: "Super + Ctrl + N", titleKey: "sc.network", subKey: "sc.networkSub", argv: ["opro-network"] },
    { id: "sc:devices", cat: "suite", keys: "Super + Ctrl + H", titleKey: "sc.devices", subKey: "sc.devicesSub", argv: ["opro-devices"] }
  ]

  var custom = Array.isArray(customShortcuts) ? customShortcuts : []
  for (var c = 0; c < custom.length; c++) {
    var shortcut = custom[c]
    if (!shortcut || !String(shortcut.keys || "").trim()) continue
    items.push({
      id: "custom:" + String(shortcut.id || c),
      cat: "custom",
      keys: String(shortcut.keys),
      title: String(shortcut.label || shortcut.keys),
      subtitle: String(shortcut.command || ""),
      argv: []
    })
  }

  for (var i = 0; i < items.length; i++) {
    items[i].keyList = splitKeys(items[i].keys)
  }
  return items
}

function filterShortcuts(items, category, query, trFn) {
  var list = Array.isArray(items) ? items : []
  var cat = String(category || "all")
  var needle = String(query || "").trim().toLowerCase()
  var t = typeof trFn === "function" ? trFn : function(k) { return k }
  var counts = { all: 0, essentials: 0, windows: 0, workspaces: 0, capture: 0, suite: 0, custom: 0 }
  var out = []

  for (var i = 0; i < list.length; i++) {
    var it = list[i]
    if (!it) continue
    var title = String(it.title || t(it.titleKey) || "")
    var sub = String(it.subtitle || t(it.subKey) || "")
    var hay = (title + " " + sub + " " + String(it.keys || "") + " " + String(it.cat || "")).toLowerCase()
    if (needle && hay.indexOf(needle) === -1) continue

    counts.all += 1
    if (counts[it.cat] !== undefined) counts[it.cat] += 1
    if (cat === "all" || it.cat === cat) {
      out.push({
        id: it.id,
        cat: it.cat,
        keys: it.keys,
        keyList: it.keyList || splitKeys(it.keys),
        title: title,
        subtitle: sub,
        argv: it.argv || []
      })
    }
  }

  return { items: out, counts: counts }
}

if (typeof module !== "undefined") {
  module.exports = {
    splitKeys: splitKeys,
    parseCustomShortcuts: parseCustomShortcuts,
    getShortcuts: getShortcuts,
    filterShortcuts: filterShortcuts
  }
}
