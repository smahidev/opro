import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
  id: root

  property url directory: ""
  property var englishCatalog: ({})
  property var activeCatalog: ({})

  function _dirPath() {
    const raw = String(directory || "")
    return raw.replace(/^file:\/\//, "").replace(/\/+$/, "")
  }

  function _lang() {
    const env = String(Quickshell.env("LC_ALL") || Quickshell.env("LC_MESSAGES") || Quickshell.env("LANG") || "en")
    return env.split(/[_.@-]/)[0].toLowerCase() || "en"
  }

  function _parseJson(txt) {
    try {
      const obj = JSON.parse(String(txt || "{}"))
      return (obj && typeof obj === "object") ? obj : {}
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

  property FileView _enFile: FileView {
    path: root._dirPath() ? (root._dirPath() + "/en.json") : ""
    onLoaded: root.englishCatalog = root._parseJson(text())
  }

  property FileView _langFile: FileView {
    path: (root._dirPath() && root._lang() !== "en") ? (root._dirPath() + "/" + root._lang() + ".json") : ""
    onLoaded: root.activeCatalog = root._parseJson(text())
  }
}
