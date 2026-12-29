pragma Singleton

import QtQuick
import Quickshell

QtObject {
  id: root

  readonly property string _standaloneShim:
    "export PATH=\"$HOME/.local/bin:$PATH\"; " +
    "if ! command -v omarchy-shell >/dev/null 2>&1; then " +
    "  omarchy-shell() { \"$HOME/.local/bin/opro-shell-ipc\" \"$@\"; }; export -f omarchy-shell; " +
    "fi; " +
    "if ! command -v omarchy-launch-terminal >/dev/null 2>&1; then " +
    "  omarchy-launch-terminal() { \"$HOME/.local/bin/opro-exec\" terminal \"$@\"; }; export -f omarchy-launch-terminal; " +
    "fi; " +
    "if ! command -v omarchy-launch-browser >/dev/null 2>&1; then " +
    "  omarchy-launch-browser() { \"$HOME/.local/bin/opro-exec\" browser \"$@\"; }; export -f omarchy-launch-browser; " +
    "fi; " +
    "if ! command -v omarchy-launch-files >/dev/null 2>&1; then " +
    "  omarchy-launch-files() { \"$HOME/.local/bin/opro-exec\" files \"$@\"; }; export -f omarchy-launch-files; " +
    "fi; " +
    "if ! command -v omarchy-launch-tui >/dev/null 2>&1; then " +
    "  omarchy-launch-tui() { \"$HOME/.local/bin/opro-exec\" terminal \"$@\"; }; export -f omarchy-launch-tui; " +
    "fi; " +
    "if ! command -v omarchy-launch-about >/dev/null 2>&1; then " +
    "  omarchy-launch-about() { \"$HOME/.local/bin/opro-exec\" about; }; export -f omarchy-launch-about; " +
    "fi; " +
    "if ! command -v omarchy-system-lock >/dev/null 2>&1; then " +
    "  omarchy-system-lock() { \"$HOME/.local/bin/opro-exec\" lock \"$@\"; }; export -f omarchy-system-lock; " +
    "fi; " +
    "if ! command -v omarchy-system >/dev/null 2>&1; then " +
    "  omarchy-system() { \"$HOME/.local/bin/opro-exec\" system \"$@\"; }; export -f omarchy-system; " +
    "fi; " +
    "if ! command -v omarchy-hyprland-window-minimize >/dev/null 2>&1; then " +
    "  omarchy-hyprland-window-minimize() { \"$HOME/.local/bin/opro-exec\" minimize \"$@\"; }; export -f omarchy-hyprland-window-minimize; " +
    "fi; " +
    "if ! command -v omarchy-dock >/dev/null 2>&1; then " +
    "  omarchy-dock() { \"$HOME/.local/bin/opro-exec\" dock \"$@\"; }; export -f omarchy-dock; " +
    "fi; " +
    "if ! command -v omarchy-menu >/dev/null 2>&1; then " +
    "  omarchy-menu() { \"$HOME/.local/bin/opro-shell-ipc\" shell toggle opro.launcher; }; export -f omarchy-menu; " +
    "fi; " +
    "if ! command -v omarchy-theme-set >/dev/null 2>&1; then " +
    "  omarchy-theme-set() { \"$HOME/.local/bin/opro-theme\" set \"$@\" --standalone; }; export -f omarchy-theme-set; " +
    "fi; " +
    "if ! command -v omarchy-theme-bg-set >/dev/null 2>&1; then " +
    "  omarchy-theme-bg-set() { \"$HOME/.local/bin/opro-theme\" bg-set \"$@\"; }; export -f omarchy-theme-bg-set; " +
    "fi; " +
    "if ! command -v omarchy-theme-bg-next >/dev/null 2>&1; then " +
    "  omarchy-theme-bg-next() { \"$HOME/.local/bin/opro-theme\" bg-next; }; export -f omarchy-theme-bg-next; " +
    "fi; " +
    "if ! command -v omarchy-hyprland-workspace-layout-toggle >/dev/null 2>&1; then " +
    "  omarchy-hyprland-workspace-layout-toggle() { \"$HOME/.local/bin/opro-exec\" layout-toggle; }; export -f omarchy-hyprland-workspace-layout-toggle; " +
    "fi; " +
    "if ! command -v omarchy-capture-screenshot >/dev/null 2>&1; then " +
    "  omarchy-capture-screenshot() { \"$HOME/.local/bin/opro-exec\" capture \"${1:-region}\"; }; export -f omarchy-capture-screenshot; " +
    "fi; " +
    "if ! command -v omarchy-capture-screenrecording >/dev/null 2>&1; then " +
    "  omarchy-capture-screenrecording() { \"$HOME/.local/bin/opro-exec\" capture record \"$@\"; }; export -f omarchy-capture-screenrecording; " +
    "fi; " +
    "if ! command -v omarchy-capture-text >/dev/null 2>&1; then " +
    "  omarchy-capture-text() { \"$HOME/.local/bin/opro-exec\" capture ocr; }; export -f omarchy-capture-text; " +
    "fi; " +
    "if ! command -v omarchy-capture-qr >/dev/null 2>&1; then " +
    "  omarchy-capture-qr() { \"$HOME/.local/bin/opro-exec\" capture qr; }; export -f omarchy-capture-qr; " +
    "fi; " +
    "if ! command -v omarchy >/dev/null 2>&1; then " +
    "  omarchy() { " +
    "    case \"$1:$2\" in " +
    "      theme:bg) shift 2; [ \"$1\" = next ] && \"$HOME/.local/bin/opro-theme\" bg-next || \"$HOME/.local/bin/opro-theme\" bg-set \"$@\" ;; " +
    "      theme:set) shift 2; \"$HOME/.local/bin/opro-theme\" set \"$@\" --standalone ;; " +
    "      theme:current) \"$HOME/.local/bin/opro-theme\" current ;; " +
    "      theme:list) shift 2; \"$HOME/.local/bin/opro-theme\" list \"$@\" ;; " +
    "      launch:files) shift 2; \"$HOME/.local/bin/opro-exec\" files \"$@\" ;; " +
    "      launch:terminal) shift 2; \"$HOME/.local/bin/opro-exec\" terminal \"$@\" ;; " +
    "      launch:browser) shift 2; \"$HOME/.local/bin/opro-exec\" browser \"$@\" ;; " +
    "      toggle:nightlight) shift 2; case \"${1:-toggle}\" in status|--status) \"$HOME/.local/bin/opro-exec\" nightlight status ;; *) \"$HOME/.local/bin/opro-exec\" nightlight toggle ;; esac ;; " +
    "      toggle:idle) shift 2; case \"${1:-toggle}\" in status|--status) \"$HOME/.local/bin/opro-exec\" idle status ;; *) \"$HOME/.local/bin/opro-exec\" idle toggle ;; esac ;; " +
    "      toggle:notification) shift 2; \"$HOME/.local/bin/opro-exec\" dnd toggle ;; " +
    "      brightness:display) shift 2; [ \"${1:-}\" = \"--no-osd\" ] && shift; if [ -n \"${1:-}\" ]; then brightnessctl set \"$1\"; else brightnessctl -m 2>/dev/null | awk -F, '{gsub(/%/,\"\",$4); print $4; exit}'; fi ;; " +
    "      powerprofiles:set) shift 2; [ \"${1:-}\" = \"autodetect\" ] && shift; [ -n \"${1:-}\" ] && powerprofilesctl set \"$1\" ;; " +
    "      reminder:*) shift; \"$HOME/.local/bin/opro-exec\" reminder \"$@\" ;; " +
    "      capture:screenshot) shift 2; \"$HOME/.local/bin/opro-exec\" capture \"${1:-region}\" ;; " +
    "      capture:screenrecord) shift 2; \"$HOME/.local/bin/opro-exec\" capture record \"$@\" ;; " +
    "      *) \"$HOME/.local/bin/opro\" \"$@\" ;; " +
    "    esac; " +
    "  }; export -f omarchy; " +
    "fi; "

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
    if (!Array.isArray(argv) || argv.length === 0) return []
    var bin = String(argv[0] || "")
    var rest = argv.slice(1)
    var home = Quickshell.env("HOME") || ""
    var localBin = home ? (home + "/.local/bin") : ""
    if (bin === "omarchy-shell") return [localBin + "/opro-shell-ipc"].concat(rest)
    if (bin === "omarchy-launch-terminal") return [localBin + "/opro-exec", "terminal"].concat(rest)
    if (bin === "omarchy-launch-browser") return [localBin + "/opro-exec", "browser"].concat(rest)
    if (bin === "omarchy-launch-files") return [localBin + "/opro-exec", "files"].concat(rest)
    if (bin === "omarchy-launch-tui") return [localBin + "/opro-exec", "terminal"].concat(rest)
    if (bin === "omarchy-launch-about") return [localBin + "/opro-exec", "about"]
    if (bin === "omarchy-system-lock") return [localBin + "/opro-exec", "lock"].concat(rest)
    if (bin === "omarchy-system") return [localBin + "/opro-exec", "system"].concat(rest)
    if (bin === "omarchy-hyprland-window-minimize") return [localBin + "/opro-exec", "minimize"].concat(rest)
    if (bin === "omarchy-dock") return [localBin + "/opro-exec", "dock"].concat(rest)
    if (bin === "omarchy-menu") return [localBin + "/opro-shell-ipc", "shell", "toggle", "opro.launcher"]
    if (bin === "omarchy-theme-set") return [localBin + "/opro-theme", "set"].concat(rest).concat(["--standalone"])
    if (bin === "omarchy-theme-bg-set") return [localBin + "/opro-theme", "bg-set"].concat(rest)
    if (bin === "omarchy-theme-bg-next") return [localBin + "/opro-theme", "bg-next"]
    if (bin === "omarchy-hyprland-workspace-layout-toggle") return [localBin + "/opro-exec", "layout-toggle"]
    if (bin === "omarchy-capture-screenshot") return [localBin + "/opro-exec", "capture", rest.length > 0 ? rest[0] : "region"]
    if (bin === "omarchy-capture-screenrecording") return [localBin + "/opro-exec", "capture", "record"].concat(rest)
    if (bin === "omarchy-capture-text") return [localBin + "/opro-exec", "capture", "ocr"]
    if (bin === "omarchy-capture-qr") return [localBin + "/opro-exec", "capture", "qr"]
    if (bin === "omarchy" && rest.length >= 1) {
      var s0 = String(rest[0] || "")
      var s1 = rest.length >= 2 ? String(rest[1] || "") : ""
      if (s0 === "launch" && (s1 === "files" || s1 === "terminal" || s1 === "browser")) {
        return [localBin + "/opro-exec", s1].concat(rest.slice(2))
      }
      if (s0 === "reminder") {
        return [localBin + "/opro-exec", "reminder"].concat(rest.slice(1))
      }
      if (s0 === "toggle" && s1 === "nightlight") {
        var nlArg = rest.length >= 3 ? String(rest[2]) : "toggle"
        return [localBin + "/opro-exec", "nightlight", (nlArg === "status" || nlArg === "--status") ? "status" : "toggle"]
      }
      if (s0 === "toggle" && s1 === "idle") {
        var idArg = rest.length >= 3 ? String(rest[2]) : "toggle"
        return [localBin + "/opro-exec", "idle", (idArg === "status" || idArg === "--status") ? "status" : "toggle"]
      }
      if (s0 === "toggle" && s1 === "notification") {
        return [localBin + "/opro-exec", "dnd", "toggle"]
      }
      if (s0 === "brightness" && s1 === "display") {
        var bArgs = rest.slice(2).filter(function(x) { return String(x) !== "--no-osd" })
        if (bArgs.length > 0) return ["brightnessctl", "set", String(bArgs[0])]
      }
      if (s0 === "powerprofiles" && s1 === "set") {
        var pArgs = rest.slice(2).filter(function(x) { return String(x) !== "autodetect" })
        if (pArgs.length > 0) return ["powerprofilesctl", "set", String(pArgs[0])]
      }
    }
    return argv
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
