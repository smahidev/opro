import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "opro.workspace-pills"

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isMacos: styleMode === "macos"
  readonly property bool isWindows: styleMode === "windows"

  readonly property bool isPrimaryScreen: {
    var win = root.QsWindow ? root.QsWindow.window : null
    var scr = win ? win.screen : null
    var screens = Quickshell.screens || []
    return !scr || screens.length === 0 || scr === screens[0]
  }
  readonly property int slots: 10
  readonly property var monitor: {
    var _mons = Hyprland.monitors ? Hyprland.monitors.values : []
    var win = root.QsWindow ? root.QsWindow.window : null
    var scr = win ? win.screen : null
    var found = scr ? Hyprland.monitorFor(scr) : null
    if (found) return found
    if (scr && _mons && _mons.length > 0) {
      for (var i = 0; i < _mons.length; i++) {
        if (_mons[i] && _mons[i].name === scr.name) return _mons[i]
      }
    }
    return Hyprland.focusedMonitor
  }
  readonly property string monitorName: root.monitor ? root.monitor.name : ""

  function luaEscape(value) {
    return String(value || "").replace(/\\/g, "\\\\").replace(/"/g, "\\\"")
  }

  // Per-monitor workspace block assignments.
  property var blocks: ({})

  function readBlocks(text) {
    var next = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 3 && fields[1] !== "") next[fields[1]] = parseInt(fields[0], 10)
    }
    root.blocks = next
  }

  FileView {
    path: (Quickshell.env("OPRO_STATE_DIR") || ((Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/opro")) + "/monitors/workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readBlocks(text())
    onLoadFailed: root.readBlocks("")
  }

  function blockOf(id) {
    return Math.floor((id - 1) / root.slots)
  }

  function slotOf(id) {
    return (id - 1) % root.slots + 1
  }

  function activeWorkspaceId() {
    return root.monitor && root.monitor.activeWorkspace ? root.monitor.activeWorkspace.id : -1
  }

  readonly property int activeId: {
    var id = activeWorkspaceId()
    return id > 0 ? id : 1
  }

  readonly property int block: {
    var b = root.blocks[root.monitorName]
    if (b !== undefined) return b
    var id = activeWorkspaceId()
    return id > 0 ? root.blockOf(id) : 0
  }

  function workspaceById(id) {
    var vals = Hyprland.workspaces ? Hyprland.workspaces.values : []
    for (var i = 0; i < vals.length; i++) {
      if (vals[i] && vals[i].id === id) return vals[i]
    }
    return null
  }

  function isOccupied(id) {
    var ws = workspaceById(id)
    return ws !== null && ws.toplevels && ws.toplevels.values && ws.toplevels.values.length > 0
  }

  readonly property var workspaceList: {
    var base = root.block * root.slots
    var ids = [base + 1, base + 2, base + 3, base + 4, base + 5]
    var guests = []
    var vals = Hyprland.workspaces ? Hyprland.workspaces.values : []
    for (var i = 0; i < vals.length; i++) {
      var id = vals[i] ? vals[i].id : -1
      if (id <= 0) continue
      if (root.blockOf(id) === root.block) {
        if (ids.indexOf(id) === -1) ids.push(id)
      } else if (vals[i].monitor && vals[i].monitor.name === root.monitorName) {
        guests.push(id)
      }
    }
    ids.sort(function(a, b) { return a - b })
    guests.sort(function(a, b) { return a - b })
    return ids.concat(guests)
  }

  function nextFreeWorkspace() {
    var base = root.block * root.slots
    for (var slot = 1; slot <= root.slots; slot++) {
      if (!isOccupied(base + slot)) return base + slot
    }
    var curSlot = root.slotOf(root.activeId)
    return base + (curSlot < root.slots ? curSlot + 1 : 1)
  }

  function focusWorkspace(id) {
    if (root.blockOf(id) === root.block && root.monitorName) {
      Hyprland.dispatch("opro_workspaces.focus(" + root.slotOf(id) + ", \"" + root.luaEscape(root.monitorName) + "\")")
    } else {
      Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + id + "\" })")
    }
  }

  property real wheelAccumulator: 0

  function scrollWorkspaces(delta) {
    var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
    root.wheelAccumulator = wheel.remainder
    if (wheel.steps === 0) return

    var ids = root.workspaceList
    var index = ids.indexOf(root.activeWorkspaceId())
    if (index === -1) return
    var target = ids[Util.clamp(index - wheel.steps, 0, ids.length - 1)]
    if (target !== ids[index]) root.focusWorkspace(target)
  }

  // 3-mode workspace layout (dwindle / floating / scrolling), synced via opro-exec.
  property string layoutMode: "dwindle"
  property var modeCache: ({})
  property int modeGeneration: 0
  property int modeProcWorkspace: -1
  property int modeProcGeneration: 0
  property bool modeStale: false

  function modeGlyph(mode) {
    if (mode === "scrolling") return "\u{F0765}"
    if (mode === "floating") return "\u{F0536}"
    return "\u{F14FB}"
  }

  function modeLabel(mode) {
    if (mode === "scrolling") return strings.t("ws.scrolling")
    if (mode === "floating") return strings.t("ws.floating")
    return strings.t("ws.tiling")
  }

  function nextMode(current, reverse) {
    if (reverse) {
      if (current === "dwindle") return "scrolling"
      if (current === "scrolling") return "floating"
      return "dwindle"
    }
    if (current === "dwindle") return "floating"
    if (current === "floating") return "scrolling"
    return "dwindle"
  }

  function showActiveMode() {
    var id = root.activeWorkspaceId()
    if (id === -1) return
    var mode = root.modeCache[id]
    if (mode !== undefined) root.layoutMode = mode
    else readMode()
  }

  function readMode() {
    if (modeProc.running) {
      root.modeStale = true
      return
    }
    var id = root.activeWorkspaceId()
    if (id === -1) return
    root.modeProcWorkspace = id
    root.modeProcGeneration = root.modeGeneration
    modeProc.command = ["bash", "-lc", "if command -v opro-exec >/dev/null 2>&1; then exec opro-exec layout-current \"$1\"; else echo tile; fi", "_", String(id)]
    modeProc.running = true
  }

  function refresh() {
    root.modeCache = ({})
    root.modeGeneration++
    readMode()
  }

  function cycleLayout(reverse) {
    if (!root.bar) return
    root.layoutMode = nextMode(root.layoutMode, reverse)
    var command = reverse
      ? "opro-exec layout-toggle back"
      : "opro-exec layout-toggle"
    if (root.monitor && !root.monitor.focused && root.monitorName !== "") {
      command = "hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ monitor = \"" + root.luaEscape(root.monitorName) + "\" })") + " >/dev/null && " + command
    }
    root.bar.run(command)
  }

  function openOverview() {
    if (!root.bar) return
    if (root.bar.shell && typeof root.bar.shell.toggle === "function"
        && root.bar.shell.toggle("opro.overview", "{}")) {
      return
    }
    root.bar.run("opro-shell-ipc shell toggle opro.overview")
  }

  Component.onCompleted: refresh()
  onMonitorChanged: root.showActiveMode()

  Connections {
    target: root.monitor
    function onActiveWorkspaceChanged() { root.showActiveMode() }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "configreloaded") root.refresh()
      if (!root.isPrimaryScreen) return
      var switched = name === "workspacev2"
      if (switched || name === "moveworkspacev2" || name === "changeworkspaceid") {
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
        if (typeof Hyprland.refreshToplevels === "function") Hyprland.refreshToplevels()
      }
    }
  }

  Process {
    id: modeProc
    stdout: StdioCollector {
      onStreamFinished: {
        var mode = String(text || "").trim()
        if (!mode || root.modeProcGeneration !== root.modeGeneration) return
        if (mode !== "dwindle" && mode !== "floating" && mode !== "scrolling") return
        root.modeCache[root.modeProcWorkspace] = mode
        if (root.modeProcWorkspace === root.activeWorkspaceId()) root.layoutMode = mode
      }
    }
    onExited: {
      if (!root.modeStale) return
      root.modeStale = false
      Qt.callLater(root.showActiveMode)
    }
  }

  // Receive layout refresh broadcasts from Super + L / opro-exec layout-toggle.
  ShellIpc {
    target: "opro.workspaces"

    function refresh(): void { root.broadcast("refresh") }
  }

  WheelHandler {
    enabled: !root.vertical
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    onWheel: function(event) {
      root.scrollWorkspaces(event.angleDelta.y)
      event.accepted = true
    }
  }

  implicitWidth: root.vertical ? root.barSize : (isMacos ? macRow.implicitWidth : (isWindows ? winRow.implicitWidth : hybridCapsule.implicitWidth))
  implicitHeight: root.vertical ? col.implicitHeight : root.barSize

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // macOS minimal dot indicators + compact 3-mode layout + overview button
  Row {
    id: macRow
    visible: !root.vertical && root.isMacos
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(6)

    Repeater {
      model: root.workspaceList

      delegate: Rectangle {
        id: macDot
        required property int modelData
        readonly property int pillSlot: root.slotOf(modelData)
        readonly property bool isActive: modelData === root.activeId
        readonly property bool occupied: root.isOccupied(modelData)

        anchors.verticalCenter: parent.verticalCenter
        width: isActive ? Style.space(16) : Style.space(6)
        height: Style.space(6)
        radius: height / 2
        color: isActive
          ? (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
          : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, occupied ? 0.55 : 0.25)

        Behavior on width {
          NumberAnimation { duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }

        MouseArea {
          anchors.fill: parent
          anchors.margins: -4
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: {
            if (root.bar && typeof root.bar.showTooltip === "function") {
              var sTxt = String(macDot.pillSlot === root.slots ? "0" : macDot.pillSlot)
              root.bar.showTooltip(macDot, strings.t("ws.tooltip").arg(sTxt), "Super + " + sTxt)
            }
          }
          onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(macDot)
          onClicked: root.focusWorkspace(macDot.modelData)
        }
      }
    }

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: 1
      height: Style.space(12)
      color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.16)
    }

    Rectangle {
      id: macLayoutBtn
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(20)
      height: Style.space(18)
      radius: Style.space(5)
      color: macLayoutMouse.containsMouse
        ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
        : "transparent"

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.modeGlyph(root.layoutMode)
        color: root.layoutMode !== "dwindle"
          ? Commons.Color.accent
          : (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      MouseArea {
        id: macLayoutMouse
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(macLayoutBtn, root.modeLabel(root.layoutMode) + " \u00b7 " + strings.t("ws.layoutToggle"), "Super + Alt + L")
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(macLayoutBtn)
        onClicked: function(mouse) { root.cycleLayout(mouse.button === Qt.RightButton) }
      }
    }

    Rectangle {
      id: macOvBtn
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(20)
      height: Style.space(18)
      radius: Style.space(5)
      color: macOvMouse.containsMouse
        ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
        : "transparent"

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "\u{F056F}"
        color: Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      MouseArea {
        id: macOvMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(macOvBtn, strings.t("ws.overview"), "Super + Tab")
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(macOvBtn)
        onClicked: root.openOverview()
      }
    }
  }

  // Windows 11 Task View / Desktop switcher pill + 3-mode layout chip
  Row {
    id: winRow
    visible: !root.vertical && root.isWindows
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(4)

    Rectangle {
      id: taskViewBtn
      anchors.verticalCenter: parent.verticalCenter
      height: Style.space(32)
      width: tvInner.implicitWidth + Style.space(16)
      radius: Style.space(6)
      color: tvMouse.containsMouse
        ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.06)

      Row {
        id: tvInner
        anchors.centerIn: parent
        spacing: Style.space(6)

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "\u{F056F}"
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("ws.taskView").arg(String(root.slotOf(root.activeId)))
          color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }

      MouseArea {
        id: tvMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(taskViewBtn, strings.t("ws.overview"), "Super + Tab")
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(taskViewBtn)
        onClicked: root.openOverview()
      }
    }

    Rectangle {
      id: winAddBtn
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(26)
      height: Style.space(32)
      radius: Style.space(6)
      color: winAddMouse.containsMouse
        ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
        : "transparent"

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "+"
        color: Commons.Color.bar.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      MouseArea {
        id: winAddMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(winAddBtn, strings.t("ws.new"), "")
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(winAddBtn)
        onClicked: root.focusWorkspace(root.nextFreeWorkspace())
      }
    }

    Rectangle {
      id: winLayoutBtn
      anchors.verticalCenter: parent.verticalCenter
      height: Style.space(32)
      width: winLayoutInner.implicitWidth + Style.space(12)
      radius: Style.space(6)
      color: winLayoutMouse.containsMouse
        ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.06)

      Row {
        id: winLayoutInner
        anchors.centerIn: parent
        spacing: Style.space(4)
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.modeGlyph(root.layoutMode)
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.modeLabel(root.layoutMode)
          color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }

      MouseArea {
        id: winLayoutMouse
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(winLayoutBtn, root.modeLabel(root.layoutMode) + " \u00b7 " + strings.t("ws.layoutToggle"), "Super + Alt + L")
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(winLayoutBtn)
        onClicked: function(mouse) { root.cycleLayout(mouse.button === Qt.RightButton) }
      }
    }
  }

  // Hybrid signature frosted-glass capsule: workspace pills + Tile/Float/Scroll chip + Overview
  Rectangle {
    id: hybridCapsule
    visible: !root.vertical && !root.isMacos && !root.isWindows
    anchors.verticalCenter: parent.verticalCenter
    height: Math.max(Style.space(26), root.barSize - Style.space(8))
    implicitWidth: hybridRow.implicitWidth + Style.space(8)
    width: implicitWidth
    radius: height / 2
    color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.08)
    border.width: 1
    border.color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.13)

    Row {
      id: hybridRow
      anchors.centerIn: parent
      spacing: Style.space(3)

      Repeater {
        model: root.workspaceList

        delegate: Rectangle {
          id: pill
          required property int modelData
          readonly property int pillSlot: root.slotOf(modelData)
          readonly property string pillText: pillSlot === root.slots ? "0" : String(pillSlot)
          readonly property bool isActive: modelData === root.activeId
          readonly property bool occupied: root.isOccupied(modelData)

          anchors.verticalCenter: parent.verticalCenter
          width: isActive ? Style.space(28) : Style.space(20)
          height: Style.space(20)
          radius: height / 2
          color: isActive
            ? Commons.Color.accent
            : (pillMouse.containsMouse
                ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.16)
                : (occupied
                    ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.09)
                    : "transparent"))

          Behavior on width {
            NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
          }
          Behavior on color {
            ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
          }
          scale: pillMouse.pressed ? 0.92 : 1.0
          Behavior on scale {
            NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
          }

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: pill.pillText
            color: pill.isActive
              ? (Commons.Color.accent.hslLightness > 0.55 ? "#11131a" : "#ffffff")
              : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, pill.occupied ? 0.92 : 0.42)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: pill.isActive
          }

          MouseArea {
            id: pillMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(pill, strings.t("ws.tooltip").arg(pill.pillText), "Super + " + pill.pillText)
            onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(pill)
            onClicked: root.focusWorkspace(pill.modelData)
          }
        }
      }

      Rectangle {
        id: addBtn
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(20)
        height: Style.space(20)
        radius: height / 2
        color: addMouse.containsMouse
          ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
          : "transparent"
        scale: addMouse.pressed ? 0.92 : 1.0
        Behavior on scale {
          NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "+"
          color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.72)
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }

        MouseArea {
          id: addMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(addBtn, strings.t("ws.new"), "")
          onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(addBtn)
          onClicked: root.focusWorkspace(root.nextFreeWorkspace())
        }
      }

      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: 1
        height: Style.space(14)
        color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.16)
      }

      Rectangle {
        id: layoutPill
        anchors.verticalCenter: parent.verticalCenter
        height: Style.space(20)
        width: layoutRow.implicitWidth + Style.space(12)
        radius: height / 2
        color: layoutMouse.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
          : (root.layoutMode !== "dwindle"
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
              : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.08))
        border.width: 1
        border.color: root.layoutMode !== "dwindle"
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.38)
          : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.12)
        scale: layoutMouse.pressed ? 0.94 : 1.0
        Behavior on scale {
          NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }

        Row {
          id: layoutRow
          anchors.centerIn: parent
          spacing: Style.space(4)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.modeGlyph(root.layoutMode)
            color: root.layoutMode !== "dwindle"
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.80)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          Text {
            id: layoutLabel
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.modeLabel(root.layoutMode)
            color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }

        MouseArea {
          id: layoutMouse
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(layoutPill, root.modeLabel(root.layoutMode) + " \u00b7 " + strings.t("ws.layoutToggle"), "Super + Alt + L")
          onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(layoutPill)
          onClicked: function(mouse) { root.cycleLayout(mouse.button === Qt.RightButton) }
        }
      }

      Rectangle {
        id: hybridOvBtn
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(22)
        height: Style.space(20)
        radius: height / 2
        color: hybridOvMouse.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
          : "transparent"

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "\u{F056F}"
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        MouseArea {
          id: hybridOvMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(hybridOvBtn, strings.t("ws.overview"), "Super + Tab")
          onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(hybridOvBtn)
          onClicked: root.openOverview()
        }
      }
    }
  }

  Column {
    id: col
    visible: root.vertical
    anchors.horizontalCenter: parent.horizontalCenter
    spacing: Style.space(4)

    Repeater {
      model: root.workspaceList.slice(0, 6)
      delegate: Rectangle {
        id: vPill
        required property int modelData
        readonly property int pillSlot: root.slotOf(modelData)
        readonly property string pillText: pillSlot === root.slots ? "0" : String(pillSlot)
        readonly property bool isActive: modelData === root.activeId
        width: Style.space(22)
        height: isActive ? Style.space(22) : Style.space(18)
        radius: Style.space(9)
        color: isActive
          ? Commons.Color.accent
          : (vPillMouse.containsMouse
              ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.18)
              : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.10))

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: vPill.pillText
          color: vPill.isActive ? "#ffffff" : Commons.Color.bar.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        MouseArea {
          id: vPillMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(vPill, strings.t("ws.tooltip").arg(vPill.pillText), "Super + " + vPill.pillText)
          onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(vPill)
          onClicked: root.focusWorkspace(vPill.modelData)
        }
      }
    }
  }
}
