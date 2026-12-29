import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PowerModel.js" as Model

Item {
  id: root

  property bool opened: false
  property var shell: null
  property var manifest: null
  property string uptimeFormatted: "0m"
  property int powerConfirmSeconds: 5

  readonly property string configDir: {
    var envDir = Quickshell.env("OPRO_CONFIG_DIR")
    if (envDir && envDir.length > 0) return envDir
    var cfg = Quickshell.env("XDG_CONFIG_HOME")
    if (cfg && cfg.length > 0) return cfg + "/omarchy"
    return (Quickshell.env("HOME") || "") + "/.config/omarchy"
  }

  readonly property string userLabel: Quickshell.env("USER") || Quickshell.env("LOGNAME") || "user"

  readonly property var batteryDev: UPower.displayDevice
  readonly property bool batteryPresent: !!(batteryDev && batteryDev.isPresent)
  readonly property int batteryPercent: batteryPresent
    ? Math.max(0, Math.min(100, Math.round((batteryDev.percentage || 0) * 100)))
    : 0
  readonly property bool batteryCharging: !!(batteryDev && (
    batteryDev.state === UPowerDeviceState.Charging ||
    batteryDev.state === UPowerDeviceState.PendingCharge
  ))

  FileView {
    id: uptimeFile
    path: "/proc/uptime"
    printErrors: false
    onLoaded: {
      var secs = Model.parseUptimeText(String(text() || "0"))
      root.uptimeFormatted = Model.formatUptime(secs)
    }
  }

  FileView {
    id: featuresFile
    path: root.configDir + "/opro-features.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var f = JSON.parse(String(text() || "{}") || "{}")
        if (f && typeof f.powerConfirmSeconds === "number" && isFinite(f.powerConfirmSeconds)) {
          root.powerConfirmSeconds = Math.max(0, Math.min(15, Math.round(f.powerConfirmSeconds)))
        }
      } catch (e) {
      }
    }
  }

  function open(payloadJson) {
    uptimeFile.reload()
    powerCard.resetState()
    root.opened = true
    Qt.callLater(function() { powerCard.focusCard() })
  }

  function close() {
    powerCard.cancelPending()
    root.opened = false
  }

  function toggle() {
    if (root.opened) close()
    else open("{}")
  }

  function runAction(actionObj) {
    close()
    if (!actionObj || !Array.isArray(actionObj.argv) || actionObj.argv.length === 0) return
    Util.execArgv(actionObj.argv)
  }

  ShellIpc {
    target: "powerhud"
    function toggle(): string { root.toggle(); return "ok" }
    function open(payloadJson: string): string { root.open(payloadJson); return "ok" }
    function close(): string { root.close(); return "ok" }
    function state(): string { return root.opened ? "open" : "closed" }
    function ping(): string { return "ok" }
  }

  OverlayWindow {
    id: overlay
    shown: root.opened
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "omarchy-power"

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0.03, 0.05, 0.10, 0.50)
      opacity: root.opened ? 1 : 0
      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 160 : 110)
          easing.type: Easing.OutCubic
        }
      }

      MouseArea {
        anchors.fill: parent
        onClicked: root.close()
      }
    }

    PowerCard {
      id: powerCard
      anchors.centerIn: parent
      userLabel: root.userLabel
      uptimeFormatted: root.uptimeFormatted
      batteryPresent: root.batteryPresent
      batteryPercent: root.batteryPercent
      batteryCharging: root.batteryCharging
      confirmDurationSeconds: root.powerConfirmSeconds

      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1.0 : 0.96

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 160 : 110)
          easing.type: Easing.OutCubic
        }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(root.opened ? 160 : 110)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      onActionTriggered: function(act) { root.runAction(act) }
      onCloseRequested: root.close()
    }
  }
}
