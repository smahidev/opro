// Pure JS model for opro.ai-quota — ES5-compatible for QJSEngine and Node.

function sanitizeText(val, maxLen) {
  var lim = (typeof maxLen === "number" && maxLen > 0) ? maxLen : 120
  var s = String(val === undefined || val === null ? "" : val)
  s = s.replace(/[<>]/g, "").replace(/[\r\n\t]+/g, " ").trim()
  if (s.length > lim) s = s.slice(0, lim)
  return s
}

function clampPct(val) {
  if (typeof val !== "number" || isNaN(val)) return null
  return Math.max(0, Math.min(100, Math.round(val)))
}

function severityForPct(pct) {
  if (typeof pct !== "number" || isNaN(pct)) return "neutral"
  if (pct <= 10) return "critical"
  if (pct <= 25) return "warn"
  return "ok"
}

function formatTokens(n) {
  var num = Number(n || 0)
  if (isNaN(num) || num <= 0) return "0"
  if (num >= 1000000) return (num / 1000000).toFixed(num >= 10000000 ? 0 : 1) + "M"
  if (num >= 1000) return (num / 1000).toFixed(num >= 10000 ? 0 : 1) + "k"
  return String(Math.round(num))
}

function formatResetCountdown(isoStr, nowMs) {
  if (!isoStr) return ""
  var target = Date.parse(String(isoStr))
  if (isNaN(target)) return ""
  var now = (typeof nowMs === "number" && !isNaN(nowMs)) ? nowMs : Date.now()
  var diffSec = Math.floor((target - now) / 1000)
  if (diffSec <= 0) return ""
  if (diffSec < 60) return "<1m"
  var totalMins = Math.ceil(diffSec / 60)
  var days = Math.floor(totalMins / 1440)
  var hours = Math.floor((totalMins % 1440) / 60)
  var mins = totalMins % 60
  if (days > 0) return days + "d " + hours + "h"
  if (hours > 0) return mins > 0 ? (hours + "h " + mins + "m") : (hours + "h")
  return mins + "m"
}

function parsePayload(raw) {
  var empty = {
    schemaVersion: 1,
    updatedAt: "",
    summary: {
      installedCount: 0,
      totalCount: 0,
      lowestRemainingPct: null,
      lowestProviderId: "",
      lowestProviderName: "",
      severity: "neutral"
    },
    providers: []
  }
  if (!raw) return empty
  var obj = raw
  if (typeof raw === "string") {
    try {
      obj = JSON.parse(raw)
    } catch (e) {
      return empty
    }
  }
  if (!obj || typeof obj !== "object" || !Array.isArray(obj.providers)) return empty

  var outProviders = []
  var limit = Math.min(16, obj.providers.length)
  for (var i = 0; i < limit; i++) {
    var p = obj.providers[i]
    if (!p || typeof p !== "object") continue
    var pid = String(p.id || "")
    if (!/^[a-z0-9_-]{1,32}$/.test(pid)) continue

    var wins = []
    if (Array.isArray(p.windows)) {
      var wLim = Math.min(4, p.windows.length)
      for (var j = 0; j < wLim; j++) {
        var w = p.windows[j]
        if (!w || typeof w !== "object") continue
        wins.push({
          id: sanitizeText(w.id || "win", 16),
          label: sanitizeText(w.label || "", 32),
          usedPct: clampPct(w.usedPct),
          remainingPct: clampPct(w.remainingPct),
          resetsAt: sanitizeText(w.resetsAt || "", 40)
        })
      }
    }

    var accent = String(p.accent || "")
    if (!/^#[0-9a-fA-F]{6}$/.test(accent)) accent = "#5e9eff"

    outProviders.push({
      id: pid,
      name: sanitizeText(p.name || pid, 40),
      shortName: sanitizeText(p.shortName || p.name || pid, 24),
      glyph: sanitizeText(p.glyph || "\u{F0674}", 8),
      accent: accent,
      installNote: sanitizeText(p.installNote || "", 80),
      installed: !!p.installed,
      version: sanitizeText(p.version || "", 24),
      authStatus: sanitizeText(p.authStatus || "unknown", 24),
      plan: sanitizeText(p.plan || "", 24),
      remainingPct: clampPct(p.remainingPct),
      windows: wins,
      tokensToday: Math.max(0, Math.round(Number(p.tokensToday || 0) || 0)),
      requestsToday: Math.max(0, Math.round(Number(p.requestsToday || 0) || 0)),
      statusNote: sanitizeText(p.statusNote || "", 48),
      binary: sanitizeText(p.binary || "", 32)
    })
  }

  var installedCount = 0
  var lowestPct = null
  var lowestId = ""
  var lowestName = ""
  for (var k = 0; k < outProviders.length; k++) {
    var pr = outProviders[k]
    if (!pr.installed) continue
    installedCount++
    if (typeof pr.remainingPct === "number") {
      if (lowestPct === null || pr.remainingPct < lowestPct) {
        lowestPct = pr.remainingPct
        lowestId = pr.id
        lowestName = pr.shortName
      }
    }
  }

  return {
    schemaVersion: 1,
    updatedAt: sanitizeText(obj.updatedAt || "", 40),
    summary: {
      installedCount: installedCount,
      totalCount: outProviders.length,
      lowestRemainingPct: lowestPct,
      lowestProviderId: lowestId,
      lowestProviderName: lowestName,
      severity: severityForPct(lowestPct)
    },
    providers: outProviders
  }
}

function buildBarSummary(payload, labels) {
  var data = (payload && payload.summary) ? payload : parsePayload(payload)
  var sum = data.summary
  var l = labels || {}
  var emptyLbl = sanitizeText(l.barEmpty || "AI", 16)
  var countTmpl = String(l.barCount || "%1 AI")
  var hasPct = (typeof sum.lowestRemainingPct === "number" && !isNaN(sum.lowestRemainingPct))
  var label = emptyLbl
  if (hasPct) {
    label = sum.lowestRemainingPct + "%"
  } else if (sum.installedCount > 0) {
    label = sanitizeText(countTmpl.replace("%1", String(sum.installedCount)), 16)
  }

  var tipLines = []
  for (var i = 0; i < data.providers.length; i++) {
    var p = data.providers[i]
    if (!p.installed) continue
    if (typeof p.remainingPct === "number") {
      tipLines.push(p.shortName + " " + p.remainingPct + "%")
    } else {
      tipLines.push(p.shortName)
    }
  }

  return {
    label: label,
    severity: sum.severity,
    installedCount: sum.installedCount,
    totalCount: sum.totalCount,
    hasPct: hasPct,
    lowestPct: sum.lowestRemainingPct,
    tooltipSummary: sanitizeText(tipLines.join(" · "), 140)
  }
}

function filterProviders(providers, tab) {
  if (!Array.isArray(providers)) return []
  if (tab === "all") return providers.slice()
  var out = []
  for (var i = 0; i < providers.length; i++) {
    var p = providers[i]
    if (!p) continue
    if (tab === "installed" && p.installed) out.push(p)
    else if (tab === "available" && !p.installed) out.push(p)
  }
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    sanitizeText: sanitizeText,
    severityForPct: severityForPct,
    formatTokens: formatTokens,
    formatResetCountdown: formatResetCountdown,
    parsePayload: parsePayload,
    buildBarSummary: buildBarSummary,
    filterProviders: filterProviders
  }
}
