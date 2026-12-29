import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "OsdModel.js" as OsdModel

Item {
  id: root

  property bool opened: false
  property string icon: "\u{F057E}"
  property string message: ""
  property string iconKey: ""
  property int value: 0
  property int maxValue: 100
  property bool hasProgress: true
  property bool isMuted: false
  property int duration: 1300
  property string barPosition: "top"
  property bool dockAtBottom: false

  readonly property bool barAtBottom: barPosition === "bottom"
  readonly property int bottomClearance: root.barAtBottom
    ? Style.space(68)
    : (root.dockAtBottom ? Style.space(92) : Style.space(56))
  readonly property bool mediaOsd: iconKey.indexOf("media") === 0 || iconKey.indexOf("player") === 0

  readonly property string shellConfigPath: {
    var envDir = Quickshell.env("OPRO_CONFIG_DIR")
    if (envDir && envDir.length > 0) return envDir + "/shell.json"
    var cfg = Quickshell.env("XDG_CONFIG_HOME")
    if (cfg && cfg.length > 0) return cfg + "/omarchy/shell.json"
    return (Quickshell.env("HOME") || "") + "/.config/omarchy/shell.json"
  }

  FileView {
    id: shellCfgFile
    path: root.shellConfigPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var parsed = JSON.parse(text() || "{}")
        if (parsed && parsed.bar && typeof parsed.bar.position === "string") {
          root.barPosition = parsed.bar.position
        }
        var dockCfg = parsed && parsed.dock ? parsed.dock : null
        var dockVis = dockCfg && typeof dockCfg.visibility === "string" ? dockCfg.visibility.toLowerCase() : "first-app"
        var dockPos = dockCfg && typeof dockCfg.position === "string" ? dockCfg.position.toLowerCase() : "bottom"
        root.dockAtBottom = (dockVis !== "off" && dockPos === "bottom")
      } catch (e) {
      }
    }
  }

  function iconFor(name, percent) {
    return OsdModel.iconFor(name, percent)
  }

  function show(iconName, rawMessage, rawValue, rawMax, rawProgressText, rawDuration, audioSink) {
    var port = undefined
    try {
      if (typeof PulseAudio !== "undefined" && PulseAudio) {
        port = audioSink ? PulseAudio.ports[audioSink] : PulseAudio.defaultPort
      }
    } catch (e) {
      port = undefined
    }
    var next = OsdModel.stateForShow(
      iconName,
      rawMessage,
      rawValue,
      rawMax,
      rawProgressText,
      rawDuration,
      Commons.I18n.formatNumber,
      port
    )
    iconKey = next.iconKey
    maxValue = next.maxValue
    hasProgress = next.hasProgress
    value = next.value
    message = next.message
    icon = next.icon
    duration = next.duration
    isMuted = next.muted
    opened = true
    if (duration > 0) hideTimer.restart()
    else hideTimer.stop()
  }

  function open(payloadJson) {
    try {
      var p = JSON.parse(payloadJson || "{}")
      show(
        p.icon || "",
        p.message || "",
        p.value === undefined ? "" : String(p.value),
        p.max === undefined ? "100" : String(p.max),
        p.progressText || "",
        p.duration === undefined ? "1300" : String(p.duration),
        p.audioSink
      )
      return true
    } catch (e) {
      return false
    }
  }

  function close() {
    opened = false
    hideTimer.stop()
  }

  Timer {
    id: hideTimer
    interval: root.duration
    onTriggered: root.opened = false
  }

  ShellIpc {
    target: "osd"
    function show(payloadJson: string): string {
      return root.open(payloadJson) ? "ok" : "invalid payload: " + payloadJson
    }
    function close(): string { root.close(); return "ok" }
    function state(): string { return root.opened ? "open" : "closed" }
    function ping(): string { return "ok" }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchy-osd"
    mask: Region {}

    GlassPill {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: root.bottomClearance

      icon: root.icon
      message: root.message
      value: root.value
      maxValue: root.maxValue
      hasProgress: root.hasProgress
      isMuted: root.isMuted
      mediaOsd: root.mediaOsd
      animateBar: root.opened

      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1.0 : 0.95

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 180 : 120)
          easing.type: Easing.OutCubic
        }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(root.opened ? 180 : 120)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }
    }
  }
}
