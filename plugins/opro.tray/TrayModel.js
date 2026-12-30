// Pure JS model for opro.tray — ES5-compatible for QJSEngine and Node.

function sanitizeText(val, maxLen) {
  var lim = (typeof maxLen === "number" && maxLen > 0) ? maxLen : 120
  var s = String(val === undefined || val === null ? "" : val)
  s = s.replace(/[<>]/g, "").replace(/[\r\n\t]+/g, " ").trim()
  if (s.length > lim) s = s.slice(0, lim)
  return s
}

function isSymbolicIcon(icon) {
  var name = String(icon || "").split("?")[0].trim()
  return name.length >= 9 && name.slice(-9) === "-symbolic"
}

function trayTooltip(item) {
  if (!item || typeof item !== "object") return ""
  var raw = item.tooltipTitle || item.title || item.id || ""
  return sanitizeText(raw, 100)
}

function filterItems(items, hiddenIds) {
  var list = items || []
  var hidden = Array.isArray(hiddenIds) ? hiddenIds : []
  var out = []
  var cap = 24
  for (var i = 0; i < list.length && out.length < cap; i++) {
    var it = list[i]
    if (!it) continue
    // Status.Passive === 0 in Quickshell.Services.SystemTray
    if (it.status === 0 || String(it.status || "").toLowerCase() === "passive") continue
    var iid = String(it.id || "")
    if (iid && hidden.indexOf(iid) !== -1) continue
    out.push(it)
  }
  return out
}

function fallbackGlyph(item) {
  var hay = (String((item && item.id) || "") + " " + String((item && item.title) || "")).toLowerCase()
  if (/network|wifi|nm-applet|vpn|tailscale/.test(hay)) return "\u{F05A9}"
  if (/audio|volume|pipewire|pulse|sound|mic/.test(hay)) return "\u{F057E}"
  if (/blue|bt/.test(hay)) return "\u{F00AF}"
  if (/term|ssh|console|kitty|ghostty/.test(hay)) return "\u{F018D}"
  if (/discord|slack|telegram|chat|signal/.test(hay)) return "\u{F02DC}"
  return "\u{F0438}"
}

if (typeof module !== "undefined") {
  module.exports = {
    sanitizeText: sanitizeText,
    isSymbolicIcon: isSymbolicIcon,
    trayTooltip: trayTooltip,
    filterItems: filterItems,
    fallbackGlyph: fallbackGlyph
  }
}
