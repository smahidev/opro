// Pure JS model for opro.switcher — ES5-compatible for QJSEngine and Node.

function orderWindows(windows, mruAddresses) {
  var list = Array.isArray(windows) ? windows : []
  var mru = Array.isArray(mruAddresses) ? mruAddresses : []

  var valid = []
  for (var i = 0; i < list.length; i++) {
    var w = list[i]
    if (!w) continue
    var title = String(w.title || "").trim()
    if (!title) continue
    valid.push({
      item: w,
      origIdx: i,
      active: !!w.active,
      mruIdx: mru.indexOf(String(w.address || ""))
    })
  }

  valid.sort(function(a, b) {
    if (a.active !== b.active) return a.active ? -1 : 1
    var aHasMru = a.mruIdx >= 0
    var bHasMru = b.mruIdx >= 0
    if (aHasMru && bHasMru && a.mruIdx !== b.mruIdx) return a.mruIdx - b.mruIdx
    if (aHasMru !== bHasMru) return aHasMru ? -1 : 1
    return a.origIdx - b.origIdx
  })

  var out = []
  for (var j = 0; j < valid.length; j++) out.push(valid[j].item)
  return out
}

function stepIndex(current, count, delta) {
  if (!count || count <= 0) return 0
  var d = typeof delta === "number" ? delta : 1
  return ((current + d) % count + count) % count
}

function initialIndex(count, step) {
  if (!count || count <= 1) return 0
  var s = typeof step === "number" ? step : 1
  if (s < 0) return count - 1
  return 1
}

if (typeof module !== "undefined") {
  module.exports = {
    orderWindows: orderWindows,
    stepIndex: stepIndex,
    initialIndex: initialIndex
  }
}
