function splitKeys(shortcut) {
  var raw = String(shortcut || "").trim()
  if (!raw) return []
  return raw.split(/\s*\+\s*/).filter(function(k) { return k.length > 0 })
}

function getShortcuts(preset) {
  var mode = String(preset || "hybrid").toLowerCase().trim()
  if (mode !== "hybrid" && mode !== "macos" && mode !== "windows") mode = "hybrid"

  var items = [
    // Essentials
    { id: "sc:launcher", cat: "essentials", keys: "Super + Space", titleKey: "sc.launcher", subKey: "sc.launcherSub", argv: ["omarchy-shell", "shell", "toggle", "opro.launcher"] },
    { id: "sc:menu", cat: "essentials", keys: "Super + Alt + Space", titleKey: "sc.menu", subKey: "sc.menuSub", argv: ["omarchy-shell", "shell", "toggle", "opro.launcher"] },
    { id: "sc:settings", cat: "essentials", keys: mode === "macos" ? "Super + ," : "Super + I", titleKey: "sc.settings", subKey: "sc.settingsSub", argv: ["opro-settings"] },
    { id: "sc:drawer", cat: "essentials", keys: "Super + N", titleKey: "sc.drawer", subKey: "sc.drawerSub", argv: ["omarchy-shell", "shell", "toggle", "opro.drawer"] },
    { id: "sc:clipboard", cat: "essentials", keys: "Super + Shift + V", titleKey: "sc.clipboard", subKey: "sc.clipboardSub", argv: ["omarchy-shell", "shell", "toggle", "opro.clipboard"] },
    { id: "sc:emojis", cat: "essentials", keys: "Super + .", titleKey: "sc.emojis", subKey: "sc.emojisSub", argv: ["omarchy-shell", "shell", "toggle", "opro.emojis"] },
    { id: "sc:terminal", cat: "essentials", keys: "Super + Return", titleKey: "sc.terminal", subKey: "sc.terminalSub", argv: ["omarchy-launch-terminal"] },
    { id: "sc:files", cat: "essentials", keys: "Super + E", titleKey: "sc.files", subKey: "sc.filesSub", argv: ["omarchy", "launch", "files"] },
    { id: "sc:lock", cat: "essentials", keys: "Super + L", titleKey: "sc.lock", subKey: "sc.lockSub", argv: ["omarchy-system-lock"] },
    { id: "sc:power", cat: "essentials", keys: "Super + Esc", titleKey: "sc.power", subKey: "sc.powerSub", argv: ["omarchy-shell", "shell", "toggle", "opro.power"] },

    // Windows & Snap
    { id: "sc:switcher", cat: "windows", keys: "Alt + Tab", titleKey: "sc.switcher", subKey: "sc.switcherSub", argv: ["omarchy-shell", "switcher", "next"] },
    { id: "sc:snap", cat: "windows", keys: "Super + Z", titleKey: "sc.snap", subKey: "sc.snapSub", argv: ["omarchy-shell", "shell", "toggle", "opro.snap"] },
    { id: "sc:closeWin", cat: "windows", keys: "Super + W", titleKey: "sc.closeWin", subKey: "sc.closeWinSub", argv: [] },
    { id: "sc:minimize", cat: "windows", keys: "Super + M", titleKey: "sc.minimize", subKey: "sc.minimizeSub", argv: [] },
    { id: "sc:max", cat: "windows", keys: mode === "windows" ? "Super + Up" : "Super + F", titleKey: "sc.maximize", subKey: "sc.maximizeSub", argv: [] },
    { id: "sc:float", cat: "windows", keys: "Super + T", titleKey: "sc.floatTile", subKey: "sc.floatTileSub", argv: [] },

    // Workspaces
    { id: "sc:overview", cat: "workspaces", keys: "Super + Tab", titleKey: "sc.overview", subKey: "sc.overviewSub", argv: ["omarchy-shell", "shell", "toggle", "opro.overview"] },
    { id: "sc:wsNums", cat: "workspaces", keys: "Super + 1-9", titleKey: "sc.wsJump", subKey: "sc.wsJumpSub", argv: [] },
    { id: "sc:wsMove", cat: "workspaces", keys: "Super + Shift + 1-9", titleKey: "sc.wsMove", subKey: "sc.wsMoveSub", argv: [] },
    { id: "sc:wsLayout", cat: "workspaces", keys: "Super + Alt + L", titleKey: "sc.wsLayout", subKey: "sc.wsLayoutSub", argv: ["omarchy-hyprland-workspace-layout-toggle"] },

    // Capture & Appearance
    { id: "sc:capture", cat: "capture", keys: mode === "macos" ? "Super + Shift + 5" : "Super + Shift + S", titleKey: "sc.capture", subKey: "sc.captureSub", argv: ["omarchy-shell", "shell", "toggle", "opro.capture"] },
    { id: "sc:themes", cat: "capture", keys: "Super + Ctrl + T", titleKey: "sc.themes", subKey: "sc.themesSub", argv: ["omarchy-shell", "shell", "summon", "opro.image-picker", "{\"source\":\"themes\"}"] },
    { id: "sc:wallpapers", cat: "capture", keys: "Super + Ctrl + Space", titleKey: "sc.wallpapers", subKey: "sc.wallpapersSub", argv: ["omarchy-shell", "shell", "summon", "opro.image-picker", "{\"source\":\"backgrounds\"}"] },
    { id: "sc:shortcuts", cat: "capture", keys: "Super + /", titleKey: "sc.shortcuts", subKey: "sc.shortcutsSub", argv: [] },

    // Opro Suite Apps
    { id: "sc:monitor", cat: "suite", keys: "Ctrl + Shift + Esc", titleKey: "sc.monitor", subKey: "sc.monitorSub", argv: ["opro-monitor"] },
    { id: "sc:store", cat: "suite", keys: "Opro Store", titleKey: "sc.store", subKey: "sc.storeSub", argv: ["opro-store"] },
    { id: "sc:devices", cat: "suite", keys: "Opro Devices", titleKey: "sc.devices", subKey: "sc.devicesSub", argv: ["opro-devices"] },
    { id: "sc:backup", cat: "suite", keys: "Opro Backup", titleKey: "sc.backup", subKey: "sc.backupSub", argv: ["opro-backup"] },
    { id: "sc:network", cat: "suite", keys: "Opro Network", titleKey: "sc.network", subKey: "sc.networkSub", argv: ["opro-network"] },
    { id: "sc:disks", cat: "suite", keys: "Opro Disks", titleKey: "sc.disks", subKey: "sc.disksSub", argv: ["opro-disks"] },
    { id: "sc:audio", cat: "suite", keys: "Opro Audio", titleKey: "sc.audio", subKey: "sc.audioSub", argv: ["opro-audio"] }
  ]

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
  var counts = { all: 0, essentials: 0, windows: 0, workspaces: 0, capture: 0, suite: 0 }
  var out = []

  for (var i = 0; i < list.length; i++) {
    var it = list[i]
    if (!it) continue
    var title = String(t(it.titleKey) || "")
    var sub = String(t(it.subKey) || "")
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
    getShortcuts: getShortcuts,
    filterShortcuts: filterShortcuts
  }
}
