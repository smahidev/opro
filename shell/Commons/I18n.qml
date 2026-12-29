pragma Singleton

import QtQuick
import Quickshell

QtObject {
  id: root

  readonly property string language: {
    const lang = String(Quickshell.env("LC_ALL") || Quickshell.env("LC_MESSAGES") || Quickshell.env("LANG") || "en")
    return lang.split(/[_.@-]/)[0].toLowerCase() || "en"
  }
  readonly property string formatLocale: {
    const raw = String(Quickshell.env("LC_ALL") || Quickshell.env("LC_NUMERIC") || Quickshell.env("LANG") || "en_US")
    const base = raw.split(/[.@]/)[0]
    if (/^[a-z]{2,3}_[A-Z]{2}$/.test(base)) {
      return base.replace("_", "-")
    }
    if (/^[a-z]{2,3}-[A-Z]{2}$/.test(base)) {
      return base
    }
    return "en-US"
  }
  readonly property bool rightToLeft: language === "ar" || language === "he" || language === "fa" || language === "ur"

  readonly property var builtInStrings: ({
    "lock.authenticationFailed": "Authentication failed (%1)",
    "common.search": "Search",
    "common.cancel": "Cancel",
    "common.close": "Close",
    "common.ok": "OK"
  })

  function formatNumber(value, decimals) {
    const num = Number(value)
    if (isNaN(num)) return String(value || "0")
    if (decimals !== undefined && decimals !== null) {
      return num.toFixed(Math.max(0, Number(decimals) || 0))
    }
    if (Number.isInteger(num)) return String(num)
    return String(num)
  }

  function t(key, fallback) {
    const k = String(key || "")
    if (Object.prototype.hasOwnProperty.call(builtInStrings, k)) {
      return builtInStrings[k]
    }
    return (fallback !== undefined && fallback !== null) ? String(fallback) : k
  }
}
