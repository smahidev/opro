import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "LockModel.js" as Model

Item {
  id: root

  property string backgroundPath: ""
  property string videoPosterPath: ""
  property int backgroundVersion: 0
  property string backgroundVersionPrefix: "v"
  property size wallpaperDecodeSize: Qt.size(0, 0)
  property bool fingerprintConfigured: false
  property bool fingerprintUnavailable: false
  property bool authenticatingPassword: false
  property string failureMessage: ""
  property int failedAttempts: 0
  property bool inputEnabled: true
  property bool loadBackground: true
  property string passwordText: ""
  property bool syncingPasswordText: false
  property bool viewReady: false

  // Optional overrides for offscreen visual verification
  property string previewClockText: ""
  property string previewDateText: ""
  property string previewUser: ""
  property var previewBattery: null
  property var previewMedia: null
  property bool lockShowMedia: true
  property string kbLayoutLabel: ""
  property int kbLayoutCount: 1

  function formatKbLabel(code, keymap) {
    var c = String(code || "").trim().toLowerCase()
    var map = {
      "us": "US · QWERTY",
      "fr": "FR · AZERTY",
      "be": "BE · AZERTY",
      "de": "DE · QWERTZ",
      "gb": "GB · QWERTY",
      "es": "ES · QWERTY",
      "it": "IT · QWERTY",
      "ch": "CH · QWERTZ",
      "pt": "PT · QWERTY",
      "ca": "CA · QWERTY",
      "dk": "DK · QWERTY",
      "se": "SE · QWERTY",
      "no": "NO · QWERTY",
      "fi": "FI · QWERTY",
      "nl": "NL · QWERTY",
      "pl": "PL · QWERTY",
      "ara": "AR",
      "ru": "RU",
      "ua": "UA",
      "gr": "GR",
      "il": "IL"
    }
    if (map[c]) return map[c]
    var km = String(keymap || "").toLowerCase()
    if (km.indexOf("french") >= 0) return "FR · AZERTY"
    if (km.indexOf("belgian") >= 0) return "BE · AZERTY"
    if (km.indexOf("german") >= 0) return "DE · QWERTZ"
    if (km.indexOf("english (us)") >= 0) return "US · QWERTY"
    return c ? c.toUpperCase() : ""
  }

  function refreshKeyboardLayout() {
    if (!kbSyncProc.running) kbSyncProc.running = true
  }

  function switchKeyboardLayout() {
    if (root.kbLayoutCount < 2) return
    kbSwitchProc.running = false
    kbSwitchProc.running = true
  }

  Process {
    id: kbSwitchProc
    command: ["hyprctl", "switchxkblayout", "all", "next"]
    onExited: root.refreshKeyboardLayout()
  }

  Process {
    id: kbSyncProc
    command: ["hyprctl", "-j", "devices"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var data = JSON.parse(String(text || "{}"))
          var kbs = Array.isArray(data.keyboards) ? data.keyboards : []
          var mainKb = null
          for (var i = 0; i < kbs.length; i++) {
            if (kbs[i] && kbs[i].main) {
              mainKb = kbs[i]
              break
            }
          }
          if (!mainKb && kbs.length > 0) mainKb = kbs[0]
          if (mainKb && mainKb.layout) {
            var parts = String(mainKb.layout).split(",").map(function(s) { return s.trim() }).filter(function(s) { return s.length > 0 })
            root.kbLayoutCount = parts.length
            var idx = typeof mainKb.active_layout_index === "number" ? mainKb.active_layout_index : 0
            if (idx < 0 || idx >= parts.length) idx = 0
            root.kbLayoutLabel = root.formatKbLabel(parts[idx] || "", mainKb.active_keymap || "")
          }
        } catch (e) {
        }
      }
    }
  }

  Timer {
    interval: 1200
    repeat: true
    running: root.inputEnabled
    onTriggered: root.refreshKeyboardLayout()
  }

  FileView {
    id: lockFeaturesFile
    path: (Quickshell.env("OPRO_CONFIG_DIR") || ((Quickshell.env("XDG_CONFIG_HOME") || ((Quickshell.env("HOME") || "") + "/.config")) + "/opro")) + "/opro-features.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var f = JSON.parse(String(text() || "{}") || "{}")
        if (f && typeof f.lockShowMedia === "boolean") root.lockShowMedia = f.lockShowMedia
      } catch (e) {
      }
    }
  }

  Translations {
    id: lockStrings
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property string activeUserRaw: previewUser || Quickshell.env("USER") || Quickshell.env("LOGNAME") || "user"
  readonly property string displayUserName: Model.formatUserName(activeUserRaw)
  readonly property string userInitials: Model.initialsFor(activeUserRaw)

  property date nowDate: new Date()
  readonly property var activeLocale: Qt.locale(Commons.I18n.formatLocale)
  readonly property string clockText: previewClockText || activeLocale.toString(nowDate, "HH:mm")
  readonly property string dateText: previewDateText || activeLocale.toString(nowDate, "dddd, MMMM d")

  readonly property var batteryDev: UPower.displayDevice
  readonly property bool batteryPresent: !!(previewBattery ? previewBattery.present : (batteryDev && batteryDev.isPresent))
  readonly property int batteryPercent: previewBattery
    ? Math.max(0, Math.min(100, Math.round(Number(previewBattery.percent || 0))))
    : (batteryPresent ? Math.max(0, Math.min(100, Math.round((batteryDev.percentage || 0) * 100))) : 0)
  readonly property bool batteryCharging: previewBattery
    ? !!previewBattery.charging
    : !!(batteryDev && (batteryDev.state === UPowerDeviceState.Charging || batteryDev.state === UPowerDeviceState.PendingCharge))
  readonly property bool batteryFull: previewBattery
    ? !!previewBattery.full
    : !!(batteryDev && batteryDev.state === UPowerDeviceState.FullyCharged)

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
  readonly property bool hasMedia: !!(previewMedia || (lockShowMedia && activePlayer && (activePlayer.trackTitle || activePlayer.isPlaying)))
  readonly property string mediaTitle: Model.sanitizeText(
    previewMedia ? previewMedia.title : (activePlayer ? activePlayer.trackTitle : ""),
    72
  )
  readonly property string mediaArtist: Model.sanitizeText(
    previewMedia ? previewMedia.artist : (activePlayer ? activePlayer.trackArtist : ""),
    48
  )
  readonly property string mediaArtUrl: previewMedia
    ? String(previewMedia.artUrl || "")
    : (activePlayer ? String(activePlayer.trackArtUrl || "") : "")
  readonly property bool mediaPlaying: previewMedia
    ? !!previewMedia.isPlaying
    : !!(activePlayer && activePlayer.isPlaying)

  readonly property string placeholderText: lockStrings.t("lk.enterPassword")
  readonly property int fieldWidth: Style.space(368)
  readonly property int fieldHeight: Style.space(52)
  readonly property int outlineThickness: 2
  readonly property int fieldFontSize: Style.font.subtitle
  readonly property int passwordDotFontSize: Math.round(Style.font.heading * 1.25)
  readonly property int passwordDotLetterSpacing: Math.round(Style.font.bodySmall * 0.25)
  readonly property real sideActionReserve: Math.round(Style.space(36) + (fingerprintConfigured ? Style.space(26) : 0))
  readonly property real passwordDotScale: dotMetrics.advanceWidth > 0
    ? Math.min(1, Math.max(Style.space(80), passwordInput.width - 8) / dotMetrics.advanceWidth)
    : 1
  readonly property bool showPasswordCursor: inputEnabled && !authenticatingPassword && failureMessage.length === 0
  readonly property bool errorState: failureMessage.length > 0
  readonly property color fieldBorderColor: errorState
    ? Commons.Color.urgent
    : (passwordInput.activeFocus ? Commons.Color.accent : Util.alpha(Commons.Color.popups.border, 0.65))

  readonly property bool video: Util.isVideoPath(root.backgroundPath)

  signal submitPassword(string password)
  signal passwordTextEdited(string password)
  signal clearFailureRequested()
  signal wakeRequested()

  function forcePasswordFocus() {
    passwordInput.forceActiveFocus()
  }

  function clearPassword() {
    passwordTextEdited("")
  }

  function dropsAutoRepeat(key) {
    return key !== Qt.Key_Backspace && key !== Qt.Key_Delete
  }

  function syncPasswordText() {
    if (passwordInput.text === passwordText) return
    syncingPasswordText = true
    passwordInput.text = passwordText
    syncingPasswordText = false
  }

  function restorePasswordFocus() {
    if (inputEnabled && passwordInput.enabled && !passwordInput.activeFocus) forcePasswordFocus()
  }

  onPasswordTextChanged: syncPasswordText()
  onFailedAttemptsChanged: {
    if (!viewReady) return
    if (failedAttempts > 0 && !Style.reduceMotion) {
      shakeAnimation.restart()
    } else {
      shakeAnimation.stop()
      shakeTransform.x = 0
    }
  }
  onInputEnabledChanged: {
    if (inputEnabled) {
      root.refreshKeyboardLayout()
      Qt.callLater(forcePasswordFocus)
    }
  }

  Window.onActiveFocusItemChanged: Qt.callLater(restorePasswordFocus)
  Component.onCompleted: {
    viewReady = true
    syncPasswordText()
    if (inputEnabled) {
      root.refreshKeyboardLayout()
      Qt.callLater(forcePasswordFocus)
    }
  }

  // Only ticks while the lock view is actively displaying
  Timer {
    interval: 1000
    repeat: true
    running: !root.previewClockText && (root.loadBackground || root.inputEnabled)
    onTriggered: root.nowDate = new Date()
  }

  TextMetrics {
    id: dotMetrics
    font.family: Style.font.family
    font.pixelSize: root.passwordDotFontSize
    font.letterSpacing: root.passwordDotLetterSpacing
    text: "●".repeat(passwordInput.text.length)
  }

  Rectangle {
    anchors.fill: parent
    color: Commons.Color.background

    // Ambient theme fallback gradient behind wallpaper when wallpaper is unloaded or missing
    Rectangle {
      anchors.fill: parent
      gradient: Gradient {
        GradientStop { position: 0.0; color: Qt.darker(Commons.Color.background, 1.15) }
        GradientStop { position: 0.55; color: Qt.tint(Commons.Color.background, Util.alpha(Commons.Color.accent, 0.14)) }
        GradientStop { position: 1.0; color: "#07090f" }
      }
    }

    BackgroundMedia {
      id: wallpaper
      objectName: "lockWallpaper"
      anchors.fill: parent
      path: root.loadBackground ? (root.video ? root.videoPosterPath : root.backgroundPath) : ""
      version: root.backgroundVersion
      versionPrefix: root.backgroundVersionPrefix
      cached: true
      constrainDecode: true
      decodeSize: root.wallpaperDecodeSize.width > 0 && root.wallpaperDecodeSize.height > 0
        ? root.wallpaperDecodeSize
        : Qt.size(width, height)
    }

    MultiEffect {
      anchors.fill: wallpaper
      source: wallpaper
      autoPaddingEnabled: false
      blurEnabled: root.loadBackground && wallpaper.ready
      blur: 1.0
      blurMax: 128
      blurMultiplier: 1.25
      contrast: -0.08
    }

    // Legibility gradient scrim
    Rectangle {
      anchors.fill: parent
      gradient: Gradient {
        GradientStop { position: 0.0; color: Qt.rgba(0.02, 0.03, 0.07, 0.24) }
        GradientStop { position: 0.52; color: Qt.rgba(0.02, 0.03, 0.07, 0.38) }
        GradientStop { position: 1.0; color: Qt.rgba(0.01, 0.02, 0.05, 0.64) }
      }
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onClicked: {
        root.wakeRequested()
        root.forcePasswordFocus()
      }
      onPositionChanged: root.wakeRequested()
    }

    // ── TOP-RIGHT FROSTED STATUS CHIPS ────────────────────────────────────────
    Row {
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: Style.space(22)
      anchors.rightMargin: Style.space(24)
      spacing: Style.space(8)

      Rectangle {
        id: kbChip
        visible: root.kbLayoutLabel !== ""
        activeFocusOnTab: root.kbLayoutCount > 1
        width: Math.round(kbChipRow.implicitWidth) + Style.space(18)
        height: Style.space(30)
        radius: Math.round(height / 2)
        color: kbChipMouse.containsMouse ? Util.alpha(Commons.Color.accent, 0.25) : Util.alpha(Commons.Color.popups.background, 0.72)
        border.width: kbChip.activeFocus ? 2 : 1
        border.color: (kbChip.activeFocus || kbChipMouse.containsMouse) ? Commons.Color.accent : Util.alpha(Commons.Color.popups.border, 0.45)
        Accessible.role: Accessible.Button
        Accessible.name: root.kbLayoutLabel
        Accessible.focusable: root.kbLayoutCount > 1
        Keys.onReturnPressed: { root.switchKeyboardLayout(); root.forcePasswordFocus() }
        Keys.onEnterPressed: { root.switchKeyboardLayout(); root.forcePasswordFocus() }
        Keys.onSpacePressed: { root.switchKeyboardLayout(); root.forcePasswordFocus() }

        Row {
          id: kbChipRow
          anchors.centerIn: parent
          spacing: Style.space(6)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "⌨"
            color: Commons.Color.accent
            font.pixelSize: Style.font.bodySmall
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.kbLayoutLabel
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
        }

        MouseArea {
          id: kbChipMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: root.kbLayoutCount > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: {
            root.switchKeyboardLayout()
            root.forcePasswordFocus()
          }
        }
      }

      Rectangle {
        visible: root.batteryPresent
        width: Math.round(batChipRow.implicitWidth) + Style.space(18)
        height: Style.space(30)
        radius: Math.round(height / 2)
        color: Util.alpha(Commons.Color.popups.background, 0.72)
        border.width: 1
        border.color: Util.alpha(Commons.Color.popups.border, 0.45)

        Row {
          id: batChipRow
          anchors.centerIn: parent
          spacing: Style.space(6)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: Model.batteryGlyph(root.batteryPercent, root.batteryCharging, root.batteryFull)
            color: root.batteryCharging ? Commons.Color.accent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: Commons.I18n.formatNumber(root.batteryPercent) + "%"
              + (root.batteryCharging ? (" · " + lockStrings.t("lk.charging")) : "")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
        }
      }

      Rectangle {
        width: Math.round(lockBadgeRow.implicitWidth) + Style.space(18)
        height: Style.space(30)
        radius: Math.round(height / 2)
        color: Util.alpha(Commons.Color.popups.background, 0.72)
        border.width: 1
        border.color: Util.alpha(Commons.Color.popups.border, 0.45)

        Row {
          id: lockBadgeRow
          anchors.centerIn: parent
          spacing: Style.space(6)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\uf023"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: lockStrings.t("lk.lockedBadge") + " · " + root.displayUserName
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
        }
      }
    }

    // ── CENTER HERO CLOCK + FROSTED AUTH CARD + MEDIA PILL ────────────────────
    Column {
      anchors.centerIn: parent
      spacing: Style.space(22)
      width: Math.max(Style.space(440), authCard.width)

      // Upper-center date & giant clock
      Column {
        width: parent.width
        spacing: Style.space(4)

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: root.dateText
          color: Util.alpha(Commons.Color.foreground, 0.82)
          font.family: Style.font.family
          font.pixelSize: Style.font.title
          font.bold: true
        }

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: root.clockText
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.space(86)
          font.bold: true
          lineHeight: 0.96
        }
      }

      // Frosted Auth Card
      Rectangle {
        id: authCard
        anchors.horizontalCenter: parent.horizontalCenter
        width: Style.space(420)
        height: Math.round(authCol.implicitHeight) + Style.space(36)
        radius: Style.cornerRadius + Style.space(10)
        color: Util.alpha(Commons.Color.popups.background, 0.78)
        border.width: Style.normalBorderWidth
        border.color: Util.alpha(Commons.Color.popups.border, 0.52)
        Accessible.role: Accessible.Dialog
        Accessible.name: lockStrings.t("lk.lockedBadge") + " · " + root.displayUserName

        // Inner top white sheen
        Rectangle {
          anchors.top: parent.top
          anchors.topMargin: 1
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.max(Style.space(48), parent.width - Math.round(parent.radius * 2.2))
          height: 1
          color: Qt.rgba(1, 1, 1, 0.28)
        }

        Column {
          id: authCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(18)
          spacing: Style.space(12)

          // Avatar Monogram + Display Name
          Column {
            width: parent.width
            spacing: Style.space(8)

            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              width: Style.space(64)
              height: Style.space(64)
              radius: Math.round(width / 2)
              color: Util.alpha(Commons.Color.accent, 0.20)
              border.width: 2
              border.color: Util.alpha(Commons.Color.accent, 0.78)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.userInitials
                color: Commons.Color.foreground
                font.family: Style.font.family
                font.pixelSize: Style.space(22)
                font.bold: true
              }
            }

            Text {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: root.displayUserName
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.heading
              font.bold: true
              elide: Text.ElideRight
            }
          }

          // Frosted Pill Password Input
          Rectangle {
            id: inputField
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.fieldWidth
            height: root.fieldHeight
            radius: Math.round(height / 2)
            color: Util.alpha(Commons.Color.background, 0.72)
            border.width: root.outlineThickness
            border.color: root.fieldBorderColor
            clip: true

            Behavior on border.color {
              ColorAnimation { duration: Style.duration(140) }
            }

            Rectangle {
              anchors.top: parent.top
              anchors.topMargin: 1
              anchors.horizontalCenter: parent.horizontalCenter
              width: Math.max(Style.space(48), parent.width - Math.round(parent.radius * 2.0))
              height: 1
              color: Qt.rgba(1, 1, 1, 0.18)
            }

            transform: Translate {
              id: shakeTransform

              SequentialAnimation on x {
                id: shakeAnimation
                running: false
                NumberAnimation { to: -14; duration: Style.duration(45); easing.type: Easing.OutQuad }
                NumberAnimation { to: 12; duration: Style.duration(65); easing.type: Easing.InOutSine }
                NumberAnimation { to: -8; duration: Style.duration(55); easing.type: Easing.InOutSine }
                NumberAnimation { to: 4; duration: Style.duration(45); easing.type: Easing.InOutSine }
                NumberAnimation { to: 0; duration: Style.duration(40); easing.type: Easing.OutQuad }
              }
            }

            TextInput {
              id: passwordInput
              anchors.fill: parent
              anchors.leftMargin: root.sideActionReserve
              anchors.rightMargin: root.sideActionReserve
              verticalAlignment: TextInput.AlignVCenter
              horizontalAlignment: TextInput.AlignHCenter
              activeFocusOnPress: true
              clip: true
              enabled: root.inputEnabled && !root.authenticatingPassword
              readOnly: root.authenticatingPassword
              echoMode: TextInput.Password
              passwordCharacter: "\u25CF"
              passwordMaskDelay: 0
              Accessible.role: Accessible.EditableText
              Accessible.name: root.placeholderText
              Accessible.description: lockStrings.t("lk.unlockHint")
              color: Commons.Color.foreground
              selectionColor: Util.alpha(Commons.Color.accent, 0.45)
              selectedTextColor: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: text.length > 0 ? Math.max(1, Math.floor(root.passwordDotFontSize * root.passwordDotScale)) : root.fieldFontSize
              font.letterSpacing: text.length > 0 ? root.passwordDotLetterSpacing * root.passwordDotScale : 0
              cursorVisible: activeFocus && root.showPasswordCursor && text.length > 0
              cursorDelegate: Rectangle {
                width: 2
                color: Commons.Color.accent
                visible: passwordInput.cursorVisible
              }

              onTextChanged: {
                if (!root.syncingPasswordText) root.passwordTextEdited(text)
                if (text.length > 0) root.wakeRequested()
                if (text.length > 0 && root.failureMessage.length > 0) root.clearFailureRequested()
              }

              onAccepted: {
                var submitted = root.passwordText
                root.passwordTextEdited("")
                if (submitted.length > 0) root.submitPassword(submitted)
              }

              Keys.onBacktabPressed: function(event) {
                event.accepted = true
                root.switchKeyboardLayout()
              }

              Keys.onPressed: function(event) {
                root.wakeRequested()
                if (event.isAutoRepeat && root.dropsAutoRepeat(event.key)) {
                  event.accepted = true
                  return
                }
                if (event.key === Qt.Key_Escape || ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_U)) {
                  root.passwordTextEdited("")
                  event.accepted = true
                }
              }
            }

            // Placeholder / Status inside pill
            Text {
              textFormat: Text.PlainText
              anchors.fill: passwordInput
              text: root.authenticatingPassword
                ? lockStrings.t("lk.checking")
                : (root.failureMessage.length > 0 ? root.failureMessage : root.placeholderText)
              visible: passwordInput.text.length === 0
              color: root.authenticatingPassword
                ? Commons.Color.popups.text
                : (root.failureMessage.length > 0 ? Commons.Color.urgent : Util.alpha(Commons.Color.popups.text, 0.56))
              font.family: Style.font.family
              font.pixelSize: root.fieldFontSize
              font.italic: !root.authenticatingPassword && root.failureMessage.length > 0
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
              elide: Text.ElideRight
            }

            // Fingerprint icon indicator (left when submit arrow visible, right otherwise)
            Text {
              id: fingerprintIcon
              objectName: "fingerprintIndicator"
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.leftMargin: Style.space(16)
              anchors.verticalCenter: parent.verticalCenter
              visible: root.fingerprintConfigured
              text: root.fingerprintUnavailable ? "\u{F0EB1}" : "\u{F0237}"
              color: root.fingerprintUnavailable ? Commons.Color.urgent : Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.iconLarge
            }

            // Submit pill arrow button (active when characters entered)
            Item {
              id: submitBtn
              visible: root.passwordText.length > 0 && !root.authenticatingPassword
              activeFocusOnTab: true
              anchors.right: parent.right
              anchors.rightMargin: Style.space(9)
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(34)
              height: Style.space(34)
              Accessible.role: Accessible.Button
              Accessible.name: lockStrings.t("lk.unlockHint")
              Accessible.focusable: true
              Keys.onReturnPressed: {
                var submitted = root.passwordText
                root.passwordTextEdited("")
                if (submitted.length > 0) root.submitPassword(submitted)
              }
              Keys.onEnterPressed: {
                var submitted = root.passwordText
                root.passwordTextEdited("")
                if (submitted.length > 0) root.submitPassword(submitted)
              }
              Keys.onSpacePressed: {
                var submitted = root.passwordText
                root.passwordTextEdited("")
                if (submitted.length > 0) root.submitPassword(submitted)
              }

              Rectangle {
                anchors.fill: parent
                radius: Math.round(width / 2)
                color: submitMa.containsMouse ? Commons.Color.accent : Util.alpha(Commons.Color.accent, 0.85)
                border.width: submitBtn.activeFocus ? 2 : 0
                border.color: Commons.Color.foreground
              }

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: Commons.I18n.rightToLeft ? "\u{F004D}" : "\u{F0054}"
                color: Commons.Color.background
                font.family: Style.font.family
                font.pixelSize: Style.font.icon
                font.bold: true
              }

              MouseArea {
                id: submitMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  var submitted = root.passwordText
                  root.passwordTextEdited("")
                  if (submitted.length > 0) root.submitPassword(submitted)
                }
              }
            }
          }

          // Helpful hint / fingerprint error notice below field
          Text {
            objectName: "fingerprintUnavailableNotice"
            Accessible.role: Accessible.AlertMessage
            Accessible.name: text
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: (root.fingerprintConfigured && root.fingerprintUnavailable)
              ? lockStrings.t("lk.fingerprintUnavailable")
              : (root.fingerprintConfigured ? lockStrings.t("lk.fingerprintHint") : lockStrings.t("lk.unlockHint"))
            color: (root.fingerprintConfigured && root.fingerprintUnavailable)
              ? Commons.Color.urgent
              : Util.alpha(Commons.Color.popups.text, 0.62)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }
        }
      }

      // Floating Frosted Now-Playing Media Pill (shown when MPRIS active or previewMedia set)
      Rectangle {
        visible: root.hasMedia
        anchors.horizontalCenter: parent.horizontalCenter
        width: Style.space(380)
        height: Style.space(62)
        radius: Math.round(height / 2)
        color: Util.alpha(Commons.Color.popups.background, 0.82)
        border.width: Style.normalBorderWidth
        border.color: Util.alpha(Commons.Color.popups.border, 0.52)
        Accessible.role: Accessible.Dialog
        Accessible.name: lockStrings.t("lk.lockedBadge") + " · " + root.displayUserName

        Rectangle {
          anchors.top: parent.top
          anchors.topMargin: 1
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.max(Style.space(48), parent.width - Math.round(parent.radius * 2.0))
          height: 1
          color: Qt.rgba(1, 1, 1, 0.24)
        }

        Row {
          anchors.fill: parent
          anchors.leftMargin: Style.space(12)
          anchors.rightMargin: Style.space(12)
          spacing: Style.space(10)

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(40)
            height: Style.space(40)
            radius: Math.round(width / 2)
            color: Util.alpha(Commons.Color.accent, 0.20)
            border.width: 1
            border.color: Util.alpha(Commons.Color.accent, 0.45)
            clip: true

            Image {
              anchors.fill: parent
              fillMode: Image.PreserveAspectCrop
              source: root.mediaArtUrl
              visible: status === Image.Ready
            }

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F075A}"
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.iconLarge
              visible: !root.mediaArtUrl
            }
          }

          Column {
            width: Math.max(Style.space(90), parent.width - Style.space(164))
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.mediaTitle
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: true
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.mediaArtist
              visible: root.mediaArtist !== ""
              color: Util.alpha(Commons.Color.popups.text, 0.68)
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }
          }

          Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)

            Repeater {
              model: [
                { id: "prev", glyph: "\u{F04AE}" },
                { id: "toggle", glyph: root.mediaPlaying ? "\u{F03E4}" : "\u{F040A}" },
                { id: "next", glyph: "\u{F04AD}" }
              ]

              delegate: Item {
                id: mCtrlBtn
                required property var modelData
                activeFocusOnTab: true
                width: Style.space(28)
                height: Style.space(28)
                Accessible.role: Accessible.Button
                Accessible.name: modelData.id === "prev" ? "Previous track" : (modelData.id === "next" ? "Next track" : (root.mediaPlaying ? "Pause" : "Play"))
                Accessible.focusable: true
                function activateMedia() {
                  var p = root.activePlayer
                  if (!p) return
                  if (modelData.id === "prev" && p.canGoPrevious) p.previous()
                  else if (modelData.id === "toggle" && p.canTogglePlaying) p.togglePlaying()
                  else if (modelData.id === "next" && p.canGoNext) p.next()
                }
                Keys.onReturnPressed: activateMedia()
                Keys.onEnterPressed: activateMedia()
                Keys.onSpacePressed: activateMedia()

                Rectangle {
                  anchors.fill: parent
                  radius: Math.round(width / 2)
                  color: modelData.id === "toggle"
                    ? (mCtrlMa.containsMouse ? Commons.Color.accent : Util.alpha(Commons.Color.accent, 0.25))
                    : (mCtrlMa.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.16) : "transparent")
                  border.width: mCtrlBtn.activeFocus ? 2 : 0
                  border.color: Commons.Color.accent
                }

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData.glyph
                  color: modelData.id === "toggle" && mCtrlMa.containsMouse ? Commons.Color.background : Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                }

                MouseArea {
                  id: mCtrlMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: mCtrlBtn.activateMedia()
                }
              }
            }
          }
        }
      }
    }
  }
}
