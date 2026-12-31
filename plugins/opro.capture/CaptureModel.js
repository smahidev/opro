function getModes(isRecording) {
  var rec = Boolean(isRecording)
  return [
    {
      id: "region",
      key: "1",
      letter: "r",
      glyph: "\uF030",
      labelKey: "cap.modeRegion",
      tipKey: "cap.modeRegionTip",
      urgent: false
    },
    {
      id: "windows",
      key: "2",
      letter: "w",
      glyph: "\u{F05AF}",
      labelKey: "cap.modeWindow",
      tipKey: "cap.modeWindowTip",
      urgent: false
    },
    {
      id: "fullscreen",
      key: "3",
      letter: "f",
      glyph: "\u{F0379}",
      labelKey: "cap.modeScreen",
      tipKey: "cap.modeScreenTip",
      urgent: false
    },
    {
      id: "record",
      key: "4",
      letter: "v",
      glyph: rec ? "\u{F04DB}" : "\uF03D",
      labelKey: rec ? "cap.modeStopRecord" : "cap.modeRecord",
      tipKey: rec ? "cap.modeStopRecordTip" : "cap.modeRecordTip",
      urgent: rec
    },
    {
      id: "ocr",
      key: "5",
      letter: "t",
      glyph: "\u{F0D11}",
      labelKey: "cap.modeOcr",
      tipKey: "cap.modeOcrTip",
      urgent: false
    },
    {
      id: "qr",
      key: "6",
      letter: "q",
      glyph: "\u{F0432}",
      labelKey: "cap.modeQr",
      tipKey: "cap.modeQrTip",
      urgent: false
    },
    {
      id: "color",
      key: "7",
      letter: "c",
      glyph: "\u{F00C9}",
      labelKey: "cap.modeColor",
      tipKey: "cap.modeColorTip",
      urgent: false
    }
  ]
}

function stepIndex(current, count, delta) {
  var total = Number(count) || 0
  if (total <= 0) return 0
  var cur = Number(current) || 0
  return ((cur + delta) % total + total) % total
}

function indexForKey(keyStr) {
  var k = String(keyStr || "").trim().toLowerCase()
  var map = {
    "1": 0, "r": 0,
    "2": 1, "w": 1,
    "3": 2, "f": 2,
    "4": 3, "v": 3,
    "5": 4, "t": 4,
    "6": 5, "q": 5,
    "7": 6, "c": 6
  }
  return map[k] !== undefined ? map[k] : -1
}

function buildCommand(modeId, options) {
  var id = String(modeId || "")
  var opts = options || {}
  var shotOut = String(opts.shotOutput || "default")

  if (id === "region" || id === "windows" || id === "fullscreen") {
    var args = ["opro-exec", "capture", id]
    if (shotOut === "copy" || shotOut === "save") args.push(shotOut)
    return args
  }

  if (id === "record") {
    if (opts.isRecording) return ["opro-exec", "capture", "record", "--stop-recording"]
    var recArgs = ["opro-exec", "capture", "record"]
    if (opts.recordFullscreen) recArgs.push("--fullscreen")
    if (opts.desktopAudio) recArgs.push("--with-desktop-audio")
    if (opts.micAudio) recArgs.push("--with-microphone-audio")
    if (opts.webcam) recArgs.push("--with-webcam")
    return recArgs
  }

  if (id === "ocr") return ["opro-exec", "capture", "ocr"]
  if (id === "qr") return ["opro-exec", "capture", "qr"]
  if (id === "color") return ["bash", "-lc", "pkill hyprpicker || hyprpicker -a"]
  return []
}

if (typeof module !== "undefined") {
  module.exports = {
    getModes: getModes,
    stepIndex: stepIndex,
    indexForKey: indexForKey,
    buildCommand: buildCommand
  }
}
