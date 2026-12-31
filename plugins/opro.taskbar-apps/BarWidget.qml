import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../opro.bar" as OproPopup

BarWidget {
  id: root
  moduleName: "opro.taskbar-apps"

  readonly property string styleMode: root.bar && root.bar.presetStyle ? root.bar.presetStyle : "hybrid"
  readonly property bool isWindows: styleMode === "windows"
  readonly property bool isMacos: styleMode === "macos"

  // Context menu state for right-clicked open windows
  property bool ctxMenuOpen: false
  property var ctxWindow: null
  property Item ctxAnchor: root

  // Optional mock list for offscreen visual verification
  property var previewWindows: null

  function close() {
    ctxMenuOpen = false
  }

  function resolveAppIcon(desktopIds) {
    // Subscribe to DesktopEntries list changes so icons appear when entries load
    var rev = DesktopEntries.applications && DesktopEntries.applications.values
      ? DesktopEntries.applications.values.length
      : 0
    if (rev < 0 || !desktopIds) return ""
    for (var i = 0; i < desktopIds.length; i++) {
      var raw = String(desktopIds[i] || "").trim()
      if (!raw) continue
      var entry = DesktopEntries.byId(raw)
      if (!entry && typeof DesktopEntries.heuristicLookup === "function") {
        entry = DesktopEntries.heuristicLookup(raw)
      }
      if (entry && entry.icon) {
        var resolved = Quickshell.iconPath(entry.icon, true)
        if (resolved) return resolved
      }
    }
    return ""
  }

  function fallbackGlyphFor(appId, title) {
    var hay = (String(appId || "") + " " + String(title || "")).toLowerCase()
    if (/term|ghostty|kitty|alacritty|foot|wezterm|console/.test(hay)) return "\u{F018D}"
    if (/chrom|firefox|brave|zen|browser|web/.test(hay)) return "\u{F059F}"
    if (/folio|nautilus|dolphin|thunar|files/.test(hay)) return "\u{F024B}"
    if (/opro-settings|settings/.test(hay)) return "\ue615"
    if (/code|vscode|editor|nvim|omawrite/.test(hay)) return "\u{F0A1E}"
    return "\u{F05AF}"
  }

  function sanitizeAddress(addr) {
    return String(addr || "").replace(/^0x/i, "").replace(/[^0-9a-fA-F]/g, "")
  }

  readonly property var pinnedApps: [
    {
      glyph: "\u{F024B}",
      tip: strings.t("tb.files"),
      shortcut: "Super + E",
      cmd: "opro-exec files",
      desktopIds: ["opro-files", "folio", "org.gnome.Nautilus", "nautilus", "dolphin", "thunar"]
    },
    {
      glyph: "\u{F059F}",
      tip: strings.t("tb.browser"),
      shortcut: "Super + Shift + B",
      cmd: "omarchy-launch-browser",
      desktopIds: ["omarchy-browser", "chromium", "firefox", "google-chrome", "brave-browser"]
    },
    {
      glyph: "\u{F018D}",
      tip: strings.t("tb.terminal"),
      shortcut: "Super + Return",
      cmd: "omarchy-launch-terminal",
      desktopIds: ["omarchy-terminal", "com.mitchellh.ghostty", "ghostty", "Alacritty", "kitty", "foot"]
    },
    {
      glyph: "\ue615",
      tip: strings.t("tb.settings"),
      shortcut: root.isMacos ? "Super + ," : "Super + I",
      cmd: "opro-settings",
      desktopIds: ["opro-settings"]
    }
  ]

  readonly property var openWindows: {
    if (previewWindows && previewWindows.length > 0) return previewWindows
    var out = []
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    if (!list) return out
    for (var i = 0; i < list.length && out.length < 6; i++) {
      var tl = list[i]
      if (!tl) continue
      var title = String(tl.title || "")
      if (!title) continue
      var appId = String((tl.wayland && tl.wayland.appId) || tl.appId || "")
      var label = title.split(" - ").pop()
      if (label.length > 14) label = label.slice(0, 13) + "\u2026"
      out.push({
        toplevel: tl,
        address: String(tl.address || ""),
        appId: appId,
        title: title,
        shortLabel: label,
        iconSource: root.resolveAppIcon([appId, appId.toLowerCase(), label.toLowerCase()]),
        fallbackGlyph: root.fallbackGlyphFor(appId, title),
        active: !!(tl.wayland && tl.wayland.activated)
      })
    }
    return out
  }

  function openLauncher() {
    if (!root.bar) return
    if (root.bar.shell && typeof root.bar.shell.toggle === "function"
        && root.bar.shell.toggle("opro.launcher", "{}")) {
      return
    }
    root.bar.run("omarchy-shell shell toggle opro.launcher")
  }

  function launchCmd(cmd) {
    if (root.bar) root.bar.run(cmd)
  }

  function focusWindow(entry) {
    if (!entry) return
    if (entry.toplevel && entry.toplevel.wayland && typeof entry.toplevel.wayland.activate === "function") {
      entry.toplevel.wayland.activate()
      return
    }
    var clean = sanitizeAddress(entry.address)
    if (clean) {
      Hyprland.dispatch("hl.dsp.focus({ window = \"address:0x" + clean + "\" })")
    }
  }

  function runWindowAction(action, entry) {
    ctxMenuOpen = false
    if (!entry) return
    var clean = sanitizeAddress(entry.address)
    if (action === "focus") {
      focusWindow(entry)
    } else if (action === "minimize") {
      if (clean) {
        Util.execArgv(["omarchy-hyprland-window-minimize", "0x" + clean])
      }
    } else if (action === "maximize") {
      focusWindow(entry)
      if (clean) {
        Hyprland.dispatch("hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\", window = \"address:0x" + clean + "\" })")
      } else {
        Hyprland.dispatch("hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\" })")
      }
    } else if (action === "float") {
      if (clean) {
        Hyprland.dispatch("hl.dsp.window.float({ action = \"toggle\", window = \"address:0x" + clean + "\" })")
      }
    } else if (action === "close") {
      if (clean) {
        Hyprland.dispatch("hl.dsp.window.close({ window = \"address:0x" + clean + "\" })")
      }
    }
  }

  implicitWidth: root.vertical ? root.barSize : contentRow.implicitWidth
  implicitHeight: root.vertical ? Style.space(28) : root.barSize

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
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

  component CtxMenuItem: Rectangle {
    id: mi
    required property string glyph
    required property string labelText
    property string shortcutHint: ""
    property bool destructive: false
    signal triggered()

    readonly property var scKeys: root.splitKeys(shortcutHint)

    width: parent ? parent.width : Style.space(226)
    height: Style.space(30)
    radius: Style.space(6)
    color: miMouse.containsMouse
      ? (mi.destructive
          ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.22)
          : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20))
      : "transparent"

    Row {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(8)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(16)
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: mi.glyph
        color: mi.destructive ? Commons.Color.urgent : Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(Style.space(40), parent.width - Style.space(24) - (ctxScRow.visible ? ctxScRow.implicitWidth + Style.space(8) : 0))
        textFormat: Text.PlainText
        text: mi.labelText
        color: mi.destructive ? Commons.Color.urgent : Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }
    }

    Row {
      id: ctxScRow
      visible: mi.scKeys.length > 0
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      Repeater {
        model: mi.scKeys
        delegate: Rectangle {
          required property string modelData
          anchors.verticalCenter: parent.verticalCenter
          height: Style.space(16)
          width: Math.max(Style.space(16), ctxKbdLbl.implicitWidth + Style.space(7))
          radius: Style.space(4)
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)

          Text {
            id: ctxKbdLbl
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: modelData
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
            font.family: Style.font.family
            font.pixelSize: Math.max(8, Style.font.caption - 2)
            font.bold: true
          }
        }
      }
    }

    MouseArea {
      id: miMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: mi.triggered()
    }
  }

  Row {
    id: contentRow
    visible: !root.vertical
    anchors.verticalCenter: parent.verticalCenter
    spacing: root.isWindows ? Style.space(6) : Style.space(4)

    // Search pill (Win11 Search bar / macOS Spotlight pill / compact Hybrid icon)
    Rectangle {
      id: searchPill
      anchors.verticalCenter: parent.verticalCenter
      height: root.isWindows ? Style.space(30) : (root.isMacos ? Style.space(21) : Style.space(24))
      width: root.isWindows ? Style.space(146) : (root.isMacos ? spotlightRow.implicitWidth + Style.space(18) : Style.space(26))
      radius: height / 2
      color: searchMouse.containsMouse
        ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.16)
        : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, root.isWindows ? 0.10 : 0.08)
      border.width: root.isWindows || root.isMacos ? 1 : 0
      border.color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.16)
      scale: searchMouse.pressed ? 0.96 : 1.0

      Behavior on color {
        ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }

      Row {
        id: spotlightRow
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: root.isWindows ? parent.left : undefined
        anchors.leftMargin: root.isWindows ? Style.space(12) : 0
        anchors.horizontalCenter: root.isWindows ? undefined : parent.horizontalCenter
        spacing: Style.space(6)

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "\u{F0349}"
          color: Commons.Color.bar.text
          font.family: Style.font.family
          font.pixelSize: root.isMacos ? Style.font.caption : Style.font.bodySmall
        }

        Text {
          visible: root.isWindows || root.isMacos
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.isWindows ? strings.t("tb.search") : strings.t("tb.spotlight")
          color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.72)
          font.family: Style.font.family
          font.pixelSize: root.isMacos ? Style.font.caption : Style.font.bodySmall
        }
      }

      MouseArea {
        id: searchMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(searchPill, root.isMacos ? strings.t("tb.spotlight") : strings.t("tb.search"), "Super + Space")
        onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(searchPill)
        onClicked: root.openLauncher()
      }
    }

    // Windows 11 pinned quick-launch icons (real desktop icons with Nerd Font fallback)
    Row {
      visible: root.isWindows
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(3)

      Repeater {
        model: root.pinnedApps

        delegate: Rectangle {
          id: pinTile
          required property var modelData
          readonly property string iconSource: root.resolveAppIcon(modelData.desktopIds)
          width: Style.space(34)
          height: Style.space(34)
          radius: Style.space(6)
          color: pinMouse.containsMouse
            ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)
            : "transparent"
          scale: pinMouse.pressed ? 0.90 : 1.0

          Behavior on color {
            ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
          }
          Behavior on scale {
            NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
          }

          Image {
            id: pinImg
            anchors.centerIn: parent
            width: Style.space(22)
            height: Style.space(22)
            source: pinTile.iconSource
            sourceSize: Qt.size(44, 44)
            fillMode: Image.PreserveAspectFit
            smooth: true
            asynchronous: true
            visible: source !== "" && status === Image.Ready
          }

          Text {
            anchors.centerIn: parent
            visible: pinImg.status !== Image.Ready
            textFormat: Text.PlainText
            text: pinTile.modelData.glyph
            color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
          }

          MouseArea {
            id: pinMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(pinTile, pinTile.modelData.tip, pinTile.modelData.shortcut)
            onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(pinTile)
            onClicked: root.launchCmd(pinTile.modelData.cmd)
          }
        }
      }
    }

    // Divider before live running windows
    Rectangle {
      visible: root.isWindows && root.openWindows.length > 0
      anchors.verticalCenter: parent.verticalCenter
      width: 1
      height: Style.space(20)
      color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.18)
    }

    // Windows 11 live running windows with real icons, active accent underline, and right-click context menu
    Row {
      visible: root.isWindows && root.openWindows.length > 0
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(4)

      Repeater {
        model: root.openWindows

        delegate: Rectangle {
          id: winTile
          required property var modelData
          width: Math.min(Style.space(146), winContent.implicitWidth + Style.space(18))
          height: Style.space(34)
          radius: Style.space(6)
          color: winTile.modelData.active
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
            : (winMouse.containsMouse
                ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.12)
                : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.05))
          border.width: 1
          border.color: winTile.modelData.active
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.35)
            : "transparent"

          Row {
            id: winContent
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -1
            spacing: Style.space(6)

            Item {
              width: Style.space(18)
              height: Style.space(18)
              anchors.verticalCenter: parent.verticalCenter

              Image {
                id: winImg
                anchors.fill: parent
                source: winTile.modelData.iconSource || ""
                sourceSize: Qt.size(36, 36)
                fillMode: Image.PreserveAspectFit
                smooth: true
                asynchronous: true
                visible: source !== "" && status === Image.Ready
              }

              Text {
                anchors.centerIn: parent
                visible: winImg.status !== Image.Ready
                textFormat: Text.PlainText
                text: winTile.modelData.fallbackGlyph || "\u{F05AF}"
                color: winTile.modelData.active
                  ? Commons.Color.accent
                  : (root.bar ? root.bar.barForeground : Commons.Color.bar.text)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(Style.space(102), implicitWidth)
              textFormat: Text.PlainText
              text: winTile.modelData.shortLabel
              color: root.bar ? root.bar.barForeground : Commons.Color.bar.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: winTile.modelData.active
              elide: Text.ElideRight
            }
          }

          // Windows 11 bottom accent underline pill
          Rectangle {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Style.space(3)
            anchors.horizontalCenter: parent.horizontalCenter
            width: winTile.modelData.active ? Style.space(18) : Style.space(8)
            height: 3
            radius: 1.5
            color: winTile.modelData.active
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.45)

            Behavior on width {
              NumberAnimation { duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
            }
          }

          MouseArea {
            id: winMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onEntered: if (root.bar && typeof root.bar.showTooltip === "function") root.bar.showTooltip(winTile, winTile.modelData.title + " \u00b7 " + strings.t("tb.rightClickHint"), "Alt + Tab")
            onExited: if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(winTile)
            onClicked: function(mouse) {
              if (mouse.button === Qt.RightButton) {
                root.ctxWindow = winTile.modelData
                root.ctxAnchor = winTile
                root.ctxMenuOpen = true
              } else {
                root.ctxMenuOpen = false
                root.focusWindow(winTile.modelData)
              }
            }
          }
        }
      }
    }
  }

  // Right-click Window Context Menu PopupCard
  OproPopup.PopupCard {
    id: ctxPopup
    anchorItem: root.ctxAnchor
    bar: root.bar
    owner: root
    open: root.ctxMenuOpen && !!root.ctxWindow
    contentWidth: ctxPopup.fittedContentWidth(Style.space(248))
    contentHeight: ctxPopup.fittedContentHeight(ctxCol.implicitHeight)

    Column {
      id: ctxCol
      width: parent.width
      spacing: Style.space(3)

      // Window title header
      Row {
        width: parent.width
        height: Style.space(26)
        spacing: Style.space(6)
        leftPadding: Style.space(6)
        rightPadding: Style.space(6)

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.ctxWindow ? (root.ctxWindow.fallbackGlyph || "\u{F05AF}") : "\u{F05AF}"
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - Style.space(34)
          textFormat: Text.PlainText
          text: root.ctxWindow ? String(root.ctxWindow.title || "") : ""
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
          elide: Text.ElideRight
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
      }

      CtxMenuItem {
        glyph: "\u{F02D1}"
        labelText: strings.t("tb.ctxFocus")
        onTriggered: root.runWindowAction("focus", root.ctxWindow)
      }

      CtxMenuItem {
        glyph: "\u{F0374}"
        labelText: strings.t("tb.ctxMinimize")
        shortcutHint: "Super + M"
        onTriggered: root.runWindowAction("minimize", root.ctxWindow)
      }

      CtxMenuItem {
        glyph: "\u{F05AF}"
        labelText: strings.t("tb.ctxMaximize")
        shortcutHint: root.isWindows ? "Super + Up" : "Super + Alt + F"
        onTriggered: root.runWindowAction("maximize", root.ctxWindow)
      }

      CtxMenuItem {
        glyph: "\u{F05B2}"
        labelText: strings.t("tb.ctxToggleFloat")
        shortcutHint: "Super + T"
        onTriggered: root.runWindowAction("float", root.ctxWindow)
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
      }

      CtxMenuItem {
        glyph: "\u{F0156}"
        labelText: strings.t("tb.ctxClose")
        shortcutHint: "Super + Q"
        destructive: true
        onTriggered: root.runWindowAction("close", root.ctxWindow)
      }
    }
  }
}
