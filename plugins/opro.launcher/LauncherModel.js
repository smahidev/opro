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

var LINEAR_UNITS = {
  // Length (base: meter)
  mm: { g: "len", f: 0.001, label: "mm" },
  millimeter: { g: "len", f: 0.001, label: "mm" },
  millimeters: { g: "len", f: 0.001, label: "mm" },
  cm: { g: "len", f: 0.01, label: "cm" },
  centimeter: { g: "len", f: 0.01, label: "cm" },
  centimeters: { g: "len", f: 0.01, label: "cm" },
  m: { g: "len", f: 1, label: "m" },
  meter: { g: "len", f: 1, label: "m" },
  meters: { g: "len", f: 1, label: "m" },
  km: { g: "len", f: 1000, label: "km" },
  kilometer: { g: "len", f: 1000, label: "km" },
  kilometers: { g: "len", f: 1000, label: "km" },
  "in": { g: "len", f: 0.0254, label: "in" },
  inch: { g: "len", f: 0.0254, label: "in" },
  inches: { g: "len", f: 0.0254, label: "in" },
  ft: { g: "len", f: 0.3048, label: "ft" },
  foot: { g: "len", f: 0.3048, label: "ft" },
  feet: { g: "len", f: 0.3048, label: "ft" },
  yd: { g: "len", f: 0.9144, label: "yd" },
  yard: { g: "len", f: 0.9144, label: "yd" },
  yards: { g: "len", f: 0.9144, label: "yd" },
  mi: { g: "len", f: 1609.344, label: "mi" },
  mile: { g: "len", f: 1609.344, label: "mi" },
  miles: { g: "len", f: 1609.344, label: "mi" },

  // Mass (base: gram)
  mg: { g: "mass", f: 0.001, label: "mg" },
  g: { g: "mass", f: 1, label: "g" },
  gram: { g: "mass", f: 1, label: "g" },
  grams: { g: "mass", f: 1, label: "g" },
  kg: { g: "mass", f: 1000, label: "kg" },
  kilogram: { g: "mass", f: 1000, label: "kg" },
  kilograms: { g: "mass", f: 1000, label: "kg" },
  t: { g: "mass", f: 1000000, label: "t" },
  tonne: { g: "mass", f: 1000000, label: "t" },
  tonnes: { g: "mass", f: 1000000, label: "t" },
  oz: { g: "mass", f: 28.349523125, label: "oz" },
  lb: { g: "mass", f: 453.59237, label: "lb" },
  lbs: { g: "mass", f: 453.59237, label: "lb" },
  pound: { g: "mass", f: 453.59237, label: "lb" },
  pounds: { g: "mass", f: 453.59237, label: "lb" },

  // Data (base: byte)
  b: { g: "data", f: 1, label: "B" },
  "byte": { g: "data", f: 1, label: "B" },
  bytes: { g: "data", f: 1, label: "B" },
  kb: { g: "data", f: 1000, label: "KB" },
  mb: { g: "data", f: 1000000, label: "MB" },
  gb: { g: "data", f: 1000000000, label: "GB" },
  tb: { g: "data", f: 1000000000000, label: "TB" },
  kib: { g: "data", f: 1024, label: "KiB" },
  mib: { g: "data", f: 1048576, label: "MiB" },
  gib: { g: "data", f: 1073741824, label: "GiB" },
  tib: { g: "data", f: 1099511627776, label: "TiB" },
  bit: { g: "data", f: 0.125, label: "bit" },
  bits: { g: "data", f: 0.125, label: "bit" },
  kbit: { g: "data", f: 125, label: "Kbit" },
  mbit: { g: "data", f: 125000, label: "Mbit" },
  gbit: { g: "data", f: 125000000, label: "Gbit" },

  // Speed (base: m/s)
  mps: { g: "spd", f: 1, label: "m/s" },
  "m/s": { g: "spd", f: 1, label: "m/s" },
  kmh: { g: "spd", f: 1 / 3.6, label: "km/h" },
  kph: { g: "spd", f: 1 / 3.6, label: "km/h" },
  "km/h": { g: "spd", f: 1 / 3.6, label: "km/h" },
  mph: { g: "spd", f: 0.44704, label: "mph" },
  kn: { g: "spd", f: 1852 / 3600, label: "kn" },
  knot: { g: "spd", f: 1852 / 3600, label: "kn" },
  knots: { g: "spd", f: 1852 / 3600, label: "kn" },

  // Time (base: second)
  ms: { g: "time", f: 0.001, label: "ms" },
  s: { g: "time", f: 1, label: "s" },
  sec: { g: "time", f: 1, label: "s" },
  secs: { g: "time", f: 1, label: "s" },
  second: { g: "time", f: 1, label: "s" },
  seconds: { g: "time", f: 1, label: "s" },
  min: { g: "time", f: 60, label: "min" },
  mins: { g: "time", f: 60, label: "min" },
  minute: { g: "time", f: 60, label: "min" },
  minutes: { g: "time", f: 60, label: "min" },
  h: { g: "time", f: 3600, label: "h" },
  hr: { g: "time", f: 3600, label: "h" },
  hrs: { g: "time", f: 3600, label: "h" },
  hour: { g: "time", f: 3600, label: "h" },
  hours: { g: "time", f: 3600, label: "h" },
  d: { g: "time", f: 86400, label: "d" },
  day: { g: "time", f: 86400, label: "d" },
  days: { g: "time", f: 86400, label: "d" },
  wk: { g: "time", f: 604800, label: "wk" },
  week: { g: "time", f: 604800, label: "wk" },
  weeks: { g: "time", f: 604800, label: "wk" },

  // Volume (base: liter)
  ml: { g: "vol", f: 0.001, label: "ml" },
  l: { g: "vol", f: 1, label: "L" },
  liter: { g: "vol", f: 1, label: "L" },
  liters: { g: "vol", f: 1, label: "L" },
  floz: { g: "vol", f: 0.0295735295625, label: "fl oz" },
  cup: { g: "vol", f: 0.2365882365, label: "cup" },
  cups: { g: "vol", f: 0.2365882365, label: "cups" },
  pt: { g: "vol", f: 0.473176473, label: "pt" },
  pint: { g: "vol", f: 0.473176473, label: "pt" },
  gal: { g: "vol", f: 3.785411784, label: "gal" },
  gallon: { g: "vol", f: 3.785411784, label: "gal" },
  gallons: { g: "vol", f: 3.785411784, label: "gal" }
}

var TEMP_UNITS = {
  c: "°C",
  celsius: "°C",
  "°c": "°C",
  f: "°F",
  fahrenheit: "°F",
  "°f": "°F",
  k: "K",
  kelvin: "K"
}

function evalUnitConversion(raw) {
  var s = String(raw || "").trim()
  if (!s) return null
  var m = s.match(/^\s*([+-]?(?:\d+(?:\.\d*)?|\.\d+))\s*([a-zA-Z°/]+)\s+(?:to|in|as|->)\s+([a-zA-Z°/]+)\s*$/i)
  if (!m) return null

  var val = parseFloat(m[1])
  if (!isFinite(val) || isNaN(val)) return null
  var fromKey = String(m[2] || "").toLowerCase()
  var toKey = String(m[3] || "").toLowerCase()

  var fromTemp = TEMP_UNITS[fromKey]
  var toTemp = TEMP_UNITS[toKey]
  if (fromTemp && toTemp) {
    var celsius = fromTemp === "°C" ? val : (fromTemp === "°F" ? (val - 32) * (5 / 9) : (val - 273.15))
    var outTemp = toTemp === "°C" ? celsius : (toTemp === "°F" ? (celsius * 1.8 + 32) : (celsius + 273.15))
    var outTempStr = formatMathNumber(outTemp)
    if (outTempStr === null) return null
    var srcTempStr = formatMathNumber(val) || m[1]
    return {
      expr: srcTempStr + " " + fromTemp + " \u2192 " + toTemp,
      formatted: outTempStr + " " + toTemp,
      valueText: outTempStr,
      rawValue: outTemp,
      targetUnit: toTemp,
      isConversion: true
    }
  }

  var uFrom = Object.prototype.hasOwnProperty.call(LINEAR_UNITS, fromKey) ? LINEAR_UNITS[fromKey] : null
  var uTo = Object.prototype.hasOwnProperty.call(LINEAR_UNITS, toKey) ? LINEAR_UNITS[toKey] : null
  if (!uFrom || !uTo || uFrom.g !== uTo.g) return null

  var converted = (val * uFrom.f) / uTo.f
  var outStr = formatMathNumber(converted)
  if (outStr === null) return null
  var inStr = formatMathNumber(val) || m[1]
  return {
    expr: inStr + " " + uFrom.label + " \u2192 " + uTo.label,
    formatted: outStr + " " + uTo.label,
    valueText: outStr,
    rawValue: converted,
    targetUnit: uTo.label,
    isConversion: true
  }
}

function fileGlyphForName(name) {
  var lower = String(name || "").toLowerCase()
  if (/\.(png|jpg|jpeg|webp|svg|gif|bmp|avif)$/.test(lower)) return "\u{F02E9}"
  if (/\.(mp4|mkv|webm|mov|mp3|flac|wav|ogg|opus)$/.test(lower)) return "\u{F0384}"
  if (/\.(tar|gz|zst|xz|bz2|zip|7z|rar)$/.test(lower)) return "\u{F003C}"
  if (/\.(qml|cpp|hpp|c|h|js|ts|py|rs|go|lua|json|jsonc|toml|yaml|yml|sh|css|html)$/.test(lower)) return "\u{F0169}"
  if (/\.(pdf|md|txt|doc|docx|odt|csv)$/.test(lower)) return "\u{F0219}"
  return "\u{F0214}"
}

function parseFileResults(rawStdout, homeDir, labels) {
  var lines = String(rawStdout || "").split(/\r?\n/)
  var home = String(homeDir || "").replace(/\/+$/, "")
  var badge = (labels && labels.badgeFile) || "File"
  var out = []
  var seen = ({})
  for (var i = 0; i < lines.length && out.length < 24; i++) {
    var clean = String(lines[i] || "").trim().replace(/\/+$/, "")
    if (!clean || seen[clean]) continue
    seen[clean] = true
    var slash = clean.lastIndexOf("/")
    var base = slash >= 0 ? clean.slice(slash + 1) : clean
    var parent = slash > 0 ? clean.slice(0, slash) : "/"
    if (home && parent === home) parent = "~"
    else if (home && parent.indexOf(home + "/") === 0) parent = "~" + parent.slice(home.length)
    out.push({
      kind: "file",
      id: "file:" + clean,
      title: base || clean,
      subtitle: parent,
      badge: badge,
      badgeAccent: false,
      iconSource: "",
      glyph: fileGlyphForName(base),
      payload: { path: clean },
      score: 90 - out.length
    })
  }
  return out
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
      fileOnly: false,
      prefixActive: true
    }
  }
  if (/^(w|win)\s+/i.test(raw)) {
    return {
      category: "windows",
      term: raw.replace(/^(w|win)\s+/i, "").trim(),
      webOnly: false,
      fileOnly: false,
      prefixActive: true
    }
  }
  if (/^(f|file|files)\s+/i.test(raw)) {
    return {
      category: "files",
      term: raw.replace(/^(f|file|files)\s+/i, "").trim(),
      webOnly: false,
      fileOnly: true,
      prefixActive: true
    }
  }
  if (/^(\?|g)\s+/i.test(raw)) {
    return {
      category: "web",
      term: raw.replace(/^(\?|g)\s+/i, "").trim(),
      webOnly: true,
      fileOnly: false,
      prefixActive: true
    }
  }
  return {
    category: cat,
    term: trimmed,
    webOnly: false,
    fileOnly: false,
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
      keywords: "opro devices com serial ttyusb ttyacm uart baud monitor arduino esp32",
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
      id: "cmd:opro-network",
      title: tr("pl.cmdNetworkTitle", "Opro Network, VPN & Firewall"),
      subtitle: tr("pl.cmdNetworkSub", "Manage Wi-Fi, Hotspot, DNS, Static IPv4, WireGuard/OpenVPN, Tailscale & UFW"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F05A9}",
      keywords: "opro network wifi ethernet dns ip hotspot vpn wireguard openvpn tailscale firewall ufw",
      command: "opro-network"
    },
    {
      id: "cmd:opro-network-vpn",
      title: tr("pl.cmdNetworkVpnTitle", "VPN Tunnels & Tailscale"),
      subtitle: tr("pl.cmdNetworkVpnSub", "Import or toggle WireGuard/OpenVPN profiles and manage Tailscale tailnet"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F0582}",
      keywords: "opro network vpn wireguard openvpn tailscale exit node tunnel",
      command: "opro-network --vpn"
    },
    {
      id: "cmd:opro-network-firewall",
      title: tr("pl.cmdNetworkFirewallTitle", "UFW Firewall Rules"),
      subtitle: tr("pl.cmdNetworkFirewallSub", "Inspect, unlock, and configure UFW firewall profiles and port rules"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F0498}",
      keywords: "opro network firewall ufw security ports allow deny rules",
      command: "opro-network --firewall"
    },
    {
      id: "cmd:opro-disks",
      title: tr("pl.cmdDisksTitle", "Opro Disks & Storage Analyzer"),
      subtitle: tr("pl.cmdDisksSub", "Manage drives, partitions, LUKS encryption, storage usage, SMART health & USB flasher"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F02CA}",
      keywords: "opro disks storage drives partitions mount luks smart nvme trim btrfs usb iso flash",
      command: "opro-disks"
    },
    {
      id: "cmd:opro-disks-analyzer",
      title: tr("pl.cmdDisksAnalyzerTitle", "Storage Usage Analyzer"),
      subtitle: tr("pl.cmdDisksAnalyzerSub", "Inspect largest folders and caches across your drives with safe Trash cleanup"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F012A}",
      keywords: "opro disks storage analyzer folder usage space cache trash",
      command: "opro-disks --analyzer"
    },
    {
      id: "cmd:opro-disks-flasher",
      title: tr("pl.cmdDisksFlasherTitle", "Bootable USB ISO Flasher"),
      subtitle: tr("pl.cmdDisksFlasherSub", "Verify SHA-256 and write .iso or .img images safely to removable USB drives"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F0553}",
      keywords: "opro disks usb iso img flasher bootable write dd",
      command: "opro-disks --flasher"
    },
    {
      id: "cmd:opro-files",
      title: tr("pl.cmdFilesTitle", "Opro Files"),
      subtitle: tr("pl.cmdFilesSub", "Frosted-glass file manager with Spacebar Quick Look, bookmarks & drives"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F024B}",
      keywords: "opro files folder explorer manager quicklook preview trash",
      command: "opro-files"
    },
    {
      id: "cmd:opro-audio",
      title: tr("pl.cmdAudioTitle", "Opro Audio Mixer & Studio"),
      subtitle: tr("pl.cmdAudioSub", "PipeWire per-app volume, stream routing, mic meter, Bluetooth codecs & quantum tuning"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F057E}",
      keywords: "opro audio sound mixer volume pipewire routing mic bluetooth ldac eq",
      command: "opro-audio"
    },
    {
      id: "cmd:opro-audio-mixer",
      title: tr("pl.cmdAudioMixerTitle", "Per-App Volume & Routing"),
      subtitle: tr("pl.cmdAudioMixerSub", "Adjust playback or capture levels per app and move streams between devices"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F062E}",
      keywords: "opro audio mixer app volume route stream speakers headset",
      command: "opro-audio --apps"
    },
    {
      id: "cmd:opro-audio-profiles",
      title: tr("pl.cmdAudioProfilesTitle", "Bluetooth Audio Codecs & Profiles"),
      subtitle: tr("pl.cmdAudioProfilesSub", "Switch LDAC/AAC/HFP Bluetooth codecs, ALSA/HDMI profiles & A/V sync offset"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F02CB}",
      keywords: "opro audio bluetooth codec ldac aptx aac hfp profile latency offset",
      command: "opro-audio --profiles"
    },
    {
      id: "cmd:opro-updates",
      title: tr("pl.cmdMenuTitle", "Opro System Update"),
      subtitle: tr("pl.cmdMenuSub", "Update system packages and Opro Suite in one click"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F06B0}",
      keywords: "system update upgrade opro packages",
      command: "opro-updates --run-all"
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
      id: "cmd:capture",
      title: tr("pl.cmdCaptureTitle", "Capture Studio"),
      subtitle: tr("pl.cmdCaptureSub", "Region, window & screen capture, recording studio, OCR text, QR, color"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\uF030",
      keywords: "capture screenshot screenrecord record ocr qr color picker snip studio",
      command: "omarchy-shell shell toggle opro.capture"
    },
    {
      id: "cmd:shortcuts",
      title: tr("pl.cmdShortcutsTitle", "Keyboard Shortcuts"),
      subtitle: tr("pl.cmdShortcutsSub", "Interactive frosted cheatsheet of all active desktop and Opro bindings"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F030C}",
      keywords: "shortcuts keybindings cheatsheet hotkeys help keys super alt",
      command: "omarchy-shell shell toggle opro.shortcuts"
    },
    {
      id: "cmd:emojis",
      title: tr("pl.cmdEmojisTitle", "Emoji & Symbol Studio"),
      subtitle: tr("pl.cmdEmojisSub", "Search emojis, math & arrow symbols, macOS glyphs with recents and insert"),
      badge: tr("pl.badgeCommand", "Command"),
      badgeAccent: true,
      glyph: "\u{F01F5}",
      keywords: "emoji emojis symbols unicode kaomoji math arrow currency copy insert",
      command: "omarchy-shell shell toggle opro.emojis"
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
      id: "cmd:browse-themes",
      title: tr("pl.cmdBrowseThemesTitle", "Browse Themes Gallery"),
      subtitle: tr("pl.cmdBrowseThemesSub", "Open the frosted-glass visual theme studio (Super + Ctrl + T)"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "themes gallery switcher browse appearance glass omarchy",
      command: "omarchy-shell shell summon opro.image-picker '{\"source\":\"themes\"}'"
    },
    {
      id: "cmd:browse-wallpapers",
      title: tr("pl.cmdBrowseWallpapersTitle", "Browse Wallpapers Gallery"),
      subtitle: tr("pl.cmdBrowseWallpapersSub", "Open the frosted-glass desktop wallpaper gallery (Super + Ctrl + Space)"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F02E9}",
      keywords: "wallpapers background picker gallery browse image",
      command: "omarchy-shell shell summon opro.image-picker '{\"source\":\"backgrounds\"}'"
    },
    {
      id: "cmd:next-wallpaper",
      title: tr("pl.cmdNextWallpaperTitle", "Next Wallpaper"),
      subtitle: tr("pl.cmdNextWallpaperSub", "Switch to the next curated wallpaper in the active theme"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: false,
      glyph: "\u{F04AD}",
      keywords: "wallpaper background next cycle random",
      command: "omarchy theme bg next"
    },
    {
      id: "cmd:theme-glass-dark",
      title: tr("pl.cmdThemeGlassDarkTitle", "Theme: Opro Glass Dark"),
      subtitle: tr("pl.cmdThemeGlassDarkSub", "Frosted midnight glass with electric sapphire accent"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "theme dark glass frosted sapphire opro",
      command: "omarchy theme set opro-glass-dark"
    },
    {
      id: "cmd:theme-glass-light",
      title: tr("pl.cmdThemeGlassLightTitle", "Theme: Opro Glass Light"),
      subtitle: tr("pl.cmdThemeGlassLightSub", "Frosted alpine white glass with cobalt accent"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "theme light glass frosted cobalt white opro",
      command: "omarchy theme set opro-glass-light"
    },
    {
      id: "cmd:theme-aurora",
      title: tr("pl.cmdThemeAuroraTitle", "Theme: Opro Aurora"),
      subtitle: tr("pl.cmdThemeAuroraSub", "Nordic obsidian glass with emerald & cyan aurora"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "theme dark aurora emerald cyan nordic opro",
      command: "omarchy theme set opro-aurora"
    },
    {
      id: "cmd:theme-aurora-light",
      title: tr("pl.cmdThemeAuroraLightTitle", "Theme: Opro Aurora Light"),
      subtitle: tr("pl.cmdThemeAuroraLightSub", "Frosted mint-alabaster light glass with Nordic emerald accent"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "theme light aurora emerald mint bright nordic opro",
      command: "omarchy theme set opro-aurora-light"
    },
    {
      id: "cmd:theme-sunset",
      title: tr("pl.cmdThemeSunsetTitle", "Theme: Opro Sunset"),
      subtitle: tr("pl.cmdThemeSunsetSub", "Warm obsidian glass with coral-amber & rose-gold"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "theme dark sunset amber rose warm dusk opro",
      command: "omarchy theme set opro-sunset"
    },
    {
      id: "cmd:theme-sunset-light",
      title: tr("pl.cmdThemeSunsetLightTitle", "Theme: Opro Sunset Light"),
      subtitle: tr("pl.cmdThemeSunsetLightSub", "Sunlit warm ivory glass with coral-terracotta accent"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "theme light sunset ivory coral terracotta warm opro",
      command: "omarchy theme set opro-sunset-light"
    },
    {
      id: "cmd:theme-min-dark",
      title: tr("pl.cmdThemeMinDarkTitle", "Theme: Opro Minimal Dark"),
      subtitle: tr("pl.cmdThemeMinDarkSub", "Crisp matte charcoal with violet-indigo accent"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "theme dark minimal matte charcoal opro",
      command: "omarchy theme set opro-minimal-dark"
    },
    {
      id: "cmd:theme-min-light",
      title: tr("pl.cmdThemeMinLightTitle", "Theme: Opro Minimal Light"),
      subtitle: tr("pl.cmdThemeMinLightSub", "Warm porcelain matte with indigo accent"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F03D8}",
      keywords: "theme light minimal matte porcelain opro",
      command: "omarchy theme set opro-minimal-light"
    },
    {
      id: "cmd:theme-mode-toggle",
      title: tr("pl.cmdThemeModeToggleTitle", "Toggle Dark / Light Mode"),
      subtitle: tr("pl.cmdThemeModeToggleSub", "Switch the current theme between Dark and Light mode"),
      badge: tr("pl.badgeTheme", "Theme"),
      badgeAccent: true,
      glyph: "\u{F050E}",
      keywords: "dark light mode toggle switch appearance theme current",
      command: "opro theme-mode toggle"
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
  var files = options.files || []
  var recentIds = options.recentIds || []
  var labels = options.labels || {}

  var convResult = (!parsed.webOnly && !parsed.fileOnly && (cat === "all")) ? evalUnitConversion(rawQuery) : null
  var calcResult = (!parsed.webOnly && !parsed.fileOnly && (cat === "all")) ? (evalMath(rawQuery) || convResult) : null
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

  // Inline calculator or unit conversion action at top
  if (calcResult) {
    var copyVal = calcResult.isConversion ? (calcResult.valueText || calcResult.formatted) : calcResult.formatted
    items.push({
      kind: "calc",
      id: "calc:" + calcResult.formatted,
      title: "= " + calcResult.formatted,
      subtitle: calcResult.expr + " \u2022 " + (labels.calcSubtitle || "Copy result to clipboard"),
      badge: calcResult.isConversion ? (labels.badgeConvert || "Convert") : (labels.badgeCalc || "Calc"),
      badgeAccent: true,
      iconSource: "",
      glyph: calcResult.isConversion ? "\u{F04E1}" : "\u{F00EC}",
      payload: { value: copyVal, expr: calcResult.expr },
      score: 1000
    })
  }

  var isPureMath = !!calcResult && (rawQuery.trim().charAt(0) === "=" || !!(calcResult.isConversion) || /^[0-9+\-*/%^()., \t]+$/.test(rawQuery.trim()) || /^(sqrt|abs|round|floor|ceil|sin|cos|tan|log|pow|min|max)\s*\(/i.test(rawQuery.trim()))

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
    var matchedOproNetworkApp = false
    var matchedOproDisksApp = false
    var matchedOproAudioApp = false
    var matchedOproFilesApp = false
    for (var chk = 0; chk < items.length; chk++) {
      if (items[chk].kind === "app" && items[chk].payload) {
        var chkAppId = String(items[chk].payload.id || "").toLowerCase()
        if (chkAppId === "opro-settings") matchedOproSettingsApp = true
        if (chkAppId === "opro-store") matchedOproStoreApp = true
        if (chkAppId === "opro-devices") matchedOproDevicesApp = true
        if (chkAppId === "opro-monitor") matchedOproMonitorApp = true
        if (chkAppId === "opro-backup") matchedOproBackupApp = true
        if (chkAppId === "opro-network") matchedOproNetworkApp = true
        if (chkAppId === "opro-disks") matchedOproDisksApp = true
        if (chkAppId === "opro-audio") matchedOproAudioApp = true
        if (chkAppId === "opro-files") matchedOproFilesApp = true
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
        if (cat === "all" && matchedOproNetworkApp && cmd.id === "cmd:opro-network") continue
        if (cat === "all" && matchedOproDisksApp && cmd.id === "cmd:opro-disks") continue
        if (cat === "all" && matchedOproAudioApp && cmd.id === "cmd:opro-audio") continue
        if (cat === "all" && matchedOproFilesApp && cmd.id === "cmd:opro-files") continue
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
      var cmdCap = cat === "commands" ? 40 : (term ? 36 : 6)
      for (var cx = 0; cx < cmdMatches.length && cx < cmdCap; cx++) {
        items.push(cmdMatches[cx])
      }
    }

    // Local Files
    if (cat === "files") {
      for (var fi = 0; fi < files.length; fi++) {
        items.push(files[fi])
      }
    }

    // Keep global order crisp when searching across categories
    if (term && cat === "all") {
      sortItems(items)
    }

    // Append web search fallback for non-empty non-math queries
    if (term.length > 0 && cat !== "windows" && cat !== "commands" && cat !== "files") {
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
    evalUnitConversion: evalUnitConversion,
    parseFileResults: parseFileResults,
    parseQuery: parseQuery,
    scoreMatch: scoreMatch,
    recentBonusFor: recentBonusFor,
    builtinCommands: builtinCommands,
    buildResults: buildResults
  }
}
