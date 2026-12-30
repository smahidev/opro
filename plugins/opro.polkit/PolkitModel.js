// Pure JS model for opro.polkit — ES5-compatible for QJSEngine and Node.

function sanitizeLine(val, maxLen) {
  var lim = (typeof maxLen === "number" && maxLen > 0) ? maxLen : 160
  var s = String(val === undefined || val === null ? "" : val)
  s = s.replace(/[\x00-\x1f\x7f<>]/g, " ").replace(/\s{2,}/g, " ").trim()
  if (s.length > lim) s = s.slice(0, lim)
  return s
}

function extractProgramName(message) {
  var msg = sanitizeLine(message, 260)
  if (!msg) return ""
  var m = msg.match(/`([^`]+)'|'([^']+)'|"([^"]+)"/)
  var raw = m ? (m[1] || m[2] || m[3] || "") : ""
  if (!raw) return ""
  var firstToken = raw.trim().split(/\s+/)[0] || ""
  var parts = firstToken.split("/")
  return sanitizeLine(parts[parts.length - 1] || firstToken, 64)
}

function matchExpectedLabel(message, expectedObj, nowMs) {
  if (!expectedObj || typeof expectedObj !== "object") return ""
  var until = Number(expectedObj.until || 0)
  var now = (typeof nowMs === "number" && nowMs > 0) ? nowMs : Date.now()
  if (until > 0 && now > until) return ""
  var expectedProg = sanitizeLine(expectedObj.program || "", 200)
  var label = sanitizeLine(expectedObj.label || "", 140)
  if (!label) return ""
  if (!expectedProg) return label
  var msg = sanitizeLine(message, 320).toLowerCase()
  var progName = extractProgramName(expectedProg).toLowerCase()
  if (msg.indexOf(expectedProg.toLowerCase()) !== -1) return label
  if (progName && msg.indexOf(progName) !== -1) return label
  return ""
}

function friendlyTitle(message, customLabel, fallbackTitle) {
  var label = sanitizeLine(customLabel, 140)
  if (label) return label
  var msg = sanitizeLine(message, 160)
  if (msg) return msg
  return sanitizeLine(fallbackTitle || "Authentication required", 140)
}

function hasFingerprintPam(raw) {
  var lines = String(raw || "").split(/\r?\n/)
  for (var i = 0; i < lines.length; i++) {
    var ln = lines[i].trim()
    if (!ln || ln.charAt(0) === "#") continue
    if (/pam_fprintd\.so\b/.test(ln)) return true
  }
  return false
}

if (typeof module !== "undefined") {
  module.exports = {
    sanitizeLine: sanitizeLine,
    extractProgramName: extractProgramName,
    matchExpectedLabel: matchExpectedLabel,
    friendlyTitle: friendlyTitle,
    hasFingerprintPam: hasFingerprintPam
  }
}
