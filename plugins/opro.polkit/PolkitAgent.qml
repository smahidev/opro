import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Services.Polkit
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PolkitModel.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool dismissed: false
  property bool submitted: false
  property bool showPassword: false
  property bool errorFlash: false
  property string currentMessage: ""
  property string currentLabel: ""
  property string currentSupplementary: ""
  property bool responseRequired: false
  property bool responseVisible: false
  property var expected: null
  property real shakeOffset: 0
  property bool fingerprintConfigured: false

  readonly property bool dialogVisible: Boolean(polkitAgent.isActive && !dismissed)
  readonly property bool showFingerprintBadge: fingerprintConfigured && dialogVisible && !responseRequired && !submitted && !errorFlash
  readonly property string programBadge: Model.extractProgramName(currentMessage)
  readonly property string headingText: Model.friendlyTitle(currentMessage, currentLabel, strings.t("pk.title"))

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function resetFields() {
    currentMessage = ""
    currentLabel = ""
    currentSupplementary = ""
    responseRequired = false
    responseVisible = false
    submitted = false
    showPassword = false
    errorFlash = false
    passwordInput.text = ""
  }

  function syncFromFlow() {
    var flow = polkitAgent.flow
    if (!flow) return
    currentMessage = Model.sanitizeLine(flow.message || "", 260)
    currentSupplementary = Model.sanitizeLine(flow.supplementaryMessage || "", 180)
    responseRequired = !!flow.isResponseRequired
    responseVisible = !!flow.responseVisible
    if (responseRequired) submitted = false
  }

  function beginFlow() {
    dismissed = false
    submitted = false
    showPassword = false
    errorFlash = false
    passwordInput.text = ""
    syncFromFlow()
    var matched = Model.matchExpectedLabel(currentMessage, expected, Date.now())
    currentLabel = matched
    if (matched) expected = null
    Qt.callLater(function() {
      if (root.dialogVisible) passwordInput.forceActiveFocus()
    })
  }

  function dismiss() {
    dismissed = true
    resetFields()
  }

  function cancel() {
    var flow = polkitAgent.flow
    dismissed = true
    resetFields()
    if (flow && typeof flow.cancelAuthenticationRequest === "function") {
      flow.cancelAuthenticationRequest()
    }
  }

  function submit() {
    var flow = polkitAgent.flow
    if (!flow || !flow.isResponseRequired || submitted) return
    submitted = true
    errorFlash = false
    var secret = passwordInput.text
    passwordInput.text = ""
    flow.submit(secret)
    secret = ""
  }

  function triggerFailure() {
    submitted = false
    errorFlash = true
    passwordInput.text = ""
    errorResetTimer.restart()
    shakeAnim.restart()
    Qt.callLater(function() {
      if (root.dialogVisible) passwordInput.forceActiveFocus()
    })
  }

  Timer {
    id: errorResetTimer
    interval: 1600
    repeat: false
    onTriggered: root.errorFlash = false
  }

  SequentialAnimation {
    id: shakeAnim
    NumberAnimation { target: root; property: "shakeOffset"; to: -8; duration: Style.duration(40); easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 8; duration: Style.duration(50); easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: -5; duration: Style.duration(40); easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: Style.duration(45); easing.type: Easing.OutQuad }
  }

  FileView {
    id: pamFile
    path: "/etc/pam.d/polkit-1"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.fingerprintConfigured = Model.hasFingerprintPam(String(text() || ""))
    onLoadFailed: root.fingerprintConfigured = false
  }

  PolkitAgent {
    id: polkitAgent
    path: "/org/opro/PolkitAgent"

    onAuthenticationRequestStarted: root.beginFlow()
    onIsActiveChanged: {
      if (isActive) root.syncFromFlow()
      else {
        root.dismissed = false
        root.resetFields()
      }
    }
  }

  Connections {
    target: polkitAgent.flow

    function onIsResponseRequiredChanged() {
      root.syncFromFlow()
      if (!polkitAgent.flow || !polkitAgent.flow.isResponseRequired) passwordInput.text = ""
      Qt.callLater(function() {
        if (root.dialogVisible) passwordInput.forceActiveFocus()
      })
    }
    function onResponseVisibleChanged() { root.syncFromFlow() }
    function onSupplementaryMessageChanged() { root.syncFromFlow() }
    function onAuthenticationFailed() {
      root.syncFromFlow()
      root.triggerFailure()
    }
    function onAuthenticationSucceeded() { root.dismiss() }
  }

  ShellIpc {
    target: "omarchy.polkit"
    function ping(): string { return "ok" }
    function expect(program: string, label: string): string {
      root.expected = {
        program: Model.sanitizeLine(program, 200),
        label: Model.sanitizeLine(label, 140),
        until: Date.now() + 60000
      }
      return "ok"
    }
  }

  OverlayWindow {
    id: overlay
    shown: root.dialogVisible
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "omarchy-polkit"

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.50)

      MouseArea {
        anchors.fill: parent
      }

      Rectangle {
        id: card
        width: Math.min(Style.space(390), parent.width - Style.space(48))
        implicitHeight: cardCol.implicitHeight + Style.space(36)
        height: implicitHeight
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: root.shakeOffset
        radius: Style.space(16)
        color: Commons.Color.popups.background
        border.width: 1
        border.color: root.errorFlash
          ? Commons.Color.urgent
          : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.48)

        Column {
          id: cardCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(18)
          spacing: Style.space(14)

          // Header: lock badge + title + program chip
          Row {
            width: parent.width
            spacing: Style.space(12)

            Rectangle {
              width: Style.space(40)
              height: Style.space(40)
              radius: Style.space(11)
              anchors.verticalCenter: parent.verticalCenter
              color: Qt.rgba((root.errorFlash ? Commons.Color.urgent : Commons.Color.accent).r,
                             (root.errorFlash ? Commons.Color.urgent : Commons.Color.accent).g,
                             (root.errorFlash ? Commons.Color.urgent : Commons.Color.accent).b, 0.18)
              border.width: 1
              border.color: Qt.rgba((root.errorFlash ? Commons.Color.urgent : Commons.Color.accent).r,
                                    (root.errorFlash ? Commons.Color.urgent : Commons.Color.accent).g,
                                    (root.errorFlash ? Commons.Color.urgent : Commons.Color.accent).b, 0.45)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u{F033E}"
                color: root.errorFlash ? Commons.Color.urgent : Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.space(19)
              }
            }

            Column {
              width: Math.max(Style.space(120), parent.width - Style.space(52))
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(3)

              Text {
                width: parent.width
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: root.headingText
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.subtitle
                font.bold: true
              }

              Text {
                width: parent.width
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: root.errorFlash
                  ? strings.t("pk.failed")
                  : (root.currentSupplementary || strings.t("pk.subtitle"))
                color: root.errorFlash
                  ? Commons.Color.urgent
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.68)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
          }

          Rectangle {
            visible: root.programBadge.length > 0
            implicitWidth: progLbl.implicitWidth + Style.space(14)
            height: Style.space(22)
            radius: Style.space(6)
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

            Text {
              id: progLbl
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.programBadge
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.80)
              font.family: "monospace"
              font.pixelSize: Math.max(10, Style.font.caption - 1)
            }
          }

          Rectangle {
            visible: root.showFingerprintBadge
            width: parent.width
            height: Style.space(52)
            radius: Style.space(10)
            color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.14)
            border.width: 1
            border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.36)

            Row {
              anchors.centerIn: parent
              spacing: Style.space(10)
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "\u{F0237}"
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.space(22)
                SequentialAnimation on opacity {
                  running: root.showFingerprintBadge
                  loops: Animation.Infinite
                  NumberAnimation { from: 0.45; to: 1.0; duration: Style.duration(900); easing.type: Easing.InOutQuad }
                  NumberAnimation { from: 1.0; to: 0.45; duration: Style.duration(900); easing.type: Easing.InOutQuad }
                }
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: strings.t("pk.touchFingerprint")
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.weight: Font.DemiBold
              }
            }
          }

          // Password input with visibility toggle
          Rectangle {
            width: parent.width
            height: Style.space(40)
            radius: Style.space(9)
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
            border.width: 1
            border.color: passwordInput.activeFocus
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)

            TextInput {
              id: passwordInput
              anchors.left: parent.left
              anchors.right: eyeBtn.left
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(12)
              anchors.rightMargin: Style.space(6)
              enabled: !root.submitted
              echoMode: (root.responseVisible || root.showPassword) ? TextInput.Normal : TextInput.Password
              color: Commons.Color.popups.text
              selectionColor: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              clip: true
              onAccepted: root.submit()
              Keys.onEscapePressed: root.cancel()

              Text {
                visible: passwordInput.text.length === 0
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: strings.t("pk.passwordPlaceholder")
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.45)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }
            }

            Rectangle {
              id: eyeBtn
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.rightMargin: Style.space(6)
              width: Style.space(28)
              height: Style.space(28)
              radius: Style.space(6)
              color: eyeMa.containsMouse
                ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
                : "transparent"

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.showPassword ? "\u{F06D1}" : "\u{F06D0}"
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              MouseArea {
                id: eyeMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.showPassword = !root.showPassword
              }
            }
          }

          // Footer buttons
          Row {
            anchors.right: parent.right
            spacing: Style.space(8)

            Rectangle {
              implicitWidth: cancelLbl.implicitWidth + Style.space(24)
              height: Style.space(34)
              radius: Style.space(8)
              color: cancelMa.containsMouse
                ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
              border.width: 1
              border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

              Text {
                id: cancelLbl
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: strings.t("pk.cancel")
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.weight: Font.DemiBold
              }

              MouseArea {
                id: cancelMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.cancel()
              }
            }

            Rectangle {
              implicitWidth: okLbl.implicitWidth + Style.space(26)
              height: Style.space(34)
              radius: Style.space(8)
              opacity: root.submitted ? 0.6 : 1.0
              color: okMa.containsMouse
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.92)
                : Commons.Color.accent

              Text {
                id: okLbl
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.submitted ? strings.t("pk.verifying") : strings.t("pk.authenticate")
                color: "#0b1018"
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }

              MouseArea {
                id: okMa
                anchors.fill: parent
                enabled: !root.submitted
                hoverEnabled: true
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.submit()
              }
            }
          }
        }
      }
    }
  }
}
