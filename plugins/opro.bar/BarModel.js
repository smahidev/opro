// Shared layout helpers for opro.bar.

var sections = ["left", "centerBegin", "center", "centerEnd", "right", "tray"]

// Qt6/QML may hand over list values wrapped as V4ReferenceObject/QVariantList
// where Array.isArray() returns false even though .length and indexing work.
function isArrayLike(value) {
  return !!value && typeof value === "object" && typeof value.length === "number" && value.length >= 0
}

function isPlainObject(value) {
  return !!value && typeof value === "object" && !isArrayLike(value)
}

// Recursively convert QML/Qt reference objects into plain native JS arrays and objects.
function normalizeValue(value) {
  if (value === null || value === undefined) return value
  if (isArrayLike(value)) {
    var arr = []
    for (var i = 0; i < value.length; i++) {
      arr.push(normalizeValue(value[i]))
    }
    return arr
  }
  if (typeof value === "object") {
    var obj = {}
    for (var key in value) {
      obj[key] = normalizeValue(value[key])
    }
    return obj
  }
  return value
}

function normalizeLayout(layout) {
  var result = {}
  for (var s = 0; s < sections.length; s++) {
    var name = sections[s]
    var raw = isPlainObject(layout) ? layout[name] : null
    result[name] = isArrayLike(raw) ? normalizeValue(raw) : []
  }
  return result
}

function normalizePosition(value) {
  var next = String(value || "").trim().toLowerCase()
  return /^(top|bottom|left|right)$/.test(next) ? next : "top"
}

function normalizeBackground(value) {
  var next = String(value || "").trim().toLowerCase()
  return /^(opaque|glassy|none)$/.test(next) ? next : "glassy"
}

function normalizeStyle(value) {
  var next = String(value || "").trim().toLowerCase()
  return /^(hybrid|macos|windows)$/.test(next) ? next : "hybrid"
}

function entryId(entry) {
  if (typeof entry === "string") return entry
  if (isPlainObject(entry) && entry.id !== undefined && entry.id !== null) {
    return String(entry.id)
  }
  return ""
}

function entrySettings(entry) {
  if (!isPlainObject(entry)) return {}
  var copy = {}
  for (var key in entry) {
    if (key === "id") continue
    copy[key] = normalizeValue(entry[key])
  }
  return copy
}

function canonicalWidgetId(id) {
  var text = String(id || "").trim()
  if (text === "") return ""
  return text
}

function sectionEntries(layout, sectionName) {
  if (!isPlainObject(layout)) return []
  var raw = layout[sectionName]
  return isArrayLike(raw) ? normalizeValue(raw) : []
}

function slotEdge(count, index, defaultEdge, firstEdge, lastEdge) {
  if (count < 2) return defaultEdge
  if (firstEdge && index === 0) return firstEdge
  if (lastEdge && index === count - 1) return lastEdge
  return defaultEdge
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

function parseTooltipSpec(text, shortcut) {
  var label = String(text || "").trim()
  var explicitSc = String(shortcut || "").trim()
  if (explicitSc) {
    return {
      label: label,
      shortcut: explicitSc,
      keys: splitShortcutKeys(explicitSc)
    }
  }
  var m = label.match(/^(.*?)\s*\(((?:Super|Ctrl|Control|Alt|Shift|Esc|Escape|Tab|Space|Return|Enter|Print|XF86\w+|F(?:1[0-2]|[1-9]))(?:\s*\+\s*[^\s()]+){0,3})\)\s*$/i)
  if (m && String(m[1] || "").trim()) {
    var extracted = String(m[2] || "").trim()
    return {
      label: String(m[1] || "").trim(),
      shortcut: extracted,
      keys: splitShortcutKeys(extracted)
    }
  }
  return {
    label: label,
    shortcut: "",
    keys: []
  }
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    normalizeLayout: normalizeLayout,
    normalizePosition: normalizePosition,
    normalizeBackground: normalizeBackground,
    normalizeStyle: normalizeStyle,
    entryId: entryId,
    entrySettings: entrySettings,
    canonicalWidgetId: canonicalWidgetId,
    sectionEntries: sectionEntries,
    slotEdge: slotEdge,
    splitShortcutKeys: splitShortcutKeys,
    parseTooltipSpec: parseTooltipSpec
  };
}
