import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "CalendarModel.js" as Cal
import "WeatherModel.js" as Weather

BarWidget {
  id: root
  moduleName: "opro.clock"

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isWindows: styleMode === "windows"
  readonly property bool isMacos: styleMode === "macos"
  readonly property bool isHybrid: !isWindows && !isMacos && !root.vertical

  property bool popupOpen: false
  property bool use24h: setting("use24h", !isMacos) === true
  property bool dndOn: false
  property date now: new Date()
  property int viewYear: now.getFullYear()
  property int viewMonth: now.getMonth()
  property int selYear: now.getFullYear()
  property int selMonth: now.getMonth()
  property int selDay: now.getDate()

  // Local inline tooltip state for controls inside PopupCard
  property string tipText: ""
  property string tipShortcut: ""
  property var tipTarget: null
  property real tipX: 0
  property real tipY: 0
  property real tipH: 0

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

  // Morphing Dynamic Island live state + offscreen preview overrides
  property var previewMedia: null
  property string previewActivity: ""
  property string previewReminderLabel: ""
  property bool recordingActive: false
  property string activeReminderShort: ""
  property bool islandMedia: true
  property bool islandReminders: true
  property bool islandRecording: true

  FileView {
    id: featuresFile
    path: (Quickshell.env("OPRO_CONFIG_DIR") || ((Quickshell.env("XDG_CONFIG_HOME") || ((Quickshell.env("HOME") || "") + "/.config")) + "/opro")) + "/opro-features.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var f = JSON.parse(String(text() || "{}") || "{}")
        if (f && typeof f.islandMedia === "boolean") root.islandMedia = f.islandMedia
        if (f && typeof f.islandReminders === "boolean") root.islandReminders = f.islandReminders
        if (f && typeof f.islandRecording === "boolean") root.islandRecording = f.islandRecording
      } catch (e) {
      }
    }
  }

  readonly property var activePlayer: {
    var players = Mpris.players ? Mpris.players.values : []
    if (!players || players.length === 0) return null
    var firstWithMedia = null
    for (var i = 0; i < players.length; i++) {
      var p = players[i]
      if (!p) continue
      if (p.isPlaying) return p
      if (!firstWithMedia && (p.trackTitle || p.trackArtist)) firstWithMedia = p
    }
    return firstWithMedia
  }

  readonly property bool mediaPlaying: previewMedia ? !!previewMedia.isPlaying : !!(activePlayer && activePlayer.isPlaying)
  readonly property string mediaTitle: previewMedia ? String(previewMedia.title || "") : (activePlayer ? String(activePlayer.trackTitle || "") : "")
  readonly property string mediaArtist: previewMedia ? String(previewMedia.artist || "") : (activePlayer ? String(activePlayer.trackArtist || "") : "")
  readonly property string mediaArtUrl: previewMedia ? String(previewMedia.artUrl || "") : (activePlayer ? String(activePlayer.trackArtUrl || "") : "")
  readonly property bool hasMedia: previewMedia
    ? (String(previewMedia.title || "") !== "" || !!previewMedia.isPlaying)
    : !!(activePlayer && (activePlayer.trackTitle || activePlayer.trackArtist || activePlayer.isPlaying))
  readonly property string effectiveReminder: previewActivity === "reminder"
    ? (previewReminderLabel || "15m")
    : activeReminderShort

  readonly property bool showRecording: isHybrid && islandRecording && (recordingActive || previewActivity === "recording")
  readonly property bool showReminder: isHybrid && islandReminders && !showRecording && effectiveReminder !== ""
  readonly property bool showMedia: isHybrid && islandMedia && !showRecording && !showReminder && hasMedia && mediaTitle !== ""
  readonly property bool islandExpanded: showRecording || showReminder || showMedia

  readonly property var activeLocale: Qt.locale(Commons.I18n.formatLocale)
  readonly property var timeParts: Cal.formatTimeParts(root.now, root.use24h)
  readonly property bool viewingCurrentMonth: viewYear === now.getFullYear() && viewMonth === now.getMonth()
  readonly property var gridCells: Cal.monthGrid(root.viewYear, root.viewMonth)
  readonly property var weekHeaders: Cal.weekdayHeaders(root.activeLocale)

  function close() {
    clearInlineTip(null)
    popupOpen = false
  }

  function jumpToToday() {
    var d = new Date()
    root.now = d
    root.viewYear = d.getFullYear()
    root.viewMonth = d.getMonth()
    root.selYear = d.getFullYear()
    root.selMonth = d.getMonth()
    root.selDay = d.getDate()
  }

  function stepMonth(delta) {
    var m = root.viewMonth + delta
    var y = root.viewYear
    if (m < 0) {
      m = 11
      y -= 1
    } else if (m > 11) {
      m = 0
      y += 1
    }
    root.viewYear = y
    root.viewMonth = m
  }

  function scheduleReminder(minutes) {
    if (!root.bar) return
    var title = strings.t("clock.reminderTitle")
    root.bar.run("opro-exec reminder " + String(minutes) + " " + Util.shellQuote(title))
    root.popupOpen = false
  }

  function toggleMedia() {
    if (!activePlayer) return
    if (typeof activePlayer.togglePlaying === "function") activePlayer.togglePlaying()
    else if (activePlayer.isPlaying && typeof activePlayer.pause === "function") activePlayer.pause()
    else if (!activePlayer.isPlaying && typeof activePlayer.play === "function") activePlayer.play()
  }

  function prevMedia() {
    if (activePlayer && activePlayer.canGoPrevious && typeof activePlayer.previous === "function") {
      activePlayer.previous()
    }
  }

  function nextMedia() {
    if (activePlayer && activePlayer.canGoNext && typeof activePlayer.next === "function") {
      activePlayer.next()
    }
  }

  property var weatherData: null
  property string weatherUnit: "C"
  property bool weatherLoading: false
  property real weatherLastFetchMs: 0

  function refreshWeather(force) {
    if (weatherProc.running) return
    var nowMs = Date.now()
    if (!force && root.weatherLastFetchMs > 0 && (nowMs - root.weatherLastFetchMs) < 1800000) return
    root.weatherLoading = true
    weatherProc.running = true
  }

  Process {
    id: weatherProc
    command: [
      "bash", "-c",
      "CACHE=\"${XDG_CACHE_HOME:-$HOME/.cache}/opro/weather.json\"; " +
      "mkdir -p \"$(dirname \"$CACHE\")\"; " +
      "GEO=$(curl -fsSL --max-time 5 'https://ipwho.is/' 2>/dev/null || true); " +
      "LAT=$(printf '%s' \"$GEO\" | jq -r 'if .success==true then .latitude else empty end' 2>/dev/null || true); " +
      "LON=$(printf '%s' \"$GEO\" | jq -r 'if .success==true then .longitude else empty end' 2>/dev/null || true); " +
      "CITY=$(printf '%s' \"$GEO\" | jq -r 'if .success==true then (.city // \"\") else \"\" end' 2>/dev/null || true); " +
      "if [ -n \"$LAT\" ] && [ -n \"$LON\" ]; then " +
      "  MET=$(curl -fsSL --max-time 5 \"https://api.open-meteo.com/v1/forecast?latitude=${LAT}&longitude=${LON}&current=temperature_2m,weather_code,is_day,wind_speed_10m\" 2>/dev/null || true); " +
      "  OUT=$(printf '%s' \"$MET\" | jq -c --arg city \"$CITY\" --argjson ts \"$(date +%s)\" 'if .current then {tempC:.current.temperature_2m,code:.current.weather_code,isDay:(.current.is_day!=0),windKmh:.current.wind_speed_10m,city:$city,updatedAt:$ts} else empty end' 2>/dev/null || true); " +
      "  if [ -n \"$OUT\" ]; then printf '%s\\n' \"$OUT\" > \"$CACHE\"; printf '%s\\n' \"$OUT\"; exit 0; fi; " +
      "fi; " +
      "[ -f \"$CACHE\" ] && cat \"$CACHE\" || true"
    ]
    stdout: StdioCollector { id: weatherOut }
    onExited: {
      root.weatherLoading = false
      root.weatherLastFetchMs = Date.now()
      var parsed = Weather.parseWeatherPayload(String(weatherOut.text || "").trim())
      if (parsed) root.weatherData = parsed
    }
  }

  onPopupOpenChanged: {
    if (popupOpen) {
      jumpToToday()
      refreshWeather(false)
    } else {
      clearInlineTip(null)
    }
  }

  onSettingsChanged: {
    use24h = setting("use24h", !isMacos) === true
  }

  Timer {
    id: clockTick
    interval: root.popupOpen ? 1000 : 15000
    running: true
    repeat: true
    onTriggered: root.now = new Date()
  }

  Process {
    id: activityProc
    command: [
      "bash", "-c",
      "rec=0; (pgrep -x gpu-screen-recorder >/dev/null 2>&1 || pgrep -x wf-recorder >/dev/null 2>&1) && rec=1; " +
      "rem_raw=$(exec_bin=\"$(command -v opro-exec || printf '%s' \"$HOME/.local/bin/opro-exec\")\"; if [ -x \"$exec_bin\" ]; then \"$exec_bin\" reminder show --json 2>/dev/null; fi); " +
      "rem=$(printf '%s' \"$rem_raw\" | jq -r 'if .active and (.reminders|length)>0 then (.reminders[0].remainingSeconds | if . >= 3600 then ((./3600|floor|tostring)+\"h\") elif . >= 60 then (((./60|ceil))|tostring)+\"m\" else (tostring+\"s\") end) else \"\" end' 2>/dev/null || true); " +
      "printf 'rec=%s\\nrem=%s\\n' \"$rec\" \"$rem\""
    ]
    stdout: StdioCollector { id: actOut }
    onExited: {
      var lines = String(actOut.text || "").split("\n")
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim()
        if (line.indexOf("rec=") === 0 && root.previewActivity === "") {
          root.recordingActive = (line.slice(4).trim() === "1")
        } else if (line.indexOf("rem=") === 0 && root.previewActivity === "") {
          root.activeReminderShort = line.slice(4).trim()
        }
      }
    }
  }

  readonly property bool isPrimaryScreen: {
    var win = root.QsWindow ? root.QsWindow.window : null
    var scr = win ? win.screen : null
    var screens = Quickshell.screens || []
    return !scr || screens.length === 0 || scr === screens[0]
  }

  Timer {
    id: activityTimer
    interval: 10000
    running: root.isHybrid && root.isPrimaryScreen
    repeat: true
    onTriggered: if (!activityProc.running) activityProc.running = true
  }

  component EqBar: Rectangle {
    id: eqb
    property int minH: Style.space(4)
    property int maxH: Style.space(12)
    property int cycleMs: 420
    property int pauseMs: 0
    width: Math.max(2, Style.space(2))
    height: Math.round((minH + maxH) / 2)
    radius: 1
    anchors.verticalCenter: parent.verticalCenter
    color: Commons.Color.accent

    SequentialAnimation on height {
      running: root.showMedia && Style.duration(eqb.cycleMs) > 0
      loops: Animation.Infinite
      PauseAnimation { duration: eqb.pauseMs }
      NumberAnimation { to: eqb.maxH; duration: Math.max(120, Style.duration(eqb.cycleMs)); easing.type: Easing.InOutQuad }
      NumberAnimation { to: eqb.minH; duration: Math.max(120, Style.duration(eqb.cycleMs)); easing.type: Easing.InOutQuad }
    }
  }

  implicitWidth: root.vertical ? root.barSize : triggerBtn.implicitWidth
  implicitHeight: root.vertical ? Style.space(42) : root.barSize

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  TextMetrics {
    id: mediaTitleMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    font.bold: true
    text: root.mediaTitle
  }

  // Preset-aware clock / Morphing Dynamic Island trigger
  Item {
    id: triggerBtn
    anchors.centerIn: parent
    implicitWidth: root.isWindows
      ? Math.max(Style.space(76), winCol.implicitWidth + Style.space(14))
      : (root.isMacos
          ? (macLbl.implicitWidth + Style.space(14))
          : (hybridRow.implicitWidth + Style.space(18)))
    implicitHeight: root.isWindows
      ? Math.max(Style.space(34), root.barSize - Style.space(8))
      : root.barSize

    Behavior on implicitWidth {
      NumberAnimation { duration: Style.duration(200); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      height: root.isWindows
        ? parent.height
        : (root.isHybrid
            ? Math.max(Style.space(26), root.barSize - Style.space(8))
            : Math.max(Style.space(20), parent.height - Style.space(6)))
      radius: root.isWindows ? Style.space(6) : height / 2
      color: root.showRecording
        ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.22)
        : (root.popupOpen
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20)
            : (trigMouse.containsMouse
                ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.12)
                : (root.isHybrid ? "transparent" : (root.islandExpanded ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.12) : "transparent"))))
      border.width: root.isHybrid ? 0 : (root.islandExpanded ? 1 : 0)
      border.color: root.showRecording
        ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.55)
        : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.35)

      Behavior on color {
        ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
      }
    }

    MouseArea {
      id: trigMouse
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(triggerBtn, strings.t("clock.tooltip"), "")
      onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(triggerBtn)
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) root.use24h = !root.use24h
        else root.popupOpen = !root.popupOpen
      }
    }

    // macOS top-right single-line clock
    Text {
      id: macLbl
      visible: root.isMacos && !root.vertical
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: Cal.barLabel(root.now, root.use24h, root.activeLocale)
      color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.bold: true
    }

    // Hybrid Morphing Dynamic Island (live recording / reminder / media + clock)
    Row {
      id: hybridRow
      visible: root.isHybrid
      anchors.centerIn: parent
      spacing: Style.space(8)

      // 1. Live Screen Recording indicator pill
      Item {
        id: recChip
        visible: root.showRecording
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: recInner.implicitWidth
        implicitHeight: recInner.implicitHeight

        Row {
          id: recInner
          anchors.centerIn: parent
          spacing: Style.space(5)

          Rectangle {
            width: Style.space(8)
            height: Style.space(8)
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            color: Commons.Color.urgent

            SequentialAnimation on opacity {
              running: root.showRecording && Style.duration(550) > 0
              loops: Animation.Infinite
              NumberAnimation { to: 0.32; duration: Math.max(150, Style.duration(550)); easing.type: Easing.InOutQuad }
              NumberAnimation { to: 1.0; duration: Math.max(150, Style.duration(550)); easing.type: Easing.InOutQuad }
            }
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.t("clock.rec")
            color: Commons.Color.urgent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(recChip, strings.t("clock.recordingTip"), "Super + Shift + S")
          onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(recChip)
          onClicked: if (root.bar) root.bar.run("opro-exec capture record")
        }
      }

      // 2. Active Reminder countdown chip
      Item {
        id: remChip
        visible: root.showReminder
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: remInner.implicitWidth
        implicitHeight: remInner.implicitHeight

        Row {
          id: remInner
          anchors.centerIn: parent
          spacing: Style.space(4)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{F051F}"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.effectiveReminder
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(remChip, strings.t("clock.reminderTip") + " \u00b7 " + root.effectiveReminder, "")
          onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(remChip)
          onClicked: root.popupOpen = !root.popupOpen
        }
      }

      // 3. Live Media equalizer / play glyph + track chip
      Item {
        id: mediaChip
        visible: root.showMedia
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: mediaInner.implicitWidth
        implicitHeight: mediaInner.implicitHeight

        Row {
          id: mediaInner
          anchors.centerIn: parent
          spacing: Style.space(6)
          opacity: root.mediaPlaying ? 1.0 : 0.72

          Rectangle {
            width: Style.space(18)
            height: Style.space(18)
            radius: Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
            clip: true

            Text {
              anchors.centerIn: parent
              visible: islandArt.status !== Image.Ready
              textFormat: Text.PlainText
              text: "\u{F075A}"
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            Image {
              id: islandArt
              anchors.fill: parent
              source: root.mediaArtUrl
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              smooth: true
              visible: source !== "" && status === Image.Ready
            }
          }

          Row {
            visible: root.mediaPlaying
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(14)
            spacing: 2
            EqBar { minH: Style.space(4); maxH: Style.space(11); cycleMs: 360; pauseMs: 0 }
            EqBar { minH: Style.space(5); maxH: Style.space(13); cycleMs: 440; pauseMs: 110 }
            EqBar { minH: Style.space(3); maxH: Style.space(10); cycleMs: 390; pauseMs: 60 }
          }

          Text {
            visible: !root.mediaPlaying
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{F040A}"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(Style.space(132), Math.ceil(mediaTitleMetrics.advanceWidth) + 2)
            textFormat: Text.PlainText
            text: root.mediaTitle
            color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }
        }

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: {
            if (root.bar && typeof root.bar.showTooltip === "function") {
              var summary = root.mediaArtist ? (root.mediaTitle + " — " + root.mediaArtist) : root.mediaTitle
              root.bar.showTooltip(mediaChip, summary + " · " + strings.t("clock.mediaTip"), "")
            }
          }
          onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(mediaChip)
          onClicked: function(mouse) {
            if (mouse.button === Qt.MiddleButton) root.nextMedia()
            else if (mouse.button === Qt.RightButton) root.popupOpen = !root.popupOpen
            else root.toggleMedia()
          }
          onWheel: function(wheel) {
            if (wheel.angleDelta.y > 0) root.prevMedia()
            else if (wheel.angleDelta.y < 0) root.nextMedia()
            wheel.accepted = true
          }
        }
      }

      // Subtle vertical separator when island expanded
      Rectangle {
        visible: root.islandExpanded
        anchors.verticalCenter: parent.verticalCenter
        width: 1
        height: Style.space(12)
        color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.24)
      }

      // Clock readout
      Text {
        id: singleLbl
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: Cal.barLabel(root.now, root.use24h, root.activeLocale)
        color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.bold: true
      }
    }

    // Windows 11 stacked 2-line taskbar clock
    Column {
      id: winCol
      visible: root.isWindows && !root.vertical
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: 1

      Text {
        anchors.right: parent.right
        textFormat: Text.PlainText
        text: root.timeParts.ampm ? (root.timeParts.main + " " + root.timeParts.ampm) : root.timeParts.main
        color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
      }
      Text {
        anchors.right: parent.right
        textFormat: Text.PlainText
        text: Cal.shortDate(root.now, root.activeLocale)
        color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.72)
        font.family: Style.font.family
        font.pixelSize: Math.max(9, Style.font.caption - 1)
      }
    }
  }

  // Frosted-glass Calendar PopupCard matching opro.control-center
  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(332))
    contentHeight: popup.fittedContentHeight(popupStage.implicitHeight)
    onContentHeightChanged: if (open && anchor) Qt.callLater(function() { if (open && anchor) anchor.updateAnchor() })
    onOpenChanged: if (open && anchor) Qt.callLater(function() { if (open && anchor) anchor.updateAnchor() })

    Item {
      id: popupStage
      width: parent.width
      implicitHeight: cardCol.implicitHeight
      height: implicitHeight

      TextMetrics {
        id: clockTipMetrics
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.weight: Font.Medium
        text: root.tipText
      }

      Rectangle {
        id: clockInlineTip
        readonly property bool shown: root.popupOpen && root.tipText !== "" && !inlineTipTimer.running
        visible: opacity > 0
        opacity: shown ? 1 : 0
        scale: shown ? 1.0 : 0.96
        z: 100
        width: Math.min(popupStage.width - Style.space(8), clockTipLbl.width + Style.space(18))
        height: Style.space(26)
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

        Text {
          id: clockTipLbl
          anchors.centerIn: parent
          width: Math.min(Math.ceil(clockTipMetrics.advanceWidth) + 2, popupStage.width - Style.space(26))
          textFormat: Text.PlainText
          text: root.tipText
          color: Commons.Color.tooltip.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.weight: Font.Medium
          elide: Text.ElideRight
        }
      }

      Column {
        id: cardCol
        width: parent.width
        spacing: Style.space(12)

      // Hero Clock Header
      Item {
        width: parent.width
        height: heroCol.implicitHeight

        Column {
          id: heroCol
          anchors.left: parent.left
          spacing: Style.space(2)

          Row {
            spacing: Style.space(2)

            Text {
              textFormat: Text.PlainText
              text: root.timeParts.main
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Math.max(24, Style.font.display)
              font.bold: true
            }

            Text {
              anchors.baseline: parent.children[0].baseline
              textFormat: Text.PlainText
              text: root.timeParts.seconds + (root.timeParts.ampm ? " " + root.timeParts.ampm : "")
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.52)
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
            }
          }

          Text {
            textFormat: Text.PlainText
            text: Cal.fullDate(root.now, root.activeLocale)
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        // Return-to-today chip when browsing another month
        Rectangle {
          id: todayChip
          visible: !root.viewingCurrentMonth
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          height: Style.space(24)
          width: todayLbl.implicitWidth + Style.space(16)
          radius: height / 2
          color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.50)

          Text {
            id: todayLbl
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("clock.today")
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.showInlineTip(todayChip, strings.t("clock.todayTip"), "")
            onExited: root.clearInlineTip(todayChip)
            onClicked: root.jumpToToday()
          }
        }
      }

      // Frosted Now Playing Card (shown when MPRIS media is active)
      Rectangle {
        visible: root.hasMedia
        width: parent.width
        implicitHeight: Style.space(58)
        radius: Math.max(Style.space(10), Math.min(Style.cornerRadius, Style.space(14)))
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

        Row {
          anchors.fill: parent
          anchors.margins: Style.space(8)
          spacing: Style.space(10)

          Rectangle {
            width: Style.space(42)
            height: Style.space(42)
            radius: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
            clip: true

            Text {
              anchors.centerIn: parent
              visible: cardArtImg.status !== Image.Ready
              textFormat: Text.PlainText
              text: "\u{F075A}"
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
            }

            Image {
              id: cardArtImg
              anchors.fill: parent
              source: popup.visible ? root.mediaArtUrl : ""
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              smooth: true
              visible: source !== "" && status === Image.Ready
            }
          }

          Column {
            width: parent.width - Style.space(42) - transportRow.width - Style.space(20)
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.mediaTitle
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
              elide: Text.ElideRight
            }

            Text {
              visible: root.mediaArtist !== ""
              width: parent.width
              textFormat: Text.PlainText
              text: root.mediaArtist
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.68)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          Row {
            id: transportRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)
            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: true

            Repeater {
              model: [
                { id: "prev", glyph: "\u{F04AE}", highlight: false, tip: strings.t("clock.prevTrackTip") },
                { id: "toggle", glyph: root.mediaPlaying ? "\u{F03E4}" : "\u{F040A}", highlight: true, tip: root.mediaPlaying ? strings.t("clock.pauseTip") : strings.t("clock.playTip") },
                { id: "next", glyph: "\u{F04AD}", highlight: false, tip: strings.t("clock.nextTrackTip") }
              ]

              delegate: Rectangle {
                id: tBtn
                required property var modelData
                width: Style.space(26)
                height: Style.space(26)
                radius: width / 2
                color: tBtn.modelData.highlight
                  ? (tMouse.containsMouse ? Commons.Color.accent : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24))
                  : (tMouse.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14) : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06))
                scale: tMouse.pressed ? 0.90 : 1.0
                Behavior on scale {
                  NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
                }

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: tBtn.modelData.glyph
                  color: tBtn.modelData.highlight && tMouse.containsMouse
                    ? "#ffffff"
                    : Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }

                MouseArea {
                  id: tMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: root.showInlineTip(tBtn, tBtn.modelData.tip, "")
                  onExited: root.clearInlineTip(tBtn)
                  onClicked: {
                    if (tBtn.modelData.id === "prev") root.prevMedia()
                    else if (tBtn.modelData.id === "next") root.nextMedia()
                    else root.toggleMedia()
                  }
                }
              }
            }
          }
        }
      }

      // Glass Calendar Grid Card
      Rectangle {
        width: parent.width
        implicitHeight: calInner.implicitHeight + Style.space(24)
        radius: Math.max(Style.space(10), Math.min(Style.cornerRadius, Style.space(14)))
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

        Column {
          id: calInner
          anchors.fill: parent
          anchors.margins: Style.space(12)
          spacing: Style.space(8)

          // Month / Year Header + Nav Buttons
          Item {
            width: parent.width
            height: Style.space(26)

            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: Cal.monthTitle(root.viewYear, root.viewMonth, root.activeLocale)
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: true
            }

            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)

              Repeater {
                model: [
                  { glyph: "\u2039", delta: -1, tip: strings.t("clock.prevMonth") },
                  { glyph: "\u203a", delta: 1, tip: strings.t("clock.nextMonth") }
                ]
                delegate: Rectangle {
                  id: navBtn
                  required property var modelData
                  width: Style.space(26)
                  height: Style.space(26)
                  radius: width / 2
                  color: navMouse.containsMouse
                    ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
                  scale: navMouse.pressed ? 0.90 : 1.0
                  Behavior on scale {
                    NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
                  }

                  Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -1
                    textFormat: Text.PlainText
                    text: navBtn.modelData.glyph
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.subtitle
                    font.bold: true
                  }

                  MouseArea {
                    id: navMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.showInlineTip(navBtn, navBtn.modelData.tip, "")
                    onExited: root.clearInlineTip(navBtn)
                    onClicked: root.stepMonth(navBtn.modelData.delta)
                  }
                }
              }
            }
          }

          // Weekday Headers Row
          Grid {
            width: parent.width
            columns: 7
            Repeater {
              model: root.weekHeaders
              delegate: Item {
                required property string modelData
                width: Math.floor(calInner.width / 7)
                height: Style.space(20)
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: parent.modelData
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.50)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }
            }
          }

          // 6x7 Day Cells Grid
          Grid {
            width: parent.width
            columns: 7
            rowSpacing: Style.space(2)

            Repeater {
              model: root.gridCells

              delegate: Item {
                id: cell
                required property var modelData
                readonly property bool isSelected: modelData.year === root.selYear
                  && modelData.month === root.selMonth
                  && modelData.day === root.selDay

                width: Math.floor(calInner.width / 7)
                height: Style.space(32)

                Rectangle {
                  anchors.centerIn: parent
                  width: Style.space(30)
                  height: Style.space(30)
                  radius: width / 2
                  color: cell.modelData.isToday
                    ? Commons.Color.accent
                    : (cellMouse.containsMouse
                        ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                        : "transparent")
                  border.width: cell.isSelected && !cell.modelData.isToday ? 1.5 : 0
                  border.color: Commons.Color.accent

                  Behavior on color {
                    ColorAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
                  }

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: Commons.I18n.formatNumber(cell.modelData.day, 0)
                    color: cell.modelData.isToday
                      ? (Commons.Color.accent.hslLightness > 0.55 ? "#11131a" : "#ffffff")
                      : (cell.modelData.inMonth
                          ? Commons.Color.popups.text
                          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.30))
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: cell.modelData.isToday || cell.isSelected
                  }
                }

                MouseArea {
                  id: cellMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.selYear = cell.modelData.year
                    root.selMonth = cell.modelData.month
                    root.selDay = cell.modelData.day
                    if (!cell.modelData.inMonth) {
                      root.viewYear = cell.modelData.year
                      root.viewMonth = cell.modelData.month
                    }
                  }
                }
              }
            }
          }
        }
      }

      // Compact Frosted Weather Strip (Open-Meteo, hidden offline when uncached)
      Rectangle {
        visible: !!root.weatherData
        width: parent.width
        height: Style.space(40)
        radius: Math.max(Style.space(8), Math.min(Style.cornerRadius, Style.space(10)))
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

        readonly property var wInfo: root.weatherData ? Weather.wmoInfo(root.weatherData.code, root.weatherData.isDay) : null

        Row {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: parent.parent.wInfo ? parent.parent.wInfo.glyph : "\u{F0590}"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.weatherData ? Weather.formatTemp(root.weatherData.tempC, root.weatherUnit) : "--"
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Text {
              textFormat: Text.PlainText
              text: parent.parent.parent.wInfo ? strings.t(parent.parent.parent.wInfo.condKey) : ""
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Math.max(10, Style.font.caption - 1)
              font.bold: true
            }
            Text {
              visible: !!(root.weatherData && root.weatherData.city)
              textFormat: Text.PlainText
              text: root.weatherData ? root.weatherData.city : ""
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 2)
            }
          }
        }

        Row {
          anchors.right: parent.right
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(4)

          Rectangle {
            width: Style.space(28)
            height: Style.space(22)
            radius: Style.space(6)
            color: unitMa.containsMouse
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "°" + root.weatherUnit
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
              font.bold: true
            }
            MouseArea {
              id: unitMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.weatherUnit = (root.weatherUnit === "C" ? "F" : "C")
            }
          }

          Rectangle {
            id: wRefBtn
            width: Style.space(24)
            height: Style.space(22)
            radius: Style.space(6)
            color: wRefMa.containsMouse
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
              : "transparent"
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0450}"
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            MouseArea {
              id: wRefMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.showInlineTip(wRefBtn, strings.t("clock.weatherRefresh"), "")
              onExited: root.clearInlineTip(wRefBtn)
              onClicked: root.refreshWeather(true)
            }
          }
        }
      }

      // Quick Actions Footer: Reminders + 12/24h Toggle + DND
      Column {
        width: parent.width
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: strings.t("clock.quickReminder")
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.55)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        Row {
          width: parent.width
          spacing: Style.space(6)

            Repeater {
            model: [
              { label: strings.t("clock.rem15"), mins: 15 },
              { label: strings.t("clock.rem30"), mins: 30 },
              { label: strings.t("clock.rem60"), mins: 60 }
            ]
            delegate: Rectangle {
              id: remBtn
              required property var modelData
              width: Style.space(48)
              height: Style.space(28)
              radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
              color: remMouse.containsMouse
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
              border.width: 1
              border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: remBtn.modelData.label
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              MouseArea {
                id: remMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.showInlineTip(remBtn, strings.t("clock.remTip").arg(remBtn.modelData.label), "")
                onExited: root.clearInlineTip(remBtn)
                onClicked: root.scheduleReminder(remBtn.modelData.mins)
              }
            }
          }

          // 12h / 24h toggle pill
          Rectangle {
            id: fmtBtn
            width: Style.space(46)
            height: Style.space(28)
            radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
            color: fmtMouse.containsMouse
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
            border.width: 1
            border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.use24h ? strings.t("clock.format24h") : strings.t("clock.format12h")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            MouseArea {
              id: fmtMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.showInlineTip(fmtBtn, strings.t("clock.formatTip"), "")
              onExited: root.clearInlineTip(fmtBtn)
              onClicked: root.use24h = !root.use24h
            }
          }

          // DND toggle pill (takes remaining width)
          Rectangle {
            id: dndBtn
            width: cardCol.width - Style.space(48 * 3 + 46 + 24)
            height: Style.space(28)
            radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
            color: root.dndOn
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
              : (dndMouse.containsMouse
                  ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08))
            border.width: 1
            border.color: root.dndOn
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.55)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F009B} " + (root.dndOn ? strings.t("clock.dnd") : "DND")
              color: root.dndOn ? Commons.Color.accent : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: root.dndOn
              elide: Text.ElideRight
            }

            MouseArea {
              id: dndMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.showInlineTip(dndBtn, strings.t("clock.dndTip"), "")
              onExited: root.clearInlineTip(dndBtn)
              onClicked: {
                root.dndOn = !root.dndOn
                if (root.bar) root.bar.run("opro-shell-ipc notifications toggleDnd")
              }
            }
          }
        }
      }
    }
  }
}
}
