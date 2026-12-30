// Pure JS helpers for opro.desktop-widgets (no Qt/QML dependencies, unit-testable in Node).

function sanitizeText(raw, maxLen) {
  var s = String(raw === undefined || raw === null ? "" : raw)
  s = s.replace(/[\x00-\x1f\x7f]/g, " ").replace(/[<>]/g, "").trim()
  var lim = typeof maxLen === "number" && maxLen > 0 ? maxLen : 120
  if (s.length > lim) s = s.slice(0, lim - 1) + "…"
  return s
}

function parseFeaturesJson(raw) {
  var out = {
    enabled: false,
    position: "top-right",
    showClock: true,
    showWeather: true,
    showVitals: true,
    showNote: true
  }
  try {
    var obj = JSON.parse(String(raw || "{}"))
    if (obj && typeof obj === "object") {
      if (typeof obj.desktopWidgetsEnabled === "boolean") out.enabled = obj.desktopWidgetsEnabled
      if (obj.desktopWidgetsPosition === "top-left" || obj.desktopWidgetsPosition === "top-right") {
        out.position = obj.desktopWidgetsPosition
      }
    }
  } catch (e) {}
  return out
}

function pad2(n) {
  return n < 10 ? "0" + String(n) : String(n)
}

function formatClockParts(dateObj, use24h) {
  var d = dateObj instanceof Date ? dateObj : new Date()
  var h = d.getHours()
  var m = d.getMinutes()
  var period = ""
  if (!use24h) {
    period = h >= 12 ? "PM" : "AM"
    h = h % 12
    if (h === 0) h = 12
  }
  return {
    timeText: (use24h ? pad2(h) : String(h)) + ":" + pad2(m),
    periodText: period
  }
}

function parseCpuSample(statText) {
  var lines = String(statText || "").split(/\r?\n/)
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (line.indexOf("cpu ") === 0) {
      var parts = line.split(/\s+/).slice(1).map(Number)
      if (parts.length < 4) return null
      var total = 0
      for (var j = 0; j < parts.length; j++) {
        if (!isNaN(parts[j])) total += parts[j]
      }
      var idle = (parts[3] || 0) + (parts[4] || 0)
      return { total: total, idle: idle }
    }
  }
  return null
}

function computeCpuPercent(prevSample, currSample) {
  if (!prevSample || !currSample) return 0
  var dt = currSample.total - prevSample.total
  var di = currSample.idle - prevSample.idle
  if (dt <= 0) return 0
  var pct = Math.round(((dt - di) / dt) * 100)
  return Math.max(0, Math.min(100, pct))
}

function parseMemInfo(meminfoText) {
  var totalKb = 0
  var availKb = 0
  var lines = String(meminfoText || "").split(/\r?\n/)
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    var mt = /^MemTotal:\s+(\d+)/.exec(line)
    if (mt) totalKb = Number(mt[1])
    var ma = /^MemAvailable:\s+(\d+)/.exec(line)
    if (ma) availKb = Number(ma[1])
  }
  if (totalKb <= 0) return { percent: 0, usedGb: 0, totalGb: 0 }
  var usedKb = Math.max(0, totalKb - availKb)
  var pct = Math.max(0, Math.min(100, Math.round((usedKb / totalKb) * 100)))
  return {
    percent: pct,
    usedGb: Math.round((usedKb / 1048576) * 10) / 10,
    totalGb: Math.round((totalKb / 1048576) * 10) / 10
  }
}

function parseWeatherCache(raw) {
  try {
    var obj = JSON.parse(String(raw || "{}"))
    if (!obj || typeof obj !== "object" || typeof obj.tempC !== "number" || isNaN(obj.tempC)) {
      return { valid: false, tempC: 0, tempF: 0, condition: "", city: "", icon: "\u{F0590}" }
    }
    var tempC = Math.round(obj.tempC)
    var tempF = Math.round((obj.tempC * 9) / 5 + 32)
    return {
      valid: true,
      tempC: tempC,
      tempF: tempF,
      condition: sanitizeText(obj.condition || "", 40),
      city: sanitizeText(obj.city || "", 40),
      icon: typeof obj.icon === "string" && obj.icon.length > 0 ? obj.icon : "\u{F0590}"
    }
  } catch (e) {
    return { valid: false, tempC: 0, tempF: 0, condition: "", city: "", icon: "\u{F0590}" }
  }
}

function sanitizeNotePreview(raw) {
  var lines = String(raw || "").split(/\r?\n/)
  var kept = []
  for (var i = 0; i < lines.length && kept.length < 4; i++) {
    var t = sanitizeText(lines[i], 80)
    if (t.length > 0) kept.push(t)
  }
  var joined = kept.join("\n")
  if (joined.length > 240) joined = joined.slice(0, 239) + "…"
  return joined
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    sanitizeText: sanitizeText,
    parseFeaturesJson: parseFeaturesJson,
    formatClockParts: formatClockParts,
    parseCpuSample: parseCpuSample,
    computeCpuPercent: computeCpuPercent,
    parseMemInfo: parseMemInfo,
    parseWeatherCache: parseWeatherCache,
    sanitizeNotePreview: sanitizeNotePreview
  }
}
