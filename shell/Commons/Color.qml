pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
  id: root

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string xdgState: Quickshell.env("XDG_STATE_HOME") || (homeDir + "/.local/state")
  readonly property string stateDir: Quickshell.env("OPRO_STATE_DIR") || (xdgState + "/opro")
  readonly property string colorsPath: stateDir + "/current/theme/colors.toml"
  readonly property string shellTomlPath: stateDir + "/current/theme/shell.toml"

  property var parsedColors: ({})
  property int reloadTick: 0

  function _hex(key, fallback) {
    const v = parsedColors && parsedColors[key]
    return (typeof v === "string" && /^#[0-9a-fA-F]{6}$/.test(v)) ? v : fallback
  }

  function _rgba(hex, a) {
    const c = Qt.color(hex)
    return Qt.rgba(c.r, c.g, c.b, Math.max(0, Math.min(1, Number(a))))
  }

  function parseToml(text) {
    const map = {}
    const lines = String(text || "").split(/\r?\n/)
    for (let i = 0; i < lines.length; i++) {
      const m = lines[i].match(/^\s*([a-z0-9_]+)\s*=\s*["']?(#[0-9a-fA-F]{6})["']?\s*(?:#.*)?$/)
      if (m) map[m[1]] = m[2]
    }
    return map
  }

  function reload() {
    colorsFile.reload()
    reloadTick += 1
  }

  readonly property bool isLight: {
    const c = Qt.color(_hex("background", "#0f121a"))
    return (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b) > 0.52
  }

  readonly property color background: _hex("background", "#0f121a")
  readonly property color foreground: _hex("foreground", "#eef2fa")
  readonly property color accent: _hex("accent", "#5e9eff")
  readonly property color urgent: _hex("red", "#f7768e")

  readonly property QtObject bar: QtObject {
    property color background: root._rgba(root._hex("darker_background", root._hex("background", "#0f121a")), root.isLight ? 0.80 : 0.74)
    property color text: root._hex("foreground", "#eef2fa")
    property color active: root._hex("accent", "#5e9eff")
    property color border: root._rgba(root._hex("foreground", "#eef2fa"), root.isLight ? 0.14 : 0.16)
    property color pill: root._rgba(root._hex("lighter_background", root._hex("background", "#1c2230")), root.isLight ? 0.65 : 0.68)
    property color hover: root._rgba(root._hex("accent", "#5e9eff"), 0.18)
  }

  readonly property QtObject menu: QtObject {
    property color background: root._rgba(root._hex("background", "#0f121a"), root.isLight ? 0.90 : 0.86)
    property color surface: root._rgba(root._hex("lighter_background", root._hex("background", "#181d29")), root.isLight ? 0.94 : 0.90)
    property color text: root._hex("foreground", "#eef2fa")
    property color muted: root._hex("muted", "#94a3b8")
    property color border: root._rgba(root._hex("foreground", "#eef2fa"), root.isLight ? 0.16 : 0.18)
    property color scrim: root._rgba("#04070d", 0.45)
    property color accent: root._hex("accent", "#5e9eff")
  }

  readonly property QtObject popups: QtObject {
    property color background: root._rgba(root._hex("background", "#0f121a"), root.isLight ? 0.92 : 0.88)
    property color surface: root._rgba(root._hex("lighter_background", root._hex("background", "#181d29")), root.isLight ? 0.95 : 0.92)
    property color text: root._hex("foreground", "#eef2fa")
    property color muted: root._hex("muted", "#94a3b8")
    property color border: root._rgba(root._hex("foreground", "#eef2fa"), root.isLight ? 0.16 : 0.18)
  }

  readonly property QtObject tooltip: QtObject {
    property color background: root._rgba(root._hex("darker_background", root._hex("background", "#0f121a")), 0.96)
    property color text: root._hex("foreground", "#eef2fa")
    property color border: root._rgba(root._hex("foreground", "#eef2fa"), 0.18)
  }

  property FileView _colorsWatcher: FileView {
    id: colorsFile
    path: root.colorsPath
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.parsedColors = root.parseToml(text())
  }
}
