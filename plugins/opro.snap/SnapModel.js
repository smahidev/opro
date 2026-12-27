// Pure JS model for opro.snap — ES5-compatible for QJSEngine and Node.

function getLayouts() {
  return [
    {
      id: "split50",
      digit: "1",
      titleKey: "sn.layoutSplit50",
      zones: [
        { id: "split50-left", action: "rect", x: 0.0, y: 0.0, w: 0.5, h: 1.0, labelKey: "sn.zoneLeftHalf" },
        { id: "split50-right", action: "rect", x: 0.5, y: 0.0, w: 0.5, h: 1.0, labelKey: "sn.zoneRightHalf" }
      ]
    },
    {
      id: "focus70",
      digit: "2",
      titleKey: "sn.layoutFocus70",
      zones: [
        { id: "focus70-main", action: "rect", x: 0.0, y: 0.0, w: 0.7, h: 1.0, labelKey: "sn.zoneMain70" },
        { id: "focus70-side", action: "rect", x: 0.7, y: 0.0, w: 0.3, h: 1.0, labelKey: "sn.zoneSide30" }
      ]
    },
    {
      id: "cols3",
      digit: "3",
      titleKey: "sn.layoutCols3",
      zones: [
        { id: "cols3-l", action: "rect", x: 0.0, y: 0.0, w: 1.0 / 3.0, h: 1.0, labelKey: "sn.zoneColLeft" },
        { id: "cols3-c", action: "rect", x: 1.0 / 3.0, y: 0.0, w: 1.0 / 3.0, h: 1.0, labelKey: "sn.zoneColCenter" },
        { id: "cols3-r", action: "rect", x: 2.0 / 3.0, y: 0.0, w: 1.0 / 3.0, h: 1.0, labelKey: "sn.zoneColRight" }
      ]
    },
    {
      id: "quads",
      digit: "4",
      titleKey: "sn.layoutQuads",
      zones: [
        { id: "quad-tl", action: "rect", x: 0.0, y: 0.0, w: 0.5, h: 0.5, labelKey: "sn.zoneQuadTL" },
        { id: "quad-tr", action: "rect", x: 0.5, y: 0.0, w: 0.5, h: 0.5, labelKey: "sn.zoneQuadTR" },
        { id: "quad-bl", action: "rect", x: 0.0, y: 0.5, w: 0.5, h: 0.5, labelKey: "sn.zoneQuadBL" },
        { id: "quad-br", action: "rect", x: 0.5, y: 0.5, w: 0.5, h: 0.5, labelKey: "sn.zoneQuadBR" }
      ]
    },
    {
      id: "stageCenter",
      digit: "5",
      titleKey: "sn.layoutStage",
      zones: [
        { id: "stage-center", action: "rect", x: 0.125, y: 0.075, w: 0.75, h: 0.85, labelKey: "sn.zoneStage" }
      ]
    },
    {
      id: "maxRestore",
      digit: "6",
      titleKey: "sn.layoutMaxRestore",
      zones: [
        { id: "zone-max", action: "maximize", x: 0.0, y: 0.0, w: 0.5, h: 1.0, labelKey: "sn.zoneMaximize" },
        { id: "zone-restore", action: "restore", x: 0.5, y: 0.0, w: 0.5, h: 1.0, labelKey: "sn.zoneRestore" }
      ]
    }
  ]
}

function flattenZones(layouts) {
  var list = Array.isArray(layouts) ? layouts : getLayouts()
  var out = []
  var flatIdx = 0
  for (var li = 0; li < list.length; li++) {
    var lay = list[li]
    var zones = lay && Array.isArray(lay.zones) ? lay.zones : []
    for (var zi = 0; zi < zones.length; zi++) {
      out.push({
        flatIndex: flatIdx++,
        layoutIndex: li,
        zoneIndex: zi,
        layoutId: lay.id,
        digit: lay.digit,
        zone: zones[zi]
      })
    }
  }
  return out
}

function findFlatIndexForDigit(flatList, digitStr, currentFlatIndex) {
  var list = Array.isArray(flatList) ? flatList : flattenZones()
  var d = String(digitStr || "").trim()
  var matches = []
  for (var i = 0; i < list.length; i++) {
    if (String(list[i].digit) === d) matches.push(i)
  }
  if (matches.length === 0) return currentFlatIndex
  var curPos = matches.indexOf(currentFlatIndex)
  if (curPos >= 0) return matches[(curPos + 1) % matches.length]
  return matches[0]
}

function sanitizeAddress(addr) {
  var clean = String(addr || "").trim()
  if (!clean) return ""
  if (clean.indexOf("0x") !== 0 && clean.indexOf("0X") !== 0) clean = "0x" + clean
  return /^0x[0-9a-fA-F]+$/.test(clean) ? clean.toLowerCase() : ""
}

function computePixelRect(zone, monX, monY, monW, monH, outerGap, barPos, barReservePx) {
  var gap = (typeof outerGap === "number" && isFinite(outerGap) && outerGap >= 0) ? outerGap : 14
  var reserve = (typeof barReservePx === "number" && isFinite(barReservePx) && barReservePx >= 0) ? barReservePx : 46
  var bPos = String(barPos || "top").toLowerCase().trim()

  var wx = (typeof monX === "number" ? monX : 0) + gap
  var wy = (typeof monY === "number" ? monY : 0) + gap
  var ww = Math.max(320, (typeof monW === "number" ? monW : 1920) - gap * 2)
  var wh = Math.max(240, (typeof monH === "number" ? monH : 1080) - gap * 2)

  if (bPos === "top") {
    wy += reserve
    wh = Math.max(240, wh - reserve)
  } else if (bPos === "bottom") {
    wh = Math.max(240, wh - reserve)
  } else if (bPos === "left") {
    wx += reserve
    ww = Math.max(320, ww - reserve)
  } else if (bPos === "right") {
    ww = Math.max(320, ww - reserve)
  }

  var action = zone && zone.action ? String(zone.action) : "rect"
  if (action === "maximize") {
    return { x: Math.round(wx), y: Math.round(wy), w: Math.round(ww), h: Math.round(wh) }
  }

  var zx = zone ? Number(zone.x) : 0
  var zy = zone ? Number(zone.y) : 0
  var zw = zone ? Number(zone.w) : 1
  var zh = zone ? Number(zone.h) : 1

  var innerGap = Math.max(6, Math.round((gap * 0.65) / 2) * 2)
  var halfGap = innerGap / 2

  var leftPad = zx > 0.001 ? halfGap : 0
  var rightPad = (zx + zw) < 0.999 ? halfGap : 0
  var topPad = zy > 0.001 ? halfGap : 0
  var botPad = (zy + zh) < 0.999 ? halfGap : 0

  var px = Math.round(wx + zx * ww + leftPad)
  var py = Math.round(wy + zy * wh + topPad)
  var pw = Math.max(160, Math.round(zw * ww - leftPad - rightPad))
  var ph = Math.max(120, Math.round(zh * wh - topPad - botPad))

  return { x: px, y: py, w: pw, h: ph }
}

function buildDispatchCommands(address, zone, pixelRect) {
  var addr = sanitizeAddress(address)
  if (!addr || !zone) return []
  var action = String(zone.action || "rect")
  var winRef = "window = \"address:" + addr + "\""

  if (action === "restore") {
    return [
      "hl.dsp.window.float({ action = \"off\", " + winRef + " })",
      "hl.dsp.focus({ " + winRef + " })"
    ]
  }

  if (!pixelRect || !(pixelRect.w > 0) || !(pixelRect.h > 0)) return []
  var w = Math.round(pixelRect.w)
  var h = Math.round(pixelRect.h)
  var x = Math.round(pixelRect.x)
  var y = Math.round(pixelRect.y)
  return [
    "hl.dsp.window.float({ action = \"on\", " + winRef + " })",
    "hl.dsp.window.resize({ x = " + w + ", y = " + h + ", relative = false, " + winRef + " })",
    "hl.dsp.window.move({ x = " + x + ", y = " + y + ", relative = false, " + winRef + " })",
    "hl.dsp.focus({ " + winRef + " })"
  ]
}

function buildLuaBatch(address, zone, pixelRect) {
  var cmds = buildDispatchCommands(address, zone, pixelRect)
  if (cmds.length === 0) return ""
  var body = []
  for (var i = 0; i < cmds.length; i++) {
    body.push("hl.dispatch(" + cmds[i] + ")")
  }
  return "function() " + body.join(" ") + " end"
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    getLayouts: getLayouts,
    flattenZones: flattenZones,
    findFlatIndexForDigit: findFlatIndexForDigit,
    sanitizeAddress: sanitizeAddress,
    computePixelRect: computePixelRect,
    buildDispatchCommands: buildDispatchCommands,
    buildLuaBatch: buildLuaBatch
  };
}
