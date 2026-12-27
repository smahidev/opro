// Pure JS model for opro.lock — ES5-compatible for QJSEngine and Node.

function sanitizeText(raw, maxLen) {
  var limit = (typeof maxLen === "number" && maxLen > 0) ? maxLen : 120
  return String(raw || "").replace(/[\r\n\t]+/g, " ").replace(/\s+/g, " ").trim().slice(0, limit)
}

function formatUserName(raw) {
  var clean = sanitizeText(raw, 64)
  if (!clean) return "User"
  var parts = clean.split(/[._\-\s]+/)
  var out = []
  for (var i = 0; i < parts.length; i++) {
    var w = parts[i]
    if (!w) continue
    out.push(w.charAt(0).toUpperCase() + w.slice(1))
  }
  return out.length > 0 ? out.join(" ") : "User"
}

function initialsFor(raw) {
  var formatted = formatUserName(raw)
  var parts = formatted.split(/\s+/)
  if (parts.length >= 2) {
    return (parts[0].charAt(0) + parts[1].charAt(0)).toUpperCase()
  }
  return parts[0].slice(0, 2).toUpperCase() || "U"
}

function batteryGlyph(percent, charging, full) {
  if (charging) return "\u{F0084}"
  var p = typeof percent === "number" && isFinite(percent) ? percent : 0
  if (full || p >= 95) return "\u{F0079}"
  if (p >= 75) return "\u{F0081}"
  if (p >= 50) return "\u{F007F}"
  if (p >= 25) return "\u{F007C}"
  return "\u{F007A}"
}

function mediaSummary(title, artist) {
  var t = sanitizeText(title, 96)
  if (!t) return ""
  var a = sanitizeText(artist, 64)
  return a ? (t + " — " + a) : t
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    sanitizeText: sanitizeText,
    formatUserName: formatUserName,
    initialsFor: initialsFor,
    batteryGlyph: batteryGlyph,
    mediaSummary: mediaSummary
  };
}
