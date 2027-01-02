import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "AiQuotaModel.js" as Model

BarWidget {
  id: root
  moduleName: "opro.ai-quota"

  property bool popupOpen: false
  property bool providerPickerOpen: false
  property bool loading: false
  property string filterTab: "installed"
  property string previewJson: ""
  property string actionNotice: ""
  property real lastRefreshMs: 0
  property var quotaData: Model.parsePayload("")
  property string selectedProviderId: ""
  property string pendingSelectionJson: ""
  property string pickerErrorNotice: ""
  property real lastPickerCloseMs: 0
  property real lastPopupCloseMs: 0

  readonly property bool isPrimaryScreen: {
    var window = root.QsWindow ? root.QsWindow.window : null
    var scr = window ? window.screen : null
    var screens = Quickshell.screens || []
    return !scr || screens.length === 0 || scr === screens[0]
  }

  QtObject {
    id: pickerOwner
    function close() {
      if (root.providerPickerOpen) root.lastPickerCloseMs = Date.now()
      root.providerPickerOpen = false
    }
  }

  QtObject {
    id: popupOwner
    function close() {
      if (root.popupOpen) root.lastPopupCloseMs = Date.now()
      root.popupOpen = false
    }
  }

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isMacos: styleMode === "macos"
  readonly property bool isWindows: styleMode === "windows"

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string helperBin: {
    var local = homeDir ? (homeDir + "/.local/bin/opro-ai-quota") : ""
    if (local.length > 0) return local
    return "opro-ai-quota"
  }

  readonly property var summary: Model.buildBarSummary(quotaData, {
    barEmpty: strings.t("aq.barEmpty"),
    barCount: strings.t("aq.barCount")
  }, effectiveProviderId)
  readonly property int installedCount: quotaData.summary ? quotaData.summary.installedCount : 0
  readonly property int totalCount: quotaData.summary ? quotaData.summary.totalCount : 0
  readonly property int availableCount: Math.max(0, totalCount - installedCount)
  readonly property var visibleProviders: Model.filterProviders(quotaData.providers || [], filterTab)
  readonly property var installedProviders: Model.filterProviders(quotaData.providers || [], "installed")
  readonly property string effectiveProviderId: {
    for (var i = 0; i < installedProviders.length; i++) {
      if (installedProviders[i].id === selectedProviderId) return selectedProviderId
    }
    return installedProviders.length > 0 ? installedProviders[0].id : ""
  }
  readonly property real selectorHitWidth: installedProviders.length > 1 && !root.vertical ? Style.space(22) : 0
  readonly property real selectorHitHeight: installedProviders.length > 1 && root.vertical ? Style.space(14) : 0

  readonly property color okColor: "#2ee6a6"
  readonly property color warnColor: "#f59e0b"
  readonly property color critColor: "#ef4444"
  readonly property bool lightBarSurface: Util.luminance(root.bar ? root.bar.barForeground : Commons.Color.bar.text) < 0.5
  readonly property bool lightPopupSurface: Util.luminance(Commons.Color.popups.text) < 0.5

  readonly property int fontSubtitle: Math.round((Style.font && Style.font.subtitle) ? Style.font.subtitle : 14)
  readonly property int fontBody: Math.round((Style.font && Style.font.body) ? Style.font.body : 13)
  readonly property int fontBodySmall: Math.round((Style.font && Style.font.bodySmall) ? Style.font.bodySmall : 12)
  readonly property int fontCaption: Math.round((Style.font && Style.font.caption) ? Style.font.caption : 11)
  readonly property int fontMicro: Math.max(9, fontCaption - 1)
  readonly property int fontTiny: Math.max(8, fontCaption - 2)

  function fmtInt(n) {
    var num = Math.round(Number(n || 0))
    return isNaN(num) ? "0" : String(num)
  }

  function colorForSeverity(sev) {
    if (sev === "critical") return root.critColor
    if (sev === "warn") return root.warnColor
    if (sev === "ok") return root.okColor
    return Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.45)
  }

  function colorForPopupSeverity(sev) {
    if (sev === "critical") return root.critColor
    if (sev === "warn") return root.warnColor
    if (sev === "ok") return root.okColor
    return Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.45)
  }

  function authLabel(authStatus) {
    if (authStatus === "signed_in") return strings.t("aq.signedIn")
    if (authStatus === "api_key") return strings.t("aq.apiKey")
    if (authStatus === "not_signed_in") return strings.t("aq.notSignedIn")
    return strings.t("aq.unknownAuth")
  }

  function windowLabel(win) {
    if (!win) return ""
    var rawLabel = Model.sanitizeText(win.label || "", 36)
    if (rawLabel.length > 0 && rawLabel !== "5h Window" && rawLabel !== "Weekly" && rawLabel !== "Daily") {
      return rawLabel
    }
    if (win.id === "5h") return strings.t("aq.win5h")
    if (win.id === "7d") return strings.t("aq.win7d")
    if (win.id === "daily") return strings.t("aq.winDaily")
    return rawLabel || Model.sanitizeText(win.id || "", 24)
  }

  function activityText(prov) {
    if (!prov) return ""
    var tok = Number(prov.tokensToday || 0)
    var runs = Number(prov.requestsToday || 0)
    if (tok > 0 && runs > 0) {
      return strings.t("aq.todayTokensAndRuns")
        .arg(Model.formatTokens(tok))
        .arg(root.fmtInt(runs))
    }
    if (tok > 0) {
      return strings.t("aq.todayTokens").arg(Model.formatTokens(tok))
    }
    if (runs > 0) {
      return strings.t("aq.todayRuns").arg(root.fmtInt(runs))
    }
    if (prov.authStatus === "not_signed_in") {
      return strings.t("aq.signInForQuota")
    }
    return strings.t("aq.ready")
  }

  function buildTooltipText() {
    if (summary.installedCount === 0) {
      return Model.sanitizeText(strings.t("aq.tooltipIdle"), 140)
    }
    if (summary.tooltipSummary && summary.tooltipSummary.length > 0) {
      return Model.sanitizeText(strings.t("aq.tooltipQuota").arg(summary.tooltipSummary), 160)
    }
    return Model.sanitizeText(strings.t("aq.tooltipCount").arg(root.fmtInt(summary.installedCount)), 140)
  }

  function loadProviderSelection(text) {
    try {
      var config = JSON.parse(String(text || "{}"))
      var id = config && typeof config.provider === "string" ? config.provider : ""
      if (!id && config && Array.isArray(config.providers) && config.providers.length > 0) id = String(config.providers[0] || "")
      root.selectedProviderId = /^[a-z0-9_-]{1,32}$/.test(id) ? id : ""
    } catch (e) {
      root.selectedProviderId = ""
    }
  }

  function reloadProviderSelection() {
    if (!selectionWriteProc.running) providerSelectionFile.reload()
  }

  function chooseProviderForBar(providerId) {
    if (root.previewJson && root.previewJson.length > 0) return
    var id = String(providerId || "")
    if (!/^[a-z0-9_-]{1,32}$/.test(id)) return
    var installed = false
    for (var i = 0; i < root.installedProviders.length; i++) {
      if (root.installedProviders[i].id === id) installed = true
    }
    if (!installed) return
    root.pickerErrorNotice = ""
    root.selectedProviderId = id
    root.pendingSelectionJson = JSON.stringify({ provider: id })
    root.providerPickerOpen = false
    if (!selectionWriteProc.running) {
      selectionWriteProc.writePayload = root.pendingSelectionJson
      selectionWriteProc.running = true
    }
  }

  function close() {
    popupOpen = false
    providerPickerOpen = false
  }

  function applyRawPayload(rawText) {
    var parsed = Model.parsePayload(String(rawText || ""))
    root.quotaData = parsed
    root.lastRefreshMs = Date.now()
    if (root.filterTab === "installed" && parsed.summary.installedCount === 0 && parsed.summary.totalCount > 0) {
      root.filterTab = "available"
    }
  }

  function refreshQuota(force) {
    if (root.previewJson && root.previewJson.length > 0) return
    if (probeProc.running) return
    var now = Date.now()
    if (!force && root.lastRefreshMs > 0 && (now - root.lastRefreshMs) < 15000) return
    root.loading = true
    probeProc.forceRefresh = !!force
    probeProc.running = true
  }

  function runHelperAction(flag, providerId, noticeLabel) {
    var pid = String(providerId || "")
    if (!/^[a-z0-9_-]{1,32}$/.test(pid)) return
    if (noticeLabel) {
      root.actionNotice = noticeLabel
      noticeTimer.restart()
    }
    var cmd = "BIN=\"\"; for c in " + Util.shellQuote(root.helperBin) + " /usr/bin/opro-ai-quota; do [ -x \"$c\" ] && BIN=\"$c\" && break; done; "
      + "[ -z \"$BIN\" ] && command -v opro-ai-quota >/dev/null 2>&1 && BIN=\"$(command -v opro-ai-quota)\"; "
      + "[ -n \"$BIN\" ] && exec \"$BIN\" " + flag + " " + Util.shellQuote(pid)
    if (root.bar && typeof root.bar.run === "function") {
      root.bar.run(cmd)
    }
  }

  onPreviewJsonChanged: {
    if (previewJson && previewJson.length > 0) {
      applyRawPayload(previewJson)
    }
  }

  onPopupOpenChanged: {
    if (popupOpen) {
      refreshQuota(false)
    } else {
      noticeTimer.stop()
      actionNotice = ""
    }
  }

  Component.onCompleted: {
    if (root.previewJson && root.previewJson.length > 0) {
      applyRawPayload(root.previewJson)
    } else {
      refreshQuota(false)
    }
  }

  Timer {
    id: pollTimer
    interval: 180000
    running: root.isPrimaryScreen && !(root.previewJson && root.previewJson.length > 0)
    repeat: true
    onTriggered: root.refreshQuota(false)
  }

  Timer {
    id: noticeTimer
    interval: 4500
    repeat: false
    onTriggered: root.actionNotice = ""
  }

  Process {
    id: probeProc
    property bool forceRefresh: false
    command: [
      "bash", "-c",
      "BIN=\"\"; for c in " + Util.shellQuote(root.helperBin) + " /usr/bin/opro-ai-quota; do [ -x \"$c\" ] && BIN=\"$c\" && break; done; "
      + "[ -z \"$BIN\" ] && command -v opro-ai-quota >/dev/null 2>&1 && BIN=\"$(command -v opro-ai-quota)\"; "
      + "[ -n \"$BIN\" ] && exec \"$BIN\" --json" + (probeProc.forceRefresh ? " --refresh" : "")
    ]
    stdout: StdioCollector { id: probeOut }
    onExited: {
      root.loading = false
      var raw = String(probeOut.text || "").trim()
      if (raw.length > 0) {
        root.applyRawPayload(raw)
      }
    }
  }

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  FileView {
    id: providerSelectionFile
    path: (Quickshell.env("OPRO_CONFIG_DIR") || ((Quickshell.env("XDG_CONFIG_HOME") || ((Quickshell.env("HOME") || "") + "/.config")) + "/opro")) + "/ai-quota-bar.json"
    watchChanges: true
    printErrors: false
    onFileChanged: if (!selectionWriteProc.running) reload()
    onLoaded: if (!selectionWriteProc.running) root.loadProviderSelection(text())
    onLoadFailed: if (!selectionWriteProc.running) root.selectedProviderId = ""
  }

  Process {
    id: selectionWriteProc
    property string writePayload: ""
    command: [
      "python3", "-c",
      "import json,os,sys,tempfile; p=sys.argv[1]; d=os.path.dirname(p) or '.'; os.makedirs(d, exist_ok=True); fd,t=tempfile.mkstemp(dir=d, prefix='.ai-quota-', suffix='.tmp'); \ntry:\n with os.fdopen(fd,'w',encoding='utf-8') as f: json.dump(json.loads(sys.argv[2]),f,indent=2); f.write('\\n')\n os.replace(t,p)\nexcept Exception:\n os.unlink(t) if os.path.exists(t) else None; raise",
      providerSelectionFile.path,
      writePayload
    ]
    stderr: StdioCollector { id: selectionWriteErr }
    onExited: function(exitCode) {
      if (writePayload !== root.pendingSelectionJson) {
        writePayload = root.pendingSelectionJson
        running = true
        return
      }
      if (exitCode !== 0) {
        console.warn("AI quota provider selection could not be saved: " + String(selectionWriteErr.text || "").trim())
        root.pickerErrorNotice = strings.t("aq.selectionSaveFailed")
        root.actionNotice = strings.t("aq.selectionSaveFailed")
        noticeTimer.restart()
        Util.execArgv(["opro-exec", "notify", strings.t("aq.title"), strings.t("aq.selectionSaveFailed")])
      } else {
        root.pickerErrorNotice = ""
        root.broadcast("reloadProviderSelection")
      }
    }
  }

  implicitWidth: root.vertical ? (root.barSize || Style.space(32)) : triggerPill.implicitWidth
  implicitHeight: root.vertical ? (root.selectorHitHeight > 0 ? Style.space(48) : Style.space(38)) : triggerPill.implicitHeight

  Rectangle {
    id: triggerPill
    anchors.centerIn: parent
    implicitWidth: root.vertical ? (root.barSize || Style.space(30)) : pillChromeRow.implicitWidth + (root.isMacos ? Style.space(10) : Style.space(12))
    implicitHeight: root.vertical ? (root.selectorHitHeight > 0 ? Style.space(44) : Style.space(34)) : (root.isWindows ? Style.space(34) : (root.isMacos ? Style.space(24) : Math.max(Style.space(26), (root.barSize || Style.space(34)) - Style.space(8))))
    width: implicitWidth
    height: implicitHeight
    radius: root.isWindows ? Style.space(6) : height / 2
    color: {
      if (root.popupOpen || root.providerPickerOpen) return Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
      if (root.isMacos) return pillMouse.containsMouse || selectorMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.12) : "transparent"
      if (root.isWindows) return pillMouse.containsMouse || selectorMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14) : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.06)
      return pillMouse.containsMouse || selectorMouse.containsMouse
        ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.08)
    }
    border.width: root.isMacos ? 0 : 1
    border.color: root.popupOpen || root.providerPickerOpen
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
      : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, root.isWindows ? 0.10 : 0.13)

    Row {
      id: pillChromeRow
      anchors.centerIn: parent
      spacing: Style.space(4)
      visible: !root.vertical

      Item {
        id: mainPillPart
        width: pillRow.implicitWidth + Style.space(4)
        height: triggerPill.height

        Row {
          id: pillRow
          anchors.centerIn: parent
          spacing: Style.space(5)

          Rectangle {
            visible: root.summary.installedCount > 0
            width: Style.space(6)
            height: Style.space(6)
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            color: root.summary.hasPct ? root.colorForSeverity(root.summary.severity) : Commons.Color.accent
          }

          ProviderLogo {
            visible: root.summary.primaryProviderId.length > 0
            anchors.verticalCenter: parent.verticalCenter
            providerId: root.summary.primaryProviderId
            fallbackGlyph: "\u{F0674}"
            fallbackColor: root.summary.hasPct && root.summary.severity === "critical"
              ? root.critColor
              : (root.summary.hasPct && root.summary.severity === "warn" ? root.warnColor : Commons.Color.accent)
            lightSurface: root.lightBarSurface
            size: Style.space(13)
          }

          Text {
            visible: root.summary.primaryProviderId.length === 0
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{F0674}"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: root.fontBodySmall
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.summary.label
            color: root.summary.hasPct && root.summary.severity === "critical"
              ? root.critColor
              : (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
            font.family: Style.font.family
            font.pixelSize: root.fontCaption
            font.weight: Font.DemiBold
          }
        }

        MouseArea {
          id: pillMouse
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: {
            if (root.bar && typeof root.bar.showTooltip === "function") {
              root.bar.showTooltip(triggerPill, root.buildTooltipText(), "")
            }
          }
          onExited: {
            if (root.bar && typeof root.bar.hideTooltip === "function") {
              root.bar.hideTooltip(triggerPill)
            }
          }
          onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) {
              root.refreshQuota(true)
            } else {
              root.providerPickerOpen = false
              if (!root.popupOpen && (Date.now() - root.lastPopupCloseMs) < 180) return
              root.popupOpen = !root.popupOpen
            }
          }
        }
      }

      Rectangle {
        visible: root.selectorHitWidth > 0
        width: 1
        height: Style.space(12)
        anchors.verticalCenter: parent.verticalCenter
        color: Qt.rgba((root.bar ? root.bar.barForeground : Commons.Color.bar.text).r, (root.bar ? root.bar.barForeground : Commons.Color.bar.text).g, (root.bar ? root.bar.barForeground : Commons.Color.bar.text).b, 0.22)
      }

      Rectangle {
        visible: root.selectorHitWidth > 0
        width: Style.space(18)
        height: Math.max(Style.space(18), triggerPill.height - Style.space(4))
        anchors.verticalCenter: parent.verticalCenter
        radius: Math.min(height / 2, Style.space(6))
        color: selectorMouse.containsMouse || root.providerPickerOpen
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
          : "transparent"

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "\u{F078}"
          color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
          font.family: Style.font.family
          font.pixelSize: root.fontTiny
        }

        MouseArea {
          id: selectorMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: {
            if (root.bar && typeof root.bar.showTooltip === "function") {
              root.bar.showTooltip(triggerPill, strings.t("aq.providerPickerTitle"), "")
            }
          }
          onExited: {
            if (root.bar && typeof root.bar.hideTooltip === "function") {
              root.bar.hideTooltip(triggerPill)
            }
          }
          onClicked: {
            root.popupOpen = false
            if (!root.providerPickerOpen && (Date.now() - root.lastPickerCloseMs) < 180) return
            root.providerPickerOpen = !root.providerPickerOpen
            if (root.providerPickerOpen && typeof providerPicker.anchor.updateAnchor === "function") {
              Qt.callLater(function() { if (root.providerPickerOpen) providerPicker.anchor.updateAnchor() })
            }
          }
        }
      }
    }

    Column {
      id: verticalPillCol
      anchors.centerIn: parent
      spacing: Style.space(2)
      visible: root.vertical

      Item {
        width: triggerPill.width
        height: Style.space(26)

        ProviderLogo {
          anchors.centerIn: parent
          visible: root.summary.primaryProviderId.length > 0
          providerId: root.summary.primaryProviderId
          fallbackGlyph: "\u{F0674}"
          fallbackColor: root.summary.hasPct && root.summary.severity === "critical" ? root.critColor : Commons.Color.accent
          lightSurface: root.lightBarSurface
          size: Style.space(15)
        }

        Text {
          anchors.centerIn: parent
          visible: root.summary.primaryProviderId.length === 0
          textFormat: Text.PlainText
          text: "\u{F0674}"
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: root.fontBody
        }

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) {
              root.refreshQuota(true)
            } else {
              root.providerPickerOpen = false
              if (!root.popupOpen && (Date.now() - root.lastPopupCloseMs) < 180) return
              root.popupOpen = !root.popupOpen
            }
          }
        }
      }

      Item {
        visible: root.selectorHitHeight > 0
        width: triggerPill.width
        height: root.selectorHitHeight

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "\u{F078}"
          color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
          font.family: Style.font.family
          font.pixelSize: root.fontTiny
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            root.popupOpen = false
            if (!root.providerPickerOpen && (Date.now() - root.lastPickerCloseMs) < 180) return
            root.providerPickerOpen = !root.providerPickerOpen
            if (root.providerPickerOpen && typeof providerPicker.anchor.updateAnchor === "function") {
              Qt.callLater(function() { if (root.providerPickerOpen) providerPicker.anchor.updateAnchor() })
            }
          }
        }
      }
    }
  }

  component ProviderLogo: Item {
    id: logo
    property string providerId: ""
    property string fallbackGlyph: "\u{F0674}"
    property color fallbackColor: Commons.Color.popups.text
    property bool lightSurface: false
    property real size: Style.space(18)

    readonly property var candidates: Model.logoCandidatesFor(logo.providerId, logo.lightSurface)
    property int candidateIndex: 0
    onProviderIdChanged: candidateIndex = 0
    onLightSurfaceChanged: candidateIndex = 0

    width: logo.size
    height: logo.size
    implicitWidth: logo.size
    implicitHeight: logo.size

    Image {
      id: logoImg
      anchors.fill: parent
      source: logo.candidateIndex < logo.candidates.length ? Qt.resolvedUrl(logo.candidates[logo.candidateIndex]) : ""
      sourceSize.width: Math.max(16, Math.ceil(logo.size * 2))
      sourceSize.height: Math.max(16, Math.ceil(logo.size * 2))
      fillMode: Image.PreserveAspectFit
      smooth: true
      mipmap: true
      visible: status === Image.Ready
      onStatusChanged: {
        if (status === Image.Error && logo.candidateIndex < logo.candidates.length) {
          logo.candidateIndex += 1
        }
      }
    }

    Text {
      anchors.centerIn: parent
      visible: logoImg.status !== Image.Ready
      textFormat: Text.PlainText
      text: logo.fallbackGlyph
      color: logo.fallbackColor
      font.family: Style.font.family
      font.pixelSize: Math.max(10, Math.round(logo.size * 0.78))
    }
  }

  component SmallActionBtn: Rectangle {
    id: btn
    required property string labelText
    property string glyph: ""
    property bool primary: false
    property real btnHeight: Style.space(24)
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
      spacing: Style.space(4)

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
    id: providerPicker
    anchorItem: root
    bar: root.bar
    owner: pickerOwner
    open: root.providerPickerOpen
    contentWidth: providerPicker.fittedContentWidth(Style.space(224))
    contentHeight: providerPicker.fittedContentHeight(providerPickerStage.implicitHeight)
    onContentHeightChanged: if (open && anchor && typeof anchor.updateAnchor === "function") Qt.callLater(function() { if (open && anchor) anchor.updateAnchor() })
    onOpenChanged: if (open && anchor && typeof anchor.updateAnchor === "function") Qt.callLater(function() { if (open && anchor) anchor.updateAnchor() })

    Item {
      id: providerPickerStage
      readonly property real maxStageH: (providerPicker.availableCardHeight !== undefined && providerPicker.availableCardHeight > 0)
        ? Math.max(Style.space(120), providerPicker.availableCardHeight - (providerPicker.verticalContentInset || 0))
        : Style.space(320)
      width: parent.width
      implicitHeight: Math.min(providerPickerColumn.implicitHeight, maxStageH)
      height: implicitHeight

      Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: providerPickerColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: providerPickerColumn
          width: parent.width
          spacing: Style.space(5)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("aq.providerPickerTitle")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: root.fontCaption
            font.weight: Font.DemiBold
          }

          Text {
            visible: root.pickerErrorNotice.length > 0
            width: parent.width
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: root.pickerErrorNotice
            color: root.critColor
            font.family: Style.font.family
            font.pixelSize: root.fontMicro
          }

          Repeater {
            model: root.installedProviders

            delegate: Rectangle {
              required property var modelData
              readonly property bool selected: modelData.id === root.effectiveProviderId
              width: providerPickerColumn.width
              height: Style.space(34)
              radius: Style.space(6)
              color: selected
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
                : (providerRowMouse.containsMouse
                  ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
                  : "transparent")
              border.width: selected ? 1 : 0
              border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)

              ProviderLogo {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(7)
                anchors.verticalCenter: parent.verticalCenter
                providerId: modelData.id
                fallbackGlyph: modelData.glyph || "\u{F0674}"
                fallbackColor: modelData.accent || Commons.Color.accent
                lightSurface: root.lightPopupSurface
                size: Style.space(18)
              }

              Text {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(32)
                anchors.right: quotaLabel.left
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: modelData.shortName
                color: parent.selected ? Commons.Color.accent : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: root.fontBodySmall
                font.weight: parent.selected ? Font.DemiBold : Font.Medium
                elide: Text.ElideRight
              }

              Text {
                id: quotaLabel
                anchors.right: parent.right
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: typeof modelData.remainingPct === "number" ? modelData.remainingPct + "%" : ""
                color: root.colorForPopupSeverity(Model.severityForPct(modelData.remainingPct))
                font.family: Style.font.family
                font.pixelSize: root.fontMicro
              }

              MouseArea {
                id: providerRowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.chooseProviderForBar(modelData.id)
              }
            }
          }
        }
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: popupOwner
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(396))
    contentHeight: popup.fittedContentHeight(popupStage.implicitHeight)
    onContentHeightChanged: if (open && anchor && typeof anchor.updateAnchor === "function") Qt.callLater(function() { if (open && anchor) anchor.updateAnchor() })
    onOpenChanged: if (open && anchor && typeof anchor.updateAnchor === "function") Qt.callLater(function() { if (open && anchor) anchor.updateAnchor() })

    Item {
      id: popupStage
      readonly property real maxStageHeight: (popup.availableCardHeight !== undefined && popup.availableCardHeight > 0)
        ? Math.max(Style.space(220), popup.availableCardHeight - (popup.verticalContentInset || 0))
        : Style.space(520)
      width: parent.width
      implicitHeight: Math.min(contentCol.implicitHeight, maxStageHeight)
      height: implicitHeight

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
              text: "\u{F0674}"
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: root.fontSubtitle
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: strings.t("aq.title")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: root.fontSubtitle
              font.bold: true
            }

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              implicitWidth: countBadgeText.implicitWidth + Style.space(12)
              height: Style.space(18)
              radius: height / 2
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
              border.width: 1
              border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.34)

              Text {
                id: countBadgeText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.fmtInt(root.installedCount) + "/" + root.fmtInt(root.totalCount)
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: root.fontMicro
                font.weight: Font.DemiBold
              }
            }
          }

          SmallActionBtn {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            glyph: "\u{F0450}"
            labelText: root.loading ? strings.t("aq.loading") : strings.t("aq.refresh")
            onClicked: root.refreshQuota(true)
          }
        }

        // Segmented Filter Tabs
        Rectangle {
          width: parent.width
          height: Style.space(30)
          radius: Style.space(8)
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

          Row {
            anchors.fill: parent
            anchors.margins: Style.space(3)
            spacing: Style.space(3)

            Repeater {
              model: [
                { key: "installed", label: strings.t("aq.tabInstalled").arg(root.fmtInt(root.installedCount)) },
                { key: "available", label: strings.t("aq.tabInstall").arg(root.fmtInt(root.availableCount)) },
                { key: "all", label: strings.t("aq.tabAll").arg(root.fmtInt(root.totalCount)) }
              ]

              delegate: Rectangle {
                required property var modelData
                readonly property bool selected: root.filterTab === modelData.key
                width: (parent.width - Style.space(6)) / 3
                height: parent.height
                radius: Style.space(6)
                color: selected
                  ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
                  : (tabMouse.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.07) : "transparent")
                border.width: selected ? 1 : 0
                border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)

                Text {
                  anchors.centerIn: parent
                  width: parent.width - Style.space(6)
                  horizontalAlignment: Text.AlignHCenter
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: modelData.label
                  color: selected
                    ? Commons.Color.popups.text
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
                  font.family: Style.font.family
                  font.pixelSize: root.fontCaption
                  font.weight: selected ? Font.DemiBold : Font.Medium
                }

                MouseArea {
                  id: tabMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.filterTab = modelData.key
                }
              }
            }
          }
        }

        // Action Notice Banner (shown after clicking Install / Login / Open CLI)
        Rectangle {
          visible: root.actionNotice.length > 0
          width: parent.width
          implicitHeight: noticeText.implicitHeight + Style.space(12)
          height: implicitHeight
          radius: Style.space(7)
          color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.14)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.36)

          Text {
            id: noticeText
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

        // Empty state for current tab
        Rectangle {
          visible: root.visibleProviders.length === 0
          width: parent.width
          implicitHeight: emptyLbl.implicitHeight + Style.space(28)
          height: implicitHeight
          radius: Style.space(10)
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.04)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

          Text {
            id: emptyLbl
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(14)
            anchors.rightMargin: Style.space(14)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: root.filterTab === "installed"
              ? strings.t("aq.emptyInstalled")
              : (root.installedCount === root.totalCount && root.totalCount > 0 ? strings.t("aq.allInstalled") : strings.t("aq.emptyAvailable"))
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.68)
            font.family: Style.font.family
            font.pixelSize: root.fontBodySmall
          }
        }

        // Scrollable provider cards
        Flickable {
          id: listFlick
          visible: root.visibleProviders.length > 0
          width: parent.width
          height: Math.min(listCol.implicitHeight, Style.space(420))
          contentWidth: width
          contentHeight: listCol.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          Column {
            id: listCol
            width: listFlick.width
            spacing: Style.space(8)

            Repeater {
              model: root.visibleProviders

              delegate: Rectangle {
                id: card
                required property var modelData
                readonly property bool isInstalled: !!modelData.installed
                readonly property color provAccent: modelData.accent || Commons.Color.accent
                readonly property string authTxt: root.authLabel(modelData.authStatus)
                readonly property bool needsLogin: isInstalled && modelData.authStatus === "not_signed_in"

                width: listCol.width
                implicitHeight: cardCol.implicitHeight + Style.space(18)
                height: implicitHeight
                radius: Style.space(10)
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, isInstalled ? 0.06 : 0.035)
                border.width: 1
                border.color: isInstalled
                  ? Qt.rgba(provAccent.r, provAccent.g, provAccent.b, 0.28)
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

                Column {
                  id: cardCol
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.top: parent.top
                  anchors.margins: Style.space(9)
                  spacing: Style.space(7)

                  // Card header row
                  Row {
                    width: parent.width
                    spacing: Style.space(8)

                    Rectangle {
                      width: Style.space(30)
                      height: Style.space(30)
                      radius: Style.space(8)
                      anchors.verticalCenter: parent.verticalCenter
                      color: Qt.rgba(card.provAccent.r, card.provAccent.g, card.provAccent.b, card.isInstalled ? 0.22 : 0.10)
                      border.width: 1
                      border.color: Qt.rgba(card.provAccent.r, card.provAccent.g, card.provAccent.b, card.isInstalled ? 0.45 : 0.18)

                      ProviderLogo {
                        anchors.centerIn: parent
                        providerId: card.modelData.id
                        fallbackGlyph: card.modelData.glyph || "\u{F0674}"
                        fallbackColor: card.isInstalled ? card.provAccent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.55)
                        lightSurface: root.lightPopupSurface
                        size: Style.space(18)
                        opacity: card.isInstalled ? 1.0 : 0.75
                      }
                    }

                    Column {
                      width: parent.width - Style.space(38) - (card.isInstalled ? 0 : installBtn.width + Style.space(8))
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(2)

                      Row {
                        width: parent.width
                        spacing: Style.space(6)

                        Text {
                          anchors.verticalCenter: parent.verticalCenter
                          textFormat: Text.PlainText
                          text: card.modelData.name
                          color: Commons.Color.popups.text
                          font.family: Style.font.family
                          font.pixelSize: root.fontBodySmall
                          font.bold: true
                          elide: Text.ElideRight
                        }

                        Rectangle {
                          visible: card.isInstalled && String(card.modelData.plan || "").length > 0
                          anchors.verticalCenter: parent.verticalCenter
                          implicitWidth: planLbl.implicitWidth + Style.space(8)
                          height: Style.space(16)
                          radius: Style.space(4)
                          color: Qt.rgba(card.provAccent.r, card.provAccent.g, card.provAccent.b, 0.20)

                          Text {
                            id: planLbl
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: String(card.modelData.plan || "").toUpperCase()
                            color: card.provAccent
                            font.family: Style.font.family
                            font.pixelSize: root.fontTiny
                            font.bold: true
                          }
                        }

                        Text {
                          visible: card.isInstalled && String(card.modelData.version || "").length > 0
                          anchors.verticalCenter: parent.verticalCenter
                          textFormat: Text.PlainText
                          text: "v" + card.modelData.version
                          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.50)
                          font.family: Style.font.family
                          font.pixelSize: root.fontMicro
                        }
                      }

                      // Subtitle: Auth pill + activity for installed, install note for available
                      Row {
                        visible: card.isInstalled
                        width: parent.width
                        spacing: Style.space(6)

                        Row {
                          id: authRow
                          spacing: Style.space(4)
                          anchors.verticalCenter: parent.verticalCenter

                          Rectangle {
                            width: Style.space(6)
                            height: Style.space(6)
                            radius: width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            color: card.needsLogin ? root.warnColor : root.okColor
                          }

                          Text {
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: card.authTxt
                            color: card.needsLogin
                              ? root.warnColor
                              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
                            font.family: Style.font.family
                            font.pixelSize: root.fontMicro
                          }
                        }

                        Text {
                          width: Math.max(0, parent.width - authRow.width - Style.space(6))
                          anchors.verticalCenter: parent.verticalCenter
                          textFormat: Text.PlainText
                          text: "·  " + root.activityText(card.modelData)
                          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
                          font.family: Style.font.family
                          font.pixelSize: root.fontMicro
                          elide: Text.ElideRight
                        }
                      }

                      Text {
                        visible: !card.isInstalled
                        width: parent.width
                        textFormat: Text.PlainText
                        text: card.modelData.installNote || ""
                        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.62)
                        font.family: Style.font.family
                        font.pixelSize: root.fontMicro
                        elide: Text.ElideRight
                      }
                    }

                    SmallActionBtn {
                      id: installBtn
                      visible: !card.isInstalled
                      anchors.verticalCenter: parent.verticalCenter
                      primary: true
                      glyph: "\u{F01DA}"
                      labelText: strings.t("aq.install")
                      onClicked: {
                        root.runHelperAction(
                          "--install",
                          card.modelData.id,
                          strings.t("aq.installingNotice").arg(card.modelData.name)
                        )
                      }
                    }
                  }

                  // Quota windows (when exposed)
                  Column {
                    visible: card.isInstalled && Boolean(card.modelData.windows && card.modelData.windows.length > 0)
                    width: parent.width
                    spacing: Style.space(5)

                    Repeater {
                      model: card.modelData.windows || []

                      delegate: Column {
                        id: winItem
                        required property var modelData
                        readonly property bool hasPct: typeof modelData.remainingPct === "number" && !isNaN(modelData.remainingPct)
                        readonly property string winSev: hasPct ? Model.severityForPct(modelData.remainingPct) : "neutral"
                        readonly property string resetText: Model.formatResetCountdown(modelData.resetsAt)
                        width: parent.width
                        spacing: Style.space(3)

                        Item {
                          width: parent.width
                          height: Style.space(14)

                          Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: root.windowLabel(winItem.modelData)
                            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.78)
                            font.family: Style.font.family
                            font.pixelSize: root.fontMicro
                            font.weight: Font.Medium
                          }

                          Row {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Style.space(6)

                            Text {
                              visible: winItem.resetText.length > 0
                              textFormat: Text.PlainText
                              text: strings.t("aq.resetsIn").arg(winItem.resetText)
                              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.54)
                              font.family: Style.font.family
                              font.pixelSize: root.fontMicro
                            }

                            Text {
                              visible: winItem.hasPct
                              textFormat: Text.PlainText
                              text: strings.t("aq.remainingPct").arg(root.fmtInt(winItem.modelData.remainingPct))
                              color: root.colorForPopupSeverity(winItem.winSev)
                              font.family: Style.font.family
                              font.pixelSize: root.fontMicro
                              font.weight: Font.DemiBold
                            }
                          }
                        }

                        Rectangle {
                          visible: winItem.hasPct
                          width: parent.width
                          height: Style.space(7)
                          radius: height / 2
                          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

                          Rectangle {
                            width: Math.max(0, Math.min(parent.width, parent.width * ((winItem.modelData.remainingPct || 0) / 100)))
                            height: parent.height
                            radius: height / 2
                            color: root.colorForPopupSeverity(winItem.winSev)
                            Behavior on width {
                              NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
                            }
                          }
                        }
                      }
                    }
                  }

                  // Actions row for installed providers
                  Row {
                    visible: card.isInstalled
                    width: parent.width
                    spacing: Style.space(6)

                    SmallActionBtn {
                      glyph: "\u{F018D}"
                      labelText: strings.t("aq.launch")
                      onClicked: {
                        root.runHelperAction("--launch", card.modelData.id, "")
                        root.popupOpen = false
                      }
                    }

                    SmallActionBtn {
                      visible: card.needsLogin
                      primary: true
                      glyph: "\u{F033E}"
                      labelText: strings.t("aq.login")
                      onClicked: {
                        root.runHelperAction("--login", card.modelData.id, "")
                        root.popupOpen = false
                      }
                    }
                  }
                }
              }
            }
          }
        }

        // Footer hint
        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: strings.t("aq.autoRefreshHint")
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.45)
          font.family: Style.font.family
          font.pixelSize: root.fontMicro
        }
      }
    }
  }
}
