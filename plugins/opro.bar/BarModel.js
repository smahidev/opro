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
