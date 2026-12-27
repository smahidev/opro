function clamp(value, min, max) {
  return Math.max(min, Math.min(max, value))
}

var widestIcon = "\uF028"

function iconFor(name, percent, port) {
  var n = String(name || "").toLowerCase()
  if (n === "volume-muted" || n === "volume-mute" || n === "audio-volume-muted" || n === "muted" || n === "mute") {
    return "\u{F0581}"
  }
  if (port && port.headphones && /^(volume|audio-volume|volume-(low|medium|high))$/.test(n)) {
    return "\u{F02CB}"
  }
  if (n === "volume-low" || n === "audio-volume-low") return "\u{F057F}"
  if (n === "volume-medium" || n === "audio-volume-medium") return "\u{F0580}"
  if (n === "volume-high" || n === "volume" || n === "audio-volume-high") return "\u{F057E}"
  if (n === "microphone-muted" || n === "microphone-off" || n === "mic-muted" || n === "mic-off") return "\u{F036D}"
  if (n === "microphone" || n === "mic") return "\u{F036C}"
  if (n === "keyboard") return "\u{F030C}"
  if (n === "brightness" || n === "display" || n === "display-brightness") return "\u{F00DF}"
  if (n === "touchpad") return "\u{F07F8}"
  if (n === "touch" || n === "touchscreen") return "\u{F0741}"
  if (n === "reboot" || n === "restart") return "\u{F0709}"
  if (n === "shutdown" || n === "power" || n === "poweroff") return "\u{F0425}"
  if (n === "logout" || n === "sign-out" || n === "leave") return "\u{F0343}"
  if (n === "media" || n === "player" || n === "media-source" || n === "player-source") return "\u{F075A}"
  if (n === "media-play" || n === "player-play") return "\u{F040A}"
  if (n === "media-pause" || n === "player-pause") return "\u{F03E4}"
  if (n === "media-next" || n === "player-next") return "\u{F04AD}"
  if (n === "media-prev" || n === "media-previous" || n === "player-previous") return "\u{F04AE}"
  if (n.length > 0) return String(name)
  if (percent <= 0) return "\u{F0581}"
  if (percent <= 33) return "\u{F057F}"
  if (percent <= 66) return "\u{F0580}"
  return "\u{F057E}"
}

function isMutedKey(name, hasProgress, value) {
  var n = String(name || "").toLowerCase()
  if (/muted|mute|mic-off|microphone-off/.test(n)) return true
  if (hasProgress && value <= 0 && /^(volume|audio-volume)/.test(n)) return true
  return false
}

function stateForShow(iconName, rawMessage, rawValue, rawMax, rawProgressText, rawDuration, fmt, port) {
  var number = typeof fmt === "function" ? fmt : function(v) { return String(v) }
  var maxValue = Math.max(1, parseInt(rawMax || "100", 10))
  var parsedValue = parseInt(rawValue || "0", 10)
  var hasProgress = rawValue !== "" && !isNaN(parsedValue) && rawMessage === ""
  var value = hasProgress ? clamp(parsedValue, 0, maxValue) : 0
  var percent = hasProgress ? Math.round(value * 100 / maxValue) : -1
  var parsedDuration = parseInt(rawDuration || "1200", 10)

  return {
    iconKey: String(iconName || "").toLowerCase(),
    maxValue: maxValue,
    hasProgress: hasProgress,
    value: value,
    message: String(rawMessage || (hasProgress ? (rawProgressText || number(percent) + "%") : "")),
    icon: iconFor(iconName, percent, hasProgress ? port : undefined),
    duration: isNaN(parsedDuration) ? 1200 : Math.max(0, parsedDuration),
    muted: isMutedKey(iconName, hasProgress, value)
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    widestIcon: widestIcon,
    iconFor: iconFor,
    isMutedKey: isMutedKey,
    stateForShow: stateForShow
  }
}
