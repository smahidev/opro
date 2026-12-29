import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd
import Quickshell.Wayland

// Frosted-glass Opro GUI login screen for greetd + Hyprland + Quickshell.
ShellRoot {
  id: root

  readonly property string user: Quickshell.env("OPRO_GREETER_USER") || "user"
  readonly property var sessionCmd: ["/usr/share/opro/greeter/session"]
  readonly property string bgPath: "/usr/share/opro/greeter/background.jpg"

  readonly property var layoutCodes: {
    const raw = String(Quickshell.env("OPRO_GREETER_KB_LAYOUTS") || "us,fr")
    const parts = raw.split(",").map(s => s.trim().toLowerCase()).filter(s => s.length > 0)
    return parts.length > 0 ? parts : ["us", "fr"]
  }
  property int activeLayoutIndex: 0

  function layoutLabel(code) {
    const c = String(code || "").toLowerCase()
    const labels = {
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
    return labels[c] || c.toUpperCase()
  }

  function switchLayout(idx) {
    const n = root.layoutCodes.length
    if (n === 0) return
    const target = ((Number(idx) % n) + n) % n
    root.activeLayoutIndex = target
    kbSwitchProc.command = ["hyprctl", "switchxkblayout", "all", String(target)]
    kbSwitchProc.running = false
    kbSwitchProc.running = true
  }

  function nextLayout() {
    root.switchLayout(root.activeLayoutIndex + 1)
  }

  Process {
    id: kbSwitchProc
    onExited: {
      if (!kbSyncProc.running) kbSyncProc.running = true
    }
  }

  Process {
    id: kbSyncProc
    command: ["hyprctl", "-j", "devices"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          const data = JSON.parse(String(text || "{}"))
          const kbs = Array.isArray(data.keyboards) ? data.keyboards : []
          let mainKb = null
          for (let i = 0; i < kbs.length; i++) {
            if (kbs[i] && kbs[i].main) {
              mainKb = kbs[i]
              break
            }
          }
          if (!mainKb && kbs.length > 0) mainKb = kbs[0]
          if (mainKb && typeof mainKb.active_layout_index === "number") {
            const idx = Math.max(0, Math.min(root.layoutCodes.length - 1, mainKb.active_layout_index))
            root.activeLayoutIndex = idx
          }
        } catch (e) {
        }
      }
    }
  }

  Timer {
    interval: 1200
    repeat: true
    running: root.layoutCodes.length > 1
    onTriggered: if (!kbSyncProc.running) kbSyncProc.running = true
  }

  Component.onCompleted: {
    if (!kbSyncProc.running) kbSyncProc.running = true
  }

  property bool authenticating: false
  property bool showPassword: false
  property bool sawAuthFailure: false
  property string errorText: ""
  property string infoText: ""
  property string pendingPassword: ""
  property real progress: 0
  property date now: new Date()

  Timer {
    interval: 15000
    repeat: true
    running: true
    onTriggered: root.now = new Date()
  }

  NumberAnimation {
    id: progressAnim
    target: root
    property: "progress"
    from: 0
    to: 0.85
    duration: 8000
    easing.type: Easing.OutQuad
  }

  function submitPassword(pw) {
    if (authenticating || !pw) return
    errorText = ""
    infoText = ""
    sawAuthFailure = false
    pendingPassword = pw
    authenticating = true
    progressAnim.restart()
    Greetd.createSession(root.user)
  }

  function resetAuth(msg) {
    pendingPassword = ""
    authenticating = false
    progressAnim.stop()
    progress = 0
    errorText = msg || "Incorrect password. Please try again."
  }

  Connections {
    target: Greetd

    function onAuthMessage(message, error, responseRequired, echoResponse) {
      if (!responseRequired) {
        if (message) root.infoText = message
        return
      }
      if (root.pendingPassword === "") {
        Greetd.cancelSession()
        root.resetAuth(message || "Authentication failed.")
        return
      }
      Greetd.respond(root.pendingPassword)
      root.pendingPassword = ""
    }

    function onReadyToLaunch() {
      Greetd.launch(root.sessionCmd, [], true)
    }

    function onLaunched() {
      Qt.quit()
    }

    function onAuthFailure(message) {
      root.sawAuthFailure = true
      root.resetAuth(root.infoText || "Incorrect password. Please try again.")
    }

    function onError(error) {
      // Quickshell follows auth_error with cancel_session on an already-closed worker,
      // emitting a spurious Connection refused error. Preserve the real auth failure text.
      if (root.sawAuthFailure && !root.authenticating) {
        root.sawAuthFailure = false
        return
      }
      root.resetAuth(error || "Unable to start login session.")
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      required property var modelData
      screen: modelData
      visible: true
      color: "#0b101c"
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "opro-greeter"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }

      // Deep sapphire gradient fallback
      Rectangle {
        anchors.fill: parent
        gradient: Gradient {
          GradientStop { position: 0.0; color: "#0b101c" }
          GradientStop { position: 0.55; color: "#10182a" }
          GradientStop { position: 1.0; color: "#141d30" }
        }
      }

      // Theme wallpaper when installed into /usr/share/opro/greeter/background.jpg
      Image {
        anchors.fill: parent
        source: "file://" + root.bgPath
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: status === Image.Ready
      }

      // Frosted dark vignette for legibility
      Rectangle {
        anchors.fill: parent
        gradient: Gradient {
          GradientStop { position: 0.0; color: "#66060910" }
          GradientStop { position: 0.5; color: "#4d080c16" }
          GradientStop { position: 1.0; color: "#9905070e" }
        }
      }

      // Clicking anywhere on the background returns focus to the password input
      MouseArea {
        anchors.fill: parent
        onClicked: pwInput.forceActiveFocus()
      }

      // Top clock & date
      Column {
        anchors.top: parent.top
        anchors.topMargin: Math.round(parent.height * 0.12)
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 4

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: Qt.formatDateTime(root.now, "HH:mm")
          color: "#eef2fa"
          font.family: "JetBrainsMono Nerd Font"
          font.pixelSize: 64
          font.weight: Font.DemiBold
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: Qt.formatDateTime(root.now, "dddd, d MMMM")
          color: "#c8d3e8"
          font.family: "JetBrainsMono Nerd Font"
          font.pixelSize: 16
          font.weight: Font.Medium
        }
      }

      // Centered frosted-glass sign-in card
      Rectangle {
        id: card
        width: 360
        height: cardCol.implicitHeight + 48
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 28
        radius: 20
        color: "#b80f1420"
        border.width: 1
        border.color: "#33ffffff"

        Rectangle {
          anchors.top: parent.top
          anchors.topMargin: 1
          anchors.horizontalCenter: parent.horizontalCenter
          width: parent.width - 40
          height: 1
          color: "#38ffffff"
        }

        Column {
          id: cardCol
          anchors.fill: parent
          anchors.margins: 24
          spacing: 14

          // Opro vector emblem
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 52
            height: 52
            radius: 26
            color: "#225e9eff"
            border.width: 2
            border.color: "#5e9eff"

            Rectangle {
              anchors.centerIn: parent
              width: 16
              height: 16
              radius: 8
              color: "#5e9eff"
            }
          }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Opro"
            color: "#eef2fa"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 20
            font.weight: Font.Bold
          }

          // Active user pill
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            height: 30
            width: userRow.implicitWidth + 24
            radius: 15
            color: "#1effffff"
            border.width: 1
            border.color: "#26ffffff"

            Row {
              id: userRow
              anchors.centerIn: parent
              spacing: 8

              Text {
                text: "●"
                color: "#4cd98e"
                font.pixelSize: 9
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                text: root.user
                color: "#eef2fa"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 13
                font.weight: Font.Medium
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }

          // Password input
          Rectangle {
            width: parent.width
            height: 44
            radius: 12
            color: "#22ffffff"
            border.width: 1.5
            border.color: root.errorText !== "" ? "#ff6b7a" : (pwInput.activeFocus ? "#5e9eff" : "#2effffff")

            TextInput {
              id: pwInput
              anchors.left: parent.left
              anchors.right: eyeBtn.left
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: 14
              anchors.rightMargin: 8
              focus: true
              enabled: !root.authenticating
              echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
              color: "#eef2fa"
              selectionColor: "#5e9eff"
              font.family: "JetBrainsMono Nerd Font"
              font.pixelSize: 14
              clip: true

              onAccepted: {
                const val = text
                text = ""
                root.submitPassword(val)
              }
              onTextEdited: if (root.errorText !== "") root.errorText = ""
              onEnabledChanged: if (enabled) Qt.callLater(function() { pwInput.forceActiveFocus() })
              Keys.onEscapePressed: {
                text = ""
                root.errorText = ""
              }
              Keys.onBacktabPressed: function(event) {
                event.accepted = true
                root.nextLayout()
              }
              Component.onCompleted: Qt.callLater(function() { pwInput.forceActiveFocus() })

              Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                text: root.authenticating ? "Signing in..." : "Enter password"
                color: "#8fa0bd"
                font: pwInput.font
                visible: pwInput.text.length === 0
              }
            }

            Rectangle {
              id: eyeBtn
              width: 32
              height: 32
              radius: 8
              anchors.right: parent.right
              anchors.rightMargin: 6
              anchors.verticalCenter: parent.verticalCenter
              color: eyeMouse.containsMouse ? "#26ffffff" : "transparent"

              Text {
                anchors.centerIn: parent
                text: root.showPassword ? "◉" : "○"
                color: "#b9c6de"
                font.pixelSize: 14
              }

              MouseArea {
                id: eyeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.showPassword = !root.showPassword
              }
            }
          }

          // Sign-in button
          Rectangle {
            width: parent.width
            height: 40
            radius: 12
            color: root.authenticating ? "#665e9eff" : (submitMouse.containsMouse ? "#74adff" : "#5e9eff")

            Text {
              anchors.centerIn: parent
              text: root.authenticating ? "Signing in…" : "Sign In"
              color: "#09111f"
              font.family: "JetBrainsMono Nerd Font"
              font.pixelSize: 13
              font.weight: Font.Bold
            }

            MouseArea {
              id: submitMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                const val = pwInput.text
                pwInput.text = ""
                root.submitPassword(val)
              }
            }
          }

          // Progress bar while signing in
          Rectangle {
            visible: root.authenticating
            width: parent.width
            height: 4
            radius: 2
            color: "#22ffffff"

            Rectangle {
              height: parent.height
              radius: 2
              width: Math.max(8, parent.width * root.progress)
              color: "#5e9eff"
            }
          }

          // Inline error
          Text {
            visible: root.errorText !== ""
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.errorText
            color: "#ff8591"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 12
          }
        }
      }

      // Bottom-left frosted-glass QWERTY / AZERTY keyboard layout switcher
      Column {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 24
        spacing: 6

        Rectangle {
          height: 36
          width: kbRow.implicitWidth + 12
          radius: 18
          color: "#1cffffff"
          border.width: 1
          border.color: "#2effffff"

          Row {
            id: kbRow
            anchors.centerIn: parent
            spacing: 4

            Text {
              text: "⌨"
              color: "#c8d3e8"
              font.pixelSize: 14
              anchors.verticalCenter: parent.verticalCenter
              leftPadding: 6
              rightPadding: 2
            }

            Repeater {
              model: root.layoutCodes

              delegate: Rectangle {
                required property string modelData
                required property int index
                readonly property bool active: index === root.activeLayoutIndex

                height: 26
                width: kbLbl.implicitWidth + 18
                radius: 13
                anchors.verticalCenter: parent.verticalCenter
                color: active ? "#5e9eff" : (kbMouse.containsMouse ? "#28ffffff" : "transparent")

                Text {
                  id: kbLbl
                  anchors.centerIn: parent
                  text: root.layoutLabel(modelData)
                  color: active ? "#09111f" : "#dce5f5"
                  font.family: "JetBrainsMono Nerd Font"
                  font.pixelSize: 11
                  font.weight: active ? Font.Bold : Font.Medium
                }

                MouseArea {
                  id: kbMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.switchLayout(index)
                    pwInput.forceActiveFocus()
                  }
                }
              }
            }
          }
        }

        Text {
          visible: root.layoutCodes.length > 1
          leftPadding: 8
          text: "Shift+Tab or Alt+Shift to switch"
          color: "#9aaac6"
          font.family: "JetBrainsMono Nerd Font"
          font.pixelSize: 10
        }
      }

      // Bottom-right power controls
      Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 24
        spacing: 10

        Rectangle {
          height: 36
          width: rebootLbl.implicitWidth + 28
          radius: 18
          color: rebootMouse.containsMouse ? "#33ffffff" : "#1cffffff"
          border.width: 1
          border.color: "#2effffff"

          Text {
            id: rebootLbl
            anchors.centerIn: parent
            text: "↻ Reboot"
            color: "#e6ecf7"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 12
            font.weight: Font.Medium
          }

          MouseArea {
            id: rebootMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Quickshell.execDetached(["systemctl", "reboot"])
          }
        }

        Rectangle {
          height: 36
          width: powerLbl.implicitWidth + 28
          radius: 18
          color: powerMouse.containsMouse ? "#44ff6b7a" : "#1cffffff"
          border.width: 1
          border.color: powerMouse.containsMouse ? "#88ff6b7a" : "#2effffff"

          Text {
            id: powerLbl
            anchors.centerIn: parent
            text: "⏻ Power Off"
            color: "#eef2fa"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 12
            font.weight: Font.Medium
          }

          MouseArea {
            id: powerMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Quickshell.execDetached(["systemctl", "poweroff"])
          }
        }
      }
    }
  }
}
