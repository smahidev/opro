import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ControlCenterModel.js" as Model

BarWidget {
  id: root
  moduleName: "opro.control-center"

  property bool popupOpen: false
  property bool nightLightOn: false
  property bool nightLightScheduled: false
  property int nightLightStartHour: 20
  property int nightLightEndHour: 7
  property int nightLightTemp: 4000
  property bool stayAwakeOn: false

  readonly property string configDir: {
    var envDir = Quickshell.env("OPRO_CONFIG_DIR")
    if (envDir && envDir.length > 0) return envDir
    var cfg = Quickshell.env("XDG_CONFIG_HOME")
    if (cfg && cfg.length > 0) return cfg + "/opro"
    return (Quickshell.env("HOME") || "") + "/.config/opro"
  }

  FileView {
    id: nightLightScheduleFile
    path: root.configDir + "/opro-nightlight.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var obj = JSON.parse(String(text() || "{}") || "{}")
        root.nightLightScheduled = !!obj.scheduled
        if (typeof obj.startHour === "number") root.nightLightStartHour = obj.startHour
        if (typeof obj.endHour === "number") root.nightLightEndHour = obj.endHour
        if (typeof obj.temperature === "number") root.nightLightTemp = obj.temperature
      } catch (e) {
      }
    }
  }
  property bool dndOn: false
  property int notificationCount: 0
  property string liveNotificationsJson: "[]"
  property string historyNotificationsJson: "[]"
  property real volumeLevel: 0.65
  property bool audioMuted: false
  property real brightnessLevel: 0.80
  property string activeProfile: "balanced"

  readonly property string notificationStateDir: {
    var stateDir = Quickshell.env("OPRO_STATE_DIR")
    if (stateDir && stateDir.length > 0) return stateDir + "/notifications"
    var stateHome = Quickshell.env("XDG_STATE_HOME")
    if (stateHome && stateHome.length > 0) return stateHome + "/opro/notifications"
    return (Quickshell.env("HOME") || "") + "/.local/state/opro/notifications"
  }

  FileView {
    id: notificationLiveFile
    path: root.notificationStateDir + "/live.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.liveNotificationsJson = String(text() || "[]")
      root.updateNotificationCount()
    }
    onLoadFailed: {
      root.liveNotificationsJson = "[]"
      root.updateNotificationCount()
    }
  }

  FileView {
    id: notificationHistoryFile
    path: root.notificationStateDir + "/history.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.historyNotificationsJson = String(text() || "[]")
      root.updateNotificationCount()
    }
    onLoadFailed: {
      root.historyNotificationsJson = "[]"
      root.updateNotificationCount()
    }
  }

  function updateNotificationCount() {
    try {
      var live = JSON.parse(root.liveNotificationsJson || "[]")
      var history = JSON.parse(root.historyNotificationsJson || "[]")
      var seen = ({})
      var count = 0
      var rows = (Array.isArray(live) ? live : []).concat(Array.isArray(history) ? history : [])
      for (var i = 0; i < rows.length; i++) {
        var row = rows[i]
        if (!row || typeof row !== "object") continue
        var key = String(row.key || row.originalId || ("row-" + i))
        if (seen[key]) continue
        seen[key] = true
        count++
      }
      root.notificationCount = count
    } catch (e) { root.notificationCount = 0 }
  }

  // Live radio, VPN & firewall drawer state
  property string expandedDrawer: ""
  property bool wifiEnabled: true
  property string wifiSsid: ""
  property bool btEnabled: false
  property string btDevice: ""
  property bool vpnActive: false
  property string vpnName: ""
  property string vpnUuid: ""
  property string vpnMode: "none"
  property int vpnProfileCount: 0
  property string ufwState: "inactive"

  // Local inline tooltip state for controls inside PopupCard
  property string tipText: ""
  property string tipShortcut: ""
  property var tipTarget: null
  property real tipX: 0
  property real tipY: 0
  property real tipH: 0

  // Optional mock payload used by offscreen verification screenshots
  property var previewMedia: null

  // Live UPower battery properties
  readonly property var batteryDev: UPower.displayDevice
  readonly property bool batteryPresent: !!(batteryDev && batteryDev.isPresent)
  readonly property int batteryPercent: batteryPresent
    ? Math.max(0, Math.min(100, Math.round((batteryDev.percentage || 0) * 100)))
    : 0
  readonly property bool batteryCharging: !!(batteryDev && (
    batteryDev.state === UPowerDeviceState.Charging ||
    batteryDev.state === UPowerDeviceState.PendingCharge
  ))
  readonly property bool batteryFull: !!(batteryDev && batteryDev.state === UPowerDeviceState.FullyCharged)

  readonly property string batteryGlyph: {
    if (batteryCharging) return "\u{F0084}"
    if (batteryFull || batteryPercent >= 95) return "\u{F0079}"
    if (batteryPercent >= 75) return "\u{F0081}"
    if (batteryPercent >= 50) return "\u{F007F}"
    if (batteryPercent >= 25) return "\u{F007C}"
    return "\u{F007A}"
  }

  // Live MPRIS player selection (prefers an actively playing player)
  readonly property var activePlayer: {
    var players = Mpris.players ? Mpris.players.values : []
    if (!players || players.length === 0) return null
    var firstWithTrack = null
    for (var i = 0; i < players.length; i++) {
      var p = players[i]
      if (!p) continue
      if (p.isPlaying) return p
      if (!firstWithTrack && p.trackTitle) firstWithTrack = p
    }
    return firstWithTrack || players[0] || null
  }

  readonly property bool hasMedia: !!(previewMedia || (activePlayer && (activePlayer.trackTitle || activePlayer.isPlaying)))
  readonly property string mediaTitle: previewMedia
    ? String(previewMedia.title || "")
    : (activePlayer ? String(activePlayer.trackTitle || "") : "")
  readonly property string mediaArtist: previewMedia
    ? String(previewMedia.artist || "")
    : (activePlayer ? String(activePlayer.trackArtist || "") : "")
  readonly property string mediaArtUrl: previewMedia
    ? String(previewMedia.artUrl || "")
    : (activePlayer ? String(activePlayer.trackArtUrl || "") : "")
  readonly property bool mediaPlaying: previewMedia
    ? !!previewMedia.isPlaying
    : !!(activePlayer && activePlayer.isPlaying)

  function close() {
    clearInlineTip(null)
    popupOpen = false
  }

  function splitKeys(shortcut) {
    var raw = String(shortcut || "").trim()
    if (!raw) return []
    var parts = raw.split(/\s*\+\s*/)
    var out = []
    for (var i = 0; i < parts.length; i++) {
      var tok = String(parts[i] || "").trim()
      if (tok) out.push(tok)
    }
    return out.slice(0, 4)
  }

  function showInlineTip(target, text, shortcut) {
    var clean = String(text || "").trim()
    if (!target || !clean || !popupOpen) {
      clearInlineTip(target)
      return
    }
    tipTarget = target
    tipText = clean
    tipShortcut = String(shortcut || "").trim()
    var pt = target.mapToItem(popupStage, target.width / 2, 0)
    tipX = pt.x
    tipY = pt.y
    tipH = target.height
    inlineTipTimer.restart()
  }

  function clearInlineTip(target) {
    if (target && tipTarget && target !== tipTarget) return
    inlineTipTimer.stop()
    tipTarget = null
    tipText = ""
    tipShortcut = ""
  }

  Timer {
    id: inlineTipTimer
    interval: 220
    repeat: false
  }

  function runCmd(cmd) {
    if (root.bar) root.bar.run(cmd)
  }

  function openPanel(panelId) {
    popupOpen = false
    runCmd("opro-shell-ipc shell toggle " + Util.shellQuote(panelId))
  }

  function toggleDrawerOverlay() {
    popupOpen = false
    if (!root.bar) return
    if (root.bar.shell && typeof root.bar.shell.toggle === "function"
        && root.bar.shell.toggle("opro.drawer", "{}")) {
      return
    }
    root.bar.run("opro-shell-ipc shell toggle opro.drawer")
  }

  function toggleDrawer(name) {
    expandedDrawer = (expandedDrawer === name) ? "" : name
  }

  function refreshStatus() {
    if (!statusProc.running) statusProc.running = true
  }

  Component.onCompleted: refreshStatus()

  onPopupOpenChanged: {
    if (popupOpen) refreshStatus()
    else {
      expandedDrawer = ""
      clearInlineTip(null)
    }
  }

  Process {
    id: statusProc
    command: [
      "bash", "-c",
      "if [ -x \"$HOME/.local/bin/opro-probe\" ]; then exec \"$HOME/.local/bin/opro-probe\" control-center; " +
      "elif command -v opro-probe >/dev/null 2>&1; then exec opro-probe control-center; fi; " +
      "exec_bin=\"$(command -v opro-exec || printf '%s' \"$HOME/.local/bin/opro-exec\")\"; " +
      "t=\"$(mktemp -d)\"; trap 'rm -rf \"$t\"' EXIT; " +
      "to() { if command -v timeout >/dev/null 2>&1; then timeout 1.5s \"$@\"; else \"$@\"; fi; }; " +
      "(if [ -x \"$exec_bin\" ]; then to \"$exec_bin\" nightlight status 2>/dev/null; fi >\"$t/nl\" || true) & " +
      "(if [ -x \"$exec_bin\" ]; then to \"$exec_bin\" idle status 2>/dev/null; fi >\"$t/sa\" || true) & " +
      "(if [ -x \"$exec_bin\" ]; then to \"$exec_bin\" dnd status 2>/dev/null; elif command -v makoctl >/dev/null 2>&1 && to makoctl mode 2>/dev/null | grep -qx do-not-disturb; then echo on; else echo off; fi >\"$t/dnd\" || true) & " +
      "(to wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null >\"$t/vol\" || true) & " +
      "(if command -v brightnessctl >/dev/null 2>&1; then to brightnessctl -m 2>/dev/null | awk -F, '{gsub(/%/,\"\",$4); print $4; exit}'; fi >\"$t/bri\" || true) & " +
      "(to powerprofilesctl get 2>/dev/null >\"$t/prf\" || true) & " +
      "(to nmcli -t -f WIFI g 2>/dev/null | head -n1 >\"$t/wifie\" || true) & " +
      "(to nmcli -t -f NAME,TYPE,UUID,DEVICE connection show --active 2>/dev/null >\"$t/nma\" || true) & " +
      "(to nmcli -t -f NAME,TYPE,UUID,DEVICE connection show 2>/dev/null >\"$t/nmall\" || true) & " +
      "(to bluetoothctl show 2>/dev/null | awk '/Powered:/{print $2; exit}' >\"$t/bte\" || true) & " +
      "(to bluetoothctl devices Connected 2>/dev/null | head -n1 | cut -d' ' -f3- >\"$t/btd\" || true) & " +
      "(if command -v tailscale >/dev/null 2>&1; then to tailscale status --json 2>/dev/null; fi >\"$t/ts\" || true) & " +
      "wait; " +
      "printf 'nl=%s\\n' \"$(cat \"$t/nl\" 2>/dev/null || echo off)\"; " +
      "printf 'sa=%s\\n' \"$(cat \"$t/sa\" 2>/dev/null || echo allow-idle)\"; " +
      "printf 'dnd=%s\\n' \"$(cat \"$t/dnd\" 2>/dev/null || echo off)\"; " +
      "printf 'vol=%s\\n' \"$(cat \"$t/vol\" 2>/dev/null || echo 'Volume: 0.65')\"; " +
      "printf 'bri=%s\\n' \"$(cat \"$t/bri\" 2>/dev/null || true)\"; " +
      "printf 'prf=%s\\n' \"$(cat \"$t/prf\" 2>/dev/null || true)\"; " +
      "printf 'wifie=%s\\n' \"$(cat \"$t/wifie\" 2>/dev/null || true)\"; " +
      "printf 'wifis=%s\\n' \"$(awk -F: '$2==\"802-11-wireless\"{print $1; exit}' \"$t/nma\" 2>/dev/null || true)\"; " +
      "printf 'bte=%s\\n' \"$(cat \"$t/bte\" 2>/dev/null || true)\"; " +
      "printf 'btd=%s\\n' \"$(cat \"$t/btd\" 2>/dev/null || true)\"; " +
      "printf -- '---VPN---\\n'; cat \"$t/nmall\" 2>/dev/null || true; " +
      "printf -- '---TS---\\n'; cat \"$t/ts\" 2>/dev/null || true; " +
      "printf -- '---UFW---\\n'; " +
      "command -v ufw >/dev/null 2>&1 && echo 'installed=1' || echo 'installed=0'; " +
      "grep -E '^ENABLED=' /etc/ufw/ufw.conf 2>/dev/null || true"
    ]
    stdout: StdioCollector { id: statusOut }
    onExited: {
      var raw = String(statusOut.text || "")
      var vpnParts = raw.split("---VPN---\n")
      var lines = String(vpnParts[0] || "").split("\n")
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim()
        if (line.indexOf("nl=") === 0) {
          var nlRaw = line.slice(3).trim()
          var parsedNl = false
          try {
            var nlObj = JSON.parse(nlRaw)
            if (nlObj && typeof nlObj.enabled === "boolean") {
              root.nightLightOn = nlObj.enabled
              parsedNl = true
            }
          } catch (e) {
          }
          if (!parsedNl) root.nightLightOn = /^(on|active|true)$/i.test(nlRaw)
        } else if (line.indexOf("sa=") === 0) {
          root.stayAwakeOn = /stay|awake|on|disabled/i.test(line.slice(3))
        } else if (line.indexOf("dnd=") === 0) {
          root.dndOn = /^(on|true|yes)$/i.test(line.slice(4).trim())
        } else if (line.indexOf("vol=") === 0) {
          var vLine = line.slice(4)
          root.audioMuted = /MUTED/i.test(vLine)
          var m = vLine.match(/([0-9]*\.?[0-9]+)/)
          if (m) {
            var v = parseFloat(m[1])
            if (!isNaN(v)) root.volumeLevel = Math.max(0, Math.min(1, v))
          }
        } else if (line.indexOf("bri=") === 0) {
          var b = parseInt(line.slice(4), 10)
          if (!isNaN(b) && b >= 0 && b <= 100) root.brightnessLevel = b / 100
        } else if (line.indexOf("prf=") === 0) {
          var p = line.slice(4).trim()
          if (p) root.activeProfile = p
        } else if (line.indexOf("wifie=") === 0) {
          var we = line.slice(6).trim()
          if (we) root.wifiEnabled = /enabled|yes|on/i.test(we)
        } else if (line.indexOf("wifis=") === 0) {
          root.wifiSsid = line.slice(6).trim()
        } else if (line.indexOf("bte=") === 0) {
          var be = line.slice(4).trim()
          if (be) root.btEnabled = /yes|on|true|enabled/i.test(be)
        } else if (line.indexOf("btd=") === 0) {
          root.btDevice = line.slice(4).trim()
        }
      }
      var tsSplit = String(vpnParts[1] || "").split("---TS---\n")
      var ufwSplit = String(tsSplit[1] || "").split("---UFW---\n")
      var nmState = Model.parseNmcliVpnConnections(tsSplit[0] || "")
      var tsState = Model.parseTailscaleStatus(ufwSplit[0] || "")
      var vpnSum = Model.summarizeVpnState(nmState, tsState)
      root.vpnProfileCount = nmState.count
      root.vpnActive = vpnSum.active
      root.vpnName = vpnSum.label
      root.vpnUuid = vpnSum.uuid
      root.vpnMode = vpnSum.mode
      var ufwRaw = ufwSplit[1] || ""
      var ufwInstalled = /(?:^|\n)installed=1(?:\r?\n|$)/.test(ufwRaw)
      root.ufwState = Model.parseUfwConf(ufwRaw, ufwInstalled)
    }
  }

  implicitWidth: root.vertical ? root.barSize : barCluster.implicitWidth
  implicitHeight: root.vertical ? Style.space(66) : barCluster.implicitHeight

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  component QuickTile: Rectangle {
    id: tile
    required property string glyph
    required property string labelText
    property string subText: ""
    property string tipText: ""
    property string shortcutHint: ""
    property bool tileActive: false
    property bool expandable: false
    property bool expanded: false
    signal toggled()

    width: Math.floor(((parent ? parent.width : Style.space(296)) - Style.space(8)) / 2)
    height: Style.space(46)
    activeFocusOnTab: true
    radius: Math.max(Style.space(8), Math.min(Style.cornerRadius, Style.space(12)))
    color: tile.tileActive
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, tileMouse.containsMouse ? 0.30 : 0.22)
      : (tileMouse.containsMouse
          ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06))
    border.width: tile.activeFocus ? 2 : 1
    border.color: tile.activeFocus
      ? Commons.Color.accent
      : (tile.expanded
          ? Commons.Color.accent
          : (tile.tileActive
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.55)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)))
    Accessible.role: Accessible.CheckBox
    Accessible.name: tile.labelText
    Accessible.description: tile.subText || tile.tipText
    Accessible.checkable: true
    Accessible.checked: tile.tileActive
    Accessible.focusable: true
    Keys.onReturnPressed: tile.toggled()
    Keys.onEnterPressed: tile.toggled()
    Keys.onSpacePressed: tile.toggled()

    Behavior on color {
      ColorAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic }
    }
    scale: tileMouse.pressed ? 0.96 : 1.0
    Behavior on scale {
      NumberAnimation { duration: Style.duration(120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Row {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(8)

      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(28)
        height: Style.space(28)
        radius: width / 2
        color: tile.tileActive
          ? Commons.Color.accent
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: tile.glyph
          color: tile.tileActive
            ? (Commons.Color.accent.hslLightness > 0.55 ? "#11131a" : "#ffffff")
            : Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }

      Column {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - Style.space(36) - (tile.expandable ? Style.space(14) : 0)
        spacing: 0

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: tile.labelText
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: tile.tileActive
          elide: Text.ElideRight
        }

        Text {
          visible: tile.subText !== ""
          width: parent.width
          textFormat: Text.PlainText
          text: tile.subText
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
          font.family: Style.font.family
          font.pixelSize: Math.max(9, Style.font.caption - 1)
          elide: Text.ElideRight
        }
      }

      Text {
        visible: tile.expandable
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: tile.expanded ? "\u{F0143}" : "\u{F0140}"
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }

    MouseArea {
      id: tileMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.showInlineTip(tile, tile.tipText || tile.labelText, tile.shortcutHint)
      onExited: root.clearInlineTip(tile)
      onClicked: tile.toggled()
    }
  }

  component MediaButton: Rectangle {
    id: mb
    required property string glyph
    property string tipText: ""
    property bool primary: false
    signal clicked()

    width: primary ? Style.space(30) : Style.space(26)
    height: width
    radius: width / 2
    activeFocusOnTab: true
    color: mb.primary
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, mbMouse.containsMouse ? 0.38 : 0.24)
      : (mbMouse.containsMouse
          ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08))
    border.width: mb.activeFocus ? 2 : (mb.primary ? 1 : 0)
    border.color: mb.activeFocus ? Commons.Color.accent : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
    Accessible.role: Accessible.Button
    Accessible.name: mb.tipText || mb.glyph
    Accessible.focusable: true
    Keys.onReturnPressed: mb.clicked()
    Keys.onEnterPressed: mb.clicked()
    Keys.onSpacePressed: mb.clicked()
    scale: mbMouse.pressed ? 0.90 : 1.0

    Behavior on scale {
      NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: mb.glyph
      color: mb.primary ? Commons.Color.accent : Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: mb.primary ? Style.font.body : Style.font.bodySmall
    }

    MouseArea {
      id: mbMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (mb.tipText) root.showInlineTip(mb, mb.tipText, "")
      onExited: root.clearInlineTip(mb)
      onClicked: mb.clicked()
    }
  }

  component ProSlider: Column {
    id: sliderRoot
    required property string titleText
    required property string glyph
    property real value: 0.5
    property bool muted: false
    property bool showMuteButton: false
    property string actionLabel: ""
    property string actionTip: ""
    property string muteTip: ""
    property string sliderTip: ""
    signal userChanged(real nextValue)
    signal muteToggled()
    signal actionClicked()

    width: parent ? parent.width : Style.space(296)
    spacing: Style.space(4)

    Row {
      width: parent.width
      spacing: Style.space(6)

      Text {
        width: parent.width
          - pctText.implicitWidth
          - (sliderRoot.actionLabel ? actionBtn.width + Style.space(6) : 0)
          - (sliderRoot.showMuteButton ? muteBtn.width + Style.space(12) : Style.space(6))
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: sliderRoot.glyph + "  " + sliderRoot.titleText
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.85)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
        elide: Text.ElideRight
      }

      Rectangle {
        id: actionBtn
        visible: sliderRoot.actionLabel.length > 0
        width: actionLbl.implicitWidth + Style.space(10)
        height: Style.space(18)
        anchors.verticalCenter: parent.verticalCenter
        activeFocusOnTab: true
        radius: Style.space(5)
        color: actionMouse.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.28)
          : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
        border.width: actionBtn.activeFocus ? 2 : 1
        border.color: actionBtn.activeFocus ? Commons.Color.accent : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.35)
        Accessible.role: Accessible.Button
        Accessible.name: sliderRoot.actionLabel
        Accessible.description: sliderRoot.actionTip
        Accessible.focusable: true
        Keys.onReturnPressed: sliderRoot.actionClicked()
        Keys.onEnterPressed: sliderRoot.actionClicked()
        Keys.onSpacePressed: sliderRoot.actionClicked()

        Text {
          id: actionLbl
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: sliderRoot.actionLabel
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        MouseArea {
          id: actionMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: if (sliderRoot.actionTip) root.showInlineTip(actionBtn, sliderRoot.actionTip, "")
          onExited: root.clearInlineTip(actionBtn)
          onClicked: sliderRoot.actionClicked()
        }
      }

      Rectangle {
        id: muteBtn
        visible: sliderRoot.showMuteButton
        width: Style.space(20)
        height: Style.space(18)
        activeFocusOnTab: true
        radius: Style.space(5)
        color: sliderRoot.muted
          ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.25)
          : (muteMouse.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14) : "transparent")
        border.width: muteBtn.activeFocus ? 2 : 0
        border.color: Commons.Color.accent
        Accessible.role: Accessible.CheckBox
        Accessible.name: sliderRoot.muteTip || sliderRoot.titleText
        Accessible.checkable: true
        Accessible.checked: sliderRoot.muted
        Accessible.focusable: true
        Keys.onReturnPressed: sliderRoot.muteToggled()
        Keys.onEnterPressed: sliderRoot.muteToggled()
        Keys.onSpacePressed: sliderRoot.muteToggled()

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: sliderRoot.muted ? "\u{F0581}" : "\u{F057E}"
          color: sliderRoot.muted ? Commons.Color.urgent : Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        MouseArea {
          id: muteMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: if (sliderRoot.muteTip) root.showInlineTip(muteBtn, sliderRoot.muteTip, "")
          onExited: root.clearInlineTip(muteBtn)
          onClicked: sliderRoot.muteToggled()
        }
      }

      Text {
        id: pctText
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: sliderRoot.muted ? strings.t("cc.muted") : Commons.I18n.formatNumber(Math.round(sliderRoot.value * 100), 0) + "%"
        color: sliderRoot.muted
          ? Commons.Color.urgent
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }

    Rectangle {
      id: track
      width: parent.width
      height: Style.space(18)
      activeFocusOnTab: true
      radius: height / 2
      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
      border.width: track.activeFocus ? 2 : 0
      border.color: Commons.Color.accent
      Accessible.role: Accessible.Slider
      Accessible.name: sliderRoot.titleText
      Accessible.description: sliderRoot.muted ? strings.t("cc.muted") : (Math.round(sliderRoot.value * 100) + "%")
      Accessible.focusable: true
      function stepValue(delta) {
        var v = Math.max(0, Math.min(1, sliderRoot.value + delta))
        sliderRoot.value = v
        sliderRoot.userChanged(v)
      }
      Keys.onLeftPressed: stepValue(-0.05)
      Keys.onDownPressed: stepValue(-0.05)
      Keys.onRightPressed: stepValue(0.05)
      Keys.onUpPressed: stepValue(0.05)
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Home) {
          sliderRoot.value = 0
          sliderRoot.userChanged(0)
          event.accepted = true
        } else if (event.key === Qt.Key_End) {
          sliderRoot.value = 1
          sliderRoot.userChanged(1)
          event.accepted = true
        }
      }

      Rectangle {
        width: Math.max(height, parent.width * Math.max(0, Math.min(1, sliderRoot.value)))
        height: parent.height
        radius: height / 2
        color: sliderRoot.muted ? Commons.Color.urgent : Commons.Color.accent
        opacity: sliderRoot.muted ? 0.45 : 1.0
        Behavior on width {
          NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic }
        }
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        function updateFromX(px) {
          var v = Math.max(0, Math.min(1, px / track.width))
          sliderRoot.value = v
          sliderRoot.userChanged(v)
        }
        onEntered: if (sliderRoot.sliderTip) root.showInlineTip(track, sliderRoot.sliderTip, "")
        onExited: root.clearInlineTip(track)
        onPressed: function(mouse) { updateFromX(mouse.x) }
        onPositionChanged: function(mouse) { if (pressed) updateFromX(mouse.x) }
      }
    }
  }

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isMacos: styleMode === "macos"
  readonly property bool isWindows: styleMode === "windows"

  // Preset-aware status cluster + Notification Drawer bell button in the bar.
  Grid {
    id: barCluster
    anchors.centerIn: parent
    columns: root.vertical ? 1 : 2
    spacing: Style.space(5)

    Rectangle {
      id: triggerPill
      implicitWidth: root.vertical ? root.barSize : pillRow.implicitWidth + (root.isMacos ? Style.space(10) : Style.space(16))
      implicitHeight: root.vertical ? Style.space(32) : (root.isWindows ? Style.space(34) : (root.isMacos ? Style.space(24) : Math.max(Style.space(26), root.barSize - Style.space(8))))
      width: implicitWidth
      height: implicitHeight
      radius: root.isWindows ? Style.space(6) : height / 2
      color: {
        if (root.popupOpen) return Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
        if (root.isMacos) return pillMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.12) : "transparent"
        if (root.isWindows) return pillMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14) : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.06)
        return pillMouse.containsMouse
          ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
          : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.08)
      }
      border.width: root.isMacos ? 0 : 1
      border.color: root.popupOpen
        ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, root.isWindows ? 0.10 : 0.13)

      Row {
        id: pillRow
        anchors.centerIn: parent
        spacing: Style.space(6)
        visible: !root.vertical

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.wifiEnabled ? "\u{F05A9}" : "\u{F05AA}"
          color: root.wifiEnabled
            ? (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
            : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.45)
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
        Text {
          visible: root.vpnActive
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "\u{F0582}"
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.audioMuted ? "\u{F0581}" : "\u{F057E}"
          color: root.audioMuted ? Commons.Color.urgent : (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
        Row {
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(2)
          visible: root.batteryPresent

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.batteryGlyph
            color: (!root.batteryCharging && root.batteryPercent <= 15)
              ? Commons.Color.urgent
              : (root.batteryCharging ? Commons.Color.accent : (root.bar ? root.bar.barForeground : Commons.Color.bar.text))
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: Commons.I18n.formatNumber(root.batteryPercent, 0) + "%"
            color: (!root.batteryCharging && root.batteryPercent <= 15)
              ? Commons.Color.urgent
              : (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "\u{F062E}"
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
      }

      Text {
        anchors.centerIn: parent
        visible: root.vertical
        textFormat: Text.PlainText
        text: "\u{F062E}"
        color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      MouseArea {
        id: pillMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: {
          if (root.bar && typeof root.bar.showTooltip === "function") {
            var volTxt = root.audioMuted ? strings.t("cc.muted") : (Commons.I18n.formatNumber(Math.round(root.volumeLevel * 100), 0) + "%")
            var netTxt = root.wifiEnabled ? (root.wifiSsid || strings.t("cc.wifiOn")) : strings.t("cc.wifiOff")
            root.bar.showTooltip(triggerPill, strings.t("cc.tooltipSummary").arg(volTxt).arg(netTxt), "")
          }
        }
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(triggerPill)
        onClicked: root.popupOpen = !root.popupOpen
      }
    }

    // Bell Notification & Widgets Drawer button
    Rectangle {
      id: drawerBtn
      implicitWidth: root.vertical ? root.barSize : (root.isWindows ? Style.space(32) : (root.isMacos ? Style.space(24) : Math.max(Style.space(26), root.barSize - Style.space(8))))
      implicitHeight: root.vertical ? Style.space(28) : (root.isWindows ? Style.space(34) : (root.isMacos ? Style.space(24) : Math.max(Style.space(26), root.barSize - Style.space(8))))
      width: implicitWidth
      height: implicitHeight
      radius: root.isWindows ? Style.space(6) : height / 2
      color: {
        if (root.isMacos) return drawerMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.12) : "transparent"
        if (root.isWindows) return drawerMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14) : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.06)
        return drawerMouse.containsMouse
          ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
          : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.08)
      }
      border.width: root.isMacos ? 0 : 1
      border.color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, root.isWindows ? 0.10 : 0.13)

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.dndOn ? "\u{F009B}" : "\u{F009A}"
        color: root.dndOn ? Commons.Color.accent : (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      Rectangle {
        visible: root.notificationCount > 0 && !root.dndOn
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: -Style.space(1)
        anchors.topMargin: -Style.space(1)
        width: Math.max(Style.space(12), badgeLabel.implicitWidth + Style.space(5))
        height: Style.space(12)
        radius: height / 2
        color: Commons.Color.urgent
        Text {
          id: badgeLabel
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.notificationCount > 99 ? "99+" : String(root.notificationCount)
          color: "white"
          font.family: Style.font.family
          font.pixelSize: Math.max(8, Style.font.caption - 2)
          font.bold: true
        }
      }

      MouseArea {
        id: drawerMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(drawerBtn, strings.t("cc.drawerTooltip"), "Super + N")
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(drawerBtn)
        onClicked: root.toggleDrawerOverlay()
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(324))
    contentHeight: popup.fittedContentHeight(popupStage.implicitHeight)
    onContentHeightChanged: if (open && anchor) Qt.callLater(function() { if (open && anchor) anchor.updateAnchor() })
    onOpenChanged: if (open) Qt.callLater(function() { if (open && anchor) anchor.updateAnchor(); popupStage.forceActiveFocus() })

    Item {
      id: popupStage
      focus: root.popupOpen
      Accessible.role: Accessible.Dialog
      Accessible.name: strings.t("cc.title")
      Keys.onEscapePressed: {
        if (root.expandedDrawer !== "") root.expandedDrawer = ""
        else root.close()
      }
      readonly property real maxStageHeight: popup.availableCardHeight > 0
        ? Math.max(Style.space(220), popup.availableCardHeight - popup.verticalContentInset)
        : contentCol.implicitHeight
      width: parent.width
      implicitHeight: Math.min(contentCol.implicitHeight, maxStageHeight)
      height: implicitHeight

      TextMetrics {
        id: ccTipMetrics
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.weight: Font.Medium
        text: root.tipText
      }

      Rectangle {
        id: ccInlineTip
        readonly property var keys: root.splitKeys(root.tipShortcut)
        readonly property bool shown: root.popupOpen && root.tipText !== "" && !inlineTipTimer.running
        visible: opacity > 0
        opacity: shown ? 1 : 0
        scale: shown ? 1.0 : 0.96
        z: 100
        width: Math.min(popupStage.width - Style.space(8), ccTipRow.implicitWidth + Style.space(18))
        height: Math.max(Style.space(26), ccTipRow.implicitHeight + Style.space(10))
        radius: Style.space(7)
        color: Commons.Color.tooltip.background
        border.width: 1
        border.color: Commons.Color.tooltip.border
        x: Math.max(Style.space(4), Math.min(popupStage.width - width - Style.space(4), Math.round(root.tipX - width / 2)))
        y: root.tipY < height + Style.space(10)
          ? Math.min(popupStage.height - height - Style.space(2), Math.round(root.tipY + root.tipH + Style.space(6)))
          : Math.max(Style.space(2), Math.round(root.tipY - height - Style.space(6)))

        Behavior on opacity {
          NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
        }
        Behavior on scale {
          NumberAnimation { duration: Style.duration(120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }

        Row {
          id: ccTipRow
          anchors.centerIn: parent
          spacing: Style.space(6)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(
              Math.ceil(ccTipMetrics.advanceWidth) + 2,
              popupStage.width - Style.space(30) - (ccInlineKeys.visible ? ccInlineKeys.implicitWidth + Style.space(12) : 0)
            )
            textFormat: Text.PlainText
            text: root.tipText
            color: Commons.Color.tooltip.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.weight: Font.Medium
            elide: Text.ElideRight
          }

          Row {
            id: ccInlineKeys
            visible: ccInlineTip.keys.length > 0
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Repeater {
              model: ccInlineTip.keys
              delegate: Rectangle {
                required property string modelData
                anchors.verticalCenter: parent.verticalCenter
                height: Style.space(17)
                width: Math.max(Style.space(17), ccKbdLbl.implicitWidth + Style.space(8))
                radius: Style.space(4)
                color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
                border.width: 1
                border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)

                Text {
                  id: ccKbdLbl
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData
                  color: Commons.Color.tooltip.text
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  font.bold: true
                }
              }
            }
          }
        }
      }

    Flickable {
      id: popupFlick
      anchors.fill: parent
      clip: true
      contentWidth: width
      contentHeight: contentCol.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      onContentYChanged: root.clearInlineTip(null)

    Column {
      id: contentCol
      width: popupFlick.width
      spacing: Style.space(10)

      // Header with live battery pill badge
      Item {
        width: parent.width
        height: Style.space(26)

        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("cc.title")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Rectangle {
          id: battBadge
          visible: root.batteryPresent
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: battBadgeRow.implicitWidth + Style.space(14)
          height: Style.space(22)
          radius: height / 2
          color: root.batteryCharging
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20)
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
          border.width: 1
          border.color: root.batteryCharging
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

          Row {
            id: battBadgeRow
            anchors.centerIn: parent
            spacing: Style.space(4)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.batteryGlyph
              color: root.batteryCharging
                ? Commons.Color.accent
                : (root.batteryPercent <= 15 ? Commons.Color.urgent : Commons.Color.popups.text)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.batteryCharging
                ? Commons.I18n.formatNumber(root.batteryPercent, 0) + "% \u2022 " + strings.t("cc.batteryCharging")
                : Commons.I18n.formatNumber(root.batteryPercent, 0) + "%"
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            onEntered: root.showInlineTip(battBadge, (root.batteryCharging ? strings.t("cc.batteryChargingTip") : strings.t("cc.batteryTip")).arg(Commons.I18n.formatNumber(root.batteryPercent, 0)), "")
            onExited: root.clearInlineTip(battBadge)
          }
        }
      }

      // Live MPRIS Now Playing card
      Rectangle {
        visible: root.hasMedia
        width: parent.width
        implicitHeight: Style.space(60)
        radius: Math.max(Style.space(8), Math.min(Style.cornerRadius, Style.space(12)))
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

        Row {
          anchors.fill: parent
          anchors.margins: Style.space(9)
          spacing: Style.space(10)

          // Album art with fallback music glyph
          Rectangle {
            width: Style.space(42)
            height: Style.space(42)
            radius: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
            clip: true

            Text {
              anchors.centerIn: parent
              visible: artImg.status !== Image.Ready
              textFormat: Text.PlainText
              text: "\u{F075A}"
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.title
            }

            Image {
              id: artImg
              anchors.fill: parent
              source: root.mediaArtUrl
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              smooth: true
              visible: source !== "" && status === Image.Ready
            }
          }

          // Title / Artist
          Column {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - Style.space(42) - Style.space(96) - Style.space(20)
            spacing: Style.space(1)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.mediaTitle || strings.t("cc.title")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.mediaArtist || strings.t("cc.unknownArtist")
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          // Transport buttons
          Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(5)

            MediaButton {
              glyph: "\u{F04AE}"
              tipText: strings.t("cc.prevTrackTip")
              onClicked: {
                if (root.activePlayer && typeof root.activePlayer.previous === "function") {
                  root.activePlayer.previous()
                }
              }
            }

            MediaButton {
              primary: true
              glyph: root.mediaPlaying ? "\u{F03E4}" : "\u{F040A}"
              tipText: root.mediaPlaying ? strings.t("cc.pauseTip") : strings.t("cc.playTip")
              onClicked: {
                if (root.activePlayer && typeof root.activePlayer.togglePlaying === "function") {
                  root.activePlayer.togglePlaying()
                } else if (root.previewMedia) {
                  var copy = Object.assign({}, root.previewMedia)
                  copy.isPlaying = !copy.isPlaying
                  root.previewMedia = copy
                }
              }
            }

            MediaButton {
              glyph: "\u{F04AD}"
              tipText: strings.t("cc.nextTrackTip")
              onClicked: {
                if (root.activePlayer && typeof root.activePlayer.next === "function") {
                  root.activePlayer.next()
                }
              }
            }
          }
        }
      }

      // 2x4 Quick Toggle Tile Grid
      Grid {
        width: parent.width
        columns: 2
        spacing: Style.space(8)

        QuickTile {
          glyph: root.wifiEnabled ? "\u{F05A9}" : "\u{F05AA}"
          labelText: strings.t("cc.wifi")
          subText: root.wifiEnabled ? (root.wifiSsid || strings.t("cc.wifiOn")) : strings.t("cc.wifiOff")
          tipText: strings.t("cc.wifiTip")
          tileActive: root.wifiEnabled
          expandable: true
          expanded: root.expandedDrawer === "wifi"
          onToggled: root.toggleDrawer("wifi")
        }

        QuickTile {
          glyph: root.btEnabled ? "\u{F00AF}" : "\u{F00B2}"
          labelText: strings.t("cc.bluetooth")
          subText: root.btEnabled ? (root.btDevice || strings.t("cc.btOn")) : strings.t("cc.btOff")
          tipText: strings.t("cc.btTip")
          tileActive: root.btEnabled
          expandable: true
          expanded: root.expandedDrawer === "bluetooth"
          onToggled: root.toggleDrawer("bluetooth")
        }

        QuickTile {
          glyph: "\u{F0582}"
          labelText: strings.t("cc.vpn")
          subText: root.vpnActive
            ? (root.vpnName || strings.t("cc.vpnOn"))
            : (root.vpnMode !== "none" ? strings.t("cc.vpnOff") : strings.t("cc.vpnNone"))
          tipText: strings.t("cc.vpnTip")
          tileActive: root.vpnActive
          expandable: true
          expanded: root.expandedDrawer === "vpn"
          onToggled: root.toggleDrawer("vpn")
        }

        QuickTile {
          glyph: "\u{F0498}"
          labelText: strings.t("cc.firewall")
          subText: root.ufwState === "active"
            ? strings.t("cc.ufwOn")
            : (root.ufwState === "missing" ? strings.t("cc.ufwMissing") : strings.t("cc.ufwOff"))
          tipText: strings.t("cc.firewallTip")
          tileActive: root.ufwState === "active"
          onToggled: {
            root.close()
            root.runCmd("opro-network --firewall")
          }
        }

        QuickTile {
          readonly property string nlRange: (root.nightLightStartHour < 10 ? "0" : "") + root.nightLightStartHour + ":00–"
            + (root.nightLightEndHour < 10 ? "0" : "") + root.nightLightEndHour + ":00"
          glyph: "\u{F050E}"
          labelText: strings.t("cc.nightLight")
          subText: root.nightLightScheduled ? nlRange : ""
          tipText: root.nightLightScheduled
            ? strings.t("cc.nightLightScheduledTip").replace("%1", nlRange)
            : strings.t("cc.nightLightTip")
          tileActive: root.nightLightOn
          onToggled: {
            root.nightLightOn = !root.nightLightOn
            root.runCmd("opro-exec nightlight toggle")
          }
        }

        QuickTile {
          glyph: "\u{F009B}"
          labelText: strings.t("cc.dnd")
          tipText: strings.t("cc.dndTip")
          tileActive: root.dndOn
          onToggled: {
            root.dndOn = !root.dndOn
            root.runCmd("opro-exec dnd toggle")
          }
        }

        QuickTile {
          glyph: "\uef59"
          labelText: strings.t("cc.stayAwake")
          tipText: strings.t("cc.stayAwakeTip")
          tileActive: root.stayAwakeOn
          onToggled: {
            root.stayAwakeOn = !root.stayAwakeOn
            root.runCmd("opro-exec idle toggle")
          }
        }

        QuickTile {
          glyph: "\u{F0570}"
          labelText: strings.t("cc.layout")
          tipText: strings.t("cc.layoutTip")
          shortcutHint: "Super + Alt + L"
          tileActive: false
          onToggled: root.runCmd("opro-exec layout-toggle")
        }
      }

      // Inline expandable Wi-Fi / Bluetooth / VPN Quick Drawer
      Rectangle {
        id: drawerCard
        readonly property bool isWifi: root.expandedDrawer === "wifi"
        readonly property bool isBt: root.expandedDrawer === "bluetooth"
        readonly property bool isVpn: root.expandedDrawer === "vpn"
        visible: isWifi || isBt || isVpn
        width: parent.width
        implicitHeight: visible ? drawerCol.implicitHeight + Style.space(18) : 0
        opacity: visible ? 1 : 0
        radius: Math.max(Style.space(8), Math.min(Style.cornerRadius, Style.space(12)))
        color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.08)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.30)
        clip: true

        Behavior on opacity {
          NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic }
        }

        Column {
          id: drawerCol
          anchors.fill: parent
          anchors.margins: Style.space(9)
          spacing: Style.space(8)

          Item {
            width: parent.width
            height: Style.space(24)

            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - toggleRadioBtn.width - Style.space(8)
              textFormat: Text.PlainText
              text: {
                if (drawerCard.isWifi)
                  return "\u{F05A9}  " + (root.wifiEnabled ? (root.wifiSsid || strings.t("cc.wifiNotConnected")) : strings.t("cc.wifiOffLabel"))
                if (drawerCard.isVpn)
                  return "\u{F0582}  " + (root.vpnActive ? (root.vpnName || strings.t("cc.vpnOn")) : (root.vpnName ? strings.t("cc.vpnReady").replace("%1", root.vpnName) : strings.t("cc.vpnNotConfigured")))
                return "\u{F00AF}  " + (root.btEnabled ? (root.btDevice || strings.t("cc.btReady")) : strings.t("cc.btOffLabel"))
              }
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
              elide: Text.ElideRight
            }

            Rectangle {
              id: toggleRadioBtn
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              activeFocusOnTab: true
              width: toggleRadioLbl.implicitWidth + Style.space(16)
              height: Style.space(22)
              radius: height / 2
              border.width: toggleRadioBtn.activeFocus ? 2 : 0
              border.color: Commons.Color.popups.text
              Accessible.role: Accessible.Button
              Accessible.name: toggleRadioLbl.text
              Accessible.focusable: true
              Keys.onReturnPressed: toggleRadioMouse.clicked(null)
              Keys.onEnterPressed: toggleRadioMouse.clicked(null)
              Keys.onSpacePressed: toggleRadioMouse.clicked(null)
              color: (drawerCard.isWifi ? root.wifiEnabled : (drawerCard.isVpn ? root.vpnActive : root.btEnabled))
                ? Commons.Color.accent
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

              Text {
                id: toggleRadioLbl
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: drawerCard.isVpn
                  ? (root.vpnMode === "none" ? strings.t("cc.vpnSetup") : (root.vpnActive ? strings.t("cc.vpnDisconnect") : strings.t("cc.vpnConnect")))
                  : ((drawerCard.isWifi ? root.wifiEnabled : root.btEnabled) ? strings.t("cc.turnOff") : strings.t("cc.turnOn"))
                color: (drawerCard.isWifi ? root.wifiEnabled : (drawerCard.isVpn ? root.vpnActive : root.btEnabled))
                  ? (Commons.Color.accent.hslLightness > 0.55 ? "#11131a" : "#ffffff")
                  : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              MouseArea {
                id: toggleRadioMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.showInlineTip(toggleRadioBtn, toggleRadioLbl.text, "")
                onExited: root.clearInlineTip(toggleRadioBtn)
                onClicked: {
                  if (drawerCard.isWifi) {
                    var nextWifi = !root.wifiEnabled
                    root.wifiEnabled = nextWifi
                    if (!nextWifi) root.wifiSsid = ""
                    root.runCmd("nmcli radio wifi " + (nextWifi ? "on" : "off"))
                  } else if (drawerCard.isVpn) {
                    if (root.vpnMode === "nm" && Model.isValidVpnUuid(root.vpnUuid)) {
                      var nextVpn = !root.vpnActive
                      root.vpnActive = nextVpn
                      root.runCmd("nmcli connection " + (nextVpn ? "up" : "down") + " uuid " + Util.shellQuote(root.vpnUuid))
                    } else if (root.vpnMode === "tailscale") {
                      var nextTs = !root.vpnActive
                      root.vpnActive = nextTs
                      root.runCmd("pkexec tailscale " + (nextTs ? "up" : "down"))
                    } else {
                      root.close()
                      root.runCmd("opro-network --vpn")
                    }
                  } else {
                    var nextBt = !root.btEnabled
                    root.btEnabled = nextBt
                    if (!nextBt) root.btDevice = ""
                    root.runCmd("bluetoothctl power " + (nextBt ? "on" : "off"))
                  }
                }
              }
            }
          }

          Rectangle {
            id: fullPanelBtn
            width: parent.width
            height: Style.space(26)
            activeFocusOnTab: true
            radius: Style.space(6)
            border.width: fullPanelBtn.activeFocus ? 2 : 0
            border.color: Commons.Color.accent
            Accessible.role: Accessible.Button
            Accessible.name: strings.t("cc.openFullPanel")
            Accessible.description: strings.t("cc.openFullPanelTip")
            Accessible.focusable: true
            Keys.onReturnPressed: fullPanelMouse.clicked(null)
            Keys.onEnterPressed: fullPanelMouse.clicked(null)
            Keys.onSpacePressed: fullPanelMouse.clicked(null)
            color: fullPanelMouse.containsMouse
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: strings.t("cc.openFullPanel") + " \u2192"
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            MouseArea {
              id: fullPanelMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.showInlineTip(fullPanelBtn, strings.t("cc.openFullPanelTip"), "")
              onExited: root.clearInlineTip(fullPanelBtn)
              onClicked: {
                if (drawerCard.isWifi) {
                  root.close()
                  root.runCmd("opro-network --wifi")
                } else if (drawerCard.isVpn) {
                  root.close()
                  root.runCmd("opro-network --vpn")
                } else {
                  root.close()
                  root.runCmd("opro-devices --bluetooth")
                }
              }
            }
          }
        }
      }

      // Sliders card
      Rectangle {
        width: parent.width
        implicitHeight: sliderCol.implicitHeight + Style.space(18)
        radius: Math.max(Style.space(8), Math.min(Style.cornerRadius, Style.space(12)))
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

        Column {
          id: sliderCol
          anchors.fill: parent
          anchors.margins: Style.space(10)
          spacing: Style.space(10)

          ProSlider {
            titleText: strings.t("cc.volume")
            glyph: root.audioMuted ? "\u{F0581}" : "\u{F057E}"
            value: root.volumeLevel
            muted: root.audioMuted
            showMuteButton: true
            actionLabel: strings.t("cc.mixer")
            actionTip: strings.t("cc.mixerTip")
            muteTip: strings.t("cc.muteTip")
            sliderTip: strings.t("cc.volumeSliderTip")
            onActionClicked: {
              root.close()
              root.runCmd("opro-audio")
            }
            onMuteToggled: {
              root.audioMuted = !root.audioMuted
              root.runCmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle")
            }
            onUserChanged: function(v) {
              root.audioMuted = false
              var pct = Math.round(v * 100)
              root.runCmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ " + String(pct) + "%")
            }
          }

          ProSlider {
            titleText: strings.t("cc.brightness")
            glyph: "\u{F00DF}"
            value: root.brightnessLevel
            sliderTip: strings.t("cc.brightnessSliderTip")
            onUserChanged: function(v) {
              var pct = Math.max(5, Math.round(v * 100))
              root.runCmd("brightnessctl set " + String(pct) + "%")
            }
          }
        }
      }

      // Power profile selector
      Column {
        width: parent.width
        spacing: Style.space(4)

        Text {
          textFormat: Text.PlainText
          text: strings.t("cc.powerProfile")
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        Row {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: [
              { id: "power-saver", label: strings.t("cc.powerSaver") },
              { id: "balanced", label: strings.t("cc.balanced") },
              { id: "performance", label: strings.t("cc.performance") }
            ]

            delegate: Rectangle {
              id: profBtn
              required property var modelData
              readonly property bool selected: root.activeProfile === modelData.id
              activeFocusOnTab: true
              width: Math.floor((contentCol.width - Style.space(12)) / 3)
              height: Style.space(28)
              radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
              border.width: profBtn.activeFocus ? 2 : 0
              border.color: profBtn.selected ? Commons.Color.popups.text : Commons.Color.accent
              Accessible.role: Accessible.RadioButton
              Accessible.name: profBtn.modelData.label
              Accessible.checkable: true
              Accessible.checked: profBtn.selected
              Accessible.focusable: true
              Keys.onReturnPressed: {
                root.activeProfile = profBtn.modelData.id
                root.runCmd("powerprofilesctl set " + Util.shellQuote(profBtn.modelData.id))
              }
              Keys.onEnterPressed: {
                root.activeProfile = profBtn.modelData.id
                root.runCmd("powerprofilesctl set " + Util.shellQuote(profBtn.modelData.id))
              }
              Keys.onSpacePressed: {
                root.activeProfile = profBtn.modelData.id
                root.runCmd("powerprofilesctl set " + Util.shellQuote(profBtn.modelData.id))
              }
              color: selected
                ? Commons.Color.accent
                : (profMouse.containsMouse
                    ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08))

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: profBtn.modelData.label
                color: profBtn.selected
                  ? (Commons.Color.accent.hslLightness > 0.55 ? "#11131a" : "#ffffff")
                  : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: profBtn.selected
              }

              MouseArea {
                id: profMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.showInlineTip(profBtn, strings.t("cc.powerProfileTip").arg(profBtn.modelData.label), "")
                onExited: root.clearInlineTip(profBtn)
                onClicked: {
                  root.activeProfile = profBtn.modelData.id
                  root.runCmd("powerprofilesctl set " + Util.shellQuote(profBtn.modelData.id))
                }
              }
            }
          }
        }
      }

      // Footer quick actions
      Row {
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: [
            { icon: "\ue615", label: strings.t("cc.settings"), tip: strings.t("cc.settingsTip"), sc: root.isMacos ? "Super + ," : "Super + I", cmd: "opro-settings", panel: "" },
            { icon: "\u{F0100}", label: strings.t("cc.screenshot"), tip: strings.t("cc.screenshotTip"), sc: "Shift + Print", cmd: "opro-exec capture region", panel: "" },
            { icon: "\uf023", label: strings.t("cc.lock"), tip: strings.t("cc.lockTip"), sc: "Super + L", cmd: "opro-exec lock", panel: "" },
            { icon: "\u{F0425}", label: strings.t("cc.power"), tip: strings.t("cc.powerTip"), sc: "Super + Esc", cmd: "", panel: "opro.power" }
          ]

          delegate: Rectangle {
            id: footBtn
            required property var modelData
            activeFocusOnTab: true
            width: Math.floor((contentCol.width - Style.space(18)) / 4)
            height: Style.space(30)
            radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
            border.width: footBtn.activeFocus ? 2 : 0
            border.color: Commons.Color.accent
            Accessible.role: Accessible.Button
            Accessible.name: footBtn.modelData.label
            Accessible.description: footBtn.modelData.tip
            Accessible.focusable: true
            Keys.onReturnPressed: footMouse.clicked(null)
            Keys.onEnterPressed: footMouse.clicked(null)
            Keys.onSpacePressed: footMouse.clicked(null)
            color: footMouse.containsMouse
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: footBtn.modelData.icon + " " + footBtn.modelData.label
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            MouseArea {
              id: footMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.showInlineTip(footBtn, footBtn.modelData.tip, footBtn.modelData.sc)
              onExited: root.clearInlineTip(footBtn)
              onClicked: {
                if (footBtn.modelData.panel) root.openPanel(footBtn.modelData.panel)
                else {
                  root.popupOpen = false
                  root.runCmd(footBtn.modelData.cmd)
                }
              }
            }
          }
        }
      }
    }
    }
    }
  }
}
