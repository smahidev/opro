// Pure JS model for opro.notifications — ES5-compatible for QJSEngine and Node.

function decodeEntities(str) {
  return String(str || "")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, "\"")
    .replace(/&#39;/g, "'")
    .replace(/&apos;/g, "'")
    .replace(/&amp;/g, "&")
}

function sanitizeText(val, maxLen) {
  var lim = (typeof maxLen === "number" && maxLen > 0) ? maxLen : 240
  var s = String(val === undefined || val === null ? "" : val)
  // Strip HTML tags safely before decoding entities, then strip angle brackets.
  s = s.replace(/<[^>]*>/g, " ")
  s = decodeEntities(s)
  s = s.replace(/[<>]/g, "").replace(/[\r\n\t]+/g, " ").replace(/\s{2,}/g, " ").trim()
  if (s.length > lim) s = s.slice(0, lim)
  return s
}

function urgencyLevel(raw) {
  var s = String(raw === undefined || raw === null ? "1" : raw).toLowerCase()
  if (s === "critical" || raw === 2) return 2
  if (s === "low" || raw === 0) return 0
  return 1
}

function timeoutMsFor(urgency, expireTimeout) {
  var u = urgencyLevel(urgency)
  if (u === 2) return 0
  var t = Number(expireTimeout)
  if (!isNaN(t) && t > 0) {
    // Freedesktop spec uses milliseconds; ignore -1 / 0
    return Math.max(2000, Math.min(15000, Math.round(t)))
  }
  return u === 0 ? 4000 : 5500
}

function iconGlyphFor(appName, urgency) {
  if (urgencyLevel(urgency) === 2) return "\u{F0028}"
  var hay = String(appName || "").toLowerCase()
  if (/mail|thunderbird|geary|outlook/.test(hay)) return "\u{F01EE}"
  if (/chat|slack|discord|telegram|signal|element|messages/.test(hay)) return "\u{F02DC}"
  if (/battery|power|upower/.test(hay)) return "\u{F0079}"
  if (/audio|volume|pipewire|pulse|spotify|media|music/.test(hay)) return "\u{F057E}"
  if (/download|update|store|pacman|flatpak|opro/.test(hay)) return "\u{F01DA}"
  if (/term|ghostty|kitty|alacritty|foot|ssh/.test(hay)) return "\u{F018D}"
  if (/wifi|network|vpn|tailscale/.test(hay)) return "\u{F05A9}"
  if (/capture|screen|shot|record/.test(hay)) return "\uF030"
  return "\u{F009A}"
}

function buildRecord(notification, key, nowMs) {
  var n = notification || {}
  var app = sanitizeText(n.appName || "System", 48) || "System"
  var summary = sanitizeText(n.summary || "", 120) || app
  var body = sanitizeText(n.body || "", 240)
  var urg = urgencyLevel(n.urgency)
  var ts = (typeof nowMs === "number" && nowMs > 0) ? Math.round(nowMs) : Date.now()
  return {
    key: String(key || ("n-" + ts)),
    originalId: Number(n.id || 0),
    app: app,
    summary: summary,
    body: body,
    glyph: iconGlyphFor(app, urg),
    urgency: urg,
    ts: ts
  }
}

function trimHistory(list, maxItems) {
  var cap = (typeof maxItems === "number" && maxItems > 0) ? Math.round(maxItems) : 50
  var arr = Array.isArray(list) ? list.slice(0) : []
  if (arr.length > cap) return arr.slice(0, cap)
  return arr
}

if (typeof module !== "undefined") {
  module.exports = {
    sanitizeText: sanitizeText,
    urgencyLevel: urgencyLevel,
    timeoutMsFor: timeoutMsFor,
    iconGlyphFor: iconGlyphFor,
    buildRecord: buildRecord,
    trimHistory: trimHistory
  }
}
