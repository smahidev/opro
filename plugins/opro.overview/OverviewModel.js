// Pure JS model for opro.overview — ES5-compatible for QJSEngine and Node.

function buildWorkspaces(workspaces, windows, activeWsId) {
  var wsInput = Array.isArray(workspaces) ? workspaces : []
  var winInput = Array.isArray(windows) ? windows : []
  var activeId = (typeof activeWsId === "number" && activeWsId >= 1) ? activeWsId : 1

  var counts = ({})
  for (var wi = 0; wi < winInput.length; wi++) {
    var win = winInput[wi]
    if (!win) continue
    var wid = typeof win.workspaceId === "number" ? win.workspaceId : 1
    if (wid >= 1 && wid <= 10) {
      counts[wid] = (counts[wid] || 0) + 1
    }
  }

  var ids = [1, 2, 3, 4, 5]
  if (activeId >= 1 && activeId <= 10 && ids.indexOf(activeId) === -1) ids.push(activeId)
  for (var si = 0; si < wsInput.length; si++) {
    var ws = wsInput[si]
    var sid = ws && typeof ws.id === "number" ? ws.id : -1
    if (sid >= 1 && sid <= 10 && ids.indexOf(sid) === -1) ids.push(sid)
  }
  for (var k in counts) {
    var nk = parseInt(k, 10)
    if (!isNaN(nk) && nk >= 1 && nk <= 10 && ids.indexOf(nk) === -1) ids.push(nk)
  }
  ids.sort(function(a, b) { return a - b })

  var list = []
  var occupiedMap = ({})
  for (var i = 0; i < ids.length; i++) {
    var id = ids[i]
    var cnt = counts[id] || 0
    if (cnt > 0) occupiedMap[id] = true
    list.push({
      id: id,
      active: id === activeId,
      windowCount: cnt
    })
  }

  var nextFreeId = 1
  for (var f = 1; f <= 10; f++) {
    if (!occupiedMap[f]) {
      nextFreeId = f
      break
    }
  }

  return {
    list: list,
    nextFreeId: nextFreeId
  }
}

function filterWindows(windows, workspaceFilterId, query) {
  var list = Array.isArray(windows) ? windows : []
  var filterWs = (typeof workspaceFilterId === "number" && workspaceFilterId > 0) ? workspaceFilterId : 0
  var q = String(query || "").trim().toLowerCase()

  var out = []
  for (var i = 0; i < list.length; i++) {
    var w = list[i]
    if (!w) continue
    var title = String(w.title || "").trim()
    if (!title) continue
    var wid = typeof w.workspaceId === "number" ? w.workspaceId : 1
    if (filterWs > 0 && wid !== filterWs) continue
    if (q) {
      var hay = (title + " " + String(w.appId || "")).toLowerCase()
      if (hay.indexOf(q) === -1) continue
    }
    out.push(w)
  }
  return out
}

function computeColumns(count, availableWidth, cardWidth, spacing) {
  var c = Math.max(1, count || 1)
  var avail = Math.max(cardWidth || 280, availableWidth || 800)
  var cw = Math.max(120, cardWidth || 296)
  var sp = Math.max(0, spacing || 14)
  var maxFit = Math.max(1, Math.min(4, Math.floor((avail + sp) / (cw + sp))))
  return Math.max(1, Math.min(maxFit, c))
}

if (typeof module !== "undefined") {
  module.exports = {
    buildWorkspaces: buildWorkspaces,
    filterWindows: filterWindows,
    computeColumns: computeColumns
  }
}
