import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "pro.workspace-pills"

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isMacos: styleMode === "macos"
  readonly property bool isWindows: styleMode === "windows"

  readonly property var monitor: {
    var win = root.QsWindow ? root.QsWindow.window : null
    var scr = win ? win.screen : null
    return scr ? Hyprland.monitorFor(scr) : Hyprland.focusedMonitor
  }
  readonly property int activeId: root.monitor && root.monitor.activeWorkspace ? root.monitor.activeWorkspace.id : 1
  property string layoutMode: "dwindle"

  readonly property var workspaceList: {
    var ids = [1, 2, 3, 4, 5]
    var vals = Hyprland.workspaces ? Hyprland.workspaces.values : []
    for (var i = 0; i < vals.length; i++) {
      var id = vals[i] ? vals[i].id : -1
      if (id > 0 && id <= 10 && ids.indexOf(id) === -1) ids.push(id)
    }
    ids.sort(function(a, b) { return a - b })
    return ids
  }

  function isOccupied(id) {
    var vals = Hyprland.workspaces ? Hyprland.workspaces.values : []
    for (var i = 0; i < vals.length; i++) {
      if (vals[i] && vals[i].id === id) return true
    }
    return false
  }

  function nextFreeWorkspace() {
    for (var id = 1; id <= 10; id++) {
      if (!isOccupied(id)) return id
    }
    return root.activeId < 10 ? root.activeId + 1 : 1
  }

  function focusWorkspace(id) {
    Hyprland.dispatch("workspace " + String(Math.max(1, Math.min(10, id))))
  }

  function openOverview() {
    if (!root.bar) return
    if (root.bar.shell && typeof root.bar.shell.toggle === "function"
        && root.bar.shell.toggle("pro.overview", "{}")) {
      return
    }
    root.bar.run("omarchy-shell shell toggle pro.overview")
  }

  implicitWidth: root.vertical ? root.barSize : (isMacos ? macRow.implicitWidth : (isWindows ? winRow.implicitWidth : hybridRow.implicitWidth))
  implicitHeight: root.vertical ? col.implicitHeight : root.barSize

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // macOS minimal dot indicators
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
          cursorShape: Qt.PointingHandCursor
          onClicked: root.focusWorkspace(macDot.modelData)
        }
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
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(macOvBtn, strings.t("ws.overview"))
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(macOvBtn)
        onClicked: root.openOverview()
      }
    }
  }

  // Windows 11 Task View / Desktop switcher pill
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
          text: strings.t("ws.taskView").arg(String(root.activeId))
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
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(taskViewBtn, strings.t("ws.overview"))
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(taskViewBtn)
        onClicked: root.openOverview()
      }
    }

    Rectangle {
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
        onClicked: root.focusWorkspace(root.nextFreeWorkspace())
      }
    }
  }

  // Hybrid signature expanding workspace pills + Tile/Float pill
  Row {
    id: hybridRow
    visible: !root.vertical && !root.isMacos && !root.isWindows
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(4)

    Repeater {
      model: root.workspaceList

      delegate: Rectangle {
        id: pill
        required property int modelData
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
          text: String(pill.modelData)
          color: pill.isActive
            ? (Commons.Color.accent.hslLightness > 0.55 ? "#11131a" : "#ffffff")
            : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, pill.occupied ? 0.90 : 0.45)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: pill.isActive
        }

        MouseArea {
          id: pillMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(pill, strings.t("ws.tooltip").arg(String(pill.modelData)))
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
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(addBtn, strings.t("ws.new"))
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(addBtn)
        onClicked: root.focusWorkspace(root.nextFreeWorkspace())
      }
    }

    Rectangle {
      id: layoutPill
      anchors.verticalCenter: parent.verticalCenter
      height: Style.space(20)
      width: layoutLabel.implicitWidth + Style.space(12)
      radius: height / 2
      color: layoutMouse.containsMouse
        ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.08)
      border.width: 1
      border.color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
      scale: layoutMouse.pressed ? 0.94 : 1.0
      Behavior on scale {
        NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }

      Text {
        id: layoutLabel
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.layoutMode === "floating" ? strings.t("ws.floating") : (root.layoutMode === "scrolling" ? strings.t("ws.scrolling") : strings.t("ws.tiling"))
        color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      MouseArea {
        id: layoutMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(layoutPill, strings.t("ws.layoutToggle"))
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(layoutPill)
        onClicked: {
          if (root.bar) root.bar.run("omarchy-hyprland-workspace-layout-toggle")
          root.layoutMode = root.layoutMode === "floating" ? "dwindle" : "floating"
        }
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
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.08)
      border.width: 1
      border.color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)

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
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(hybridOvBtn, strings.t("ws.overview"))
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(hybridOvBtn)
        onClicked: root.openOverview()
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
        required property int modelData
        readonly property bool isActive: modelData === root.activeId
        width: Style.space(22)
        height: isActive ? Style.space(22) : Style.space(18)
        radius: Style.space(9)
        color: isActive ? Commons.Color.accent : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.10)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: String(parent.modelData)
          color: parent.isActive ? "#ffffff" : Commons.Color.bar.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        MouseArea {
          anchors.fill: parent
          onClicked: root.focusWorkspace(parent.modelData)
        }
      }
    }
  }
}
