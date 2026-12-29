import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
  id: root

  property var directory: ""

  readonly property string language: {
    const env = String(Quickshell.env("LC_ALL") || Quickshell.env("LC_MESSAGES") || Quickshell.env("LANG") || "en")
    return env.split(/[_.@-]/)[0].toLowerCase() || "en"
  }
  readonly property string directoryPath: String(directory || "").replace(/^file:\/\//, "").replace(/\/+$/, "")

  readonly property var englishCatalog: _parseJson(_enFile.text())
  readonly property var activeCatalog: _parseJson(_langFile.text())

  function _parseJson(txt) {
    try {
      const obj = JSON.parse(String(txt || "{}"))
      return (obj && typeof obj === "object" && !Array.isArray(obj)) ? obj : {}
    } catch (e) {
      return {}
    }
  }

  function _format(str, args) {
    let out = String(str || "")
    if (!Array.isArray(args)) return out
    for (let i = 0; i < args.length; i++) {
      out = out.replace(new RegExp("%" + (i + 1), "g"), String(args[i]))
    }
    return out
  }

  function t(key, fallbackOrArgs, maybeCount) {
    const k = String(key || "")
    let entry = activeCatalog[k]
    if (entry === undefined) entry = englishCatalog[k]
    if (entry && typeof entry === "object") {
      const n = Number(maybeCount !== undefined ? maybeCount : (typeof fallbackOrArgs === "number" ? fallbackOrArgs : 1))
      const pick = (n === 0 && entry.zero) ? entry.zero : (n === 1 && entry.one) ? entry.one : (entry.other || "")
      return _format(pick, [n])
    }
    if (entry !== undefined) {
      return Array.isArray(fallbackOrArgs) ? _format(entry, fallbackOrArgs) : String(entry)
    }
    if (typeof fallbackOrArgs === "string") return fallbackOrArgs
    return k
  }

  function tn(key, count, fallback) {
    const k = String(key || "")
    let entry = activeCatalog[k]
    if (entry === undefined) entry = englishCatalog[k]
    const n = Number(count)
    if (entry && typeof entry === "object") {
      const pick = (n === 0 && entry.zero) ? entry.zero : (n === 1 && entry.one) ? entry.one : (entry.other || "")
      if (pick) return String(pick)
    } else if (typeof entry === "string" && entry.length > 0) {
      return entry
    }
    return fallback !== undefined ? String(fallback) : k
  }

  onDirectoryPathChanged: {
    Qt.callLater(function() {
      _enFile.reload()
      _langFile.reload()
    })
  }

  readonly property FileView _enFile: FileView {
    path: root.directoryPath ? (root.directoryPath + "/en.json") : ""
    printErrors: false
    preload: false
    blockAllReads: true
  }

  readonly property FileView _langFile: FileView {
    path: (root.directoryPath && root.language !== "en") ? (root.directoryPath + "/" + root.language + ".json") : ""
    printErrors: false
    preload: false
    blockAllReads: true
  }
}
