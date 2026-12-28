pragma Singleton

import QtQuick
import Quickshell

QtObject {
  id: root

  readonly property string language: {
    const lang = String(Quickshell.env("LC_ALL") || Quickshell.env("LC_MESSAGES") || Quickshell.env("LANG") || "en")
    return lang.split(/[_.@-]/)[0].toLowerCase() || "en"
  }
  readonly property var formatLocale: Qt.locale()
  readonly property bool rightToLeft: language === "ar" || language === "he" || language === "fa" || language === "ur"

  function formatNumber(n) {
    const num = Number(n)
    return isNaN(num) ? String(n || "0") : num.toLocaleString(formatLocale)
  }

  function t(key, fallback) {
    return (fallback !== undefined && fallback !== null) ? String(fallback) : String(key || "")
  }
}
