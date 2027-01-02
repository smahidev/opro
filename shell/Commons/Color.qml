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
  property var parsedShell: ({})
  property int reloadTick: 0

  function _hex(key, fallback) {
    const v = parsedColors && parsedColors[key]
    return (typeof v === "string" && /^#[0-9a-fA-F]{6}$/.test(v)) ? v : fallback
  }

  function _shellHex(section, key, fallback) {
    const sec = parsedShell && parsedShell[section]
    const v = sec && sec[key]
    return (typeof v === "string" && /^#[0-9a-fA-F]{6}$/.test(v)) ? v : fallback
  }

  function _shellAlpha(section, key, fallback) {
    const sec = parsedShell && parsedShell[section]
    const v = sec && sec[key]
    if (typeof v === "number" && isFinite(v))
      return Math.max(0, Math.min(1, v))
    return fallback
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
      if (m) {
        map[m[1]] = m[2]
        continue
      }
      const modeMatch = lines[i].match(/^\s*mode\s*=\s*["']?(light|dark)["']?\s*(?:#.*)?$/i)
      if (modeMatch)
        map.mode = modeMatch[1].toLowerCase()
    }
    return map
  }

  function parseShellToml(text) {
    const sections = {}
    let current = ""
    const lines = String(text || "").split(/\r?\n/)
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i].trim()
      if (!line || line.charAt(0) === "#") continue
      const secMatch = line.match(/^\[([a-z0-9_-]+)\]\s*(?:#.*)?$/i)
      if (secMatch) {
        current = secMatch[1].toLowerCase()
        if (!sections[current]) sections[current] = {}
        continue
      }
      if (!current) continue
      const hexMatch = line.match(/^([a-z0-9_-]+)\s*=\s*["']?(#[0-9a-fA-F]{6})["']?\s*(?:#.*)?$/i)
      if (hexMatch) {
        sections[current][hexMatch[1].toLowerCase()] = hexMatch[2]
        continue
      }
      const numMatch = line.match(/^([a-z0-9_-]+)\s*=\s*([0-9]+(?:\.[0-9]+)?)\s*(?:#.*)?$/i)
      if (numMatch)
        sections[current][numMatch[1].toLowerCase()] = parseFloat(numMatch[2])
    }
    return sections
  }

  function reload() {
    colorsFile.reload()
    shellTomlFile.reload()
    reloadTick += 1
  }

  readonly property bool isLight: {
    const mode = parsedColors && parsedColors.mode
    if (mode === "light") return true
    if (mode === "dark") return false
    const c = Qt.color(_hex("background", "#0f121a"))
    return (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b) > 0.50
  }

  readonly property color background: _hex("background", "#0f121a")
  readonly property color foreground: _hex("foreground", "#eef2fa")
  readonly property color accent: _hex("accent", "#5e9eff")
  readonly property color urgent: _hex("red", "#f7768e")

  readonly property QtObject bar: QtObject {
    property color background: root._rgba(
      root._shellHex("bar", "background", root._hex("darker_background", root._hex("background", "#0f121a"))),
      root._shellAlpha("bar", "background-alpha", root.isLight ? 0.80 : 0.74)
    )
    property color text: root._shellHex("bar", "text", root._hex("foreground", "#eef2fa"))
    property color active: root._shellHex("bar", "active", root._hex("accent", "#5e9eff"))
    property color border: root._rgba(root._hex("foreground", "#eef2fa"), root.isLight ? 0.14 : 0.16)
    property color pill: root._rgba(root._hex("lighter_background", root._hex("background", "#1c2230")), root.isLight ? 0.65 : 0.68)
    property color hover: root._rgba(root._shellHex("bar", "active", root._hex("accent", "#5e9eff")), 0.18)
  }

  readonly property QtObject menu: QtObject {
    property color background: root._rgba(
      root._shellHex("menu", "background", root._hex("background", "#0f121a")),
      root._shellAlpha("menu", "background-alpha", root.isLight ? 0.90 : 0.86)
    )
    property color surface: root._rgba(root._hex("lighter_background", root._hex("background", "#181d29")), root.isLight ? 0.94 : 0.90)
    property color text: root._shellHex("menu", "text", root._hex("foreground", "#eef2fa"))
    property color muted: root._hex("muted", "#94a3b8")
    property color border: root._rgba(
      root._shellHex("menu", "border", root._hex("foreground", "#eef2fa")),
      root._shellAlpha("menu", "border-alpha", root.isLight ? 0.16 : 0.18)
    )
    property color scrim: root._rgba(
      root._shellHex("menu", "scrim", "#04070d"),
      root._shellAlpha("menu", "scrim-alpha", 0.45)
    )
    property color accent: root._shellHex("menu", "selected-background", root._hex("accent", "#5e9eff"))
  }

  readonly property QtObject popups: QtObject {
    property color background: root._rgba(
      root._shellHex("popups", "background", root._hex("background", "#0f121a")),
      root._shellAlpha("popups", "background-alpha", root.isLight ? 0.92 : 0.88)
    )
    property color surface: root._rgba(root._hex("lighter_background", root._hex("background", "#181d29")), root.isLight ? 0.95 : 0.92)
    property color text: root._shellHex("popups", "text", root._hex("foreground", "#eef2fa"))
    property color muted: root._hex("muted", "#94a3b8")
    property color border: root._rgba(
      root._shellHex("popups", "border", root._hex("foreground", "#eef2fa")),
      root._shellAlpha("popups", "border-alpha", root.isLight ? 0.16 : 0.18)
    )
  }

  readonly property QtObject tooltip: QtObject {
    property color background: root._rgba(
      root._shellHex("tooltip", "background", root._hex("darker_background", root._hex("background", "#0f121a"))),
      root._shellAlpha("tooltip", "background-alpha", 0.96)
    )
    property color text: root._shellHex("tooltip", "text", root._hex("foreground", "#eef2fa"))
    property color border: root._rgba(
      root._shellHex("tooltip", "border", root._hex("foreground", "#eef2fa")),
      root._shellAlpha("tooltip", "border-alpha", 0.18)
    )
  }

  property FileView _colorsWatcher: FileView {
    id: colorsFile
    path: root.colorsPath
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.parsedColors = root.parseToml(text())
    onLoadFailed: root.parsedColors = ({})
  }

  property FileView _shellWatcher: FileView {
    id: shellTomlFile
    path: root.shellTomlPath
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.parsedShell = root.parseShellToml(text())
    onLoadFailed: root.parsedShell = ({})
  }
}
