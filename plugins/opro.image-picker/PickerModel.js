function sanitizeLabel(text) {
  var clean = String(text || "").replace(/[\r\n\t\x00-\x1f]/g, " ").replace(/\s+/g, " ").trim()
  if (clean.length > 120) clean = clean.slice(0, 117) + "..."
  return clean
}

function formatTitle(slugOrFilename) {
  var s = String(slugOrFilename || "").split("/").pop()
  s = s.replace(/\.[^/.]+$/, "")
  s = s.replace(/^\d+[-_]+/, "")
  var parts = s.split(/[-_]+/)
  var out = []
  for (var i = 0; i < parts.length; i++) {
    var p = parts[i]
    if (!p) continue
    out.push(p.charAt(0).toUpperCase() + p.slice(1))
  }
  return out.join(" ") || s
}

function resolutionTier(w, h) {
  var width = Number(w) || 0
  var height = Number(h) || 0
  var maxDim = Math.max(width, height)
  if (maxDim >= 5000) return "5K"
  if (maxDim >= 3800) return "4K"
  if (maxDim >= 2500) return "QHD"
  if (maxDim >= 1900) return "FHD"
  return ""
}

function resolutionLabel(w, h) {
  var width = Number(w) || 0
  var height = Number(h) || 0
  if (width <= 0 || height <= 0) return ""
  var dims = String(width) + "×" + String(height)
  var tier = resolutionTier(width, height)
  return tier ? (dims + " · " + tier) : dims
}

function filterThemes(themes, category, query) {
  var list = Array.isArray(themes) ? themes : []
  var cat = String(category || "all")
  var needle = String(query || "").trim().toLowerCase()
  var counts = { all: 0, opro: 0, omarchy: 0, dark: 0, light: 0 }
  var filtered = []

  for (var i = 0; i < list.length; i++) {
    var t = list[i]
    if (!t) continue
    var hay = (String(t.name || "") + " " + String(t.slug || "") + " " + String(t.modeLabel || "") + " " + (t.isOpro ? "opro" : "omarchy")).toLowerCase()
    if (needle && hay.indexOf(needle) === -1) continue

    counts.all += 1
    if (t.isOpro) counts.opro += 1
    else counts.omarchy += 1
    if (t.isLight) counts.light += 1
    else counts.dark += 1

    var matchCat = (cat === "all")
      || (cat === "opro" && !!t.isOpro)
      || (cat === "omarchy" && !t.isOpro)
      || (cat === "dark" && !t.isLight)
      || (cat === "light" && !!t.isLight)
    if (matchCat) filtered.push(t)
  }

  return { items: filtered, counts: counts }
}

function filterThemeFamilies(families, category, query) {
  var list = Array.isArray(families) ? families : []
  var cat = String(category || "all")
  var needle = String(query || "").trim().toLowerCase()
  var counts = { all: 0, opro: 0, omarchy: 0 }
  var filtered = []

  for (var i = 0; i < list.length; i++) {
    var f = list[i]
    if (!f) continue
    var dSlug = f.dark && f.dark.slug ? String(f.dark.slug) : ""
    var lSlug = f.light && f.light.slug ? String(f.light.slug) : ""
    var hay = (String(f.name || "") + " " + String(f.familyId || "") + " " + dSlug + " " + lSlug + " " + (f.isOpro ? "opro" : "omarchy") + " dark light").toLowerCase()
    if (needle && hay.indexOf(needle) === -1) continue

    counts.all += 1
    if (f.isOpro) counts.opro += 1
    else counts.omarchy += 1

    var matchCat = (cat === "all")
      || (cat === "opro" && !!f.isOpro)
      || (cat === "omarchy" && !f.isOpro)
    if (matchCat) filtered.push(f)
  }

  return { items: filtered, counts: counts }
}

function filterWallpapers(wallpapers, scope, query) {
  var list = Array.isArray(wallpapers) ? wallpapers : []
  var mode = String(scope || "current")
  var needle = String(query || "").trim().toLowerCase()
  var counts = { current: 0, all: 0 }
  var filtered = []

  for (var i = 0; i < list.length; i++) {
    var w = list[i]
    if (!w) continue
    var hay = (String(w.title || "") + " " + String(w.fileName || "") + " " + String(w.themeName || "") + " " + String(w.themeSlug || "")).toLowerCase()
    if (needle && hay.indexOf(needle) === -1) continue

    counts.all += 1
    if (w.isCurrentTheme) counts.current += 1

    if (mode === "all" || (mode === "current" && w.isCurrentTheme)) {
      filtered.push(w)
    }
  }

  return { items: filtered, counts: counts }
}

function parseGenericRows(rowsText, selectedImage) {
  var rawLines = String(rowsText || "").split("\n")
  var seen = {}
  var out = []
  var sel = String(selectedImage || "")

  for (var i = 0; i < rawLines.length; i++) {
    var line = rawLines[i].trim()
    if (!line) continue
    var cols = line.split("\t")
    var filePath = String(cols[0] || "")
    if (!filePath || seen[filePath]) continue
    seen[filePath] = true
    var thumbPath = String(cols[1] || filePath)
    var fileName = filePath.split("/").pop()
    out.push({
      filePath: filePath,
      thumbnailPath: thumbPath,
      fileName: fileName,
      title: formatTitle(fileName),
      isActive: Boolean(sel && filePath === sel)
    })
  }
  return out
}

function stepGridIndex(currentIndex, count, columns, direction) {
  var total = Number(count) || 0
  if (total <= 0) return 0
  var cols = Math.max(1, Number(columns) || 1)
  var cur = Math.max(0, Math.min(total - 1, Number(currentIndex) || 0))
  var dir = String(direction || "")

  if (dir === "home") return 0
  if (dir === "end") return total - 1
  if (dir === "left") return cur > 0 ? cur - 1 : total - 1
  if (dir === "right") return cur + 1 < total ? cur + 1 : 0
  if (dir === "up") {
    var upIdx = cur - cols
    return upIdx >= 0 ? upIdx : cur
  }
  if (dir === "down") {
    var downIdx = cur + cols
    if (downIdx < total) return downIdx
    var curRow = Math.floor(cur / cols)
    var lastRow = Math.floor((total - 1) / cols)
    return curRow < lastRow ? (total - 1) : cur
  }
  return cur
}

function findActiveIndex(items, mode, activeTheme, activeWallpaper, selectedImage) {
  var list = Array.isArray(items) ? items : []
  if (list.length === 0) return 0
  var m = String(mode || "themes")
  var themeSlug = String(activeTheme || "")
  var wallPath = String(activeWallpaper || "")
  var selPath = String(selectedImage || "")

  for (var i = 0; i < list.length; i++) {
    var it = list[i]
    if (!it) continue
    if (m === "themes") {
      if (it.isActive || (themeSlug && it.slug === themeSlug)
          || (themeSlug && it.dark && it.dark.slug === themeSlug)
          || (themeSlug && it.light && it.light.slug === themeSlug)) {
        return i
      }
    } else if (m === "backgrounds") {
      if (it.isActive || (wallPath && it.filePath === wallPath) || (selPath && it.filePath === selPath)) return i
    } else {
      if (it.isActive || (selPath && it.filePath === selPath)) return i
    }
  }
  return 0
}

function canDeleteTheme(item) {
  return Boolean(item && item.isDeletable === true)
}

if (typeof module !== "undefined") {
  module.exports = {
    sanitizeLabel: sanitizeLabel,
    formatTitle: formatTitle,
    resolutionTier: resolutionTier,
    resolutionLabel: resolutionLabel,
    filterThemes: filterThemes,
    filterThemeFamilies: filterThemeFamilies,
    filterWallpapers: filterWallpapers,
    parseGenericRows: parseGenericRows,
    stepGridIndex: stepGridIndex,
    findActiveIndex: findActiveIndex,
    canDeleteTheme: canDeleteTheme
  }
}
