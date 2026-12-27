// Pure JS model for opro.launcher — ES5-compatible for QJSEngine and Node.
// Provides a strict recursive-descent calculator parser (no eval/Function),
// fuzzy matching, prefix routing, built-in quick commands, and result merging.

var MATH_FUNCS = {
  sqrt: Math.sqrt,
  abs: Math.abs,
  round: Math.round,
  floor: Math.floor,
  ceil: Math.ceil,
  sin: Math.sin,
  cos: Math.cos,
  tan: Math.tan,
  log: Math.log,
  pow: Math.pow,
  min: Math.min,
  max: Math.max
}

var MATH_CONSTS = {
  pi: Math.PI,
  e: Math.E
}

function tokenizeMath(expr) {
  var tokens = []
  var i = 0
  var len = expr.length
  while (i < len) {
    var ch = expr.charAt(i)
    if (ch === " " || ch === "\t") {
      i++
      continue
    }
    if ((ch >= "0" && ch <= "9") || ch === ".") {
      var numStart = i
      var dotCount = 0
      while (i < len) {
        var nc = expr.charAt(i)
        if (nc >= "0" && nc <= "9") {
          i++
        } else if (nc === ".") {
          dotCount++
          if (dotCount > 1) return null
          i++
        } else {
          break
        }
      }
      var numStr = expr.slice(numStart, i)
      if (numStr === ".") return null
      var numVal = parseFloat(numStr)
      if (isNaN(numVal)) return null
      tokens.push({ type: "num", value: numVal })
      continue
    }
    if ((ch >= "a" && ch <= "z") || (ch >= "A" && ch <= "Z")) {
      var idStart = i
      while (i < len) {
        var ic = expr.charAt(i)
        if ((ic >= "a" && ic <= "z") || (ic >= "A" && ic <= "Z")) {
          i++
        } else {
          break
        }
      }
      tokens.push({ type: "id", value: expr.slice(idStart, i).toLowerCase() })
      continue
    }
    if (ch === "+" || ch === "-" || ch === "*" || ch === "/" || ch === "%" || ch === "^" ||
        ch === "(" || ch === ")" || ch === ",") {
      tokens.push({ type: "op", value: ch })
      i++
      continue
    }
    return null
  }
  return tokens
}

function formatMathNumber(n) {
  if (typeof n !== "number" || !isFinite(n) || isNaN(n)) return null
  if (Math.abs(n) < 1e-12) return "0"
  var absVal = Math.abs(n)
  if (absVal >= 1e15) return n.toPrecision(8)
  var roundedInt = Math.round(n)
  if (Math.abs(n - roundedInt) < 1e-10) {
    return String(roundedInt)
  }
  var fixed = n.toFixed(8)
  fixed = fixed.replace(/(\.\d*?[1-9])0+$/, "$1")
  fixed = fixed.replace(/\.0+$/, "")
  return fixed
}

function evalMath(raw) {
  var s = String(raw || "").trim()
  if (!s) return null

  var explicit = false
  if (s.charAt(0) === "=") {
    explicit = true
    s = s.slice(1).trim()
    if (!s) return null
  }

  // Only allow safe arithmetic characters.
  if (!/^[0-9a-zA-Z_+\-*/%^()., \t]+$/.test(s)) return null

  // For non-explicit queries, require at least one digit and either an operator or function call.
  if (!explicit) {
    var hasDigit = /[0-9]/.test(s)
    var hasOp = /[+\-*/%^]/.test(s)
    var hasFunc = /[a-zA-Z]+\s*\(/.test(s)
    if (!hasFunc && !(hasDigit && hasOp)) return null
  }

  var tokens = tokenizeMath(s)
  if (!tokens || tokens.length === 0) return null

  // Reject bare single-number non-explicit queries (e.g. "2026")
  if (!explicit && tokens.length === 1 && tokens[0].type === "num") return null

  var pos = 0

  function peek() {
    return pos < tokens.length ? tokens[pos] : null
  }

  function consume() {
    return tokens[pos++]
  }

  function parseExpression() {
    var left = parseTerm()
    if (left === null) return null
    while (true) {
      var tk = peek()
      if (tk && tk.type === "op" && (tk.value === "+" || tk.value === "-")) {
        consume()
        var right = parseTerm()
        if (right === null) return null
        left = tk.value === "+" ? (left + right) : (left - right)
      } else {
        break
      }
    }
    return left
  }

  function parseTerm() {
    var left = parsePower()
    if (left === null) return null
    while (true) {
      var tk = peek()
      if (tk && tk.type === "op" && (tk.value === "*" || tk.value === "/" || tk.value === "%")) {
        consume()
        var right = parsePower()
        if (right === null) return null
        if (tk.value === "*") left = left * right
        else if (tk.value === "/") {
          if (right === 0) return null
          left = left / right
        } else {
          if (right === 0) return null
          left = left % right
        }
      } else {
        break
      }
    }
    return left
  }

  function parsePower() {
    var base = parseUnary()
    if (base === null) return null
    var tk = peek()
    if (tk && tk.type === "op" && tk.value === "^") {
      consume()
      var exp = parsePower()
      if (exp === null) return null
      return Math.pow(base, exp)
    }
    return base
  }

  function parseUnary() {
    var tk = peek()
    if (tk && tk.type === "op" && (tk.value === "+" || tk.value === "-")) {
      consume()
      var val = parseUnary()
      if (val === null) return null
      return tk.value === "-" ? -val : val
    }
    return parsePrimary()
  }

  function parsePrimary() {
    var tk = peek()
    if (!tk) return null
    if (tk.type === "num") {
      consume()
      return tk.value
    }
    if (tk.type === "op" && tk.value === "(") {
      consume()
      var inner = parseExpression()
      if (inner === null) return null
      var closeTk = peek()
      if (!closeTk || closeTk.type !== "op" || closeTk.value !== ")") return null
      consume()
      return inner
    }
    if (tk.type === "id") {
      consume()
      var name = tk.value
      var nextTk = peek()
      if (nextTk && nextTk.type === "op" && nextTk.value === "(") {
        if (!Object.prototype.hasOwnProperty.call(MATH_FUNCS, name)) return null
        consume()
        var args = []
        var checkClose = peek()
        if (!checkClose) return null
        if (!(checkClose.type === "op" && checkClose.value === ")")) {
          while (true) {
            var argVal = parseExpression()
            if (argVal === null) return null
            args.push(argVal)
            var sep = peek()
            if (!sep) return null
            if (sep.type === "op" && sep.value === ",") {
              consume()
              continue
            }
            if (sep.type === "op" && sep.value === ")") {
              break
            }
            return null
          }
        }
        var endParen = peek()
        if (!endParen || endParen.type !== "op" || endParen.value !== ")") return null
        consume()
        if (args.length === 0) return null
        var fn = MATH_FUNCS[name]
        if (name === "pow" && args.length !== 2) return null
        if ((name !== "min" && name !== "max" && name !== "pow") && args.length !== 1) return null
        return fn.apply(null, args)
      }
      if (Object.prototype.hasOwnProperty.call(MATH_CONSTS, name)) {
        return MATH_CONSTS[name]
      }
      return null
    }
    return null
  }

  var result = parseExpression()
  if (result === null || pos !== tokens.length) return null
  var formatted = formatMathNumber(result)
  if (formatted === null) return null

  return {
    expr: s,
    formatted: formatted,
    rawValue: result
  }
}

function parseQuery(rawQuery, activeCategory) {
  var raw = String(rawQuery || "")
  var trimmed = raw.trim()
  var cat = activeCategory || "all"

  if (/^>\s*/.test(raw)) {
    return {
      category: "commands",
      term: raw.replace(/^>\s*/, "").trim(),
      webOnly: false,
      prefixActive: true
    }
  }
  if (/^(w|win)\s+/i.test(raw)) {
    return {
      category: "windows",
      term: raw.replace(/^(w|win)\s+/i, "").trim(),
      webOnly: false,
      prefixActive: true
    }
  }
  if (/^(\?|g)\s+/i.test(raw)) {
    return {
      category: "web",
      term: raw.replace(/^(\?|g)\s+/i, "").trim(),
      webOnly: true,
      prefixActive: true
    }
  }
  return {
    category: cat,
    term: trimmed,
    webOnly: false,
    prefixActive: false
  }
}

function scoreSingleField(q, field) {
  var f = String(field || "").toLowerCase()
  if (!f || !q) return 0
  if (f === q) return 110
  if (f.indexOf(q) === 0) return 100

  var words = f.split(/[\s\-_.:/]+/)
  var initials = ""
  for (var i = 0; i < words.length; i++) {
    var w = words[i]
    if (!w) continue
    if (w.indexOf(q) === 0) return 82
    initials += w.charAt(0)
  }

  if (f.indexOf(q) > 0) return 65
  if (initials.length >= q.length && initials.indexOf(q) === 0) return 52

  // Ordered subsequence match
  var qi = 0
  for (var fi = 0; fi < f.length && qi < q.length; fi++) {
    if (f.charAt(fi) === q.charAt(qi)) qi++
  }
  if (qi === q.length) return 30
  return 0
}

function recentBonusFor(id, recentIds) {
  if (!recentIds || !id) return 0
  var idx = recentIds.indexOf(id)
  if (idx < 0) return 0
  var bonus = 25 - idx * 2
  return bonus > 2 ? bonus : 2
}

function scoreMatch(query, primary, secondary, keywords, recentBonus) {
  var q = String(query || "").toLowerCase().trim()
  if (!q) return recentBonus || 0

  var pScore = scoreSingleField(q, primary)
  var sScore = Math.round(scoreSingleField(q, secondary) * 0.65)
  var kScore = 0
  if (keywords) {
    var kwStr = Array.isArray(keywords) ? keywords.join(" ") : String(keywords)
    kScore = Math.round(scoreSingleField(q, kwStr) * 0.55)
  }

  var best = Math.max(pScore, Math.max(sScore, kScore))
  if (best <= 0) return 0
  return best + (recentBonus || 0)
}

function builtinCommands(tFn) {
  var tr = typeof tFn === "function" ? tFn : function(k, fb) { return fb || k }
  return [
    {
      id: "cmd:opro-settings",
      title: tr("pl.cmdSettingsTitle", "Opro Settings"),
      subtitle: tr("pl.cmdSettingsSub", "Open desktop, theme, effects, and display settings"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\ue615",
      keywords: "settings preferences config appearance theme display",
      command: "opro-settings"
    },
    {
      id: "cmd:opro-store",
      title: tr("pl.cmdStoreTitle", "Opro Store"),
      subtitle: tr("pl.cmdStoreSub", "Browse, install, and update Arch, AUR, Flatpak, and Snap packages"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F03D7}",
      keywords: "store software packages install aur flatpak snap",
      command: "opro-store"
    },
    {
      id: "cmd:opro-store-updates",
      title: tr("pl.cmdUpdatesTitle", "Opro Store: Updates"),
      subtitle: tr("pl.cmdUpdatesSub", "Check and install Arch, AUR, Flatpak, and Snap updates"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F0450}",
      keywords: "updates upgrade packages pacman aur flatpak snap",
      command: "opro-store --updates"
    },
    {
      id: "cmd:opro-devices",
      title: tr("pl.cmdDevicesTitle", "Opro Devices"),
      subtitle: tr("pl.cmdDevicesSub", "Inspect hardware, COM/serial ports, USB, drives, PCI, audio, and sensors"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F0322}",
      keywords: "devices hardware manager usb pci drives serial com port drivers",
      command: "opro-devices"
    },
    {
      id: "cmd:opro-devices-serial",
      title: tr("pl.cmdSerialTitle", "COM & Serial Monitor"),
      subtitle: tr("pl.cmdSerialSub", "Inspect COM/serial ports and open built-in serial console"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F018D}",
      keywords: "com serial ttyusb ttyacm uart baud monitor arduino esp32",
      command: "opro-devices --serial"
    },
    {
      id: "cmd:opro-monitor",
      title: tr("pl.cmdMonitorTitle", "Opro Monitor"),
      subtitle: tr("pl.cmdMonitorSub", "Task manager, live CPU/RAM/GPU telemetry, systemd services, and listening ports"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F04C5}",
      keywords: "monitor system task manager process cpu ram gpu network btop",
      command: "opro-monitor"
    },
    {
      id: "cmd:opro-monitor-services",
      title: tr("pl.cmdServicesTitle", "Systemd Services & Ports"),
      subtitle: tr("pl.cmdServicesSub", "Manage systemd units, view journalctl logs, and inspect listening sockets"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F0493}",
      keywords: "opro monitor systemd service journalctl port socket ss tcp udp startup",
      command: "opro-monitor --services"
    },
    {
      id: "cmd:opro-displays",
      title: tr("pl.cmdDisplaysTitle", "Display Arrangement"),
      subtitle: tr("pl.cmdDisplaysSub", "Arrange monitors, resolution, refresh rate, scale, rotation, and display profiles"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F0379}",
      keywords: "opro displays monitors layout resolution refresh scale rotate mirror screen",
      command: "opro-settings --displays"
    },
    {
      id: "cmd:opro-backup",
      title: tr("pl.cmdBackupTitle", "Opro Backup & Snapshots"),
      subtitle: tr("pl.cmdBackupSub", "Manage Btrfs system snapshots, desktop config archives, and folder sync"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F006F}",
      keywords: "opro backup snapshot snapper btrfs restore rsync sync time machine",
      command: "opro-backup"
    },
    {
      id: "cmd:opro-backup-desktop",
      title: tr("pl.cmdBackupDesktopTitle", "Desktop & Config Backups"),
      subtitle: tr("pl.cmdBackupDesktopSub", "Create, inspect, restore, or schedule compressed desktop configuration archives"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F01BC}",
      keywords: "opro backup desktop config archive tar zstd restore schedule export",
      command: "opro-backup --desktop"
    },
    {
      id: "cmd:omarchy-menu",
      title: tr("pl.cmdMenuTitle", "Omarchy Menu"),
      subtitle: tr("pl.cmdMenuSub", "Open the full system command menu"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: false,
      glyph: "\u{F035C}",
      keywords: "system menu omarchy setup update install",
      command: "omarchy-shell shell toggle omarchy.menu"
    },
    {
      id: "cmd:overview",
      title: tr("pl.cmdOverviewTitle", "Mission Control Overview"),
      subtitle: tr("pl.cmdOverviewSub", "View all workspaces and live window cards"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F056F}",
      keywords: "mission control overview workspaces expose task view",
      command: "omarchy-shell shell toggle opro.overview"
    },
    {
      id: "cmd:drawer",
      title: tr("pl.cmdDrawerTitle", "Notifications & Widgets Drawer"),
      subtitle: tr("pl.cmdDrawerSub", "Open notification history, vitals, and quick scratchpad"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F009A}",
      keywords: "notifications drawer widgets vitals notes scratchpad alerts",
      command: "omarchy-shell shell toggle opro.drawer"
    },
    {
      id: "cmd:snap",
      title: tr("pl.cmdSnapTitle", "Snap Layouts HUD"),
      subtitle: tr("pl.cmdSnapSub", "Snap the active window into Split, 70/30, Columns, Quadrants, or Stage"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F0570}",
      keywords: "snap layout split half quadrant stage tile window",
      command: "omarchy-shell shell toggle opro.snap"
    },
    {
      id: "cmd:power",
      title: tr("pl.cmdPowerTitle", "Power & Session HUD"),
      subtitle: tr("pl.cmdPowerSub", "Lock, Suspend, Log Out, Restart, or Shut Down cleanly"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F0425}",
      keywords: "power lock suspend sleep restart reboot shutdown logout session",
      command: "omarchy-shell shell toggle opro.power"
    },
    {
      id: "cmd:clipboard",
      title: tr("pl.cmdClipboardTitle", "Visual Clipboard Manager"),
      subtitle: tr("pl.cmdClipboardSub", "Search clipboard history, pin clips, preview images and colors"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F014C}",
      keywords: "clipboard history paste pins colors images links copy",
      command: "omarchy-shell shell toggle opro.clipboard"
    },
    {
      id: "cmd:preset-hybrid",
      title: tr("pl.cmdPresetHybridTitle", "Preset: Hybrid"),
      subtitle: tr("pl.cmdPresetHybridSub", "Top floating glassy bar with auto-hide dock"),
      badge: tr("pl.badgePreset", "Preset"),
      badgeAccent: true,
      glyph: "\u{F0570}",
      keywords: "preset layout hybrid default bar dock",
      command: "opro preset hybrid"
    },
    {
      id: "cmd:preset-macos",
      title: tr("pl.cmdPresetMacosTitle", "Preset: macOS"),
      subtitle: tr("pl.cmdPresetMacosSub", "Flush top menu bar with always-visible dock"),
      badge: tr("pl.badgePreset", "Preset"),
      badgeAccent: true,
      glyph: "\uf179",
      keywords: "preset layout macos apple dock menu bar",
      command: "opro preset macos"
    },
    {
      id: "cmd:preset-windows",
      title: tr("pl.cmdPresetWindowsTitle", "Preset: Windows 11"),
      subtitle: tr("pl.cmdPresetWindowsSub", "Unified bottom taskbar with Start menu"),
      badge: tr("pl.badgePreset", "Preset"),
      badgeAccent: true,
      glyph: "\u{F05B3}",
      keywords: "preset layout windows 11 taskbar start",
      command: "opro preset windows"
    },
    {
      id: "cmd:theme-glass-dark",
      title: tr("pl.cmdThemeGlassDarkTitle", "Theme: Pro Glass Dark"),
      subtitle: tr("pl.cmdThemeGlassDarkSub", "Frosted dark glass with electric sapphire accent"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "theme dark glass frosted sapphire",
      command: "omarchy theme set opro-glass-dark"
    },
    {
      id: "cmd:theme-glass-light",
      title: tr("pl.cmdThemeGlassLightTitle", "Theme: Pro Glass Light"),
      subtitle: tr("pl.cmdThemeGlassLightSub", "Frosted alpine white glass with cobalt accent"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "theme light glass frosted cobalt white",
      command: "omarchy theme set opro-glass-light"
    },
    {
      id: "cmd:theme-min-dark",
      title: tr("pl.cmdThemeMinDarkTitle", "Theme: Pro Minimal Dark"),
      subtitle: tr("pl.cmdThemeMinDarkSub", "Crisp matte charcoal with violet-indigo accent"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "theme dark minimal matte charcoal",
      command: "omarchy theme set opro-minimal-dark"
    },
    {
      id: "cmd:theme-min-light",
      title: tr("pl.cmdThemeMinLightTitle", "Theme: Pro Minimal Light"),
      subtitle: tr("pl.cmdThemeMinLightSub", "Warm porcelain matte with indigo accent"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "theme light minimal matte porcelain",
      command: "omarchy theme set opro-minimal-light"
    },
    {
      id: "cmd:nightlight",
      title: tr("pl.cmdNightLightTitle", "Toggle Night Light"),
      subtitle: tr("pl.cmdNightLightSub", "Adjust display warmth for evening comfort"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: false,
      glyph: "\u{F050E}",
      keywords: "night light blue warmth eye comfort",
      command: "omarchy toggle nightlight"
    },
    {
      id: "cmd:dnd",
      title: tr("pl.cmdDndTitle", "Toggle Do Not Disturb"),
      subtitle: tr("pl.cmdDndSub", "Silence or restore desktop notifications"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: false,
      glyph: "\u{F009B}",
      keywords: "dnd silence notifications mute focus",
      command: "omarchy toggle notification silencing"
    },
    {
      id: "cmd:stayawake",
      title: tr("pl.cmdStayAwakeTitle", "Toggle Stay Awake"),
      subtitle: tr("pl.cmdStayAwakeSub", "Prevent automatic idle lock and sleep"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: false,
      glyph: "\uef59",
      keywords: "stay awake caffeine idle sleep lock",
      command: "omarchy toggle idle"
    },
    {
      id: "cmd:layout",
      title: tr("pl.cmdLayoutTitle", "Toggle Float / Tile"),
      subtitle: tr("pl.cmdLayoutSub", "Cycle active workspace window layout"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: false,
      glyph: "\u{F0570}",
      keywords: "layout float tile workspace scroll",
      command: "omarchy-hyprland-workspace-layout-toggle"
    },
    {
      id: "cmd:screenshot",
      title: tr("pl.cmdScreenshotTitle", "Screenshot Region"),
      subtitle: tr("pl.cmdScreenshotSub", "Capture a selected area to clipboard"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: false,
      glyph: "\u{F0100}",
      keywords: "screenshot capture snip image",
      command: "omarchy capture screenshot"
    },
    {
      id: "cmd:lock",
      title: tr("pl.cmdLockTitle", "Lock Screen"),
      subtitle: tr("pl.cmdLockSub", "Lock the current desktop session"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: false,
      glyph: "\uf023",
      keywords: "lock screen security session",
      command: "omarchy-system-lock"
    },
    {
      id: "cmd:sleep",
      title: tr("pl.cmdSleepTitle", "Sleep"),
      subtitle: tr("pl.cmdSleepSub", "Suspend the computer"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: false,
      glyph: "\u{F0904}",
      keywords: "sleep suspend hibernate power",
      command: "systemctl suspend"
    },
    {
      id: "cmd:restart",
      title: tr("pl.cmdRestartTitle", "Restart"),
      subtitle: tr("pl.cmdRestartSub", "Reboot the system"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: false,
      glyph: "\u{F0709}",
      keywords: "restart reboot power",
      command: "systemctl reboot"
    },
    {
      id: "cmd:shutdown",
      title: tr("pl.cmdShutdownTitle", "Shut Down"),
      subtitle: tr("pl.cmdShutdownSub", "Power off the system"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: false,
      glyph: "\u{F0425}",
      keywords: "shutdown poweroff power off",
      command: "systemctl poweroff"
    }
  ]
}

function sortItems(list) {
  list.sort(function(a, b) {
    if (b.score !== a.score) return b.score - a.score
    var at = String(a.title || "").toLowerCase()
    var bt = String(b.title || "").toLowerCase()
    if (at < bt) return -1
    if (at > bt) return 1
    return 0
  })
  return list
}

function buildResults(opts) {
  var options = opts || {}
  var rawQuery = String(options.query || "")
  var parsed = parseQuery(rawQuery, options.category || "all")
  var term = parsed.term
  var cat = parsed.category
  var apps = options.apps || []
  var windows = options.windows || []
  var commands = options.commands || []
  var recentIds = options.recentIds || []
  var labels = options.labels || {}

  var calcResult = (!parsed.webOnly && (cat === "all")) ? evalMath(rawQuery) : null
  var items = []

  // Forced web search mode (? or g prefix)
  if (parsed.webOnly) {
    if (term.length > 0) {
      var webUrlOnly = "https://www.google.com/search?q=" + encodeURIComponent(term)
      items.push({
        kind: "web",
        id: "web:" + term,
        title: String(labels.webTitle || "Search the web for \"%1\"").replace("%1", term),
        subtitle: labels.webSubtitle || "Open in default browser",
        badge: labels.badgeWeb || "Web",
        badgeAccent: true,
        iconSource: "",
        glyph: "\u{F059F}",
        payload: { url: webUrlOnly, query: term },
        score: 200
      })
    }
    return { calcResult: null, effectiveCategory: cat, items: items }
  }

  // Inline calculator action at top when evaluating math
  if (calcResult) {
    items.push({
      kind: "calc",
      id: "calc:" + calcResult.formatted,
      title: "= " + calcResult.formatted,
      subtitle: calcResult.expr + " \u2022 " + (labels.calcSubtitle || "Copy result to clipboard"),
      badge: labels.badgeCalc || "Calc",
      badgeAccent: true,
      iconSource: "",
      glyph: "\u{F00EC}",
      payload: { value: calcResult.formatted, expr: calcResult.expr },
      score: 1000
    })
  }

  var isPureMath = !!calcResult && (rawQuery.trim().charAt(0) === "=" || /^[0-9+\-*/%^()., \t]+$/.test(rawQuery.trim()) || /^(sqrt|abs|round|floor|ceil|sin|cos|tan|log|pow|min|max)\s*\(/i.test(rawQuery.trim()))

  if (!isPureMath) {
    // Open Windows
    if (cat === "all" || cat === "windows") {
      var winMatches = []
      for (var wi = 0; wi < windows.length; wi++) {
        var win = windows[wi]
        var wScore = term
          ? scoreMatch(term, win.title, win.appId, win.appId, win.active ? 10 : 4)
          : (win.active ? 90 : 75)
        if (wScore > 0) {
          winMatches.push({
            kind: "window",
            id: "win:" + String(win.address || wi),
            title: String(win.title || win.appId || "Window"),
            subtitle: String(win.appId || labels.badgeWindow || "Window"),
            badge: win.active ? (labels.badgeActive || "Active") : (labels.badgeWindow || "Window"),
            badgeAccent: !!win.active,
            iconSource: String(win.iconSource || ""),
            glyph: String(win.fallbackGlyph || "\u{F05AF}"),
            payload: win,
            score: term ? wScore : wScore - wi * 0.01
          })
        }
      }
      sortItems(winMatches)
      var winCap = cat === "windows" ? 30 : (term ? 6 : 3)
      for (var wx = 0; wx < winMatches.length && wx < winCap; wx++) {
        items.push(winMatches[wx])
      }
    }

    // Desktop Apps
    if (cat === "all" || cat === "apps") {
      var appMatches = []
      for (var ai = 0; ai < apps.length; ai++) {
        var app = apps[ai]
        var bonus = recentBonusFor(app.id, recentIds)
        var aScore = term
          ? scoreMatch(term, app.name, app.genericName || app.comment || "", app.keywords || "", bonus)
          : (bonus > 0 ? 50 + bonus : 40)
        if (aScore > 0) {
          appMatches.push({
            kind: "app",
            id: "app:" + String(app.id || ai),
            title: String(app.name || app.id || "App"),
            subtitle: String(app.subtitle || app.genericName || app.comment || ""),
            badge: labels.badgeApp || "App",
            badgeAccent: false,
            iconSource: String(app.iconSource || ""),
            glyph: String(app.glyph || "\u{F003B}"),
            payload: app,
            score: aScore
          })
        }
      }
      sortItems(appMatches)
      var appCap = cat === "apps" ? 40 : (term ? 18 : 24)
      for (var ax = 0; ax < appMatches.length && ax < appCap; ax++) {
        items.push(appMatches[ax])
      }
    }

    // Quick Commands
    var matchedOproSettingsApp = false
    var matchedOproStoreApp = false
    var matchedOproDevicesApp = false
    var matchedOproMonitorApp = false
    var matchedOproBackupApp = false
    for (var chk = 0; chk < items.length; chk++) {
      if (items[chk].kind === "app" && items[chk].payload) {
        var chkAppId = String(items[chk].payload.id || "").toLowerCase()
        if (chkAppId === "opro-settings") matchedOproSettingsApp = true
        if (chkAppId === "opro-store") matchedOproStoreApp = true
        if (chkAppId === "opro-devices") matchedOproDevicesApp = true
        if (chkAppId === "opro-monitor") matchedOproMonitorApp = true
        if (chkAppId === "opro-backup") matchedOproBackupApp = true
      }
    }
    if (cat === "all" || cat === "commands") {
      var cmdMatches = []
      for (var ci = 0; ci < commands.length; ci++) {
        var cmd = commands[ci]
        if (cat === "all" && matchedOproSettingsApp && cmd.id === "cmd:opro-settings") continue
        if (cat === "all" && matchedOproStoreApp && cmd.id === "cmd:opro-store") continue
        if (cat === "all" && matchedOproDevicesApp && cmd.id === "cmd:opro-devices") continue
        if (cat === "all" && matchedOproMonitorApp && cmd.id === "cmd:opro-monitor") continue
        if (cat === "all" && matchedOproBackupApp && cmd.id === "cmd:opro-backup") continue
        var cScore = term
          ? scoreMatch(term, cmd.title, cmd.subtitle, cmd.keywords, 0)
          : (cat === "commands" ? 40 - ci * 0.01 : 20 - ci * 0.01)
        if (cScore > 0) {
          cmdMatches.push({
            kind: "command",
            id: String(cmd.id || "cmd:" + ci),
            title: String(cmd.title || ""),
            subtitle: String(cmd.subtitle || ""),
            badge: String(cmd.badge || labels.badgeCommand || "Command"),
            badgeAccent: !!cmd.badgeAccent,
            iconSource: "",
            glyph: String(cmd.glyph || "\u{F018D}"),
            payload: cmd,
            score: cScore
          })
        }
      }
      sortItems(cmdMatches)
      var cmdCap = cat === "commands" ? 40 : (term ? 10 : 6)
      for (var cx = 0; cx < cmdMatches.length && cx < cmdCap; cx++) {
        items.push(cmdMatches[cx])
      }
    }

    // Keep global order crisp when searching across categories
    if (term && cat === "all") {
      sortItems(items)
    }

    // Append web search fallback for non-empty non-math queries
    if (term.length > 0 && cat !== "windows" && cat !== "commands") {
      var webUrl = "https://www.google.com/search?q=" + encodeURIComponent(term)
      items.push({
        kind: "web",
        id: "web:" + term,
        title: String(labels.webTitle || "Search the web for \"%1\"").replace("%1", term),
        subtitle: labels.webSubtitle || "Open in default browser",
        badge: labels.badgeWeb || "Web",
        badgeAccent: false,
        iconSource: "",
        glyph: "\u{F059F}",
        payload: { url: webUrl, query: term },
        score: 1
      })
    }
  }

  return {
    calcResult: calcResult,
    effectiveCategory: cat,
    items: items
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    evalMath: evalMath,
    parseQuery: parseQuery,
    scoreMatch: scoreMatch,
    recentBonusFor: recentBonusFor,
    builtinCommands: builtinCommands,
    buildResults: buildResults
  }
}
