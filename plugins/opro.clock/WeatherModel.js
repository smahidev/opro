// Pure JS model for opro.clock live weather (Open-Meteo) — ES5-compatible.

function sanitizeText(val, maxLen) {
  var lim = (typeof maxLen === "number" && maxLen > 0) ? maxLen : 64
  var s = String(val === undefined || val === null ? "" : val)
  s = s.replace(/[<>]/g, "").replace(/[\r\n\t]+/g, " ").trim()
  if (s.length > lim) s = s.slice(0, lim)
  return s
}

function wmoInfo(code, isDay) {
  var c = Math.floor(Number(code))
  var day = isDay !== false
  if (isNaN(c) || c === 0) return { glyph: day ? "\u{F0599}" : "\u{F0594}", condKey: "clock.wmoClear" }
  if (c === 1 || c === 2) return { glyph: day ? "\u{F0595}" : "\u{F0F31}", condKey: "clock.wmoPartlyCloudy" }
  if (c === 3) return { glyph: "\u{F0590}", condKey: "clock.wmoCloudy" }
  if (c === 45 || c === 48) return { glyph: "\u{F0591}", condKey: "clock.wmoFog" }
  if (c >= 51 && c <= 57) return { glyph: "\u{F0596}", condKey: "clock.wmoDrizzle" }
  if ((c >= 61 && c <= 67) || (c >= 80 && c <= 82)) return { glyph: "\u{F0597}", condKey: "clock.wmoRain" }
  if ((c >= 71 && c <= 77) || (c >= 85 && c <= 86)) return { glyph: "\u{F0598}", condKey: "clock.wmoSnow" }
  if (c >= 95 && c <= 99) return { glyph: "\u{F0593}", condKey: "clock.wmoThunder" }
  return { glyph: "\u{F0590}", condKey: "clock.wmoCloudy" }
}

function formatTemp(tempC, unit) {
  var t = Number(tempC)
  if (!isFinite(t)) return "--"
  if (String(unit || "C").toUpperCase() === "F") {
    return String(Math.round((t * 9) / 5 + 32)) + "°F"
  }
  return String(Math.round(t)) + "°C"
}

function parseWeatherPayload(raw) {
  if (!raw) return null
  var obj = raw
  if (typeof raw === "string") {
    try {
      obj = JSON.parse(raw)
    } catch (e) {
      return null
    }
  }
  if (!obj || typeof obj !== "object") return null
  var tempC = Number(obj.tempC)
  if (!isFinite(tempC) || tempC < -90 || tempC > 70) return null
  var code = Math.floor(Number(obj.code || 0))
  if (isNaN(code) || code < 0 || code > 99) code = 0
  var wind = Number(obj.windKmh || 0)
  if (!isFinite(wind) || wind < 0 || wind > 400) wind = 0
  return {
    tempC: tempC,
    code: code,
    isDay: obj.isDay !== false,
    windKmh: Math.round(wind),
    city: sanitizeText(obj.city || "", 40),
    updatedAt: Number(obj.updatedAt || 0)
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    sanitizeText: sanitizeText,
    wmoInfo: wmoInfo,
    formatTemp: formatTemp,
    parseWeatherPayload: parseWeatherPayload
  }
}
