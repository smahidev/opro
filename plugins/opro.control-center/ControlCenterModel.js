// Pure JS model for opro.control-center — ES5-compatible for QJSEngine and Node.

function isValidVpnUuid(uuid) {
  return /^[A-Za-z0-9_-]{4,64}$/.test(String(uuid || ""))
}

function splitNmcliFields(line) {
  var s = String(line || "")
  var fields = []
  var cur = ""
  for (var i = 0; i < s.length; i++) {
    var ch = s.charAt(i)
    if (ch === "\\" && i + 1 < s.length) {
      cur += s.charAt(i + 1)
      i++
    } else if (ch === ":") {
      fields.push(cur)
      cur = ""
    } else {
      cur += ch
    }
  }
  fields.push(cur)
  return fields
}

function boundLabel(val, maxLen) {
  return String(val || "").replace(/[\r\n]+/g, " ").trim().slice(0, maxLen)
}

function parseNmcliVpnConnections(rawText) {
  var lines = String(rawText || "").split(/\r?\n/)
  var profiles = []
  var activeName = ""
  var activeUuid = ""
  var firstName = ""
  var firstUuid = ""

  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (!line) continue
    var parts = splitNmcliFields(line)
    if (parts.length < 4) continue

    var name = boundLabel(parts[0], 48)
    var type = String(parts[1] || "").trim().toLowerCase()
    var uuid = String(parts[2] || "").trim()
    var device = String(parts[3] || "").trim()

    if (type !== "wireguard" && type !== "vpn") continue
    if (!isValidVpnUuid(uuid)) continue

    var active = device !== "" && device !== "--"
    if (!firstUuid) {
      firstUuid = uuid
      firstName = name || "VPN"
    }
    if (active && !activeUuid) {
      activeUuid = uuid
      activeName = name || "VPN"
    }
    profiles.push({
      name: name || uuid,
      type: type,
      uuid: uuid,
      device: active ? device : "",
      active: active
    })
  }

  return {
    activeName: activeName,
    activeUuid: activeUuid,
    primaryName: activeUuid ? activeName : firstName,
    primaryUuid: activeUuid ? activeUuid : firstUuid,
    count: profiles.length,
    profiles: profiles
  }
}

function parseTailscaleStatus(rawJson) {
  var text = String(rawJson || "").trim()
  if (!text) return { available: false, connected: false, backendState: "" }
  try {
    var obj = JSON.parse(text)
    if (!obj || typeof obj !== "object" || Array.isArray(obj)) {
      return { available: false, connected: false, backendState: "" }
    }
    var state = boundLabel(obj.BackendState || "", 32)
    return {
      available: true,
      connected: state === "Running",
      backendState: state
    }
  } catch (e) {
    return { available: false, connected: false, backendState: "" }
  }
}

function parseUfwConf(rawText, installed) {
  if (!installed) return "missing"
  return /^\s*ENABLED\s*=\s*yes\b/im.test(String(rawText || "")) ? "active" : "inactive"
}

function summarizeVpnState(nmState, tsState) {
  var nm = nmState || ({})
  var ts = tsState || ({})
  if (nm.activeUuid) {
    return {
      mode: "nm",
      active: true,
      label: nm.activeName || "VPN",
      uuid: nm.activeUuid,
      canToggle: true
    }
  }
  if (ts.connected) {
    return {
      mode: "tailscale",
      active: true,
      label: "Tailscale",
      uuid: "",
      canToggle: true
    }
  }
  if (nm.primaryUuid) {
    return {
      mode: "nm",
      active: false,
      label: nm.primaryName || "VPN",
      uuid: nm.primaryUuid,
      canToggle: true
    }
  }
  if (ts.available) {
    return {
      mode: "tailscale",
      active: false,
      label: "Tailscale",
      uuid: "",
      canToggle: true
    }
  }
  return {
    mode: "none",
    active: false,
    label: "",
    uuid: "",
    canToggle: false
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    isValidVpnUuid: isValidVpnUuid,
    splitNmcliFields: splitNmcliFields,
    parseNmcliVpnConnections: parseNmcliVpnConnections,
    parseTailscaleStatus: parseTailscaleStatus,
    parseUfwConf: parseUfwConf,
    summarizeVpnState: summarizeVpnState
  }
}
