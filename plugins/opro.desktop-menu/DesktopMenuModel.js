function getMenuItems() {
  return [
    {
      type: "action",
      id: "wallpapers",
      icon: "\u{F02E9}",
      labelKey: "dm.wallpapers",
      shortcut: "Super+Ctrl+Space",
      urgent: false,
      argv: ["omarchy-shell", "shell", "summon", "omarchy.image-picker", "{\"source\":\"backgrounds\"}"]
    },
    {
      type: "action",
      id: "next-bg",
      icon: "\u{F04AD}",
      labelKey: "dm.nextBg",
      shortcut: "",
      urgent: false,
      argv: ["omarchy-theme-bg-next"]
    },
    {
      type: "action",
      id: "themes",
      icon: "\u{F03D8}",
      labelKey: "dm.themes",
      shortcut: "Super+Ctrl+T",
      urgent: false,
      argv: ["omarchy-shell", "shell", "summon", "omarchy.image-picker", "{\"source\":\"themes\"}"]
    },
    { type: "separator", id: "sep1" },
    {
      type: "action",
      id: "capture",
      icon: "\uF030",
      labelKey: "dm.capture",
      shortcut: "Super+Shift+S",
      urgent: false,
      argv: ["omarchy-shell", "shell", "toggle", "opro.capture"]
    },
    {
      type: "action",
      id: "terminal",
      icon: "\u{F018D}",
      labelKey: "dm.terminal",
      shortcut: "Super+Return",
      urgent: false,
      argv: ["omarchy-launch-terminal"]
    },
    {
      type: "action",
      id: "files",
      icon: "\u{F024B}",
      labelKey: "dm.files",
      shortcut: "Super+E",
      urgent: false,
      argv: ["omarchy", "launch", "files"]
    },
    { type: "separator", id: "sep2" },
    {
      type: "action",
      id: "displays",
      icon: "\u{F0379}",
      labelKey: "dm.displays",
      shortcut: "",
      urgent: false,
      argv: ["opro-settings", "--displays"]
    },
    {
      type: "action",
      id: "settings",
      icon: "\u{F0493}",
      labelKey: "dm.settings",
      shortcut: "Super+I",
      urgent: false,
      argv: ["opro-settings"]
    },
    {
      type: "action",
      id: "shortcuts",
      icon: "\u{F030C}",
      labelKey: "dm.shortcuts",
      shortcut: "Super+/",
      urgent: false,
      argv: ["omarchy-shell", "shell", "toggle", "opro.shortcuts"]
    },
    { type: "separator", id: "sep3" },
    {
      type: "action",
      id: "lock",
      icon: "\uF023",
      labelKey: "dm.lock",
      shortcut: "Super+L",
      urgent: true,
      argv: ["omarchy-system-lock"]
    }
  ]
}

function clampPosition(clickX, clickY, menuW, menuH, screenW, screenH, topReserve, bottomReserve, margin) {
  var m = (typeof margin === "number" && margin >= 0) ? margin : 14
  var topR = (typeof topReserve === "number" && topReserve >= 0) ? topReserve : 48
  var botR = (typeof bottomReserve === "number" && bottomReserve >= 0) ? bottomReserve : 54
  var sw = Math.max(menuW + m * 2, Number(screenW) || 1920)
  var sh = Math.max(menuH + topR + botR, Number(screenH) || 1080)
  var x = Math.max(m, Math.min(sw - menuW - m, Number(clickX) || 0))
  var y = Math.max(topR, Math.min(sh - menuH - botR, Number(clickY) || 0))
  return { x: Math.round(x), y: Math.round(y) }
}

function nextActionIndex(items, currentIndex, delta) {
  var list = Array.isArray(items) ? items : getMenuItems()
  var total = list.length
  if (total === 0) return 0
  var step = delta < 0 ? -1 : 1
  var idx = Number(currentIndex)
  if (isNaN(idx) || idx < 0 || idx >= total) idx = step > 0 ? -1 : 0
  for (var i = 0; i < total; i++) {
    idx = ((idx + step) % total + total) % total
    if (list[idx] && list[idx].type === "action") return idx
  }
  return 0
}

if (typeof module !== "undefined") {
  module.exports = {
    getMenuItems: getMenuItems,
    clampPosition: clampPosition,
    nextActionIndex: nextActionIndex
  }
}
