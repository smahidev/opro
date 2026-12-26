// Shared layout helpers for pro.bar.

var sections = ["left", "centerBegin", "center", "centerEnd", "right", "tray"]

function isPlainObject(value) {
  return !!value && typeof value === "object" && !Array.isArray(value)
}

function normalizePosition(value) {
  var next = String(value || "").trim().toLowerCase()
  return /^(top|bottom|left|right)$/.test(next) ? next : "top"
}

function normalizeBackground(value) {
  var next = String(value || "").trim().toLowerCase()
  return /^(opaque|glassy|none)$/.test(next) ? next : "glassy"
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
    copy[key] = entry[key]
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
  return Array.isArray(raw) ? raw : []
}

function slotEdge(count, index, defaultEdge, firstEdge, lastEdge) {
  if (count < 2) return defaultEdge
  if (firstEdge && index === 0) return firstEdge
  if (lastEdge && index === count - 1) return lastEdge
  return defaultEdge
}
