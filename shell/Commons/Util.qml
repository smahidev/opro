pragma Singleton

import QtQuick
import Quickshell

QtObject {
  id: root

  function alpha(c, a) {
    const col = Qt.color(c)
    return Qt.rgba(col.r, col.g, col.b, Math.max(0, Math.min(1, Number(a))))
  }

  function clamp(v, lo, hi) {
    const n = Number(v)
    return Math.max(Number(lo), Math.min(Number(hi), isNaN(n) ? Number(lo) : n))
  }

  function shellQuote(s) {
    return "'" + String(s === undefined || s === null ? "" : s).replace(/'/g, "'\\''") + "'"
  }

  function execArgv(argv) {
    if (!Array.isArray(argv) || argv.length === 0) return ""
    return argv.map(shellQuote).join(" ")
  }

  function execDetached(argv) {
    if (Array.isArray(argv) && argv.length > 0) {
      Quickshell.execDetached(argv)
    } else if (typeof argv === "string" && argv.trim().length > 0) {
      Quickshell.execDetached(["sh", "-lc", argv])
    }
  }

  function fileUrl(path) {
    const p = String(path || "")
    if (!p) return ""
    if (p.indexOf("://") !== -1) return p
    return "file://" + p.split("/").map(encodeURIComponent).join("/").replace(/^%2F/, "/")
  }

  function isVideoPath(path) {
    return /\.(mp4|mkv|webm|mov|avi|m4v)$/i.test(String(path || ""))
  }

  function readingKey(s) {
    return String(s || "").trim().toLowerCase()
  }

  function wheelSteps(delta) {
    if (!delta) return 0
    return delta > 0 ? 1 : -1
  }
}
