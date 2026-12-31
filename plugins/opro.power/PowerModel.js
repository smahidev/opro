// Pure JS model for opro.power — ES5-compatible for QJSEngine and Node.

function getActions() {
  return [
    {
      id: "lock",
      key: "L",
      glyph: "\uf023",
      labelKey: "pw.lock",
      subKey: "pw.lockSub",
      argv: ["opro-exec", "lock"],
      confirm: false,
      destructive: false
    },
    {
      id: "suspend",
      key: "S",
      glyph: "\u{F04B2}",
      labelKey: "pw.suspend",
      subKey: "pw.suspendSub",
      argv: ["systemctl", "suspend"],
      confirm: false,
      destructive: false
    },
    {
      id: "logout",
      key: "O",
      glyph: "\u{F0343}",
      labelKey: "pw.logout",
      subKey: "pw.logoutSub",
      argv: ["opro-exec", "system", "logout"],
      confirm: true,
      destructive: true
    },
    {
      id: "restart",
      key: "R",
      glyph: "\u{F0709}",
      labelKey: "pw.restart",
      subKey: "pw.restartSub",
      argv: ["opro-exec", "system", "reboot"],
      confirm: true,
      destructive: true
    },
    {
      id: "shutdown",
      key: "P",
      glyph: "\u{F0425}",
      labelKey: "pw.shutdown",
      subKey: "pw.shutdownSub",
      argv: ["opro-exec", "system", "shutdown"],
      confirm: true,
      destructive: true
    }
  ]
}

function actionByKey(keyChar) {
  var upper = String(keyChar || "").trim().toUpperCase()
  if (!upper) return null
  var actions = getActions()
  for (var i = 0; i < actions.length; i++) {
    if (actions[i].key === upper) return actions[i]
  }
  return null
}

function stepIndex(current, count, delta) {
  if (!(count > 0)) return 0
  var cur = (typeof current === "number" && isFinite(current)) ? Math.floor(current) : 0
  var d = (typeof delta === "number" && isFinite(delta)) ? Math.floor(delta) : 0
  return ((cur + d) % count + count) % count
}

function formatUptime(seconds) {
  var sec = (typeof seconds === "number" && isFinite(seconds) && seconds >= 0) ? Math.floor(seconds) : 0
  var days = Math.floor(sec / 86400)
  var hrs = Math.floor((sec % 86400) / 3600)
  var mins = Math.floor((sec % 3600) / 60)
  if (days > 0) return days + "d " + hrs + "h"
  if (hrs > 0) return hrs + "h " + mins + "m"
  return mins + "m"
}

function parseUptimeText(raw) {
  var first = String(raw || "").trim().split(/\s+/)[0]
  var val = parseFloat(first)
  if (!isFinite(val) || val < 0) return 0
  return Math.floor(val)
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    getActions: getActions,
    actionByKey: actionByKey,
    stepIndex: stepIndex,
    formatUptime: formatUptime,
    parseUptimeText: parseUptimeText
  };
}
