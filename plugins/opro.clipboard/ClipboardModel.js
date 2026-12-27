// Pure JS model for opro.clipboard — ES5-compatible for QJSEngine and Node.

function normalizeEntry(value) {
  if (typeof value === "string") {
    return value.trim().length > 0 ? { type: "text", text: value } : null
  }
  if (!value || typeof value !== "object") return null

  var type = String(value.type || value.kind || "")
  if (type === "text") {
    var text = String(value.text || "")
    if (text.trim().length === 0) return null
    var textEntry = { type: "text", text: text }
    if (value.capturedAt !== undefined && value.capturedAt !== null) {
      textEntry.capturedAt = String(value.capturedAt)
    }
    return textEntry
  }

  if (type === "image") {
    var path = String(value.path || "")
    if (!path) return null
    var imgEntry = {
      type: "image",
      path: path,
      mime: String(value.mime || "image/png")
    }
    if (value.capturedAt !== undefined && value.capturedAt !== null) {
      imgEntry.capturedAt = String(value.capturedAt)
    }
    if (value.inode !== undefined && value.inode !== null && /^\d+$/.test(String(value.inode))) {
      imgEntry.inode = String(value.inode)
    }
    if (value.gen !== undefined && value.gen !== null && /^\d+$/.test(String(value.gen))) {
      imgEntry.gen = Number(value.gen)
    }
    return imgEntry
  }

  return null
}

function entryKey(entry) {
  if (!entry) return ""
  if (entry.type === "image") return "image:" + String(entry.path || "")
  return "text:" + String(entry.text || "")
}

function parseHistory(raw) {
  try {
    var parsed = JSON.parse(String(raw || "[]"))
    if (!Array.isArray(parsed)) return []
    var out = []
    for (var i = 0; i < parsed.length; i++) {
      var n = normalizeEntry(parsed[i])
      if (n) out.push(n)
    }
    return out
  } catch (e) {
    return []
  }
}

function addEntry(history, entry, limit) {
  var normalized = normalizeEntry(entry)
  var max = (typeof limit === "number" && isFinite(limit) && limit >= 0) ? Math.floor(limit) : 500
  if (!normalized) return Array.isArray(history) ? history.slice(0, max) : []
  if (max === 0) return []

  var key = entryKey(normalized)
  var next = [normalized]
  var values = Array.isArray(history) ? history : []

  for (var i = 0; i < values.length && next.length < max; i++) {
    var existing = normalizeEntry(values[i])
    if (!existing) continue
    if (entryKey(existing) === key) {
      if (normalized.type === "image" && existing.gen && (!normalized.gen || existing.gen > normalized.gen)) {
        normalized.gen = existing.gen
        if (existing.inode) normalized.inode = existing.inode
      }
      continue
    }
    next.push(existing)
  }

  return next
}

function removeEntryAt(history, index) {
  var values = Array.isArray(history) ? history : []
  var target = Number(index)
  if (isNaN(target) || target < 0 || target >= values.length) return values.slice()
  var next = values.slice()
  next.splice(target, 1)
  return next
}

function clearUnpinned(history, pinnedMap) {
  var values = Array.isArray(history) ? history : []
  var pins = (pinnedMap && typeof pinnedMap === "object") ? pinnedMap : {}
  var out = []
  for (var i = 0; i < values.length; i++) {
    var e = normalizeEntry(values[i])
    if (!e) continue
    if (pins[entryKey(e)]) out.push(e)
  }
  return out
}

function removedImageEntries(previousHistory, nextHistory, imageDir) {
  var dir = String(imageDir || "").replace(/\/+$/, "")
  if (!dir) return []
  var prefix = dir + "/"
  var kept = {}
  var next = Array.isArray(nextHistory) ? nextHistory : []
  for (var i = 0; i < next.length; i++) {
    var entry = next[i]
    if (entry && entry.type === "image" && entry.path) kept[String(entry.path)] = true
  }

  var removed = []
  var seen = {}
  var prev = Array.isArray(previousHistory) ? previousHistory : []
  for (var j = 0; j < prev.length; j++) {
    var oldEntry = prev[j]
    if (!oldEntry || oldEntry.type !== "image" || !oldEntry.path || !oldEntry.inode) continue
    var path = String(oldEntry.path)
    if (kept[path] || seen[path] || path.indexOf(prefix) !== 0) continue
    var name = path.substring(prefix.length)
    if (!name || name === "." || name === ".." || name.indexOf("/") >= 0) continue
    seen[path] = true
    removed.push({ path: path, inode: String(oldEntry.inode) })
  }
  return removed
}

function normalizeHexColor(text) {
  var s = String(text || "").trim()
  var m6 = s.match(/^#([0-9a-fA-F]{6})$/)
  var hex = ""
  if (m6) {
    hex = "#" + m6[1].toLowerCase()
  } else {
    var m3 = s.match(/^#([0-9a-fA-F]{3})$/)
    if (!m3) return null
    var c = m3[1].toLowerCase()
    hex = "#" + c.charAt(0) + c.charAt(0) + c.charAt(1) + c.charAt(1) + c.charAt(2) + c.charAt(2)
  }
  var r = parseInt(hex.slice(1, 3), 16)
  var g = parseInt(hex.slice(3, 5), 16)
  var b = parseInt(hex.slice(5, 7), 16)
  return {
    hex: hex,
    rgb: "rgb(" + r + ", " + g + ", " + b + ")"
  }
}

function classifyEntry(entry) {
  if (!entry) return "text"
  if (entry.type === "image") return "image"
  var raw = String(entry.text || "").trim()
  if (normalizeHexColor(raw)) return "color"
  if (/^https?:\/\/\S+$/i.test(raw) || /^file:\/\/\S+$/i.test(raw)) return "link"
  return "text"
}

function fileNameFor(path) {
  var clean = String(path || "").trim()
  if (!clean) return "Image"
  var parts = clean.split("/")
  return parts[parts.length - 1] || clean
}

function buildDisplayItems(history, pinnedMap, category, query) {
  var list = Array.isArray(history) ? history : []
  var pins = (pinnedMap && typeof pinnedMap === "object") ? pinnedMap : {}
  var cat = String(category || "all").toLowerCase().trim()
  var q = String(query || "").toLowerCase().trim()

  var counts = { all: 0, pinned: 0, text: 0, images: 0, links: 0 }
  var pinnedOut = []
  var unpinnedOut = []

  for (var i = 0; i < list.length; i++) {
    var e = normalizeEntry(list[i])
    if (!e) continue
    var key = entryKey(e)
    var isPinned = !!pins[key]
    var kind = classifyEntry(e)
    var tabCat = kind === "image" ? "images" : (kind === "link" ? "links" : "text")

    counts.all += 1
    if (isPinned) counts.pinned += 1
    counts[tabCat] += 1

    if (cat === "pinned" && !isPinned) continue
    if (cat === "text" && tabCat !== "text") continue
    if (cat === "images" && tabCat !== "images") continue
    if (cat === "links" && tabCat !== "links") continue

    var fullText = e.type === "image" ? "" : String(e.text || "")
    var colorInfo = kind === "color" ? normalizeHexColor(fullText.trim()) : null
    var title = ""
    var subtitle = ""
    var charCount = fullText.length
    var lineCount = fullText ? fullText.split(/\r?\n/).length : 0

    if (kind === "image") {
      title = fileNameFor(e.path)
      subtitle = String(e.mime || "image/png")
    } else if (kind === "color" && colorInfo) {
      title = colorInfo.hex
      subtitle = colorInfo.rgb
    } else if (kind === "link") {
      var trimmedLink = fullText.trim()
      title = trimmedLink.replace(/^https?:\/\//i, "").slice(0, 72)
      var schemeMatch = trimmedLink.match(/^([a-zA-Z]+):\/\//)
      subtitle = schemeMatch ? schemeMatch[1].toUpperCase() + " link" : "Link"
    } else {
      title = fullText.replace(/[\r\n\t]+/g, " ").replace(/\s+/g, " ").trim().slice(0, 88)
      subtitle = lineCount > 1 ? (lineCount + " lines · " + charCount + " chars") : (charCount + " chars")
    }

    var hay = (fullText + " " + title + " " + subtitle + " " + kind + " " + String(e.path || "")).toLowerCase()
    if (q && hay.indexOf(q) < 0) continue

    var row = {
      key: key,
      historyIndex: i,
      type: e.type,
      kind: kind,
      tabCategory: tabCat,
      title: title,
      subtitle: subtitle,
      fullText: fullText,
      path: e.type === "image" ? String(e.path || "") : (kind === "link" ? fullText.trim() : ""),
      mime: String(e.mime || ""),
      colorHex: colorInfo ? colorInfo.hex : "",
      rgbLabel: colorInfo ? colorInfo.rgb : "",
      pinned: isPinned,
      charCount: charCount,
      lineCount: lineCount,
      capturedAt: String(e.capturedAt || "")
    }
    if (isPinned) pinnedOut.push(row)
    else unpinnedOut.push(row)
  }

  return {
    items: pinnedOut.concat(unpinnedOut),
    counts: counts
  }
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    normalizeEntry: normalizeEntry,
    entryKey: entryKey,
    parseHistory: parseHistory,
    addEntry: addEntry,
    removeEntryAt: removeEntryAt,
    clearUnpinned: clearUnpinned,
    removedImageEntries: removedImageEntries,
    normalizeHexColor: normalizeHexColor,
    classifyEntry: classifyEntry,
    buildDisplayItems: buildDisplayItems
  };
}
