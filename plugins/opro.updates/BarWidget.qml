import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "UpdatesModel.js" as Model

BarWidget {
  id: root
  moduleName: "opro.updates"

  property bool popupOpen: false
  property bool loading: false
  property string previewJson: ""
  property string actionNotice: ""
  property string updateOutput: ""
  property string authError: ""
  property real lastRefreshMs: 0
  property bool authPrompt: false
  property bool shellRestartNeeded: false
  property bool rebootRequired: false
  property var updateData: Model.parsePayload("")
  property var progressData: Model.parseProgressPayload("")
  readonly property bool isUpdating: Boolean(progressData && progressData.running)
  readonly property string mergedUpdateLabel: strings.t("up.updateSystemAll")

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isMacos: styleMode === "macos"
  readonly property bool isWindows: styleMode === "windows"

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string helperBin: homeDir ? (homeDir + "/.local/bin/opro-updates") : "opro-updates"

  readonly property var summary: Model.buildBarSummary(updateData, {
    oproShort: strings.t("up.oproShort"),
    tipUpToDate: strings.t("up.tipUpToDate"),
    tipError: strings.t("up.tipError")
  })

  readonly property color okColor: "#2ee6a6"
  readonly property color warnColor: "#f59e0b"

  readonly property int fontSubtitle: Math.round((Style.font && Style.font.subtitle) ? Style.font.subtitle : 14)
  readonly property int fontBodySmall: Math.round((Style.font && Style.font.bodySmall) ? Style.font.bodySmall : 12)
  readonly property int fontCaption: Math.round((Style.font && Style.font.caption) ? Style.font.caption : 11)
  readonly property int fontMicro: Math.max(9, fontCaption - 1)
  readonly property int fontTiny: Math.max(8, fontCaption - 2)

  function fmtInt(n) {
    var num = Math.round(Number(n || 0))
    return isNaN(num) ? "0" : String(num)
  }

  function close() {
    if (authPrompt) return
    popupOpen = false
  }

  function applyRawPayload(rawText) {
    root.updateData = Model.parsePayload(String(rawText || ""))
    root.lastRefreshMs = Date.now()
  }

  function refreshUpdates(force) {
    if (root.previewJson && root.previewJson.length > 0) return
    if (checkProc.running) return
    var now = Date.now()
    if (!force && root.lastRefreshMs > 0 && (now - root.lastRefreshMs) < 900000) return
    root.loading = true
    checkProc.forceRefresh = !!force
    checkProc.running = true
  }

  function runUpdateAction(flag) {
    if (flag !== "--run-all") return
    if (updateProc.running) return
    root.authPrompt = false
    root.authError = ""
    authInput.text = ""
    root.shellRestartNeeded = false
    root.rebootRequired = false
    root.actionNotice = ""
    root.updateOutput = ""
    root.progressData = Model.parseProgressPayload({
      running: true,
      phase: "prepare",
      percent: 6,
      label: strings.t("up.starting")
    })
    root.popupOpen = true
    updateProc.running = true
  }

  function handleUpdateOutput(rawLine) {
    var line = String(rawLine || "").trim()
    if (line.indexOf("@@OPRO_PROGRESS ") === 0) {
      var progress = line.match(/^@@OPRO_PROGRESS\s+(\d{1,3})\s+(\S+)\s+(.+)$/)
      if (progress) {
        root.progressData = Model.parseProgressPayload({
          running: true,
          percent: Number(progress[1]),
          phase: progress[2],
          label: progress[3]
        })
      }
    } else if (line === "@@OPRO_AUTH_PROMPT Administrator password required") {
      root.authPrompt = true
      root.authError = ""
      root.popupOpen = true
      Qt.callLater(function() { authInput.forceActiveFocus() })
    } else if (line.indexOf("@@OPRO_AUTH_RETRY ") === 0) {
      root.authPrompt = true
      root.authError = strings.t("up.authRetry")
      root.popupOpen = true
      Qt.callLater(function() { authInput.forceActiveFocus() })
    } else if (line === "@@OPRO_SHELL_RESTART_NEEDED") {
      root.shellRestartNeeded = true
    } else if (line === "@@OPRO_REBOOT_REQUIRED") {
      root.rebootRequired = true
    } else if (line.length > 0) {
      var lines = root.updateOutput.length > 0 ? root.updateOutput.split("\n") : []
      lines.push(line.slice(0, 160))
      while (lines.length > 3) lines.shift()
      root.updateOutput = lines.join("\n")
    }
  }

  function submitUpdatePassword() {
    if (!authPrompt || !updateProc.running) return
    var password = authInput.text
    authInput.text = ""
    root.authPrompt = false
    root.authError = ""
    updateProc.write(password + "\n")
  }

  function cancelUpdateAuthentication() {
    if (!authPrompt || !updateProc.running) return
    authInput.text = ""
    root.authPrompt = false
    updateProc.write("@@OPRO_AUTH_CANCEL\n")
  }

  function finishUpdate(exitCode) {
    root.authPrompt = false
    authInput.text = ""
    if (exitCode === 126) {
      root.progressData = Model.parseProgressPayload({
        running: false,
        phase: "error",
        percent: 100,
        label: strings.t("up.cancelled"),
        exitCode: exitCode
      })
      root.actionNotice = strings.t("up.cancelled")
    } else if (exitCode === 0) {
      root.progressData = Model.parseProgressPayload({
        running: false,
        phase: "done",
        percent: 100,
        label: strings.t("up.complete"),
        exitCode: 0
      })
      root.actionNotice = root.rebootRequired ? strings.t("up.rebootRequired") : strings.t("up.complete")
      if (root.shellRestartNeeded) {
        restartShellProc.running = true
        return
      }
    } else {
      root.progressData = Model.parseProgressPayload({
        running: false,
        phase: "error",
        percent: 100,
        label: strings.t("up.failed"),
        exitCode: exitCode,
        error: strings.t("up.failed")
      })
      root.actionNotice = strings.t("up.failed") + (root.updateOutput.length > 0 ? "\n" + root.updateOutput : "")
    }
    noticeTimer.restart()
    root.refreshUpdates(true)
  }

  Process {
    id: updateProc
    command: [
      "bash", "-c",
      "BIN=\"\"; for c in " + Util.shellQuote(root.helperBin) + " /usr/bin/opro-updates; do [ -x \"$c\" ] && BIN=\"$c\" && break; done; "
      + "[ -z \"$BIN\" ] && command -v opro-updates >/dev/null 2>&1 && BIN=\"$(command -v opro-updates)\"; "
      + "[ -n \"$BIN\" ] && exec \"$BIN\" --run-all --gui-stream"
    ]
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function(data) { root.handleUpdateOutput(data) }
    }
    onExited: function(exitCode) { root.finishUpdate(exitCode) }
  }

  Process {
    id: restartShellProc
    command: [
      "bash", "-c",
      "BIN=\"\"; for c in " + Util.shellQuote(root.homeDir + "/.local/bin/opro-shell") + " /usr/bin/opro-shell; do [ -x \"$c\" ] && BIN=\"$c\" && break; done; "
      + "[ -n \"$BIN\" ] || exit 0; "
      + "if command -v setsid >/dev/null 2>&1; then setsid -f sh -c 'sleep 0.25; exec \"$1\" restart' _ \"$BIN\" </dev/null >/dev/null 2>&1; "
      + "else nohup \"$BIN\" restart --detached </dev/null >/dev/null 2>&1 & fi"
    ]
  }

  function openStoreUpdates() {
    if (root.isUpdating || root.authPrompt) return
    var storeLocal = root.homeDir ? (root.homeDir + "/.local/bin/opro-store") : "opro-store"
    var cmd = "BIN=\"\"; for c in " + Util.shellQuote(storeLocal) + " /usr/bin/opro-store; do [ -x \"$c\" ] && BIN=\"$c\" && break; done; "
      + "[ -z \"$BIN\" ] && command -v opro-store >/dev/null 2>&1 && BIN=\"$(command -v opro-store)\"; "
      + "[ -n \"$BIN\" ] && exec \"$BIN\" --updates"
    if (root.bar && typeof root.bar.run === "function") {
      root.bar.run(cmd)
    }
    root.popupOpen = false
  }

  function systemBreakdownText() {
    var s = root.updateData.system || {}
    var parts = []
    if (s.repoCount > 0) parts.push(strings.t("up.srcRepo").arg(root.fmtInt(s.repoCount)))
    if (s.aurCount > 0) parts.push(strings.t("up.srcAur").arg(root.fmtInt(s.aurCount)))
    if (s.flatpakCount > 0) parts.push(strings.t("up.srcFlatpak").arg(root.fmtInt(s.flatpakCount)))
    if (s.snapCount > 0) parts.push(strings.t("up.srcSnap").arg(root.fmtInt(s.snapCount)))
    return parts.join(" · ")
  }

  onPreviewJsonChanged: {
    if (previewJson && previewJson.length > 0) {
      applyRawPayload(previewJson)
    }
  }

  onPopupOpenChanged: {
    if (popupOpen) {
      refreshUpdates(false)
      if (!progressProc.running && !(root.previewJson && root.previewJson.length > 0))
        progressProc.running = true
    } else {
      noticeTimer.stop()
      actionNotice = ""
    }
  }

  Component.onCompleted: {
    if (root.previewJson && root.previewJson.length > 0) {
      applyRawPayload(root.previewJson)
    }
  }

  Timer {
    id: startupTimer
    interval: 4000
    running: !(root.previewJson && root.previewJson.length > 0)
    repeat: false
    onTriggered: root.refreshUpdates(false)
  }

  Timer {
    id: pollTimer
    interval: 21600000
    running: !(root.previewJson && root.previewJson.length > 0)
    repeat: true
    onTriggered: root.refreshUpdates(true)
  }

  Timer {
    id: noticeTimer
    interval: 4500
    repeat: false
    onTriggered: root.actionNotice = ""
  }

  Timer {
    id: progressTimer
    interval: 1500
    repeat: true
    running: root.isUpdating && !(root.previewJson && root.previewJson.length > 0)
    onTriggered: {
      if (!progressProc.running)
        progressProc.running = true
    }
  }

  Process {
    id: progressProc
    command: [
      "bash", "-c",
      "BIN=\"\"; for c in " + Util.shellQuote(root.helperBin) + " /usr/bin/opro-updates; do [ -x \"$c\" ] && BIN=\"$c\" && break; done; "
      + "[ -z \"$BIN\" ] && command -v opro-updates >/dev/null 2>&1 && BIN=\"$(command -v opro-updates)\"; "
      + "[ -n \"$BIN\" ] && exec \"$BIN\" --progress-json"
    ]
    stdout: StdioCollector { id: progOut }
    onExited: {
      var raw = String(progOut.text || "").trim()
      if (raw.length === 0) return
      var wasRunning = root.isUpdating
      root.progressData = Model.parseProgressPayload(raw)
      if (wasRunning && !root.isUpdating) {
        root.refreshUpdates(true)
      }
    }
  }

  Process {
    id: checkProc
    property bool forceRefresh: false
    command: [
      "bash", "-c",
      "BIN=\"\"; for c in " + Util.shellQuote(root.helperBin) + " /usr/bin/opro-updates; do [ -x \"$c\" ] && BIN=\"$c\" && break; done; "
      + "[ -z \"$BIN\" ] && command -v opro-updates >/dev/null 2>&1 && BIN=\"$(command -v opro-updates)\"; "
      + "[ -n \"$BIN\" ] && exec \"$BIN\" --json" + (checkProc.forceRefresh ? " --refresh" : "")
    ]
    stdout: StdioCollector { id: checkOut }
    onExited: {
      root.loading = false
      var raw = String(checkOut.text || "").trim()
      if (raw.length > 0) {
        root.applyRawPayload(raw)
      }
    }
  }

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  implicitWidth: root.vertical ? (root.barSize || Style.space(32)) : triggerPill.implicitWidth
  implicitHeight: root.vertical ? Style.space(34) : triggerPill.implicitHeight

  Rectangle {
    id: triggerPill
    anchors.centerIn: parent
    readonly property bool hasPending: root.summary.hasUpdates || root.isUpdating
    implicitWidth: root.vertical
      ? (root.barSize || Style.space(30))
      : (hasPending ? pillRow.implicitWidth + (root.isMacos ? Style.space(12) : Style.space(14)) : Math.max(Style.space(26), (root.barSize || Style.space(34)) - Style.space(8)))
    implicitHeight: root.vertical
      ? Style.space(30)
      : (root.isWindows ? Style.space(34) : (root.isMacos ? Style.space(24) : Math.max(Style.space(26), (root.barSize || Style.space(34)) - Style.space(8))))
    width: implicitWidth
    height: implicitHeight
    radius: root.isWindows ? Style.space(6) : height / 2
    color: {
      if (root.popupOpen) return Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
      if (hasPending) {
        return pillMouse.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.28)
          : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
      }
      if (root.isMacos) return pillMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.12) : "transparent"
      return pillMouse.containsMouse
        ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.12)
        : "transparent"
    }
    border.width: root.isMacos ? 0 : (hasPending || root.popupOpen ? 1 : 0)
    border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.48)

    Row {
      id: pillRow
      anchors.centerIn: parent
      spacing: Style.space(5)
      visible: !root.vertical

      Rectangle {
        visible: triggerPill.hasPending
        width: Style.space(6)
        height: Style.space(6)
        radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        color: root.summary.oproAvailable ? Commons.Color.accent : root.okColor
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "\u{F06B0}"
        color: triggerPill.hasPending
          ? Commons.Color.accent
          : (root.summary.kind === "error"
            ? root.warnColor
            : Qt.rgba((root.bar ? root.bar.barForeground : Commons.Color.bar.text).r, (root.bar ? root.bar.barForeground : Commons.Color.bar.text).g, (root.bar ? root.bar.barForeground : Commons.Color.bar.text).b, 0.70))
        font.family: Style.font.family
        font.pixelSize: root.fontBodySmall
      }

      Text {
        visible: triggerPill.hasPending && root.summary.label.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.isUpdating
          ? strings.t("up.updatingPct").arg(root.fmtInt(root.progressData.percent))
          : root.summary.label
        color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
        font.family: Style.font.family
        font.pixelSize: root.fontCaption
        font.weight: Font.DemiBold
      }
    }

    Text {
      anchors.centerIn: parent
      visible: root.vertical
      textFormat: Text.PlainText
      text: "\u{F06B0}"
      color: triggerPill.hasPending
        ? Commons.Color.accent
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.70)
      font.family: Style.font.family
      font.pixelSize: root.fontBodySmall
    }

    MouseArea {
      id: pillMouse
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: {
        if (root.bar && typeof root.bar.showTooltip === "function") {
          root.bar.showTooltip(triggerPill, root.summary.tooltipText, "")
        }
      }
      onExited: {
        if (root.bar && typeof root.bar.hideTooltip === "function") {
          root.bar.hideTooltip(triggerPill)
        }
      }
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) {
          root.refreshUpdates(true)
        } else {
          if (root.authPrompt) return
          root.popupOpen = !root.popupOpen
        }
      }
    }
  }

  component ActionBtn: Rectangle {
    id: btn
    required property string labelText
    property string glyph: ""
    property bool primary: false
    property real btnHeight: Style.space(26)
    signal clicked()

    implicitWidth: btnRow.implicitWidth + Style.space(16)
    implicitHeight: btnHeight
    width: implicitWidth
    height: implicitHeight
    radius: Style.space(6)
    color: btn.primary
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, btnMouse.containsMouse ? 0.36 : 0.24)
      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, btnMouse.containsMouse ? 0.14 : 0.08)
    border.width: 1
    border.color: btn.primary
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.50)
      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
    scale: btnMouse.pressed ? 0.96 : 1.0

    Behavior on scale {
      NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Row {
      id: btnRow
      anchors.centerIn: parent
      spacing: Style.space(5)

      Text {
        visible: btn.glyph.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: btn.glyph
        color: btn.primary ? Commons.Color.accent : Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: root.fontCaption
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: btn.labelText
        color: btn.primary ? Commons.Color.accent : Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: root.fontCaption
        font.weight: btn.primary ? Font.DemiBold : Font.Medium
      }
    }

    MouseArea {
      id: btnMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: btn.clicked()
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    wantsKeyboard: root.authPrompt
    contentWidth: popup.fittedContentWidth(Style.space(380))
    contentHeight: popup.fittedContentHeight(contentCol.implicitHeight)
    onContentHeightChanged: if (open && anchor && typeof anchor.updateAnchor === "function") Qt.callLater(function() { if (open && anchor) anchor.updateAnchor() })
    onOpenChanged: if (open && anchor && typeof anchor.updateAnchor === "function") Qt.callLater(function() { if (open && anchor) anchor.updateAnchor() })

    Column {
      id: contentCol
      width: parent.width
      spacing: Style.space(10)

      // Header
      Item {
        width: parent.width
        height: Style.space(28)

        Row {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(7)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{F06B0}"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: root.fontSubtitle
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.t("up.title")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: root.fontSubtitle
            font.bold: true
          }

          Rectangle {
            visible: root.updateData.packageManager && root.updateData.packageManager !== "unknown"
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: pmBadgeText.implicitWidth + Style.space(12)
            height: Style.space(18)
            radius: height / 2
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
            border.width: 1
            border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

            Text {
              id: pmBadgeText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.updateData.packageManager
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.78)
              font.family: Style.font.family
              font.pixelSize: root.fontMicro
              font.weight: Font.Medium
            }
          }
        }

        ActionBtn {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          btnHeight: Style.space(24)
          glyph: "\u{F0450}"
          labelText: root.loading ? strings.t("up.checking") : strings.t("up.refresh")
          onClicked: root.refreshUpdates(true)
        }
      }

      // Notice banner
      Rectangle {
        visible: root.actionNotice.length > 0
        width: parent.width
        implicitHeight: noticeLbl.implicitHeight + Style.space(12)
        height: implicitHeight
        radius: Style.space(7)
        color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.14)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.36)

        Text {
          id: noticeLbl
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(10)
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: root.actionNotice
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: root.fontCaption
        }
      }

      // Unified one-click update banner
      Rectangle {
        width: parent.width
        implicitHeight: updateAllCol.implicitHeight + Style.space(16)
        height: implicitHeight
        radius: Style.space(10)
        color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, root.summary.hasUpdates || root.isUpdating ? 0.12 : 0.06)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, root.summary.hasUpdates || root.isUpdating ? 0.35 : 0.16)

        Column {
          id: updateAllCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(10)
          spacing: Style.space(7)

          Row {
            width: parent.width
            spacing: Style.space(8)

            Column {
              width: parent.width - updateAllBtn.width - Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.isUpdating
                  ? (root.progressData.label.length > 0 ? root.progressData.label : strings.t("up.starting"))
                  : (root.summary.hasUpdates
                    ? strings.tn("up.pendingTotal", root.summary.totalUpdates).arg(root.fmtInt(root.summary.totalUpdates))
                    : strings.t("up.tipUpToDate"))
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: root.fontBodySmall
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.isUpdating
                  ? (root.fmtInt(root.progressData.percent) + "%")
                  : root.updateData.distroPretty
                color: root.isUpdating
                  ? Commons.Color.accent
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
                font.family: Style.font.family
                font.pixelSize: root.fontMicro
                elide: Text.ElideRight
              }
            }

            ActionBtn {
              id: updateAllBtn
              visible: !root.isUpdating && !root.authPrompt
              anchors.verticalCenter: parent.verticalCenter
              primary: true
              glyph: "\u{F06B0}"
              labelText: root.mergedUpdateLabel
              onClicked: root.runUpdateAction("--run-all")
            }
          }

          Rectangle {
            visible: root.isUpdating
            width: parent.width
            height: Style.space(6)
            radius: height / 2
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
            clip: true

            Rectangle {
              height: parent.height
              radius: height / 2
              width: Math.max(Style.space(14), parent.width * Math.max(0, Math.min(1, Number(root.progressData.percent || 0) / 100)))
              color: Commons.Color.accent
              Behavior on width { NumberAnimation { duration: Style.duration(260); easing.type: Easing.OutCubic } }
            }
          }
        }
      }

      Rectangle {
        visible: root.authPrompt
        width: parent.width
        implicitHeight: authCol.implicitHeight + Style.space(18)
        height: implicitHeight
        radius: Style.space(9)
        color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.10)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.34)

        Column {
          id: authCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(9)
          spacing: Style.space(6)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.authError.length > 0 ? root.authError : strings.t("up.authPrompt")
            color: root.authError.length > 0 ? root.warnColor : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: root.fontCaption
            wrapMode: Text.WordWrap
          }

          Rectangle {
            width: parent.width
            height: Style.space(34)
            radius: Style.space(6)
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
            border.width: 1
            border.color: authInput.activeFocus ? Commons.Color.accent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)

            TextInput {
              id: authInput
              anchors.fill: parent
              anchors.leftMargin: Style.space(9)
              anchors.rightMargin: Style.space(9)
              verticalAlignment: TextInput.AlignVCenter
              echoMode: TextInput.Password
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: root.fontBodySmall
              clip: true
              selectByMouse: false
              activeFocusOnTab: true
              Keys.onReturnPressed: root.submitUpdatePassword()
            }
          }

          Row {
            spacing: Style.space(6)

            ActionBtn {
              btnHeight: Style.space(24)
              primary: true
              labelText: strings.t("up.submit")
              onClicked: root.submitUpdatePassword()
            }

            ActionBtn {
              btnHeight: Style.space(24)
              labelText: strings.t("up.cancel")
              onClicked: root.cancelUpdateAuthentication()
            }
          }
        }
      }

      Text {
        visible: root.isUpdating && root.updateOutput.length > 0
        width: parent.width
        textFormat: Text.PlainText
        text: root.updateOutput
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.62)
        font.family: Style.font.family
        font.pixelSize: root.fontMicro
        maximumLineCount: 3
        wrapMode: Text.Wrap
        elide: Text.ElideRight
      }

      // Opro Suite Card
      Rectangle {
        width: parent.width
        implicitHeight: oproCol.implicitHeight + Style.space(18)
        height: implicitHeight
        radius: Style.space(10)
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
        border.width: 1
        border.color: root.updateData.opro.updateAvailable
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.36)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

        Column {
          id: oproCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(9)
          spacing: Style.space(6)

          Item {
            width: parent.width
            height: Style.space(20)

            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: strings.t("up.oproTitle")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: root.fontBodySmall
              font.bold: true
            }

            Rectangle {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              implicitWidth: oproPillTxt.implicitWidth + Style.space(12)
              height: Style.space(18)
              radius: height / 2
              color: root.updateData.opro.updateAvailable
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
                : Qt.rgba(root.okColor.r, root.okColor.g, root.okColor.b, 0.18)

              Text {
                id: oproPillTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.updateData.opro.updateAvailable
                  ? strings.t("up.versionAvailable").arg(root.updateData.opro.latestVersion)
                  : strings.t("up.upToDate")
                color: root.updateData.opro.updateAvailable ? Commons.Color.accent : root.okColor
                font.family: Style.font.family
                font.pixelSize: root.fontMicro
                font.weight: Font.DemiBold
              }
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.updateData.opro.currentVersion.length > 0
              ? strings.t("up.installedVersion").arg(root.updateData.opro.currentVersion)
              : strings.t("up.oproChecking")
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.68)
            font.family: Style.font.family
            font.pixelSize: root.fontMicro
          }

          Text {
            visible: root.updateData.opro.updateAvailable && root.updateData.opro.releaseNotes.length > 0
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: root.updateData.opro.releaseNotes
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.85)
            font.family: Style.font.family
            font.pixelSize: root.fontMicro
          }
        }
      }

      // System Packages Card
      Rectangle {
        width: parent.width
        implicitHeight: sysCol.implicitHeight + Style.space(18)
        height: implicitHeight
        radius: Style.space(10)
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
        border.width: 1
        border.color: root.updateData.system.count > 0
          ? Qt.rgba(root.okColor.r, root.okColor.g, root.okColor.b, 0.30)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

        Column {
          id: sysCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(9)
          spacing: Style.space(6)

          Item {
            width: parent.width
            height: Style.space(20)

            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: strings.t("up.systemTitle")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: root.fontBodySmall
              font.bold: true
            }

            Rectangle {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              implicitWidth: sysPillTxt.implicitWidth + Style.space(12)
              height: Style.space(18)
              radius: height / 2
              color: root.updateData.system.count > 0
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
                : Qt.rgba(root.okColor.r, root.okColor.g, root.okColor.b, 0.18)

              Text {
                id: sysPillTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.updateData.system.count > 0
                  ? strings.t("up.pendingCount").arg(root.fmtInt(root.updateData.system.count))
                  : strings.t("up.upToDate")
                color: root.updateData.system.count > 0 ? Commons.Color.accent : root.okColor
                font.family: Style.font.family
                font.pixelSize: root.fontMicro
                font.weight: Font.DemiBold
              }
            }
          }

          Text {
            readonly property string brk: root.systemBreakdownText()
            width: parent.width
            textFormat: Text.PlainText
            text: brk.length > 0 ? brk : root.updateData.distroPretty
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
            font.family: Style.font.family
            font.pixelSize: root.fontMicro
            elide: Text.ElideRight
          }

          Flickable {
            visible: root.updateData.system.packages && root.updateData.system.packages.length > 0
            width: parent.width
            height: Math.min(pkgCol.implicitHeight, Style.space(180))
            contentWidth: width
            contentHeight: pkgCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
              id: pkgCol
              width: parent.width
              spacing: Style.space(3)

              Repeater {
                model: root.updateData.system.packages || []

                delegate: Rectangle {
                  required property var modelData
                  width: pkgCol.width
                  height: Style.space(22)
                  radius: Style.space(5)
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.045)

                  Row {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(7)
                    anchors.rightMargin: Style.space(7)
                    spacing: Style.space(6)

                    Text {
                      width: Math.max(Style.space(80), parent.width * 0.44)
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: modelData.name
                      color: Commons.Color.popups.text
                      font.family: Style.font.family
                      font.pixelSize: root.fontMicro
                      font.weight: Font.Medium
                      elide: Text.ElideRight
                    }

                    Text {
                      width: Math.max(0, parent.width - Math.max(Style.space(80), parent.width * 0.44) - srcTag.width - Style.space(12))
                      anchors.verticalCenter: parent.verticalCenter
                      horizontalAlignment: Text.AlignRight
                      textFormat: Text.PlainText
                      text: modelData.current && modelData.next
                        ? (modelData.current + " → " + modelData.next)
                        : (modelData.next || "")
                      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
                      font.family: Style.font.family
                      font.pixelSize: root.fontTiny
                      elide: Text.ElideMiddle
                    }

                    Rectangle {
                      id: srcTag
                      anchors.verticalCenter: parent.verticalCenter
                      implicitWidth: srcTagTxt.implicitWidth + Style.space(8)
                      height: Style.space(14)
                      radius: Style.space(3)
                      color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.14)

                      Text {
                        id: srcTagTxt
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: modelData.source
                        color: Commons.Color.accent
                        font.family: Style.font.family
                        font.pixelSize: root.fontTiny
                      }
                    }
                  }
                }
              }
            }
          }

          Row {
            width: parent.width
            spacing: Style.space(6)

            ActionBtn {
              btnHeight: Style.space(24)
              glyph: "\u{F03D6}"
              labelText: strings.t("up.openStore")
              onClicked: root.openStoreUpdates()
            }
          }
        }
      }

      // Footer
      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: strings.t("up.footerHint")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.45)
        font.family: Style.font.family
        font.pixelSize: root.fontMicro
      }
    }
  }
}
