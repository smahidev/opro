import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DesktopWidgetsModel.js" as DWModel

Item {
  id: root

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string xdgConfig: Quickshell.env("XDG_CONFIG_HOME") || (homeDir + "/.config")
  readonly property string xdgState: Quickshell.env("XDG_STATE_HOME") || (homeDir + "/.local/state")
  readonly property string xdgCache: Quickshell.env("XDG_CACHE_HOME") || (homeDir + "/.cache")
  readonly property string configDir: Quickshell.env("OPRO_CONFIG_DIR") || (xdgConfig + "/omarchy")
  readonly property string stateDir: Quickshell.env("OPRO_STATE_DIR") || (xdgState + "/omarchy")

  property bool widgetsEnabled: false
  property string widgetPosition: "top-right"
  property bool use24h: true
  property string timeText: "--:--"
  property string periodText: ""
  property string dateText: ""
  property var weather: ({ valid: false, tempC: 0, tempF: 0, condition: "", city: "", icon: "\u{F0590}" })
  property string notePreview: ""
  property var prevCpuSample: null
  property int cpuPercent: 0
  property int ramPercent: 0
  property real ramUsedGb: 0
  property real ramTotalGb: 0
  property var rawFeatures: ({})

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function updateClock() {
    var now = new Date()
    var parts = DWModel.formatClockParts(now, root.use24h)
    root.timeText = parts.timeText
    root.periodText = parts.periodText
    try {
      var loc = Qt.locale(Commons.I18n.formatLocale)
      root.dateText = now.toLocaleDateString(loc, "dddd, d MMM")
    } catch (e) {
      root.dateText = now.toDateString()
    }
  }

  function applyFeaturesText(text) {
    try {
      var obj = JSON.parse(String(text || "{}"))
      if (obj && typeof obj === "object") root.rawFeatures = obj
    } catch (e) {}
    var cfg = DWModel.parseFeaturesJson(text)
    root.widgetsEnabled = cfg.enabled
    root.widgetPosition = cfg.position
    if (cfg.enabled) {
      root.updateClock()
      weatherFile.reload()
      noteFile.reload()
      vitalsProc.running = true
    }
  }

  function persistEnabled(nextVal) {
    var nextObj = Object.assign({}, root.rawFeatures)
    nextObj.desktopWidgetsEnabled = !!nextVal
    if (!nextObj.desktopWidgetsPosition) nextObj.desktopWidgetsPosition = root.widgetPosition
    root.widgetsEnabled = !!nextVal
    var payload = JSON.stringify(nextObj, null, 2)
    writeProc.command = ["python3", "-c", "import os,sys; p=sys.argv[1]; os.makedirs(os.path.dirname(p), exist_ok=True); t=p+'.tmp'; open(t,'w').write(sys.argv[2]); os.replace(t,p)", root.configDir + "/opro-features.json", payload]
    writeProc.running = true
    if (root.widgetsEnabled) {
      root.updateClock()
      vitalsProc.running = true
    }
  }

  FileView {
    id: featuresFile
    path: root.configDir + "/opro-features.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.applyFeaturesText(text())
  }

  FileView {
    id: weatherFile
    path: root.xdgCache + "/opro/weather.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.weather = DWModel.parseWeatherCache(text())
  }

  FileView {
    id: noteFile
    path: root.stateDir + "/opro-drawer-notes.txt"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.notePreview = DWModel.sanitizeNotePreview(text())
  }

  Timer {
    id: clockTimer
    interval: 15000
    repeat: true
    running: root.widgetsEnabled
    triggeredOnStart: true
    onTriggered: root.updateClock()
  }

  Timer {
    id: vitalsTimer
    interval: 3000
    repeat: true
    running: root.widgetsEnabled
    onTriggered: {
      if (!vitalsProc.running) vitalsProc.running = true
    }
  }

  Process {
    id: vitalsProc
    command: ["sh", "-c", "if [ -x \"$HOME/.local/bin/opro-probe\" ]; then exec \"$HOME/.local/bin/opro-probe\" desktop-vitals; elif command -v opro-probe >/dev/null 2>&1; then exec opro-probe desktop-vitals; fi; head -n 1 /proc/stat; echo '---'; grep -E '^(MemTotal|MemAvailable):' /proc/meminfo"]
    stdout: StdioCollector {
      onStreamFinished: {
        var chunks = String(text || "").split("---")
        var curr = DWModel.parseCpuSample(chunks[0] || "")
        if (curr) {
          root.cpuPercent = DWModel.computeCpuPercent(root.prevCpuSample, curr)
          root.prevCpuSample = curr
        }
        var mem = DWModel.parseMemInfo(chunks[1] || "")
        root.ramPercent = mem.percent
        root.ramUsedGb = mem.usedGb
        root.ramTotalGb = mem.totalGb
      }
    }
  }

  Process {
    id: writeProc
  }

  Process {
    id: launchProc
  }

  ShellIpc {
    target: "desktop-widgets"
    function toggle(): string { root.persistEnabled(!root.widgetsEnabled); return "ok" }
    function enable(): string { root.persistEnabled(true); return "ok" }
    function disable(): string { root.persistEnabled(false); return "ok" }
    function state(): string { return root.widgetsEnabled ? "enabled" : "disabled" }
    function ping(): string { return "ok" }
  }

  PanelWindow {
    id: overlay
    visible: root.widgetsEnabled
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "opro-desktop-widgets"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
      top: true
      right: root.widgetPosition !== "top-left"
      left: root.widgetPosition === "top-left"
    }
    margins {
      top: Style.space(62)
      right: Style.space(22)
      left: Style.space(22)
    }

    implicitWidth: Style.space(252)
    implicitHeight: stack.implicitHeight

    Column {
      id: stack
      width: parent.width
      spacing: Style.space(10)

      // Clock & Date Card
      Rectangle {
        width: parent.width
        implicitHeight: clockCol.implicitHeight + Style.space(26)
        radius: Style.space(16)
        color: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 0.72)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

        Column {
          id: clockCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.margins: Style.space(16)
          spacing: Style.space(2)

          Row {
            spacing: Style.space(6)
            Text {
              textFormat: Text.PlainText
              text: root.timeText
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.space(42)
              font.weight: Font.DemiBold
            }
            Text {
              visible: root.periodText.length > 0
              textFormat: Text.PlainText
              text: root.periodText
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
              anchors.baseline: parent.children[0].baseline
            }
          }
          Text {
            textFormat: Text.PlainText
            text: root.dateText
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
        }
      }

      // Weather Card (shown when cache exists)
      Rectangle {
        visible: root.weather.valid
        width: parent.width
        implicitHeight: weatherRow.implicitHeight + Style.space(22)
        radius: Style.space(14)
        color: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 0.68)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

        Row {
          id: weatherRow
          anchors.fill: parent
          anchors.margins: Style.space(12)
          spacing: Style.space(10)

          Text {
            textFormat: Text.PlainText
            text: root.weather.icon
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.space(22)
            anchors.verticalCenter: parent.verticalCenter
          }
          Column {
            spacing: Style.space(1)
            anchors.verticalCenter: parent.verticalCenter
            Text {
              textFormat: Text.PlainText
              text: Commons.I18n.formatNumber(root.weather.tempC) + "°C"
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }
            Text {
              textFormat: Text.PlainText
              text: root.weather.condition + (root.weather.city.length > 0 ? " • " + root.weather.city : "")
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.68)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
              width: Style.space(180)
            }
          }
        }
      }

      // System Vitals Card
      Rectangle {
        width: parent.width
        implicitHeight: vitalsCol.implicitHeight + Style.space(24)
        radius: Style.space(14)
        color: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 0.68)
        border.width: 1
        border.color: vitalsMouse.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

        Column {
          id: vitalsCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(12)
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: strings.t("dw.vitals")
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          Column {
            width: parent.width
            spacing: Style.space(3)
            Row {
              width: parent.width
              Text {
                textFormat: Text.PlainText
                text: strings.t("dw.cpu")
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                width: parent.width / 2
              }
              Text {
                textFormat: Text.PlainText
                text: Commons.I18n.formatNumber(root.cpuPercent) + "%"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                horizontalAlignment: Text.AlignRight
                width: parent.width / 2
              }
            }
            Rectangle {
              width: parent.width
              height: Style.space(5)
              radius: Style.space(3)
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
              Rectangle {
                width: Math.max(Style.space(4), parent.width * (root.cpuPercent / 100.0))
                height: parent.height
                radius: Style.space(3)
                color: Commons.Color.accent
                Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
              }
            }
          }

          Column {
            width: parent.width
            spacing: Style.space(3)
            Row {
              width: parent.width
              Text {
                textFormat: Text.PlainText
                text: strings.t("dw.ram")
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                width: parent.width / 2
              }
              Text {
                textFormat: Text.PlainText
                text: Commons.I18n.formatNumber(root.ramPercent) + "%"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                horizontalAlignment: Text.AlignRight
                width: parent.width / 2
              }
            }
            Rectangle {
              width: parent.width
              height: Style.space(5)
              radius: Style.space(3)
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
              Rectangle {
                width: Math.max(Style.space(4), parent.width * (root.ramPercent / 100.0))
                height: parent.height
                radius: Style.space(3)
                color: Commons.Color.accent
                Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
              }
            }
          }
        }

        MouseArea {
          id: vitalsMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            launchProc.command = ["opro-monitor"]
            launchProc.running = true
          }
        }
      }

      // Quick Note Card (shown when note is non-empty)
      Rectangle {
        visible: root.notePreview.length > 0
        width: parent.width
        implicitHeight: noteCol.implicitHeight + Style.space(22)
        radius: Style.space(14)
        color: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 0.68)
        border.width: 1
        border.color: noteMouse.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

        Column {
          id: noteCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(12)
          spacing: Style.space(4)

          Text {
            textFormat: Text.PlainText
            text: strings.t("dw.quickNote")
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
          Text {
            textFormat: Text.PlainText
            text: root.notePreview
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
            width: parent.width
            maximumLineCount: 4
            elide: Text.ElideRight
          }
        }

        MouseArea {
          id: noteMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            launchProc.command = ["opro-shell-ipc", "shell", "toggle", "opro.drawer"]
            launchProc.running = true
          }
        }
      }
    }
  }
}
