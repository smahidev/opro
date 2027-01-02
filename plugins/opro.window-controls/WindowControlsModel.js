// Pure helpers for opro.window-controls (QML + Node unit testable).

function sanitizeAddress(addr) {
  var clean = String(addr || "").trim()
  if (!clean) return ""
  if (clean.indexOf("0x") !== 0 && clean.indexOf("0X") !== 0) clean = "0x" + clean
  return /^0x[0-9a-fA-F]+$/.test(clean) ? clean.toLowerCase() : ""
}

function isWindowOnWorkspace(windowWorkspaceId, activeWorkspaceId) {
  return typeof windowWorkspaceId === "number"
    && windowWorkspaceId > 0
    && typeof activeWorkspaceId === "number"
    && activeWorkspaceId > 0
    && windowWorkspaceId === activeWorkspaceId
}

function workspaceHasWindowAddress(windows, address) {
  var target = sanitizeAddress(address)
  if (!target || !windows || typeof windows.length !== "number") return false
  for (var i = 0; i < windows.length; i++) {
    if (windows[i] && sanitizeAddress(windows[i].address) === target) return true
  }
  return false
}

function toplevelFocusRank(toplevel) {
  var maxRank = 9007199254740991
  if (!toplevel) return maxRank
  var ipc = toplevel.lastIpcObject
  if (!ipc || typeof ipc.focusHistoryID !== "number") return maxRank
  return ipc.focusHistoryID >= 0 ? ipc.focusHistoryID : maxRank
}

// Returns the toplevel that owns the active workspace on a bar's monitor.
// Quickshell can leave Hyprland.activeToplevel pointing at the last focused
// window after switching to an empty workspace, so the composed active
// window is only trusted when it is actually in the workspace candidate list.
function pickWorkspaceToplevel(activeToplevel, workspaceWindows) {
  var list = workspaceWindows && typeof workspaceWindows.length === "number"
    ? workspaceWindows
    : []
  if (activeToplevel && workspaceHasWindowAddress(list, activeToplevel.address)) return activeToplevel
  var best = null
  var bestRank = 9007199254740991
  for (var i = 0; i < list.length; i++) {
    var tl = list[i]
    if (!tl) continue
    var rank = toplevelFocusRank(tl)
    if (best === null || rank < bestRank) {
      best = tl
      bestRank = rank
    }
  }
  return best
}

function parseActiveSpecial(eventName, rawData) {
  var data = String(rawData || "")
  var parts = data.split(",")
  if (String(eventName || "") === "activespecialv2") {
    if (parts.length >= 3) {
      var v2Monitor = parts[parts.length - 1]
      var v2Name = parts.slice(1, parts.length - 1).join(",")
      return {
        name: v2Name.indexOf("special:") === 0 ? v2Name : "",
        monitor: v2Monitor
      }
    }
    return { name: "", monitor: parts.length >= 2 ? parts[parts.length - 1] : "" }
  }
  if (parts.length >= 2) {
    var v1Name = parts[0]
    return {
      name: v1Name.indexOf("special:") === 0 ? v1Name : "",
      monitor: parts[parts.length - 1]
    }
  }
  return { name: "", monitor: "" }
}

function fallbackGlyphFor(appId, title) {
  var hay = (String(appId || "") + " " + String(title || "")).toLowerCase()
  if (/term|ghostty|kitty|alacritty|foot|wezterm|console/.test(hay)) return "\u{F018D}"
  if (/chrom|firefox|brave|zen|vivaldi|browser|web/.test(hay)) return "\u{F059F}"
  if (/folio|nautilus|dolphin|thunar|files/.test(hay)) return "\u{F024B}"
  if (/opro-settings|settings/.test(hay)) return "\ue615"
  if (/opro-store|opro store/.test(hay)) return "\u{F03D7}"
  if (/opro-devices|opro devices/.test(hay)) return "\u{F0322}"
  if (/opro-monitor|opro monitor/.test(hay)) return "\u{F04C5}"
  if (/opro-backup|opro backup/.test(hay)) return "\u{F006F}"
  if (/opro-network|opro network/.test(hay)) return "\u{F05A9}"
  if (/opro-disks|opro disks/.test(hay)) return "\u{F02CA}"
  if (/opro-audio|opro audio/.test(hay)) return "\u{F057E}"
  if (/code|vscode|editor|nvim|neovim|omawrite/.test(hay)) return "\u{F0A1E}"
  if (/spotify|music|vlc|mpv|media|rhythmbox/.test(hay)) return "\u{F0387}"
  return "\u{F05AF}"
}

function clampLabel(text, maxLen) {
  var limit = maxLen || 32
  var s = String(text || "").trim()
  if (s.length <= limit) return s
  return s.slice(0, limit - 1).trim() + "\u2026"
}

function extractTitleAppSegment(title) {
  var clean = String(title || "").trim()
  if (!clean) return ""
  var parts = clean.split(/\s+(?:\u2014|\u2013|-|\||\u00b7)\s+/)
  if (parts.length > 1) {
    var last = String(parts[parts.length - 1] || "").trim()
    if (last && last.length <= 28) return last
    var first = String(parts[0] || "").trim()
    if (first) return clampLabel(first, 32)
  }
  return clampLabel(clean, 32)
}

function titleCaseWords(text) {
  var words = String(text || "").split(/\s+/)
  var out = []
  for (var i = 0; i < words.length; i++) {
    var w = words[i]
    if (!w) continue
    if (w === w.toLowerCase() && /^[a-z]/.test(w)) {
      out.push(w.charAt(0).toUpperCase() + w.slice(1))
    } else {
      out.push(w)
    }
  }
  return out.join(" ")
}

function formatAppName(appId, title, desktopFallback) {
  var raw = String(appId || "").trim()
  if (!raw) {
    var fromTitle = extractTitleAppSegment(title)
    return fromTitle || String(desktopFallback || "Desktop")
  }

  if (/^chrome-.*-(Default|Profile_\d+)$/i.test(raw)) {
    var webSeg = extractTitleAppSegment(title)
    return webSeg || "Web App"
  }

  var cleaned = raw.replace(/\.desktop$/i, "")
  if (cleaned.indexOf(".") !== -1) {
    var segments = cleaned.split(".")
    var tail = String(segments[segments.length - 1] || "").trim()
    if (tail) cleaned = tail
  }
  cleaned = cleaned.replace(/[-_]+/g, " ").replace(/\s+/g, " ").trim()

  var lower = cleaned.toLowerCase()
  var overrides = {
    "code oss": "Code OSS",
    "vscode": "VS Code",
    "code": "VS Code",
    "opro-settings": "Opro Settings",
    "opro settings": "Opro Settings",
    "opro-store": "Opro Store",
    "opro store": "Opro Store",
    "opro-devices": "Opro Devices",
    "opro devices": "Opro Devices",
    "opro-monitor": "Opro Monitor",
    "opro monitor": "Opro Monitor",
    "opro-backup": "Opro Backup",
    "opro backup": "Opro Backup",
    "opro-network": "Opro Network",
    "opro network": "Opro Network",
    "opro-disks": "Opro Disks",
    "opro disks": "Opro Disks",
    "opro-audio": "Opro Audio",
    "opro audio": "Opro Audio",
    "omawrite": "Omawrite",
    "omacalc": "Omacalc"
  }
  if (overrides[lower]) return clampLabel(overrides[lower], 32)

  var formatted = titleCaseWords(cleaned)
  if (formatted) return clampLabel(formatted, 32)

  var fallbackSeg = extractTitleAppSegment(title)
  return fallbackSeg || String(desktopFallback || "Desktop")
}

function tooltipSummary(appName, windowTitle) {
  var app = String(appName || "").trim()
  var title = String(windowTitle || "").trim()
  if (!title) return app
  if (!app) return title
  if (title.toLowerCase() === app.toLowerCase()) return app
  if (title.toLowerCase().indexOf(app.toLowerCase()) !== -1) return title
  return app + " \u2014 " + title
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    sanitizeAddress: sanitizeAddress,
    isWindowOnWorkspace: isWindowOnWorkspace,
    workspaceHasWindowAddress: workspaceHasWindowAddress,
    toplevelFocusRank: toplevelFocusRank,
    pickWorkspaceToplevel: pickWorkspaceToplevel,
    parseActiveSpecial: parseActiveSpecial,
    fallbackGlyphFor: fallbackGlyphFor,
    formatAppName: formatAppName,
    tooltipSummary: tooltipSummary
  }
}
