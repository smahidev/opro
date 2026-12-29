import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SnapModel.js" as Model

Item {
  id: root

  property bool opened: false
  property var shell: null
  property var manifest: null

  property string barPosition: "top"
  property int barReservePx: 46
  property int outerGapPx: 14

  property string targetAddress: ""
  property string targetAppName: ""
  property string targetWindowTitle: ""

  readonly property string configDir: {
    var envDir = Quickshell.env("OPRO_CONFIG_DIR")
    if (envDir && envDir.length > 0) return envDir
    var cfg = Quickshell.env("XDG_CONFIG_HOME")
    if (cfg && cfg.length > 0) return cfg + "/omarchy"
    return (Quickshell.env("HOME") || "") + "/.config/omarchy"
  }

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  FileView {
    id: shellConfigFile
    path: root.configDir + "/shell.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var parsed = JSON.parse(String(text() || "{}") || "{}")
        if (parsed && parsed.bar) {
          var pos = String(parsed.bar.position || "top").toLowerCase().trim()
          if (pos === "top" || pos === "bottom" || pos === "left" || pos === "right" || pos === "hidden") {
            root.barPosition = pos
          }
          if (typeof parsed.bar.height === "number" && isFinite(parsed.bar.height) && parsed.bar.height >= 24) {
            root.barReservePx = Math.round(parsed.bar.height) + 8
          }
        }
      } catch (e) {
      }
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
        if (f && typeof f.snapOuterGap === "number" && isFinite(f.snapOuterGap)) {
          root.outerGapPx = Math.max(4, Math.min(36, Math.round(f.snapOuterGap)))
        }
      } catch (e) {
      }
    }
  }

  function captureTargetWindow() {
    var active = Hyprland.activeToplevel
    var picked = null
    if (active && String(active.title || "").trim() !== "") {
      picked = active
    } else {
      var list = Hyprland.toplevels && Hyprland.toplevels.values ? Hyprland.toplevels.values : []
      for (var i = 0; i < list.length; i++) {
        var tl = list[i]
        if (tl && tl.wayland && tl.wayland.activated) { picked = tl; break }
      }
      if (!picked && list.length > 0) picked = list[0]
    }
    if (picked) {
      root.targetAddress = Model.sanitizeAddress(picked.address)
      root.targetAppName = String((picked.wayland && picked.wayland.appId) || picked.appId || "")
      root.targetWindowTitle = String(picked.title || "")
    } else {
      root.targetAddress = ""
      root.targetAppName = ""
      root.targetWindowTitle = ""
    }
  }

  function open(payloadJson) {
    captureTargetWindow()
    snapCard.resetSelection()
    root.opened = true
    Qt.callLater(function() { snapCard.focusCard() })
  }

  function close() {
    root.opened = false
  }

  function toggle() {
    if (root.opened) close()
    else open("{}")
  }

  function snapToZone(zoneObj) {
    var addr = Model.sanitizeAddress(root.targetAddress)
    if (!addr || !zoneObj) {
      close()
      return
    }
    var mon = Hyprland.focusedMonitor
    var monX = mon && typeof mon.x === "number" ? mon.x : 0
    var monY = mon && typeof mon.y === "number" ? mon.y : 0
    var monW = mon && typeof mon.width === "number" && mon.width > 0 ? mon.width : 1920
    var monH = mon && typeof mon.height === "number" && mon.height > 0 ? mon.height : 1080
    var scale = mon && typeof mon.scale === "number" && mon.scale > 0 ? mon.scale : 1.0
    var logicalW = Math.round(monW / scale)
    var logicalH = Math.round(monH / scale)

    var rect = Model.computePixelRect(
      zoneObj,
      monX,
      monY,
      logicalW,
      logicalH,
      root.outerGapPx,
      root.barPosition,
      root.barReservePx
    )
    var luaScript = Model.buildLuaBatch(addr, zoneObj, rect)
    if (luaScript) Hyprland.dispatch(luaScript)
    close()
  }

  ShellIpc {
    target: "snap"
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
    WlrLayershell.namespace: "omarchy-snap"

    // Scrim click dismisses HUD
    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0.03, 0.05, 0.10, 0.44)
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

    SnapCard {
      id: snapCard
      anchors.centerIn: parent
      barPosition: root.barPosition
      targetAppName: root.targetAppName
      targetWindowTitle: root.targetWindowTitle
      hasTargetWindow: root.targetAddress !== ""

      titleText: strings.t("sn.title")
      noWindowText: strings.t("sn.noWindow")
      hintDigitsText: strings.t("sn.hintDigits")
      hintArrowsText: strings.t("sn.hintArrows")
      hintEnterText: strings.t("sn.hintEnter")
      hintEscText: strings.t("sn.hintEsc")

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

      onZoneActivated: function(_lay, zone) { root.snapToZone(zone) }
      onCloseRequested: root.close()
    }
  }
}
