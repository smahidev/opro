// Pure JS model for opro.drawer — ES5-compatible for QJSEngine and Node.

function clamp(v, lo, hi) {
  return Math.max(lo, Math.min(hi, v))
}

function greetingKey(hour) {
  var h = typeof hour === "number" && isFinite(hour) ? hour : 12
  if (h >= 5 && h < 12) return "dr.greetMorning"
  if (h >= 12 && h < 18) return "dr.greetAfternoon"
  return "dr.greetEvening"
}

function parseMeminfo(text) {
  var s = String(text || "")
  var totalMatch = s.match(/MemTotal:\s+(\d+)\s+kB/)
  if (!totalMatch) return { percent: 0, usedGb: "0.0", totalGb: "0.0" }
  var totalKb = parseInt(totalMatch[1], 10)
  if (!totalKb || totalKb <= 0) return { percent: 0, usedGb: "0.0", totalGb: "0.0" }

  var availMatch = s.match(/MemAvailable:\s+(\d+)\s+kB/)
  if (!availMatch) availMatch = s.match(/MemFree:\s+(\d+)\s+kB/)
  var availKb = availMatch ? parseInt(availMatch[1], 10) : 0
  var usedKb = Math.max(0, totalKb - availKb)
  var pct = Math.round((usedKb / totalKb) * 100)
  var kbToGb = 1024 * 1024
  return {
    percent: clamp(pct, 0, 100),
    usedGb: (usedKb / kbToGb).toFixed(1),
    totalGb: (totalKb / kbToGb).toFixed(1)
  }
}

function parseCpuTotals(line) {
  var parts = String(line || "").trim().split(/\s+/)
  if (parts.length < 5 || parts[0].indexOf("cpu") !== 0) return null
  var total = 0
  for (var i = 1; i < parts.length; i++) {
    var n = parseInt(parts[i], 10)
    if (!isNaN(n)) total += n
  }
  var idle = (parseInt(parts[4], 10) || 0) + (parseInt(parts[5] || "0", 10) || 0)
  return { total: total, idle: idle }
}

function computeCpuPercent(prevLine, nextLine) {
  var a = parseCpuTotals(prevLine)
  var b = parseCpuTotals(nextLine)
  if (!a || !b) return 0
  var dTotal = b.total - a.total
  var dIdle = b.idle - a.idle
  if (dTotal <= 0) return 0
  var busy = ((dTotal - dIdle) / dTotal) * 100
  return clamp(Math.round(busy), 0, 100)
}

function pushSparkline(series, value, maxPoints) {
  var cap = typeof maxPoints === "number" && maxPoints > 0 ? maxPoints : 18
  var list = Array.isArray(series) ? series.slice(0) : []
  var num = clamp(Math.round(Number(value) || 0), 0, 100)
  list.push(num)
  while (list.length > cap) list.shift()
  return list
}

function formatRelativeAge(epochMs, nowMs) {
  var ts = Number(epochMs) || 0
  var now = Number(nowMs) || Date.now()
  if (ts <= 0) return ""
  // Handle seconds timestamps transparently
  if (ts < 1e12) ts = ts * 1000
  if (now < 1e12) now = now * 1000
  var diffSec = Math.max(0, Math.floor((now - ts) / 1000))
  if (diffSec < 60) return "just now"
  var mins = Math.floor(diffSec / 60)
  if (mins < 60) return String(mins) + "m ago"
  var hrs = Math.floor(mins / 60)
  if (hrs < 24) return String(hrs) + "h ago"
  var days = Math.floor(hrs / 24)
  return String(days) + "d ago"
}

function extractEntries(rawJson) {
  if (!rawJson || typeof rawJson !== "string") return []
  try {
    var parsed = JSON.parse(rawJson)
    if (Array.isArray(parsed)) return parsed
    if (parsed && Array.isArray(parsed.items)) return parsed.items
    if (parsed && Array.isArray(parsed.entries)) return parsed.entries
    if (parsed && Array.isArray(parsed.notifications)) return parsed.notifications
  } catch (e) {
  }
  return []
}

function boundText(val, maxLen) {
  return String(val || "").replace(/[\r\n]+/g, " ").trim().slice(0, maxLen)
}

function parseNotificationList(liveJson, historyJson, nowMs) {
  var live = extractEntries(liveJson)
  var hist = extractEntries(historyJson)
  var combined = live.concat(hist)
  var seen = ({})
  var out = []
  var now = Number(nowMs) || Date.now()

  for (var i = 0; i < combined.length; i++) {
    var row = combined[i]
    if (!row || typeof row !== "object") continue
    var key = String(row.key || row.originalId || ("row-" + i))
    if (seen[key]) continue
    seen[key] = true

    var app = boundText(row.app || row.appName || "System", 48)
    var summary = boundText(row.summary || row.title || "", 120)
    var body = boundText(row.bodyLine || row.body || "", 240)
    if (!summary && !body) continue

    var ts = Number(row.ts || row.timestamp || row.createdAt || 0)
    var urgency = typeof row.urgency === "number" ? row.urgency : 1
    out.push({
      key: key,
      app: app,
      summary: summary || app,
      body: body,
      glyph: String(row.glyph || "\u{F009A}").slice(0, 8),
      urgency: urgency,
      ts: ts,
      relativeTime: formatRelativeAge(ts, now)
    })
  }

  out.sort(function(a, b) {
    return (b.ts || 0) - (a.ts || 0)
  })

  return out.slice(0, 20)
}

function parseSuiteStatus(updatesJson, backupEpochSec, backupCount, serialCount, nowMs) {
  var uCount = 0
  var hasCache = false
  try {
    if (updatesJson && typeof updatesJson === "string") {
      var parsed = JSON.parse(updatesJson)
      if (parsed && typeof parsed.updatesCount === "number" && isFinite(parsed.updatesCount)) {
        uCount = Math.max(0, Math.round(parsed.updatesCount))
        hasCache = true
      }
    }
  } catch (e) {
  }

  var bSec = Number(backupEpochSec) || 0
  var bCnt = Math.max(0, parseInt(backupCount, 10) || 0)
  var sCnt = Math.max(0, parseInt(serialCount, 10) || 0)
  var bAge = bSec > 0 ? formatRelativeAge(bSec * 1000, nowMs) : ""

  return {
    updatesCount: uCount,
    hasUpdatesCache: hasCache,
    backupAge: bAge,
    backupCount: bCnt,
    serialCount: sCnt
  }
}

function splitNmcliFields(line) {
  var s = String(line || "")
  var fields = []
  var cur = ""
  for (var i = 0; i < s.length; i++) {
    var ch = s.charAt(i)
    if (ch === "\\" && i + 1 < s.length) {
      cur += s.charAt(i + 1)
      i++
    } else if (ch === ":") {
      fields.push(cur)
      cur = ""
    } else {
      cur += ch
    }
  }
  fields.push(cur)
  return fields
}

function parseNetworkSecurityStatus(nmText, tsJson, ufwText, ufwInstalled) {
  var vpnActive = false
  var vpnName = ""

  var nmLines = String(nmText || "").split(/\r?\n/)
  for (var i = 0; i < nmLines.length; i++) {
    var line = nmLines[i].trim()
    if (!line) continue
    var parts = splitNmcliFields(line)
    if (parts.length < 4) continue
    var name = boundText(parts[0], 32)
    var type = String(parts[1] || "").trim().toLowerCase()
    var device = String(parts[3] || "").trim()
    if ((type === "wireguard" || type === "vpn") && device !== "" && device !== "--") {
      vpnActive = true
      vpnName = name || "VPN"
      break
    }
  }

  if (!vpnActive) {
    var tsRaw = String(tsJson || "").trim()
    if (tsRaw) {
      try {
        var tsObj = JSON.parse(tsRaw)
        if (tsObj && typeof tsObj === "object" && !Array.isArray(tsObj) && tsObj.BackendState === "Running") {
          vpnActive = true
          vpnName = "Tailscale"
        }
      } catch (e) {
      }
    }
  }

  var ufwState = "missing"
  if (ufwInstalled) {
    ufwState = /^\s*ENABLED\s*=\s*yes\b/im.test(String(ufwText || "")) ? "active" : "inactive"
  }

  return {
    vpnActive: vpnActive,
    vpnName: vpnName,
    ufwState: ufwState
  }
}

function parseAudioVolumeLine(wpctlLine) {
  var s = String(wpctlLine || "").trim()
  if (!s) return { available: false, percent: 0, muted: false }
  var m = s.match(/([0-9]*\.?[0-9]+)/)
  if (!m) return { available: false, percent: 0, muted: false }
  var v = parseFloat(m[1])
  if (isNaN(v)) return { available: false, percent: 0, muted: false }
  return {
    available: true,
    percent: clamp(Math.round(v * 100), 0, 150),
    muted: /MUTED/i.test(s)
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    greetingKey: greetingKey,
    parseMeminfo: parseMeminfo,
    computeCpuPercent: computeCpuPercent,
    pushSparkline: pushSparkline,
    formatRelativeAge: formatRelativeAge,
    parseNotificationList: parseNotificationList,
    parseSuiteStatus: parseSuiteStatus,
    parseNetworkSecurityStatus: parseNetworkSecurityStatus,
    parseAudioVolumeLine: parseAudioVolumeLine
  }
}
