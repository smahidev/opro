// Pure JS model for opro.updates — ES5-compatible for QJSEngine and Node.

function sanitizeText(val, maxLen) {
  var lim = (typeof maxLen === "number" && maxLen > 0) ? maxLen : 120
  var s = String(val === undefined || val === null ? "" : val)
  s = s.replace(/[<>]/g, "").replace(/[\r\n\t]+/g, " ").trim()
  if (s.length > lim) s = s.slice(0, lim)
  return s
}

function sanitizeUrl(val) {
  var s = String(val === undefined || val === null ? "" : val).trim()
  if (s.indexOf("https://") === 0 || s.indexOf("http://") === 0) {
    return s.slice(0, 240)
  }
  return ""
}

function clampCount(val) {
  var n = Math.floor(Number(val || 0))
  if (isNaN(n) || n < 0) return 0
  return Math.min(99999, n)
}

function parsePayload(raw) {
  var empty = {
    schemaVersion: 1,
    updatedAt: "",
    distro: "unknown",
    distroPretty: "Linux",
    packageManager: "unknown",
    totalUpdates: 0,
    hasUpdates: false,
    opro: {
      currentVersion: "",
      latestVersion: "",
      latestTag: "",
      updateAvailable: false,
      releaseUrl: "",
      releaseNotes: "",
      error: ""
    },
    system: {
      available: false,
      count: 0,
      omarchyUpdate: false,
      repoCount: 0,
      aurCount: 0,
      flatpakCount: 0,
      snapCount: 0,
      packages: [],
      error: ""
    }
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
  if (!obj || typeof obj !== "object") return empty

  var oproRaw = (obj.opro && typeof obj.opro === "object") ? obj.opro : {}
  var sysRaw = (obj.system && typeof obj.system === "object") ? obj.system : {}

  var pkgs = []
  if (sysRaw.packages && typeof sysRaw.packages.length === "number") {
    var limit = Math.min(30, sysRaw.packages.length)
    for (var i = 0; i < limit; i++) {
      var p = sysRaw.packages[i]
      if (!p || typeof p !== "object") continue
      var name = sanitizeText(p.name || "", 64)
      if (!name) continue
      pkgs.push({
        name: name,
        current: sanitizeText(p.current || "", 40),
        next: sanitizeText(p.next || "", 40),
        source: sanitizeText(p.source || "repo", 16)
      })
    }
  }

  var omarchyUpdate = Boolean(sysRaw.omarchyUpdate)
  var sysCount = clampCount(sysRaw.count)
  if (omarchyUpdate && sysCount === 0) sysCount = 1
  var oproAvail = Boolean(oproRaw.updateAvailable)
  var total = sysCount + (oproAvail ? 1 : 0)

  return {
    schemaVersion: 1,
    updatedAt: sanitizeText(obj.updatedAt || "", 40),
    distro: sanitizeText(obj.distro || "unknown", 24),
    distroPretty: sanitizeText(obj.distroPretty || "Linux", 60),
    packageManager: sanitizeText(obj.packageManager || "unknown", 24),
    totalUpdates: total,
    hasUpdates: total > 0,
    opro: {
      currentVersion: sanitizeText(oproRaw.currentVersion || "", 32),
      latestVersion: sanitizeText(oproRaw.latestVersion || "", 32),
      latestTag: sanitizeText(oproRaw.latestTag || "", 40),
      updateAvailable: oproAvail,
      releaseUrl: sanitizeUrl(oproRaw.releaseUrl || ""),
      releaseNotes: sanitizeText(oproRaw.releaseNotes || "", 180),
      error: sanitizeText(oproRaw.error || "", 120)
    },
    system: {
      available: Boolean(sysRaw.available) || sysCount > 0,
      count: sysCount,
      omarchyUpdate: omarchyUpdate,
      repoCount: clampCount(sysRaw.repoCount),
      aurCount: clampCount(sysRaw.aurCount),
      flatpakCount: clampCount(sysRaw.flatpakCount),
      snapCount: clampCount(sysRaw.snapCount),
      packages: pkgs,
      error: sanitizeText(sysRaw.error || "", 120)
    }
  }
}

function buildBarSummary(payload, labels) {
  var data = (payload && payload.opro && payload.system) ? payload : parsePayload(payload)
  var l = labels || {}
  var oproWord = sanitizeText(l.oproShort || "Opro", 16)
  var upToDateTip = sanitizeText(l.tipUpToDate || "System and Opro are up to date", 120)
  var errTip = sanitizeText(l.tipError || "Could not check for updates", 120)
  var oproAvail = Boolean(data.opro.updateAvailable)
  var sysCount = clampCount(data.system.count)
  var hasError = (!oproAvail && sysCount === 0 && (Boolean(data.opro.error) || Boolean(data.system.error)))

  var kind = "ok"
  var label = ""
  var tip = upToDateTip

  if (oproAvail && sysCount > 0) {
    kind = "both"
    label = oproWord + " + " + sysCount
    tip = oproWord + " v" + data.opro.latestVersion + " · " + sysCount + " system"
  } else if (oproAvail) {
    kind = "opro"
    label = oproWord
    tip = oproWord + " v" + data.opro.latestVersion + " available"
  } else if (sysCount > 0) {
    kind = "system"
    label = String(sysCount)
    tip = sysCount + " system update" + (sysCount === 1 ? "" : "s") + " (" + data.packageManager + ")"
  } else if (hasError) {
    kind = "error"
    tip = errTip
  }

  return {
    hasUpdates: oproAvail || sysCount > 0,
    totalUpdates: data.totalUpdates,
    oproAvailable: oproAvail,
    systemCount: sysCount,
    kind: kind,
    label: label,
    tooltipText: sanitizeText(tip, 140)
  }
}

function parseProgressPayload(raw) {
  var empty = {
    running: false,
    phase: "idle",
    step: 0,
    totalSteps: 4,
    percent: 0,
    label: "",
    exitCode: 0,
    error: ""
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
  if (!obj || typeof obj !== "object") return empty
  var pct = Math.floor(Number(obj.percent || 0))
  if (isNaN(pct) || pct < 0) pct = 0
  if (pct > 100) pct = 100
  return {
    running: Boolean(obj.running),
    phase: sanitizeText(obj.phase || "idle", 24),
    step: clampCount(obj.step),
    totalSteps: Math.max(1, clampCount(obj.totalSteps || 4)),
    percent: pct,
    label: sanitizeText(obj.label || "", 120),
    exitCode: Math.floor(Number(obj.exitCode || 0)),
    error: sanitizeText(obj.error || "", 160)
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    sanitizeText: sanitizeText,
    sanitizeUrl: sanitizeUrl,
    parsePayload: parsePayload,
    parseProgressPayload: parseProgressPayload,
    buildBarSummary: buildBarSummary
  }
}
