// Pure JS model for opro.dock — ES5-compatible for QJSEngine and Node.

function clamp(v, lo, hi) {
  return Math.max(lo, Math.min(hi, v))
}

function normalizePosition(pos) {
  var p = String(pos || "").toLowerCase().trim()
  if (p === "left" || p === "right" || p === "top" || p === "bottom") return p
  return "bottom"
}

function normalizeVisibility(vis) {
  var v = String(vis || "").toLowerCase().trim()
  if (v === "always" || v === "autohide" || v === "first-app" || v === "off") return v
  return "first-app"
}

function normalizeBackground(bg) {
  var b = String(bg || "").toLowerCase().trim()
  if (b === "auto" || b === "glassy" || b === "clear") return b
  return "glassy"
}

function sanitizeId(raw) {
  return String(raw || "").replace(/[^a-zA-Z0-9._ -]/g, "").replace(/\s+/g, " ").trim().slice(0, 128)
}

function isVirtualBuiltinId(id) {
  var norm = stripDesktopSuffix(id)
  return norm === "opro-terminal" || norm === "opro-browser" || norm === "opro-files"
}

function pinnedBuiltinKey(pinnedMap, kind) {
  return pinnedMap["opro-" + kind] || ""
}

function sanitizeAddress(addr) {
  var clean = String(addr || "").trim()
  if (!clean) return ""
  if (clean.indexOf("0x") !== 0 && clean.indexOf("0X") !== 0) clean = "0x" + clean
  return /^0x[0-9a-fA-F]+$/.test(clean) ? clean.toLowerCase() : ""
}

function stripDesktopSuffix(id) {
  return String(id || "").toLowerCase().replace(/\.desktop$/i, "").trim()
}

function parabolicScale(distSlots, maxScale, radiusSlots) {
  var m = typeof maxScale === "number" && isFinite(maxScale) && maxScale >= 1 ? maxScale : 1.36
  var r = typeof radiusSlots === "number" && isFinite(radiusSlots) && radiusSlots > 0 ? radiusSlots : 2.2
  if (typeof distSlots !== "number" || !isFinite(distSlots)) return 1.0
  var d = Math.abs(distSlots)
  if (d >= r) return 1.0
  var t = d / r
  var weight = 1.0 - t * t
  return Math.round((1.0 + (m - 1.0) * weight) * 1000) / 1000
}

function fallbackGlyphFor(appId, title) {
  var hay = (String(appId || "") + " " + String(title || "")).toLowerCase()
  if (/term|ghostty|kitty|alacritty|foot|wezterm|console/.test(hay)) return "\u{F018D}"
  if (/chrom|firefox|brave|zen|browser|web/.test(hay)) return "\u{F059F}"
  if (/folio|nautilus|dolphin|thunar|files/.test(hay)) return "\u{F024B}"
  if (/opro-settings|settings/.test(hay)) return "\ue615"
  if (/opro-store|opro store/.test(hay)) return "\u{F03D7}"
  if (/opro-devices|opro devices/.test(hay)) return "\u{F0322}"
  if (/opro-monitor|opro monitor/.test(hay)) return "\u{F04C5}"
  if (/opro-backup|opro backup/.test(hay)) return "\u{F006F}"
  if (/opro-network|opro network/.test(hay)) return "\u{F05A9}"
  if (/opro-disks|opro disks/.test(hay)) return "\u{F02CA}"
  if (/opro-audio|opro audio/.test(hay)) return "\u{F057E}"
  if (/code|vscode|editor|nvim|omawrite/.test(hay)) return "\u{F0A1E}"
  return "\u{F05AF}"
}

function hasCategory(ent, categoryName) {
  if (!ent || !Array.isArray(ent.categories)) return false
  for (var i = 0; i < ent.categories.length; i++) {
    if (String(ent.categories[i] || "") === categoryName) return true
  }
  return false
}

function matchKeyForWindow(winAppId, winTitle, entriesByNorm, pinnedKeys) {
  var raw = stripDesktopSuffix(winAppId)
  var pinnedNormMap = {}
  if (pinnedKeys && pinnedKeys.length) {
    for (var i = 0; i < pinnedKeys.length; i++) {
      var pk = String(pinnedKeys[i] || "")
      var normPk = stripDesktopSuffix(pk)
      if (normPk && !pinnedNormMap[normPk]) pinnedNormMap[normPk] = pk
    }
  }

  var ent = raw && entriesByNorm ? entriesByNorm[raw] : null
  if (ent) {
    var entNorm = stripDesktopSuffix(ent.id)
    if (entNorm && pinnedNormMap[entNorm]) return pinnedNormMap[entNorm]
    if (hasCategory(ent, "TerminalEmulator") && pinnedBuiltinKey(pinnedNormMap, "terminal")) return pinnedBuiltinKey(pinnedNormMap, "terminal")
    if (hasCategory(ent, "WebBrowser") && pinnedBuiltinKey(pinnedNormMap, "browser")) return pinnedBuiltinKey(pinnedNormMap, "browser")
    if (hasCategory(ent, "FileManager") && pinnedBuiltinKey(pinnedNormMap, "files")) return pinnedBuiltinKey(pinnedNormMap, "files")
    return ent.id
  }

  if (raw && pinnedNormMap[raw]) return pinnedNormMap[raw]

  if (raw) {
    if (pinnedBuiltinKey(pinnedNormMap, "terminal") && /^(com\.mitchellh\.ghostty|ghostty|kitty|alacritty|foot|footclient|org\.wezfurlong\.wezterm|wezterm)$/.test(raw)) {
      return pinnedBuiltinKey(pinnedNormMap, "terminal")
    }
    if (pinnedBuiltinKey(pinnedNormMap, "browser") && /^(google-chrome|com\.google\.chrome|chromium|firefox|brave-browser|zen|zen-browser|microsoft-edge|vivaldi(-stable)?)$/.test(raw)) {
      return pinnedBuiltinKey(pinnedNormMap, "browser")
    }
    if (pinnedBuiltinKey(pinnedNormMap, "files") && /^(folio|org\.gnome\.nautilus|nautilus|dolphin|thunar)$/.test(raw)) {
      return pinnedBuiltinKey(pinnedNormMap, "files")
    }
  }

  return raw || sanitizeId(winTitle) || "window"
}

function buildDockItems(pinnedIds, entriesList, liveWindows) {
  var entries = Array.isArray(entriesList) ? entriesList : []
  var pins = Array.isArray(pinnedIds) ? pinnedIds : []
  var wins = Array.isArray(liveWindows) ? liveWindows : []

  var entriesById = {}
  var entriesByNorm = {}
  for (var e = 0; e < entries.length; e++) {
    var ent = entries[e]
    if (!ent || !ent.id) continue
    entriesById[ent.id] = ent
    entriesByNorm[stripDesktopSuffix(ent.id)] = ent
    if (ent.startupClass) entriesByNorm[stripDesktopSuffix(ent.startupClass)] = ent
  }

  var windowsByKey = {}
  var seenWinKeys = []
  for (var w = 0; w < wins.length; w++) {
    var win = wins[w]
    if (!win) continue
    var matchedKey = matchKeyForWindow(win.appId, win.title, entriesByNorm, pins)
    if (!windowsByKey[matchedKey]) {
      windowsByKey[matchedKey] = []
      seenWinKeys.push(matchedKey)
    }
    windowsByKey[matchedKey].push(win)
  }

  var usedKeys = {}
  var items = []

  function pushItem(key, isPinned) {
    if (!key || usedKeys[key]) return
    var ent = entriesById[key] || entriesByNorm[stripDesktopSuffix(key)] || null
    var wList = windowsByKey[key] || []
    if (isPinned && !(ent && ent.hasEntry) && wList.length === 0 && !isVirtualBuiltinId(key)) {
      return
    }
    usedKeys[key] = true
    var anyActive = false
    var firstIcon = (ent && ent.iconSource) ? ent.iconSource : ""
    for (var k = 0; k < wList.length; k++) {
      if (wList[k].active) anyActive = true
      if (!firstIcon && wList[k].iconSource) firstIcon = wList[k].iconSource
    }
    var displayName = (ent && ent.name) ? String(ent.name)
      : (wList.length > 0 && wList[0].appId ? String(wList[0].appId) : key)
    var glyph = (ent && ent.glyph) ? String(ent.glyph)
      : fallbackGlyphFor(key, wList.length > 0 ? wList[0].title : displayName)
    items.push({
      key: key,
      name: displayName,
      iconSource: firstIcon,
      glyph: glyph,
      windows: wList,
      count: wList.length,
      running: wList.length > 0,
      active: anyActive,
      pinned: !!isPinned,
      hasEntry: !!(ent && ent.hasEntry)
    })
  }

  for (var p = 0; p < pins.length; p++) {
    var cleanPin = sanitizeId(pins[p])
    if (cleanPin) pushItem(cleanPin, true)
  }
  for (var s = 0; s < seenWinKeys.length; s++) {
    pushItem(seenWinKeys[s], false)
  }

  return items
}

function classifyFileKind(name) {
  var lower = String(name || "").toLowerCase()
  if (/\.(png|jpg|jpeg|webp|gif|svg|bmp|avif)$/.test(lower)) return "image"
  if (/\.(zip|tar|gz|xz|zst|7z|rar|bz2)$/.test(lower)) return "archive"
  if (/\.pdf$/.test(lower)) return "pdf"
  if (/\.(md|txt|doc|docx|odt|rtf|csv|json)$/.test(lower)) return "doc"
  return "file"
}

function formatAgeParts(mtimeMs, nowMs) {
  var now = typeof nowMs === "number" && isFinite(nowMs) ? nowMs : Date.now()
  var ts = typeof mtimeMs === "number" && isFinite(mtimeMs) ? mtimeMs : now
  var diffSec = Math.max(0, Math.floor((now - ts) / 1000))
  if (diffSec < 60) return { key: "pd.justNow", n: 0 }
  var mins = Math.floor(diffSec / 60)
  if (mins < 60) return { key: "pd.minutesAgo", n: mins }
  var hrs = Math.floor(mins / 60)
  if (hrs < 24) return { key: "pd.hoursAgo", n: hrs }
  var days = Math.floor(hrs / 24)
  return { key: "pd.daysAgo", n: days }
}

function parseRecentFiles(rawText, nowMs) {
  var s = String(rawText || "").trim()
  if (!s) return []
  var lines = s.split(/\r?\n/)
  var parsed = []
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (!line) continue
    var parts = line.split("\t")
    if (parts.length < 2) continue
    var sec = parseFloat(parts[0])
    var filePath = String(parts.slice(1).join("\t")).trim()
    if (!isFinite(sec) || !filePath) continue
    var slashes = filePath.split("/")
    var name = slashes[slashes.length - 1] || filePath
    if (name.indexOf(".") === 0) continue
    var mtimeMs = Math.round(sec * 1000)
    var age = formatAgeParts(mtimeMs, nowMs)
    parsed.push({
      path: filePath,
      name: name,
      kind: classifyFileKind(name),
      mtimeMs: mtimeMs,
      ageKey: age.key,
      ageN: age.n
    })
  }
  parsed.sort(function(a, b) { return b.mtimeMs - a.mtimeMs })
  return parsed.slice(0, 8)
}

function shortcutForApp(key) {
  var norm = stripDesktopSuffix(key)
  if (!norm) return ""
  if (norm === "opro-files" || norm === "folio" || norm === "org.gnome.nautilus" || norm === "nautilus" || norm === "dolphin" || norm === "thunar") {
    return "Super + E"
  }
  if (norm === "opro-browser") return "Super + Shift + B"
  if (norm === "opro-terminal") return "Super + Return"
  if (norm === "opro-settings") return "Super + I"
  if (norm === "opro-monitor") return "Ctrl + Shift + Esc"
  return ""
}

function splitShortcutKeys(shortcut) {
  var raw = String(shortcut || "").trim()
  if (!raw) return []
  var parts = raw.split(/\s*\+\s*/)
  var out = []
  for (var i = 0; i < parts.length; i++) {
    var tok = String(parts[i] || "").trim()
    if (tok) out.push(tok)
  }
  return out.slice(0, 4)
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    clamp: clamp,
    normalizePosition: normalizePosition,
    normalizeVisibility: normalizeVisibility,
    normalizeBackground: normalizeBackground,
    sanitizeId: sanitizeId,
    isVirtualBuiltinId: isVirtualBuiltinId,
    sanitizeAddress: sanitizeAddress,
    parabolicScale: parabolicScale,
    fallbackGlyphFor: fallbackGlyphFor,
    matchKeyForWindow: matchKeyForWindow,
    buildDockItems: buildDockItems,
    classifyFileKind: classifyFileKind,
    formatAgeParts: formatAgeParts,
    parseRecentFiles: parseRecentFiles,
    shortcutForApp: shortcutForApp,
    splitShortcutKeys: splitShortcutKeys
  };
}
