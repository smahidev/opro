pragma Singleton

import QtQuick
import Quickshell

QtObject {
  id: root

  readonly property string _standaloneShim:
    "export PATH=\"$HOME/.local/bin:$PATH\"; "


  function itemContainsPoint(target, source, x, y) {
    if (!target || !target.contains(target.mapFromItem(source, x, y))) return false
    for (var item = target; item; item = item.parent) {
      if (!item.visible || item.opacity === 0 || !item.enabled) return false
      if (item.clip && !item.contains(item.mapFromItem(source, x, y))) return false
    }
    return true
  }

  function clamp(value, min, max) {
    var n = Number(value)
    if (!isFinite(n)) return min
    return Math.max(min, Math.min(max, n))
  }

  function clampAlpha(value) {
    return clamp(value, 0, 1)
  }

  function wheelSteps(accumulator, delta) {
    if (delta === undefined) {
      return accumulator ? (accumulator > 0 ? 1 : -1) : 0
    }
    var d = Math.max(-120, Math.min(120, delta))
    var acc = (accumulator * d < 0) ? 0 : accumulator
    var total = acc + d
    var steps = total < 0 ? Math.ceil(total / 120) : Math.floor(total / 120)
    return { steps: steps, remainder: total - steps * 120 }
  }

  function clampContentY(flick, y) {
    var bottom = flick.originY + Math.max(0, flick.contentHeight - flick.height)
    flick.contentY = Math.max(flick.originY, Math.min(bottom, y))
  }

  function wheelScroll(flick, event, step) {
    var delta = event.pixelDelta.y * 3.0 || event.angleDelta.y / 120 * step
    clampContentY(flick, flick.contentY - delta)
    event.accepted = true
  }

  function mix(a, b, t) {
    return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t)
  }

  function alpha(c, opacity) {
    var a = clampAlpha(opacity)
    if (!c) return Qt.rgba(0, 0, 0, a)
    if (typeof c === "string") c = Qt.color(c)
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  function luminance(color) {
    if (!color) return 0
    function channel(value) {
      var c = Number(value)
      if (!isFinite(c)) return 0
      return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(color.r) + 0.7152 * channel(color.g) + 0.0722 * channel(color.b)
  }

  function fileUrl(path) {
    var p = String(path || "")
    if (!p) return ""
    if (p.indexOf("://") !== -1) return p
    return "file://" + p.split("/").map(encodeURIComponent).join("/").replace(/^%2F/, "/")
  }

  function isVideoPath(path) {
    return /\.(mp4|m4v|mov|webm|mkv|avi)$/i.test(String(path || ""))
  }

  function shellQuote(value) {
    return "'" + String(value === undefined || value === null ? "" : value).replace(/'/g, "'\\''") + "'"
  }

  function _translateArgv(argv) {
    return Array.isArray(argv) ? argv : []
  }

  function execDetached(command) {
    if (Array.isArray(command)) {
      execArgv(command)
      return
    }
    var cmd = String(command || "").trim()
    if (!cmd) return
    Quickshell.execDetached(["env", "-u", "MALLOC_CONF", "bash", "-lc", _standaloneShim + cmd])
  }

  function execArgv(argv) {
    if (!Array.isArray(argv) || argv.length === 0) return
    var cmd = _translateArgv(argv)
    Quickshell.execDetached(["env", "-u", "MALLOC_CONF", "bash", "-lc", _standaloneShim + 'exec "$@"', "bash"].concat(cmd))
  }

  function isPlainObject(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value)
  }

  function canonicalWidgetId(id) {
    return String(id || "")
  }

  function decodeBase64(value) {
    var s = String(value || "")
    if (!s) return ""
    try { return Qt.atob(s) } catch (e) { return "" }
  }

  function cloneJson(value) {
    return JSON.parse(JSON.stringify(value === undefined ? null : value))
  }

  function parseModuleJson(raw) {
    var text = String(raw || "").trim()
    if (!text) return {}
    var lines = text.split("\n")
    try {
      return JSON.parse(lines[lines.length - 1])
    } catch (e) {
      return { text: text }
    }
  }

  function readingKey(event, vim) {
    if (typeof event === "string") return event.trim().toLowerCase()
    var key = event.key
    if (vim && (key === Qt.Key_H || event.text === "h")) key = Qt.Key_Left
    else if (vim && (key === Qt.Key_L || event.text === "l")) key = Qt.Key_Right
    return key
  }

  function editsFilter(event, text) {
    if (!text) return false
    if (event.modifiers & (Qt.AltModifier | Qt.MetaModifier)) return false
    if (event.key === Qt.Key_U) return event.modifiers === Qt.ControlModifier
    return event.key === Qt.Key_Backspace
  }

  function editedFilter(event, text) {
    if (event.key === Qt.Key_U) return ""
    if (event.modifiers & Qt.ControlModifier) return text.replace(/\s+$/, "").replace(/\S+$/, "")
    return text.slice(0, -1)
  }
}
