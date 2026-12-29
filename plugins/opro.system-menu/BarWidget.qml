import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "opro.system-menu"

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isWindows: styleMode === "windows"
  readonly property bool isMacos: styleMode === "macos"
  readonly property bool darkAppearance: Commons.Color.background.hslLightness < 0.50

  property bool popupOpen: false
  property string activePreset: "hybrid"
  property string activeThemeSlug: "opro-glass-dark"

  // Local inline tooltip state for controls inside PopupCard (avoids Wayland focus-grab fighting).
  property string tipText: ""
  property string tipShortcut: ""
  property var tipTarget: null
  property real tipX: 0
  property real tipY: 0
  property real tipH: 0

  FileView {
    path: (Quickshell.env("OPRO_CONFIG_DIR") || ((Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy")) + "/opro-preset"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var val = String(text() || "").trim().toLowerCase()
      if (val === "hybrid" || val === "macos" || val === "windows") root.activePreset = val
    }
  }

  FileView {
    path: (Quickshell.env("OPRO_STATE_DIR") || ((Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy")) + "/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var val = String(text() || "").trim().toLowerCase().replace(/\s+/g, "-")
      if (val) root.activeThemeSlug = val
    }
  }

  onPopupOpenChanged: {
    if (!popupOpen) clearInlineTip()
  }

  function close() {
    clearInlineTip()
    popupOpen = false
  }

  function runAndClose(command) {
    clearInlineTip()
    popupOpen = false
    if (root.bar) root.bar.run(command)
  }

  function openPanel(panelId) {
    clearInlineTip()
    popupOpen = false
    if (root.bar && root.bar.shell && typeof root.bar.shell.toggle === "function"
        && root.bar.shell.toggle(panelId, "{}")) {
      return
    }
    if (root.bar) root.bar.run("omarchy-shell shell toggle " + Util.shellQuote(panelId))
  }

  function openSearch() {
    openPanel("opro.launcher")
  }

  function splitKeys(shortcut) {
    var raw = String(shortcut || "").trim()
    if (!raw) return []
    var parts = raw.split(/\s*\+\s*/)
    var out = []
    for (var i = 0; i < parts.length; i++) {
      var tok = String(parts[i] || "").trim()
      if (tok) out.push(tok)
    }
    return out.slice(0, 4)
  }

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

  function presetDisplayName() {
    if (activePreset === "macos") return strings.t("menu.presetMacos")
    if (activePreset === "windows") return strings.t("menu.presetWindows")
    return strings.t("menu.presetHybrid")
  }

  Timer {
    id: inlineTipTimer
    interval: 220
    repeat: false
  }

  implicitWidth: root.isWindows ? winStartBtn.implicitWidth : emblemTrigger.implicitWidth
  implicitHeight: root.barSize

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  component KeycapRow: Row {
    id: kr
    required property string shortcutText
    property color capFill: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
    property color capBorder: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)
    property color capText: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.68)

    readonly property var keys: root.splitKeys(shortcutText)
    visible: keys.length > 0
    spacing: Style.space(2)

    Repeater {
      model: kr.keys

      delegate: Rectangle {
        required property string modelData
        anchors.verticalCenter: parent.verticalCenter
        height: Style.space(17)
        width: Math.max(Style.space(17), kbdLbl.implicitWidth + Style.space(8))
        radius: Style.space(4)
        color: kr.capFill
        border.width: 1
        border.color: kr.capBorder

        Text {
          id: kbdLbl
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: modelData
          color: kr.capText
          font.family: Style.font.family
          font.pixelSize: Math.max(9, Style.font.caption - 1)
          font.bold: true
        }
      }
    }
  }

  component MenuActionRow: Rectangle {
    id: row
    required property string iconGlyph
    required property string labelText
    property string tipText: ""
    property string shortcutHint: ""
    property bool destructive: false
    signal triggered()

    width: parent ? parent.width : Style.space(276)
    height: Style.space(32)
    radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
    color: rowMouse.containsMouse
      ? (row.destructive
          ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10))
      : "transparent"

    Behavior on color {
      ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
    }
    scale: rowMouse.pressed ? 0.97 : 1.0
    Behavior on scale {
      NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Row {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(10)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(18)
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: row.iconGlyph
        color: row.destructive ? Commons.Color.urgent : Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(Style.space(40), parent.width - Style.space(28) - (rowKeys.visible ? rowKeys.implicitWidth + Style.space(8) : 0))
        textFormat: Text.PlainText
        text: row.labelText
        color: row.destructive ? Commons.Color.urgent : Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        elide: Text.ElideRight
      }
    }

    KeycapRow {
      id: rowKeys
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      shortcutText: row.shortcutHint
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.showInlineTip(row, row.tipText || row.labelText, row.shortcutHint)
      onExited: root.clearInlineTip(row)
      onClicked: row.triggered()
    }
  }

  component PresetChip: Rectangle {
    id: chip
    required property string labelText
    required property string presetId
    property string tipText: ""
    readonly property bool selected: root.activePreset === presetId

    width: Math.floor(((parent ? parent.width : Style.space(260)) - Style.space(8)) / 3)
    height: Style.space(28)
    radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
    color: chip.selected
      ? Commons.Color.accent
      : (chipMouse.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06))
    border.width: 1
    border.color: chip.selected || chipMouse.containsMouse
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.55)
      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.11)
    scale: chipMouse.pressed ? 0.96 : 1.0
    Behavior on scale {
      NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Text {
      anchors.centerIn: parent
      width: parent.width - Style.space(8)
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: chip.labelText
      color: chip.selected
        ? (Commons.Color.accent.hslLightness > 0.55 ? "#11131a" : "#ffffff")
        : Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: true
      elide: Text.ElideRight
    }

    MouseArea {
      id: chipMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.showInlineTip(chip, chip.tipText || chip.labelText, "")
      onExited: root.clearInlineTip(chip)
      onClicked: {
        root.activePreset = chip.presetId
        root.runAndClose("opro-preset apply " + Util.shellQuote(chip.presetId))
      }
    }
  }

  // Windows 11 crisp 4-square Start button (vector Grid, works in every font)
  Rectangle {
    id: winStartBtn
    visible: root.isWindows
    anchors.centerIn: parent
    implicitWidth: Style.space(36)
    implicitHeight: Style.space(34)
    radius: Style.space(6)
    color: root.popupOpen
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
      : (startMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14) : "transparent")
    scale: startMouse.pressed ? 0.90 : 1.0
    Behavior on scale {
      NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Grid {
      anchors.centerIn: parent
      columns: 2
      spacing: 2
      Repeater {
        model: 4
        Rectangle {
          width: Style.space(7)
          height: Style.space(7)
          radius: 1.5
          color: Commons.Color.accent
        }
      }
    }

    MouseArea {
      id: startMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(winStartBtn, strings.t("menu.start"))
      onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(winStartBtn)
      onClicked: root.popupOpen = !root.popupOpen
    }
  }

  // Hybrid frosted-glass emblem pill & macOS clean emblem trigger
  Rectangle {
    id: emblemTrigger
    visible: !root.isWindows
    anchors.centerIn: parent
    implicitWidth: root.isMacos ? Style.space(28) : Style.space(32)
    implicitHeight: root.isMacos
      ? Style.space(22)
      : Math.max(Style.space(26), root.barSize - Style.space(8))
    width: implicitWidth
    height: implicitHeight
    radius: root.isMacos ? Style.space(6) : height / 2
    color: {
      if (root.popupOpen) return Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
      if (root.isMacos) return emblemMouse.containsMouse ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14) : "transparent"
      return emblemMouse.containsMouse
        ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.15)
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.08)
    }
    border.width: root.isMacos ? 0 : 1
    border.color: root.popupOpen
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.50)
      : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.13)
    scale: emblemMouse.pressed ? 0.92 : 1.0

    Behavior on color {
      ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
    }
    Behavior on scale {
      NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    readonly property bool hasOmarchyFont: Qt.fontFamilies().indexOf("omarchy") !== -1

    Text {
      visible: emblemTrigger.hasOmarchyFont
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "\ue900"
      color: root.popupOpen
        ? Commons.Color.accent
        : (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
      font.family: "omarchy"
      font.pixelSize: Style.space(14)
    }

    // Crisp vector Opro emblem fallback for Vanilla Arch / systems without the Omarchy icon font.
    Rectangle {
      visible: !emblemTrigger.hasOmarchyFont
      anchors.centerIn: parent
      width: Style.space(14)
      height: Style.space(14)
      radius: width / 2
      color: "transparent"
      border.width: Math.max(1.5, Style.space(2))
      border.color: root.popupOpen
        ? Commons.Color.accent
        : (root.bar ? root.bar.barForeground : Commons.Color.bar.text)

      Rectangle {
        anchors.centerIn: parent
        width: Style.space(5)
        height: Style.space(5)
        radius: width / 2
        color: Commons.Color.accent
      }
    }

    MouseArea {
      id: emblemMouse
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(emblemTrigger, strings.t("menu.tooltipHint"))
      onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(emblemTrigger)
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) root.runAndClose("omarchy-launch-terminal")
        else root.popupOpen = !root.popupOpen
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(root.isWindows ? Style.space(368) : Style.space(304))
    contentHeight: popup.fittedContentHeight(popupStage.implicitHeight)
    onContentHeightChanged: if (open && anchor) Qt.callLater(function() { if (open && anchor) anchor.updateAnchor() })
    onOpenChanged: if (open && anchor) Qt.callLater(function() { if (open && anchor) anchor.updateAnchor() })

    Item {
      id: popupStage
      width: parent.width
      implicitHeight: root.isWindows ? winStartCol.implicitHeight : standardCol.implicitHeight
      height: implicitHeight

      // Inline floating frosted shortcut-aware tooltip inside popupStage
      TextMetrics {
        id: inlineTipMetrics
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.weight: Font.Medium
        text: root.tipText
      }

      Rectangle {
        id: inlineTip
        readonly property var keys: root.splitKeys(root.tipShortcut)
        readonly property bool shown: root.popupOpen && root.tipText !== "" && !inlineTipTimer.running
        visible: opacity > 0
        opacity: shown ? 1 : 0
        scale: shown ? 1.0 : 0.96
        z: 100
        width: Math.min(popupStage.width - Style.space(8), inlineTipRow.implicitWidth + Style.space(18))
        height: Math.max(Style.space(26), inlineTipRow.implicitHeight + Style.space(10))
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

        Row {
          id: inlineTipRow
          anchors.centerIn: parent
          spacing: Style.space(6)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(
              Math.ceil(inlineTipMetrics.advanceWidth) + 2,
              popupStage.width - Style.space(30) - (inlineTipKeys.visible ? inlineTipKeys.implicitWidth + Style.space(12) : 0)
            )
            textFormat: Text.PlainText
            text: root.tipText
            color: Commons.Color.tooltip.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.weight: Font.Medium
            elide: Text.ElideRight
          }

          KeycapRow {
            id: inlineTipKeys
            anchors.verticalCenter: parent.verticalCenter
            shortcutText: root.tipShortcut
            capFill: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
            capBorder: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
            capText: Commons.Color.tooltip.text
          }
        }
      }

      // ── WINDOWS 11 START MENU LAYOUT ────────────────────────────────────────
      Column {
        id: winStartCol
        visible: root.isWindows
        width: parent.width
        spacing: Style.space(12)

        // Search pill + Super+Space badge
        Rectangle {
          id: winSearchBox
          width: parent.width
          height: Style.space(36)
          radius: height / 2
          color: winSearchMouse.containsMouse
            ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
          border.width: 1
          border.color: winSearchMouse.containsMouse
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

          Row {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Style.space(14)
            anchors.right: winSearchKeys.left
            anchors.rightMargin: Style.space(8)
            spacing: Style.space(8)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "\u{F0349}"
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(Style.space(40), parent.width - Style.space(22))
              textFormat: Text.PlainText
              text: strings.t("menu.searchHint")
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }
          }

          KeycapRow {
            id: winSearchKeys
            anchors.right: parent.right
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            shortcutText: "Super + Space"
          }

          MouseArea {
            id: winSearchMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.showInlineTip(winSearchBox, strings.t("menu.appsTip"), "Super + Space")
            onExited: root.clearInlineTip(winSearchBox)
            onClicked: root.openSearch()
          }
        }

        Text {
          textFormat: Text.PlainText
          text: strings.t("menu.pinned")
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.68)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
          leftPadding: Style.space(4)
        }

        // 4x2 Pinned App Tile Grid (zero dead links, complete with shortcuts & tooltips)
        Grid {
          width: parent.width
          columns: 4
          spacing: Style.space(8)

          Repeater {
            model: [
              { icon: "\u{F024B}", label: strings.t("menu.files"), tip: strings.t("menu.files"), sc: "Super + E", cmd: "omarchy-launch-files", panel: "" },
              { icon: "\u{F059F}", label: strings.t("menu.browser"), tip: strings.t("menu.browser"), sc: "Super + Shift + B", cmd: "omarchy-launch-browser", panel: "" },
              { icon: "\u{F018D}", label: strings.t("menu.terminal"), tip: strings.t("menu.terminal"), sc: "Super + Return", cmd: "omarchy-launch-terminal", panel: "" },
              { icon: "\ue615", label: strings.t("menu.settings"), tip: strings.t("menu.settingsTip"), sc: "Super + I", cmd: "opro-settings", panel: "" },
              { icon: "\u{F03D7}", label: strings.t("menu.store"), tip: strings.t("menu.storeTip"), sc: "", cmd: "opro-store", panel: "" },
              { icon: "\u{F006F}", label: strings.t("menu.backup"), tip: strings.t("menu.backupTip"), sc: "", cmd: "opro-backup", panel: "" },
              { icon: "\u{F04C5}", label: strings.t("menu.monitor"), tip: strings.t("menu.monitorTip"), sc: "Ctrl + Shift + Esc", cmd: "opro-monitor", panel: "" },
              { icon: "\u{F003B}", label: strings.t("menu.apps"), tip: strings.t("menu.appsTip"), sc: "Super + Space", cmd: "", panel: "opro.launcher" }
            ]

            delegate: Rectangle {
              id: winTile
              required property var modelData
              width: Math.floor((winStartCol.width - Style.space(24)) / 4)
              height: Style.space(62)
              radius: Style.space(9)
              color: tileM.containsMouse
                ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.04)
              border.width: 1
              border.color: tileM.containsMouse
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.35)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
              scale: tileM.pressed ? 0.94 : 1.0

              Behavior on scale {
                NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
              }

              Column {
                anchors.centerIn: parent
                width: parent.width - Style.space(8)
                spacing: Style.space(5)

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: winTile.modelData.icon
                  color: Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.heading
                }
                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  textFormat: Text.PlainText
                  text: winTile.modelData.label
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }

              MouseArea {
                id: tileM
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.showInlineTip(winTile, winTile.modelData.tip, winTile.modelData.sc)
                onExited: root.clearInlineTip(winTile)
                onClicked: {
                  if (winTile.modelData.panel) root.openPanel(winTile.modelData.panel)
                  else root.runAndClose(winTile.modelData.cmd)
                }
              }
            }
          }
        }

        // Preset switcher strip
        Row {
          width: parent.width
          spacing: Style.space(4)
          PresetChip { labelText: strings.t("menu.presetHybrid"); presetId: "hybrid"; tipText: strings.t("menu.presetHybridTip") }
          PresetChip { labelText: strings.t("menu.presetMacos"); presetId: "macos"; tipText: strings.t("menu.presetMacosTip") }
          PresetChip { labelText: strings.t("menu.presetWindows"); presetId: "windows"; tipText: strings.t("menu.presetWindowsTip") }
        }

        Rectangle {
          width: parent.width
          height: 1
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
        }

        // Windows 11 Footer (About + Welcome Tour left; Lock/Sleep/Restart/Power right)
        Item {
          width: parent.width
          height: Style.space(32)

          Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            Rectangle {
              id: winAboutChip
              height: Style.space(28)
              width: winAboutRow.implicitWidth + Style.space(14)
              radius: Style.space(7)
              color: winAboutMa.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12) : "transparent"

              Row {
                id: winAboutRow
                anchors.centerIn: parent
                spacing: Style.space(6)
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "\uea74"
                  color: Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: strings.t("menu.about")
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }
              }

              MouseArea {
                id: winAboutMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.showInlineTip(winAboutChip, strings.t("menu.aboutTip"), "")
                onExited: root.clearInlineTip(winAboutChip)
                onClicked: root.runAndClose("omarchy-launch-about")
              }
            }

            Rectangle {
              id: winTourChip
              width: Style.space(28)
              height: Style.space(28)
              radius: Style.space(7)
              color: winTourMa.containsMouse ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20) : "transparent"

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u2728"
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              MouseArea {
                id: winTourMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.showInlineTip(winTourChip, strings.t("menu.welcomeTip"), "")
                onExited: root.clearInlineTip(winTourChip)
                onClicked: root.runAndClose("opro-settings --welcome")
              }
            }
          }

          Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)

            Repeater {
              model: [
                { icon: "\uf023", tip: strings.t("menu.lock"), sc: "Super + L", cmd: "omarchy-system-lock", panel: "", urgent: false },
                { icon: "\u{F04B2}", tip: strings.t("menu.sleep"), sc: "", cmd: "systemctl suspend", panel: "", urgent: false },
                { icon: "\u{F0709}", tip: strings.t("menu.restart"), sc: "", cmd: "omarchy-system reboot", panel: "", urgent: false },
                { icon: "\u{F0425}", tip: strings.t("menu.powerTip"), sc: "Super + Esc", cmd: "", panel: "opro.power", urgent: true }
              ]
              delegate: Rectangle {
                id: winPwrBtn
                required property var modelData
                width: Style.space(28)
                height: Style.space(28)
                radius: Style.space(7)
                color: pM.containsMouse
                  ? (winPwrBtn.modelData.urgent
                      ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.24)
                      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14))
                  : "transparent"

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: winPwrBtn.modelData.icon
                  color: winPwrBtn.modelData.urgent ? Commons.Color.urgent : Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }

                MouseArea {
                  id: pM
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: root.showInlineTip(winPwrBtn, winPwrBtn.modelData.tip, winPwrBtn.modelData.sc)
                  onExited: root.clearInlineTip(winPwrBtn)
                  onClicked: {
                    if (winPwrBtn.modelData.panel) root.openPanel(winPwrBtn.modelData.panel)
                    else root.runAndClose(winPwrBtn.modelData.cmd)
                  }
                }
              }
            }
          }
        }
      }

      // ── HYBRID & MACOS HERO SYSTEM MENU ─────────────────────────────────────
      Column {
        id: standardCol
        visible: !root.isWindows
        width: parent.width
        spacing: Style.space(8)

        // 1. Hero Identity Header Card
        Rectangle {
          width: parent.width
          height: Style.space(48)
          radius: Style.space(11)
          color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.10)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)

          Row {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(9)

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(30)
              height: Style.space(30)
              radius: Style.space(8)
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
              border.width: 1
              border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\ue900"
                color: Commons.Color.accent
                font.family: "omarchy"
                font.pixelSize: Style.space(15)
              }
            }

            Column {
              anchors.verticalCenter: parent.verticalCenter
              spacing: 1

              Text {
                textFormat: Text.PlainText
                text: "Opro"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: true
              }

              Text {
                textFormat: Text.PlainText
                text: root.presetDisplayName()
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
                font.bold: true
              }
            }
          }

          Row {
            anchors.right: parent.right
            anchors.rightMargin: Style.space(9)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(5)

            Rectangle {
              id: tourBtn
              width: Style.space(28)
              height: Style.space(28)
              radius: width / 2
              color: tourMouse.containsMouse
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
              border.width: 1
              border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u2728"
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              MouseArea {
                id: tourMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.showInlineTip(tourBtn, strings.t("menu.welcomeTip"), "")
                onExited: root.clearInlineTip(tourBtn)
                onClicked: root.runAndClose("opro-settings --welcome")
              }
            }

            Rectangle {
              id: aboutBtn
              width: Style.space(28)
              height: Style.space(28)
              radius: width / 2
              color: aboutMouse.containsMouse
                ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
              border.width: 1
              border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\uea74"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              MouseArea {
                id: aboutMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.showInlineTip(aboutBtn, strings.t("menu.aboutTip"), "")
                onExited: root.clearInlineTip(aboutBtn)
                onClicked: root.runAndClose("omarchy-launch-about")
              }
            }
          }
        }

        // 2. Core Actions with Shortcut Keycaps
        Column {
          width: parent.width
          spacing: Style.space(2)

          MenuActionRow {
            iconGlyph: "\u{F003B}"
            labelText: strings.t("menu.apps")
            tipText: strings.t("menu.appsTip")
            shortcutHint: "Super + Space"
            onTriggered: root.openSearch()
          }
          MenuActionRow {
            iconGlyph: "\ue615"
            labelText: strings.t("menu.settings")
            tipText: strings.t("menu.settingsTip")
            shortcutHint: root.isMacos ? "Super + ," : "Super + I"
            onTriggered: root.runAndClose("opro-settings")
          }
          MenuActionRow {
            iconGlyph: "\u{F04C5}"
            labelText: strings.t("menu.monitor")
            tipText: strings.t("menu.monitorTip")
            shortcutHint: "Ctrl + Shift + Esc"
            onTriggered: root.runAndClose("opro-monitor")
          }
          MenuActionRow {
            iconGlyph: "\uF030"
            labelText: strings.t("menu.capture")
            tipText: strings.t("menu.captureTip")
            shortcutHint: root.isMacos ? "Super + Shift + 5" : "Super + Shift + S"
            onTriggered: root.runAndClose("omarchy-shell shell toggle opro.capture")
          }
          MenuActionRow {
            iconGlyph: "\u{F030C}"
            labelText: strings.t("menu.shortcuts")
            tipText: strings.t("menu.shortcutsTip")
            shortcutHint: "Super + /"
            onTriggered: root.runAndClose("omarchy-shell shell toggle opro.shortcuts")
          }
        }

        // 3. Opro Suite 3x2 Compact Tile Grid
        Column {
          width: parent.width
          spacing: Style.space(5)

          Text {
            textFormat: Text.PlainText
            text: strings.t("menu.suiteTitle")
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            leftPadding: Style.space(4)
          }

          Grid {
            width: parent.width
            columns: 3
            columnSpacing: Style.space(6)
            rowSpacing: Style.space(6)

            Repeater {
              model: [
                { icon: "\u{F03D7}", label: strings.t("menu.suiteStore"), tip: strings.t("menu.storeTip"), cmd: "opro-store" },
                { icon: "\u{F0322}", label: strings.t("menu.suiteDevices"), tip: strings.t("menu.devicesTip"), cmd: "opro-devices" },
                { icon: "\u{F006F}", label: strings.t("menu.suiteBackup"), tip: strings.t("menu.backupTip"), cmd: "opro-backup" },
                { icon: "\u{F05A9}", label: strings.t("menu.suiteNetwork"), tip: strings.t("menu.networkTip"), cmd: "opro-network" },
                { icon: "\u{F02CA}", label: strings.t("menu.suiteDisks"), tip: strings.t("menu.disksTip"), cmd: "opro-disks" },
                { icon: "\u{F057E}", label: strings.t("menu.suiteAudio"), tip: strings.t("menu.audioTip"), cmd: "opro-audio" }
              ]

              delegate: Rectangle {
                id: suiteTile
                required property var modelData
                width: Math.floor((standardCol.width - Style.space(12)) / 3)
                height: Style.space(50)
                radius: Style.space(9)
                color: suiteTileMouse.containsMouse
                  ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
                border.width: 1
                border.color: suiteTileMouse.containsMouse
                  ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
                scale: suiteTileMouse.pressed ? 0.95 : 1.0

                Behavior on color {
                  ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
                }
                Behavior on scale {
                  NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
                }

                Column {
                  anchors.centerIn: parent
                  width: parent.width - Style.space(8)
                  spacing: Style.space(3)

                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    textFormat: Text.PlainText
                    text: suiteTile.modelData.icon
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.subtitle
                  }

                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    text: suiteTile.modelData.label
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    font.bold: suiteTileMouse.containsMouse
                    elide: Text.ElideRight
                  }
                }

                MouseArea {
                  id: suiteTileMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: root.showInlineTip(suiteTile, suiteTile.modelData.tip, "")
                  onExited: root.clearInlineTip(suiteTile)
                  onClicked: root.runAndClose(suiteTile.modelData.cmd)
                }
              }
            }
          }
        }

        // 4. Quick Overlays Strip (Mission Control / Snap / Clipboard)
        Row {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: [
              { icon: "\u{F056F}", label: strings.t("menu.ovOverview"), tip: strings.t("menu.overviewTip"), sc: "Super + Tab", panel: "opro.overview" },
              { icon: "\u{F0570}", label: strings.t("menu.ovSnap"), tip: strings.t("menu.snapTip"), sc: "Super + Z", panel: "opro.snap" },
              { icon: "\u{F014C}", label: strings.t("menu.ovClipboard"), tip: strings.t("menu.clipboardTip"), sc: "Super + Shift + V", panel: "opro.clipboard" }
            ]

            delegate: Rectangle {
              id: ovPill
              required property var modelData
              width: Math.floor((standardCol.width - Style.space(12)) / 3)
              height: Style.space(28)
              radius: Style.space(8)
              color: ovMouse.containsMouse
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
              border.width: 1
              border.color: ovMouse.containsMouse
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.40)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
              scale: ovMouse.pressed ? 0.95 : 1.0

              Behavior on scale {
                NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
              }

              Row {
                anchors.centerIn: parent
                spacing: Style.space(4)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: ovPill.modelData.icon
                  color: Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: ovPill.modelData.label
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  font.bold: true
                  elide: Text.ElideRight
                }
              }

              MouseArea {
                id: ovMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.showInlineTip(ovPill, ovPill.modelData.tip, ovPill.modelData.sc)
                onExited: root.clearInlineTip(ovPill)
                onClicked: root.openPanel(ovPill.modelData.panel)
              }
            }
          }
        }

        // 5. Desktop Layout & Appearance Glass Card
        Rectangle {
          width: parent.width
          implicitHeight: layoutCardCol.implicitHeight + Style.space(16)
          radius: Style.space(10)
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.04)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

          Column {
            id: layoutCardCol
            anchors.fill: parent
            anchors.margins: Style.space(8)
            spacing: Style.space(6)

            Item {
              width: parent.width
              height: Style.space(22)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: strings.t("menu.presets")
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.60)
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
                font.bold: true
                leftPadding: Style.space(2)
              }

              Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(4)

                Repeater {
                  model: [
                    { icon: "\u{F03D8}", label: strings.t("menu.allThemes"), tip: strings.t("menu.allThemesTip"), sc: "Super + Ctrl + T", source: "themes" },
                    { icon: "\u{F02E9}", label: strings.t("menu.wallpapers"), tip: strings.t("menu.wallpapersTip"), sc: "Super + Ctrl + Space", source: "backgrounds" }
                  ]
                  delegate: Rectangle {
                    id: galleryPill
                    required property var modelData
                    width: galRow.implicitWidth + Style.space(12)
                    height: Style.space(20)
                    radius: Math.round(height / 2)
                    color: galMa.containsMouse
                      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20)
                      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
                    border.width: 1
                    border.color: galMa.containsMouse
                      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.50)
                      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

                    Row {
                      id: galRow
                      anchors.centerIn: parent
                      spacing: Style.space(4)

                      Text {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: galleryPill.modelData.icon
                        color: Commons.Color.accent
                        font.family: Style.font.family
                        font.pixelSize: Math.max(9, Style.font.caption - 1)
                      }

                      Text {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: galleryPill.modelData.label
                        color: Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Math.max(9, Style.font.caption - 2)
                        font.bold: true
                      }
                    }

                    MouseArea {
                      id: galMa
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onEntered: root.showInlineTip(galleryPill, galleryPill.modelData.tip, galleryPill.modelData.sc)
                      onExited: root.clearInlineTip(galleryPill)
                      onClicked: root.runAndClose("omarchy-shell shell summon omarchy.image-picker " + Util.shellQuote(JSON.stringify({ source: galleryPill.modelData.source })))
                    }
                  }
                }
              }
            }

            Row {
              width: parent.width
              spacing: Style.space(4)
              PresetChip { labelText: strings.t("menu.presetHybrid"); presetId: "hybrid"; tipText: strings.t("menu.presetHybridTip") }
              PresetChip { labelText: strings.t("menu.presetMacos"); presetId: "macos"; tipText: strings.t("menu.presetMacosTip") }
              PresetChip { labelText: strings.t("menu.presetWindows"); presetId: "windows"; tipText: strings.t("menu.presetWindowsTip") }
            }

            Item {
              width: parent.width
              height: Style.space(22)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: strings.t("menu.appearance")
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.60)
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
                font.bold: true
                leftPadding: Style.space(2)
              }

              Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(4)

                Repeater {
                  model: [
                    { mode: "dark", label: strings.t("menu.modeDark"), tip: strings.t("menu.modeDarkTip"), icon: "\u{F0594}" },
                    { mode: "light", label: strings.t("menu.modeLight"), tip: strings.t("menu.modeLightTip"), icon: "\u{F0599}" }
                  ]
                  delegate: Rectangle {
                    id: toneChip
                    required property var modelData
                    readonly property bool activeTone: (toneChip.modelData.mode === "dark") === root.darkAppearance
                    width: toneRow.implicitWidth + Style.space(12)
                    height: Style.space(20)
                    radius: Math.round(height / 2)
                    color: activeTone
                      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
                      : (toneMa.containsMouse
                          ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06))
                    border.width: 1
                    border.color: activeTone || toneMa.containsMouse
                      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
                      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

                    Row {
                      id: toneRow
                      anchors.centerIn: parent
                      spacing: Style.space(4)
                      Text {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: toneChip.modelData.icon
                        color: toneChip.activeTone ? Commons.Color.accent : Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Math.max(9, Style.font.caption - 1)
                      }
                      Text {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: toneChip.modelData.label
                        color: toneChip.activeTone ? Commons.Color.accent : Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Math.max(9, Style.font.caption - 2)
                        font.bold: toneChip.activeTone
                      }
                    }

                    MouseArea {
                      id: toneMa
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onEntered: root.showInlineTip(toneChip, toneChip.modelData.tip, "")
                      onExited: root.clearInlineTip(toneChip)
                      onClicked: {
                        var cmd = "bash -c 'cli=\"$HOME/.local/bin/opro\"; [ -x \"$cli\" ] || cli=opro; exec \"$cli\" theme-mode " + toneChip.modelData.mode + "'"
                        root.runAndClose(cmd)
                      }
                    }
                  }
                }
              }
            }

            Grid {
              width: parent.width
              columns: 2
              columnSpacing: Style.space(4)
              rowSpacing: Style.space(4)

              Repeater {
                model: [
                  { label: strings.t("menu.dark"), tip: strings.t("menu.darkTip"), darkSlug: "opro-glass-dark", lightSlug: "opro-glass-light", darkDot: "#5e9eff", lightDot: "#1d63eb" },
                  { label: strings.t("menu.aurora"), tip: strings.t("menu.auroraTip"), darkSlug: "opro-aurora", lightSlug: "opro-aurora-light", darkDot: "#2ee6a6", lightDot: "#0d9468" },
                  { label: strings.t("menu.sunset"), tip: strings.t("menu.sunsetTip"), darkSlug: "opro-sunset", lightSlug: "opro-sunset-light", darkDot: "#ff8c61", lightDot: "#d9532b" },
                  { label: strings.t("menu.light"), tip: strings.t("menu.lightTip"), darkSlug: "opro-minimal-dark", lightSlug: "opro-minimal-light", darkDot: "#8b85ff", lightDot: "#4f46e5" }
                ]
                delegate: Rectangle {
                  id: themeBtn
                  required property var modelData
                  readonly property string targetSlug: root.darkAppearance ? themeBtn.modelData.darkSlug : themeBtn.modelData.lightSlug
                  readonly property bool activeTheme: root.activeThemeSlug === themeBtn.modelData.darkSlug || root.activeThemeSlug === themeBtn.modelData.lightSlug
                  width: Math.floor((layoutCardCol.width - Style.space(4)) / 2)
                  height: Style.space(26)
                  radius: Math.max(Style.space(6), Math.min(Style.cornerRadius, Style.space(8)))
                  color: activeTheme
                    ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
                    : (apMouse.containsMouse
                        ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                        : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06))
                  border.width: 1
                  border.color: activeTheme || apMouse.containsMouse
                    ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

                  Row {
                    anchors.centerIn: parent
                    spacing: Style.space(5)

                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(8)
                      height: Style.space(8)
                      radius: width / 2
                      color: root.darkAppearance ? themeBtn.modelData.darkDot : themeBtn.modelData.lightDot
                    }

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: themeBtn.modelData.label
                      color: themeBtn.activeTheme ? Commons.Color.accent : Commons.Color.popups.text
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      font.bold: true
                      elide: Text.ElideRight
                    }
                  }

                  MouseArea {
                    id: apMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.showInlineTip(themeBtn, themeBtn.modelData.tip, "")
                    onExited: root.clearInlineTip(themeBtn)
                    onClicked: {
                      root.activeThemeSlug = themeBtn.targetSlug
                      root.runAndClose("omarchy theme set " + Util.shellQuote(themeBtn.targetSlug))
                    }
                  }
                }
              }
            }
          }
        }

        // 6. Compact 4-Button Session Footer Row
        Row {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: [
              { icon: "\uf023", label: strings.t("menu.lockShort"), tip: strings.t("menu.lock"), sc: "Super + L", cmd: "omarchy-system-lock", panel: "", destructive: false },
              { icon: "\u{F04B2}", label: strings.t("menu.sleep"), tip: strings.t("menu.sleep"), sc: "", cmd: "systemctl suspend", panel: "", destructive: false },
              { icon: "\u{F0709}", label: strings.t("menu.restart"), tip: strings.t("menu.restart"), sc: "", cmd: "omarchy-system reboot", panel: "", destructive: false },
              { icon: "\u{F0425}", label: strings.t("menu.powerShort"), tip: strings.t("menu.powerTip"), sc: "Super + Esc", cmd: "", panel: "opro.power", destructive: true }
            ]

            delegate: Rectangle {
              id: sessBtn
              required property var modelData
              width: Math.floor((standardCol.width - Style.space(18)) / 4)
              height: Style.space(30)
              radius: Style.space(8)
              color: sessMouse.containsMouse
                ? (sessBtn.modelData.destructive
                    ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.22)
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14))
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
              border.width: 1
              border.color: sessBtn.modelData.destructive && sessMouse.containsMouse
                ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.45)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
              scale: sessMouse.pressed ? 0.94 : 1.0

              Behavior on scale {
                NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
              }

              Row {
                anchors.centerIn: parent
                spacing: Style.space(4)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: sessBtn.modelData.icon
                  color: sessBtn.modelData.destructive ? Commons.Color.urgent : Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: sessBtn.modelData.label
                  color: sessBtn.modelData.destructive ? Commons.Color.urgent : Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  font.bold: sessBtn.modelData.destructive
                  elide: Text.ElideRight
                }
              }

              MouseArea {
                id: sessMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.showInlineTip(sessBtn, sessBtn.modelData.tip, sessBtn.modelData.sc)
                onExited: root.clearInlineTip(sessBtn)
                onClicked: {
                  if (sessBtn.modelData.panel) root.openPanel(sessBtn.modelData.panel)
                  else root.runAndClose(sessBtn.modelData.cmd)
                }
              }
            }
          }
        }
      }
    }
  }
}
