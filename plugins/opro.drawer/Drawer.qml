import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DrawerModel.js" as Model

Item {
  id: root

  property bool opened: false
  property var shell: null
  property var manifest: null

  property bool dndEnabled: false
  property int cpuPercent: 12
  property int memPercent: 35
  property string memSubText: ""
  property int diskPercent: 30
  property var sparklinePoints: [10, 14, 12, 18, 16, 14, 15]
  property string prevCpuLine: ""
  property string notesText: ""
  property bool notesSavedBadge: false
  property var remindersList: []
  property var notificationItems: []
  property string liveNotifRaw: "[]"
  property string histNotifRaw: "[]"
  property int storeUpdatesCount: 0
  property bool storeHasUpdatesCache: false
  property string backupLastAge: ""
  property int backupArchiveCount: 0
  property int serialPortCount: 0
  property bool vpnActive: false
  property string vpnName: ""
  property string ufwState: "missing"
  property bool audioAvailable: false
  property int audioPercent: 65
  property bool audioMuted: false

  readonly property string stateBaseDir: {
    var envDir = Quickshell.env("OPRO_STATE_DIR")
    if (envDir && envDir.length > 0) return envDir
    var st = Quickshell.env("XDG_STATE_HOME")
    var cfg = Quickshell.env("OPRO_CONFIG_DIR") || ""
    var modeDir = cfg.endsWith("/omarchy") ? "/omarchy" : "/opro"
    if (st && st.length > 0) return st + modeDir
    return (Quickshell.env("HOME") || "") + "/.local/state" + modeDir
  }
  readonly property string notifDir: stateBaseDir + "/notifications"
  readonly property string notesPath: stateBaseDir + "/opro-drawer-notes.txt"

  readonly property var batteryDev: UPower.displayDevice
  readonly property bool batteryPresent: !!(batteryDev && batteryDev.isPresent)
  readonly property int batteryPercent: batteryPresent
    ? Math.max(0, Math.min(100, Math.round((batteryDev.percentage || 0) * 100)))
    : 0
  readonly property bool batteryCharging: !!(batteryDev && (
    batteryDev.state === UPowerDeviceState.Charging ||
    batteryDev.state === UPowerDeviceState.PendingCharge
  ))

  readonly property var activeLocale: Qt.locale(Commons.I18n.formatLocale)
  readonly property date nowDate: new Date()
  readonly property string greetingStr: strings.t(Model.greetingKey(nowDate.getHours()))
  readonly property string dateStr: activeLocale.toString(nowDate, "dddd, MMMM d")

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function rebuildNotifications() {
    root.notificationItems = Model.parseNotificationList(root.liveNotifRaw, root.histNotifRaw, Date.now())
  }

  FileView {
    id: liveNotifFile
    path: root.notifDir + "/live.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.liveNotifRaw = String(text() || "[]")
      root.rebuildNotifications()
    }
  }

  FileView {
    id: histNotifFile
    path: root.notifDir + "/history.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.histNotifRaw = String(text() || "[]")
      root.rebuildNotifications()
    }
  }

  FileView {
    id: quietFile
    path: root.notifDir + "/quiet.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var q = JSON.parse(text() || "{}")
        if (q && typeof q.doNotDisturb === "boolean") root.dndEnabled = q.doNotDisturb
        else if (q && typeof q.dnd === "boolean") root.dndEnabled = q.dnd
      } catch (e) {
      }
    }
  }

  FileView {
    id: notesFile
    path: root.notesPath
    printErrors: false
    onLoaded: root.notesText = String(text() || "")
  }

  Process {
    id: saveNotesProc
    running: false
    onExited: root.notesSavedBadge = true
  }

  Timer {
    id: notesDebounce
    interval: 600
    repeat: false
    onTriggered: {
      saveNotesProc.command = [
        "bash", "-c",
        "mkdir -p \"$1\" && tmp=\"$1/.opro-drawer-notes.tmp\" && printf '%s' \"$2\" > \"$tmp\" && mv \"$tmp\" \"$1/opro-drawer-notes.txt\"",
        "bash", root.stateBaseDir, root.notesText
      ]
      saveNotesProc.running = true
    }
  }

  function applyVitalsOutput(raw, includeSlow) {
    var memSplit = String(raw || "").split("---MEM---\n")
    var cpuLine = (memSplit[0] || "").trim()
    if (cpuLine.indexOf("cpu") === 0) {
      if (root.prevCpuLine) {
        var cpuPct = Model.computeCpuPercent(root.prevCpuLine, cpuLine)
        root.cpuPercent = cpuPct
        root.sparklinePoints = Model.pushSparkline(root.sparklinePoints, cpuPct, 18)
      }
      root.prevCpuLine = cpuLine
    }
    var rest1 = memSplit[1] || ""
    var diskSplit = rest1.split("---DISK---\n")
    if (diskSplit[0]) {
      var mem = Model.parseMeminfo(diskSplit[0])
      if (Number(mem.totalGb) > 0) {
        root.memPercent = mem.percent
        root.memSubText = mem.usedGb + " / " + mem.totalGb + " GB"
      }
    }
    var rest2 = diskSplit[1] || ""
    var remSplit = rest2.split("---REM---\n")
    var diskVal = parseInt(String(remSplit[0] || "").trim(), 10)
    if (!isNaN(diskVal) && diskVal >= 0 && diskVal <= 100) {
      root.diskPercent = diskVal
    }
    var remAndSuite = String(remSplit[1] || "").split("---SUITE---\n")
    if (includeSlow && remAndSuite[0]) {
      try {
        var remJson = JSON.parse(String(remAndSuite[0]).trim() || "{}")
        if (remJson && Array.isArray(remJson.reminders)) {
          root.remindersList = remJson.reminders
        }
      } catch (e) {
      }
    }
    if (remAndSuite[1] !== undefined) {
      if (!includeSlow) {
        var ufwSplitFast = String(remAndSuite[1] || "").split("---UFW---\n")
        var suiteLinesFast = String(ufwSplitFast[0] || "").trim().split(/\r?\n/)
        var bkPartsFast = String(suiteLinesFast[1] || "0 0").trim().split(/\s+/)
        var suiteFast = Model.parseSuiteStatus(suiteLinesFast[0] || "{}", bkPartsFast[0] || 0, bkPartsFast[1] || 0, suiteLinesFast[2] || 0, Date.now())
        root.storeUpdatesCount = suiteFast.updatesCount
        root.storeHasUpdatesCache = suiteFast.hasUpdatesCache
        root.backupLastAge = suiteFast.backupAge
        root.backupArchiveCount = suiteFast.backupCount
        root.serialPortCount = suiteFast.serialCount
        return
      }
      var vpnParts = String(remAndSuite[1] || "").split("---VPN---\n")
      var suiteLines = String(vpnParts[0] || "").trim().split(/\r?\n/)
      var bkParts = String(suiteLines[1] || "0 0").trim().split(/\s+/)
      var suite = Model.parseSuiteStatus(suiteLines[0] || "{}", bkParts[0] || 0, bkParts[1] || 0, suiteLines[2] || 0, Date.now())
      root.storeUpdatesCount = suite.updatesCount
      root.storeHasUpdatesCache = suite.hasUpdatesCache
      root.backupLastAge = suite.backupAge
      root.backupArchiveCount = suite.backupCount
      root.serialPortCount = suite.serialCount

      var tsParts = String(vpnParts[1] || "").split("---TS---\n")
      var ufwParts = String(tsParts[1] || "").split("---UFW---\n")
      var audioParts = String(ufwParts[1] || "").split("---AUDIO---\n")
      var ufwRaw = String(audioParts[0] || "")
      var ufwInstalled = /(?:^|\n)installed=1(?:\r?\n|$)/.test(ufwRaw)
      var sec = Model.parseNetworkSecurityStatus(tsParts[0] || "", ufwParts[0] || "", ufwRaw, ufwInstalled)
      root.vpnActive = sec.vpnActive
      root.vpnName = sec.vpnName
      root.ufwState = sec.ufwState

      var aud = Model.parseAudioVolumeLine(audioParts[1] || "")
      root.audioAvailable = aud.available
      if (aud.available) root.audioPercent = aud.percent
      root.audioMuted = aud.muted
    }
  }

  Process {
    id: fastVitalsProc
    command: [
      "bash", "-c",
      "if [ -x \"$HOME/.local/bin/opro-probe\" ]; then exec \"$HOME/.local/bin/opro-probe\" drawer-vitals --fast-only; " +
      "elif command -v opro-probe >/dev/null 2>&1; then exec opro-probe drawer-vitals --fast-only; fi; " +
      "head -n 1 /proc/stat 2>/dev/null || true; " +
      "echo '---MEM---'; grep -E '^(MemTotal|MemAvailable|MemFree):' /proc/meminfo 2>/dev/null || true; " +
      "echo '---DISK---'; df -P / 2>/dev/null | awk 'NR==2{gsub(/%/,\"\",$5); print $5}' || true; " +
      "echo '---REM---'; echo '{}'; " +
      "echo '---SUITE---'; " +
      "cat \"${OPRO_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/omarchy}/opro-store-status.json\" 2>/dev/null | tr -d '\\n' || echo '{}'; echo; " +
      "stat -c '%Y' \"${XDG_DATA_HOME:-$HOME/.local/share}/opro/backups\"/*.manifest.json 2>/dev/null | sort -rn | awk 'NR==1{m=$1} END{print (m+0)\" \"NR}'; " +
      "ls -1 /dev/ttyUSB* /dev/ttyACM* 2>/dev/null | wc -l; " +
      "echo '---UFW---'; " +
      "command -v ufw >/dev/null 2>&1 && echo 'installed=1' || echo 'installed=0'; " +
      "grep -E '^ENABLED=' /etc/ufw/ufw.conf 2>/dev/null || true"
    ]
    stdout: StdioCollector { id: fastVitalsOut }
    onExited: root.applyVitalsOutput(fastVitalsOut.text, false)
  }

  Process {
    id: vitalsProc
    command: [
      "bash", "-c",
      "if [ -x \"$HOME/.local/bin/opro-probe\" ]; then exec \"$HOME/.local/bin/opro-probe\" drawer-vitals --with-slow; " +
      "elif command -v opro-probe >/dev/null 2>&1; then exec opro-probe drawer-vitals --with-slow; fi; " +
      "t=\"$(mktemp -d)\"; trap 'rm -rf \"$t\"' EXIT; " +
      "to() { if command -v timeout >/dev/null 2>&1; then timeout 1.5s \"$@\"; else \"$@\"; fi; }; " +
      "(if command -v omarchy >/dev/null 2>&1; then to omarchy reminder show --json 2>/dev/null; elif [ -x \"$HOME/.local/bin/opro-exec\" ]; then to \"$HOME/.local/bin/opro-exec\" reminder show --json 2>/dev/null; else echo '{}'; fi >\"$t/rem\" || true) & " +
      "(to nmcli -t -f NAME,TYPE,UUID,DEVICE connection show 2>/dev/null >\"$t/nm\" || true) & " +
      "(if command -v tailscale >/dev/null 2>&1; then to tailscale status --json 2>/dev/null; fi >\"$t/ts\" || true) & " +
      "(to wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null >\"$t/audio\" || true) & " +
      "head -n 1 /proc/stat 2>/dev/null || true; " +
      "echo '---MEM---'; grep -E '^(MemTotal|MemAvailable|MemFree):' /proc/meminfo 2>/dev/null || true; " +
      "echo '---DISK---'; df -P / 2>/dev/null | awk 'NR==2{gsub(/%/,\"\",$5); print $5}' || true; " +
      "wait; " +
      "echo '---REM---'; cat \"$t/rem\" 2>/dev/null || echo '{}'; " +
      "echo '---SUITE---'; " +
      "cat \"${OPRO_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/omarchy}/opro-store-status.json\" 2>/dev/null | tr -d '\\n' || echo '{}'; echo; " +
      "stat -c '%Y' \"${XDG_DATA_HOME:-$HOME/.local/share}/opro/backups\"/*.manifest.json 2>/dev/null | sort -rn | awk 'NR==1{m=$1} END{print (m+0)\" \"NR}'; " +
      "ls -1 /dev/ttyUSB* /dev/ttyACM* 2>/dev/null | wc -l; " +
      "echo '---VPN---'; cat \"$t/nm\" 2>/dev/null || true; " +
      "echo '---TS---'; cat \"$t/ts\" 2>/dev/null || true; " +
      "echo '---UFW---'; " +
      "command -v ufw >/dev/null 2>&1 && echo 'installed=1' || echo 'installed=0'; " +
      "grep -E '^ENABLED=' /etc/ufw/ufw.conf 2>/dev/null || true; " +
      "echo '---AUDIO---'; cat \"$t/audio\" 2>/dev/null || true"
    ]
    stdout: StdioCollector { id: vitalsOut }
    onExited: root.applyVitalsOutput(vitalsOut.text, true)
  }

  function pollNow() {
    if (!fastVitalsProc.running) fastVitalsProc.running = true
    if (!vitalsProc.running) vitalsProc.running = true
  }

  // Fast direct-syscall vitals every 2s while open (<2 ms with opro-probe)
  Timer {
    id: fastVitalsTimer
    interval: 2000
    running: root.opened
    repeat: true
    onTriggered: {
      if (!fastVitalsProc.running) fastVitalsProc.running = true
    }
  }

  // Slow daemon checks (VPN/Tailscale/audio/reminders) only every 10s while open
  Timer {
    id: vitalsTimer
    interval: 10000
    running: root.opened
    repeat: true
    onTriggered: {
      if (!vitalsProc.running) vitalsProc.running = true
    }
  }

  function open(payloadJson) {
    liveNotifFile.reload()
    histNotifFile.reload()
    quietFile.reload()
    root.rebuildNotifications()
    root.pollNow()
    drawerPanel.resetFocus()
    root.opened = true
    Qt.callLater(function() { drawerPanel.focusDrawer() })
  }

  function close() {
    drawerPanel.clearInlineTip(null)
    root.opened = false
  }

  function toggle() {
    if (root.opened) close()
    else open("{}")
  }

  function ping() {
    return "ok"
  }

  ShellIpc {
    target: "drawer"
    function toggle(): string { root.toggle(); return "ok" }
    function open(payloadJson: string): string { root.open(payloadJson); return "ok" }
    function close(): string { root.close(); return "ok" }
    function state(): string { return root.opened ? "open" : "closed" }
    function ping(): string { return "ok" }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "omarchy-drawer"

    // Backdrop scrim
    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.28)
      opacity: root.opened ? 1 : 0
      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 180 : 120)
          easing.type: Easing.OutCubic
        }
      }

      MouseArea {
        anchors.fill: parent
        onClicked: root.close()
      }
    }

    // Right-edge slide-out frosted drawer
    DrawerPanel {
      id: drawerPanel
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.right: parent.right
      anchors.topMargin: Style.space(16)
      anchors.bottomMargin: Style.space(16)
      anchors.rightMargin: Style.space(16)
      width: panelWidth
      maxPanelWidth: Math.max(Style.space(320), panel.width - Style.space(32))

      greetingText: root.greetingStr
      dateText: root.dateStr
      dndEnabled: root.dndEnabled
      cpuPercent: root.cpuPercent
      memPercent: root.memPercent
      memSubText: root.memSubText
      batteryPresent: root.batteryPresent
      batteryPercent: root.batteryPercent
      batteryCharging: root.batteryCharging
      diskPercent: root.diskPercent
      sparklinePoints: root.sparklinePoints
      notesText: root.notesText
      notesSavedBadge: root.notesSavedBadge
      remindersList: root.remindersList
      notificationItems: root.notificationItems

      dndLabel: strings.t("dr.dnd")
      focusLabel: strings.t("dr.focus25")
      vitalsTitle: strings.t("dr.vitalsTitle")
      cpuLabel: strings.t("dr.cpu")
      memoryLabel: strings.t("dr.memory")
      batteryLabel: strings.t("dr.battery")
      diskLabel: strings.t("dr.disk")
      notesTitle: strings.t("dr.notesTitle")
      notesPlaceholder: strings.t("dr.notesPlaceholder")
      notesCopyLabel: strings.t("dr.notesCopy")
      notesClearLabel: strings.t("dr.notesClear")
      notesSavedLabel: strings.t("dr.notesSaved")
      remindersTitle: strings.t("dr.remindersTitle")
      clearAllLabel: strings.t("dr.clearAll")
      clearLabel: strings.t("dr.clear")
      notificationsTitle: strings.t("dr.notificationsTitle")
      emptyTitle: strings.t("dr.emptyNotifsTitle")
      emptySub: strings.t("dr.emptyNotifsSub")

      closeTipText: strings.t("dr.closeTip")
      dndTipText: strings.t("dr.dndTip")
      focusTipText: strings.t("dr.focusTip")
      storeTipText: strings.t("dr.storeTip")
      backupTipText: strings.t("dr.backupTip")
      devicesTipText: strings.t("dr.devicesTip")
      diskTipText: strings.t("dr.diskTip")
      networkTipText: strings.t("dr.networkTip")
      audioTipText: strings.t("dr.audioTip")
      notesCopyTipText: strings.t("dr.notesCopyTip")
      notesClearTipText: strings.t("dr.notesClearTip")
      clearRemindersTipText: strings.t("dr.clearRemindersTip")
      clearNotifsTipText: strings.t("dr.clearNotifsTip")

      storeBadgeText: root.storeHasUpdatesCache
        ? (root.storeUpdatesCount > 0 ? strings.t("dr.suiteUpdates").replace("%1", String(root.storeUpdatesCount)) : strings.t("dr.suiteUpToDate"))
        : strings.t("dr.suiteStore")
      storeHighlight: root.storeUpdatesCount > 0
      backupBadgeText: root.backupLastAge
        ? strings.t("dr.suiteBackupAge").replace("%1", root.backupLastAge)
        : strings.t("dr.suiteBackupNone")
      serialBadgeText: root.serialPortCount > 0
        ? strings.t("dr.suiteSerial").replace("%1", String(root.serialPortCount))
        : strings.t("dr.suiteDevices")
      serialHighlight: root.serialPortCount > 0
      diskBadgeText: strings.t("dr.suiteDisk").replace("%1", String(root.diskPercent))
      diskHighlight: root.diskPercent >= 75 && root.diskPercent < 85
      diskUrgent: root.diskPercent >= 85
      networkBadgeText: root.vpnActive
        ? strings.t("dr.suiteVpn").replace("%1", root.vpnName || "VPN")
        : (root.ufwState === "active"
            ? strings.t("dr.suiteUfwOn")
            : (root.ufwState === "inactive" ? strings.t("dr.suiteUfwOff") : strings.t("dr.suiteNetwork")))
      networkGlyph: root.vpnActive ? "\u{F0582}" : "\u{F0498}"
      networkHighlight: root.vpnActive || root.ufwState === "active"
      networkUrgent: !root.vpnActive && root.ufwState === "inactive"
      audioBadgeText: root.audioMuted
        ? strings.t("dr.suiteMuted")
        : (root.audioAvailable ? strings.t("dr.suiteAudio").replace("%1", String(root.audioPercent)) : strings.t("dr.suiteAudioLabel"))
      audioGlyph: root.audioMuted ? "\u{F0581}" : "\u{F057E}"
      audioUrgent: root.audioMuted

      opacity: root.opened ? 1 : 0
      transform: Translate {
        x: root.opened ? 0 : Style.space(36)
        Behavior on x {
          NumberAnimation {
            duration: Style.duration(root.opened ? 180 : 120)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
        }
      }

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.opened ? 180 : 120)
          easing.type: Easing.OutCubic
        }
      }

      onToggleDndRequested: {
        root.dndEnabled = !root.dndEnabled
        Util.execArgv(["opro-shell-ipc", "notifications", "toggleDnd"])
      }
      onStartFocusRequested: {
        Util.execArgv([
          "bash", "-c",
          "if command -v omarchy >/dev/null 2>&1; then exec omarchy reminder 25 \"$1\"; elif [ -x \"$HOME/.local/bin/opro-exec\" ]; then exec \"$HOME/.local/bin/opro-exec\" reminder 25 \"$1\"; else exec opro-exec reminder 25 \"$1\"; fi",
          "bash", strings.t("dr.focusDoneMsg")
        ])
        root.pollNow()
      }
      onNotesEdited: function(nextText) {
        root.notesSavedBadge = false
        root.notesText = nextText
        notesDebounce.restart()
      }
      onCopyNotesRequested: {
        if (root.notesText.length > 0) {
          Util.execArgv(["wl-copy", "--", root.notesText])
        }
      }
      onClearNotesRequested: {
        root.notesSavedBadge = false
        root.notesText = ""
        notesDebounce.restart()
      }
      onClearRemindersRequested: {
        root.remindersList = []
        Util.execArgv([
          "bash", "-c",
          "if command -v omarchy >/dev/null 2>&1; then exec omarchy reminder clear; elif [ -x \"$HOME/.local/bin/opro-exec\" ]; then exec \"$HOME/.local/bin/opro-exec\" reminder clear; else exec opro-exec reminder clear; fi"
        ])
      }
      onClearNotificationsRequested: {
        Util.execArgv(["opro-shell-ipc", "notifications", "dismissAll"])
      }
      onOpenStoreRequested: {
        root.close()
        Util.execArgv(["opro-store", "--updates"])
      }
      onOpenBackupRequested: {
        root.close()
        Util.execArgv(["opro-backup"])
      }
      onOpenDevicesRequested: {
        root.close()
        Util.execArgv(root.serialPortCount > 0 ? ["opro-devices", "--serial"] : ["opro-devices"])
      }
      onOpenDisksRequested: {
        root.close()
        Util.execArgv(["opro-disks"])
      }
      onOpenNetworkRequested: {
        root.close()
        Util.execArgv(root.vpnActive ? ["opro-network", "--vpn"] : (root.ufwState !== "missing" ? ["opro-network", "--firewall"] : ["opro-network"]))
      }
      onOpenAudioRequested: {
        root.close()
        Util.execArgv(["opro-audio"])
      }
      onCloseRequested: root.close()
    }
  }
}
