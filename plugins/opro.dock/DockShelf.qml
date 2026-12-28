import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DockModel.js" as Model

Item {
  id: shelfRoot

  property var dockItems: []
  property var recentFiles: []
  property string position: "bottom"
  property bool glassy: true
  property bool enableLiveCapture: true
  property string activePopover: "" // "", "preview", "downloads", "context"
  property string previewKey: ""
  property string downloadsLabel: "Downloads & Captures"
  property string appsTooltipText: "Applications Launcher"
  property string downloadsTooltipText: "Downloads & Screenshots"
  property string settingsTooltipText: "Opro Settings"
  property string trashTooltipText: "Trash"
  property string openFolderText: "Open Folder"
  property string refreshFilesText: "Refresh"
  property string emptyFilesText: "No recent downloads or screenshots"
  property string closeWindowTipText: "Close window"
  property string newWindowTipText: "Launch a new window"
  property string refreshTipText: "Refresh recent files"
  property string openFolderTipText: "Open Downloads folder"
  property string closePopoverTipText: "Dismiss popup"
  property string previewHintText: "Click thumbnail to focus"
  property string notRunningText: "Click to launch"
  property string launchNewText: "New Window"
  property string focusWindowText: "Focus"
  property string closeAllText: "Quit All Windows"
  property string pinAppText: "Keep in Dock"
  property string unpinAppText: "Remove from Dock"
  property var windowCountFormatter: function(n) { return String(n) + (n === 1 ? " window" : " windows") }
  property var ageFormatter: function(item) { return "Just now" }

  // Slot hover state for parabolic magnification (-1 when pointer is outside slots row)
  property real hoveredSlotFloat: -1
  property real maxMagScale: 1.36
  property string hoveredLabel: ""
  property string hoveredShortcut: ""
  readonly property var hoveredKeys: Model.splitShortcutKeys(hoveredShortcut)
  property real hoveredCenterX: 0
  property real hoveredCenterY: 0
  property string popoverTipText: ""
  property var popoverTipTarget: null
  property real popoverTipX: 0
  property real popoverTipY: 0
  property real popoverTipTargetH: 0

  signal launchAppRequested(var item)
  signal focusWindowRequested(var winObj)
  signal closeWindowRequested(var winObj)
  signal quitAppRequested(var item)
  signal togglePinRequested(var item)
  signal launcherRequested()
  signal settingsRequested()
  signal trashRequested()
  signal openDownloadsFolderRequested()
  signal refreshDownloadsRequested()
  signal openFileRequested(string path)
  signal popoverInteracted(bool open)

  readonly property bool isVertical: position === "left" || position === "right"
  readonly property int baseIconSize: Style.space(40)
  readonly property int slotStep: Style.space(50)
  readonly property int padOuter: Style.space(10)
  readonly property int popoverGap: Style.space(18)

  function setHoveredTooltip(label, item, shortcut) {
    hoveredLabel = label ? String(label) : ""
    hoveredShortcut = shortcut ? String(shortcut) : ""
    if (!hoveredLabel || !item) return
    var pt = item.mapToItem(shelfRoot, item.width / 2, item.height / 2)
    hoveredCenterX = pt.x
    hoveredCenterY = pt.y
  }

  function clearHoveredTooltip() {
    hoveredLabel = ""
    hoveredShortcut = ""
  }

  function showPopoverTip(text, item) {
    var clean = text ? String(text).trim() : ""
    if (!clean || !item) {
      clearPopoverTip()
      return
    }
    popoverTipText = clean
    popoverTipTarget = item
    var pt = item.mapToItem(popoverCard, item.width / 2, 0)
    popoverTipX = pt.x
    popoverTipY = pt.y
    popoverTipTargetH = item.height
    popoverTipTimer.restart()
  }

  function clearPopoverTip(item) {
    if (item && popoverTipTarget && item !== popoverTipTarget) return
    popoverTipTimer.stop()
    popoverTipText = ""
    popoverTipTarget = null
  }

  readonly property var previewItem: {
    if (!previewKey) return null
    for (var i = 0; i < dockItems.length; i++) {
      if (dockItems[i].key === previewKey) return dockItems[i]
    }
    return null
  }

  onPreviewItemChanged: {
    if ((activePopover === "preview" || activePopover === "context") && !previewItem) {
      closePopovers()
    }
  }

  readonly property int previewIndex: {
    if (!previewKey) return -1
    for (var i = 0; i < dockItems.length; i++) {
      if (dockItems[i].key === previewKey) return i
    }
    return -1
  }

  function closePopovers() {
    previewDismissTimer.stop()
    activePopover = ""
    previewKey = ""
    hoveredSlotFloat = -1
    hoveredLabel = ""
    hoveredShortcut = ""
    clearPopoverTip()
    popoverInteracted(false)
  }

  function showPreviewFor(key) {
    if (!key) return
    previewDismissTimer.stop()
    previewKey = key
    activePopover = "preview"
    popoverInteracted(true)
  }

  function showContextFor(key) {
    if (!key) return
    previewDismissTimer.stop()
    previewKey = key
    activePopover = "context"
    popoverInteracted(true)
  }

  function toggleDownloadsPopover() {
    previewDismissTimer.stop()
    if (activePopover === "downloads") {
      closePopovers()
    } else {
      previewKey = ""
      activePopover = "downloads"
      popoverInteracted(true)
      refreshDownloadsRequested()
    }
  }

  function glyphForFileKind(kind) {
    if (kind === "image") return "\u{F02E9}"
    if (kind === "archive") return "\u{F05C4}"
    if (kind === "pdf") return "\u{F0226}"
    if (kind === "doc") return "\u{F0219}"
    return "\u{F0214}"
  }

  function slotCenterOffset(idx) {
    var startOffset = padOuter + baseIconSize + Style.space(12) + Style.space(6)
    return startOffset + idx * slotStep + Math.round(baseIconSize / 2)
  }

  readonly property alias pillRect: pill
  readonly property alias popoverCardItem: popoverCard
  readonly property alias pillMaskBox: pillMask
  readonly property alias popoverMaskBox: popoverMask
  readonly property bool pointerActive: pillHoverHandler.hovered || popoverHoverHandler.hovered

  implicitWidth: isVertical
    ? pill.width + popoverGap + (activePopover !== "" ? popoverCard.width : 0) + Style.space(16)
    : Math.max(Style.space(420), Math.max(pill.width, activePopover !== "" ? popoverCard.width : 0) + Style.space(32))
  implicitHeight: isVertical
    ? Math.max(Style.space(440), pill.height + Style.space(32))
    : pill.height + (activePopover !== "" ? popoverGap + popoverCard.height : 0) + Style.space(16)

  Timer {
    id: previewDismissTimer
    interval: 350
    repeat: false
    onTriggered: {
      if (shelfRoot.activePopover === "preview" && !pillHoverHandler.hovered && !popoverHoverHandler.hovered) {
        shelfRoot.closePopovers()
      }
    }
  }

  Item {
    id: pillMask
    x: shelfRoot.isVertical
      ? (shelfRoot.position === "left" ? 0 : Math.max(0, pill.x - Style.space(18)))
      : Math.max(0, pill.x - Style.space(12))
    y: shelfRoot.isVertical
      ? Math.max(0, pill.y - Style.space(12))
      : (shelfRoot.position === "top" ? 0 : Math.max(0, pill.y - Style.space(18)))
    width: shelfRoot.isVertical
      ? Math.min(shelfRoot.width - x, pill.width + Style.space(24))
      : Math.min(shelfRoot.width - x, pill.width + Style.space(24))
    height: shelfRoot.isVertical
      ? Math.min(shelfRoot.height - y, pill.height + Style.space(24))
      : Math.min(shelfRoot.height - y, pill.height + Style.space(24))
  }

  Item {
    id: popoverMask
    x: shelfRoot.position === "left"
      ? Math.max(0, popoverCard.x - shelfRoot.popoverGap - Style.space(6))
      : Math.max(0, popoverCard.x - Style.space(4))
    y: shelfRoot.position === "top"
      ? Math.max(0, popoverCard.y - shelfRoot.popoverGap - Style.space(6))
      : Math.max(0, popoverCard.y - Style.space(4))
    width: shelfRoot.isVertical
      ? Math.min(shelfRoot.width - x, popoverCard.width + shelfRoot.popoverGap + Style.space(10))
      : Math.min(shelfRoot.width - x, popoverCard.width + Style.space(8))
    height: shelfRoot.isVertical
      ? Math.min(shelfRoot.height - y, popoverCard.height + Style.space(8))
      : Math.min(shelfRoot.height - y, popoverCard.height + shelfRoot.popoverGap + Style.space(10))
  }

  Timer {
    id: popoverTipTimer
    interval: 220
    repeat: false
  }

  TextMetrics {
    id: hoverTipTextMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    font.weight: Font.Medium
    text: shelfRoot.hoveredLabel
  }

  // Frosted shortcut-aware hover tooltip pill matching opro.bar
  Rectangle {
    id: hoverTip
    readonly property bool active: shelfRoot.hoveredLabel !== "" && shelfRoot.activePopover === ""
    visible: opacity > 0
    opacity: active ? 1 : 0
    scale: active ? 1.0 : 0.96
    width: Math.min(Style.space(420), hoverTipRow.implicitWidth + Style.space(20))
    height: Math.max(Style.space(28), hoverTipRow.implicitHeight + Style.space(12))
    radius: Math.max(Style.space(7), Math.min(Style.cornerRadius, Style.space(10)))
    color: Commons.Color.tooltip.background
    border.width: 1
    border.color: Commons.Color.tooltip.border
    z: 30

    Behavior on opacity {
      NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
    }
    Behavior on scale {
      NumberAnimation { duration: Style.duration(120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    x: {
      if (shelfRoot.position === "left") return pill.x + pill.width + Style.space(10)
      if (shelfRoot.position === "right") return pill.x - width - Style.space(10)
      return Math.max(Style.space(8), Math.min(shelfRoot.width - width - Style.space(8), Math.round(shelfRoot.hoveredCenterX - width / 2)))
    }
    y: {
      if (shelfRoot.position === "top") return pill.y + pill.height + Style.space(10)
      if (shelfRoot.position === "bottom") return Math.max(Style.space(4), pill.y - height - Style.space(12))
      return Math.max(Style.space(8), Math.min(shelfRoot.height - height - Style.space(8), Math.round(shelfRoot.hoveredCenterY - height / 2)))
    }

    // Top inner frosted sheen
    Rectangle {
      anchors.top: parent.top
      anchors.topMargin: 1
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(Style.space(20), parent.width - Math.round(parent.radius * 2))
      height: 1
      color: "#ffffff"
      opacity: 0.16
    }

    Row {
      id: hoverTipRow
      anchors.centerIn: parent
      spacing: Style.space(8)

      Text {
        id: hoverTipLbl
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(Math.ceil(hoverTipTextMetrics.advanceWidth) + 2, Style.space(260))
        textFormat: Text.PlainText
        text: shelfRoot.hoveredLabel
        color: Commons.Color.tooltip.text
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.Medium
        elide: Text.ElideRight
      }

      Rectangle {
        visible: shelfRoot.hoveredKeys.length > 0
        anchors.verticalCenter: parent.verticalCenter
        width: 1
        height: Style.space(12)
        color: Qt.rgba(Commons.Color.tooltip.text.r, Commons.Color.tooltip.text.g, Commons.Color.tooltip.text.b, 0.22)
      }

      Row {
        visible: shelfRoot.hoveredKeys.length > 0
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(3)

        Repeater {
          model: shelfRoot.hoveredKeys

          delegate: Row {
            required property string modelData
            required property int index
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(3)

            Text {
              visible: index > 0
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "+"
              color: Qt.rgba(Commons.Color.tooltip.text.r, Commons.Color.tooltip.text.g, Commons.Color.tooltip.text.b, 0.48)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
            }

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              height: Style.space(18)
              width: Math.max(Style.space(18), dockKbdTxt.implicitWidth + Style.space(10))
              radius: Style.space(5)
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
              border.width: 1
              border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)

              Text {
                id: dockKbdTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData
                color: Commons.Color.tooltip.text
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
                font.bold: true
              }
            }
          }
        }
      }
    }
  }

  // Floating Popover Card (Window Previews, Downloads Stack, or Right-click Context)
  Rectangle {
    id: popoverCard
    visible: shelfRoot.activePopover !== ""
    opacity: visible ? 1 : 0
    scale: visible ? 1.0 : 0.96

    readonly property int targetWidth: {
      if (shelfRoot.activePopover === "downloads") return Style.space(356)
      if (shelfRoot.activePopover === "context") return Style.space(220)
      var cnt = shelfRoot.previewItem && shelfRoot.previewItem.windows ? shelfRoot.previewItem.windows.length : 0
      if (cnt <= 1) return Style.space(258)
      return Math.min(Style.space(520), Style.space(220) * Math.min(2, cnt) + Style.space(28))
    }

    width: targetWidth
    height: popoverCol.implicitHeight + Style.space(24)
    radius: Style.cornerRadius + Style.space(4)
    color: Util.alpha(Commons.Color.popups.background, 0.92)
    border.width: Style.normalBorderWidth
    border.color: Util.alpha(Commons.Color.popups.border, 0.55)

    x: {
      if (shelfRoot.position === "left") return pill.x + pill.width + shelfRoot.popoverGap
      if (shelfRoot.position === "right") return pill.x - width - shelfRoot.popoverGap
      var desired = Math.round((shelfRoot.width - width) / 2)
      if (shelfRoot.activePopover === "downloads") {
        desired = pill.x + pill.width - width
      } else if ((shelfRoot.activePopover === "preview" || shelfRoot.activePopover === "context") && shelfRoot.previewIndex >= 0) {
        var centerInPill = shelfRoot.slotCenterOffset(shelfRoot.previewIndex)
        desired = pill.x + centerInPill - Math.round(width / 2)
      }
      return Math.max(Style.space(8), Math.min(shelfRoot.width - width - Style.space(8), desired))
    }

    y: {
      if (shelfRoot.position === "top") return pill.y + pill.height + shelfRoot.popoverGap
      if (shelfRoot.position === "bottom") return pill.y - height - shelfRoot.popoverGap
      var desiredY = Math.round((shelfRoot.height - height) / 2)
      if (shelfRoot.activePopover === "downloads") {
        desiredY = pill.y + pill.height - height
      } else if ((shelfRoot.activePopover === "preview" || shelfRoot.activePopover === "context") && shelfRoot.previewIndex >= 0) {
        desiredY = pill.y + shelfRoot.slotCenterOffset(shelfRoot.previewIndex) - Math.round(height / 2)
      }
      return Math.max(Style.space(8), Math.min(shelfRoot.height - height - Style.space(8), desiredY))
    }

    Behavior on opacity {
      NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic }
    }
    Behavior on scale {
      NumberAnimation { duration: Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    HoverHandler {
      id: popoverHoverHandler
      onHoveredChanged: {
        if (hovered) {
          previewDismissTimer.stop()
        } else if (shelfRoot.activePopover === "preview") {
          previewDismissTimer.restart()
        }
      }
    }

    // Inner top frosted sheen
    Rectangle {
      anchors.top: parent.top
      anchors.topMargin: 1
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(Style.space(48), parent.width - Math.round(parent.radius * 2.2))
      height: 1
      color: Qt.rgba(1, 1, 1, 0.26)
    }

    // Inline tooltip overlay for buttons inside Dock popovers
    Rectangle {
      id: popoverTip
      readonly property bool shown: shelfRoot.popoverTipText !== "" && shelfRoot.activePopover !== "" && !popoverTipTimer.running
      visible: opacity > 0
      opacity: shown ? 1 : 0
      scale: shown ? 1.0 : 0.96
      z: 40
      width: Math.min(popoverCard.width - Style.space(12), popoverTipLbl.implicitWidth + Style.space(18))
      height: Style.space(26)
      radius: Style.space(7)
      color: Commons.Color.tooltip.background
      border.width: 1
      border.color: Commons.Color.tooltip.border
      x: Math.max(Style.space(6), Math.min(popoverCard.width - width - Style.space(6), Math.round(shelfRoot.popoverTipX - width / 2)))
      y: shelfRoot.popoverTipY < Style.space(42)
        ? Math.round(shelfRoot.popoverTipY + shelfRoot.popoverTipTargetH + Style.space(6))
        : Math.max(Style.space(6), Math.round(shelfRoot.popoverTipY - height - Style.space(6)))

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }

      Text {
        id: popoverTipLbl
        anchors.centerIn: parent
        width: Math.min(implicitWidth, popoverCard.width - Style.space(28))
        textFormat: Text.PlainText
        text: shelfRoot.popoverTipText
        color: Commons.Color.tooltip.text
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.weight: Font.Medium
        elide: Text.ElideRight
      }
    }

    Column {
      id: popoverCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.space(12)
      spacing: Style.space(10)

      // ── PREVIEW POPOVER CONTENT ─────────────────────────────────────────────
      Column {
        width: parent.width
        spacing: Style.space(8)
        visible: shelfRoot.activePopover === "preview" && !!shelfRoot.previewItem

        Row {
          width: parent.width
          spacing: Style.space(8)

          Column {
            width: Math.max(Style.space(90), parent.width - newWinBtn.width - Style.space(8))
            spacing: 2

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: shelfRoot.previewItem ? shelfRoot.previewItem.name : ""
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: {
                var cnt = shelfRoot.previewItem ? shelfRoot.previewItem.count : 0
                if (cnt > 0) return shelfRoot.windowCountFormatter(cnt) + " · " + shelfRoot.previewHintText
                return shelfRoot.notRunningText
              }
              color: Util.alpha(Commons.Color.popups.text, 0.68)
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }
          }

          Item {
            id: newWinBtn
            width: Math.round(newWinLabel.implicitWidth) + Style.space(14)
            height: Style.space(26)

            Rectangle {
              anchors.fill: parent
              radius: Math.round(height / 2)
              color: newWinMa.containsMouse ? Util.alpha(Commons.Color.accent, 0.25) : Util.alpha(Commons.Color.popups.text, 0.1)
              border.width: 1
              border.color: Util.alpha(Commons.Color.popups.border, 0.35)
            }

            Text {
              id: newWinLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "+ " + shelfRoot.launchNewText
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            MouseArea {
              id: newWinMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: shelfRoot.showPopoverTip(shelfRoot.newWindowTipText, newWinBtn)
              onExited: shelfRoot.clearPopoverTip(newWinBtn)
              onClicked: if (shelfRoot.previewItem) shelfRoot.launchAppRequested(shelfRoot.previewItem)
            }
          }
        }

        // Thumbnails strip (2-up grid up to 4 cards)
        Grid {
          width: parent.width
          columns: (shelfRoot.previewItem && shelfRoot.previewItem.windows && shelfRoot.previewItem.windows.length > 1) ? 2 : 1
          spacing: Style.space(8)
          visible: !!(shelfRoot.previewItem && shelfRoot.previewItem.windows && shelfRoot.previewItem.windows.length > 0)

          Repeater {
            model: shelfRoot.previewItem && shelfRoot.previewItem.windows ? shelfRoot.previewItem.windows.slice(0, 4) : []

            delegate: Item {
              required property var modelData
              readonly property int colCount: (shelfRoot.previewItem && shelfRoot.previewItem.windows && shelfRoot.previewItem.windows.length > 1) ? 2 : 1
              width: colCount > 1 ? Math.floor((popoverCol.width - Style.space(8)) / 2) : popoverCol.width
              height: Style.space(124)

              Rectangle {
                anchors.fill: parent
                radius: Style.cornerRadius
                color: cardMa.containsMouse ? Util.alpha(Commons.Color.accent, 0.14) : Util.alpha(Commons.Color.background, 0.78)
                border.width: modelData.active ? 2 : 1
                border.color: modelData.active ? Commons.Color.accent : Util.alpha(Commons.Color.popups.border, 0.45)

                MouseArea {
                  id: cardMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    shelfRoot.focusWindowRequested(modelData)
                    shelfRoot.closePopovers()
                  }
                }

                Column {
                  anchors.fill: parent
                  anchors.margins: Style.space(6)
                  spacing: Style.space(5)

                  Item {
                    width: parent.width
                    height: parent.height - Style.space(22)

                    Rectangle {
                      anchors.fill: parent
                      radius: Math.max(4, Style.cornerRadius - 3)
                      color: Util.alpha(Commons.Color.foreground, 0.06)
                      border.width: 1
                      border.color: Util.alpha(Commons.Color.popups.border, 0.25)

                      Loader {
                        id: liveLoader
                        anchors.fill: parent
                        anchors.margins: 1
                        active: shelfRoot.enableLiveCapture && shelfRoot.activePopover === "preview" && !!(modelData.waylandToplevel || modelData.toplevel)
                        source: "LiveThumbnail.qml"
                        onLoaded: {
                          item.captureObj = modelData.waylandToplevel || modelData.toplevel
                        }
                        onItemChanged: {
                          if (item) item.captureObj = modelData.waylandToplevel || modelData.toplevel
                        }
                      }

                      // Crisp glass fallback when screencopy has no live frame (or offscreen)
                      Column {
                        anchors.centerIn: parent
                        spacing: Style.space(4)
                        visible: !liveLoader.item || !liveLoader.item.hasFrame

                        Image {
                          anchors.horizontalCenter: parent.horizontalCenter
                          width: Style.space(28)
                          height: Style.space(28)
                          sourceSize: Qt.size(width * 2, height * 2)
                          fillMode: Image.PreserveAspectFit
                          smooth: true
                          source: modelData.iconSource ? modelData.iconSource : ""
                          visible: status === Image.Ready
                        }

                        Text {
                          anchors.horizontalCenter: parent.horizontalCenter
                          textFormat: Text.PlainText
                          text: shelfRoot.previewItem ? shelfRoot.previewItem.glyph : "\u{F05AF}"
                          color: modelData.active ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.78)
                          font.family: Style.font.family
                          font.pixelSize: Style.space(22)
                          visible: !modelData.iconSource
                        }
                      }

                      // Quick close window pill
                      Rectangle {
                        id: closeWinPill
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: Style.space(4)
                        width: Style.space(20)
                        height: Style.space(20)
                        radius: Math.round(width / 2)
                        color: closeWinMa.containsMouse ? Commons.Color.urgent : Util.alpha(Commons.Color.background, 0.75)

                        Text {
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: "×"
                          color: closeWinMa.containsMouse ? "#ffffff" : Commons.Color.popups.text
                          font.family: Style.font.family
                          font.pixelSize: Style.font.body
                          font.bold: true
                        }

                        MouseArea {
                          id: closeWinMa
                          anchors.fill: parent
                          hoverEnabled: true
                          cursorShape: Qt.PointingHandCursor
                          onEntered: shelfRoot.showPopoverTip(shelfRoot.closeWindowTipText, closeWinPill)
                          onExited: shelfRoot.clearPopoverTip(closeWinPill)
                          onClicked: function(mouse) {
                            mouse.accepted = true
                            shelfRoot.clearPopoverTip(closeWinPill)
                            shelfRoot.closeWindowRequested(modelData)
                          }
                        }
                      }
                    }
                  }

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: String(modelData.title || "")
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                  }
                }
              }
            }
          }
        }
      }

      // ── DOWNLOADS & CAPTURES STACK POPOVER ──────────────────────────────────
      Column {
        width: parent.width
        spacing: Style.space(8)
        visible: shelfRoot.activePopover === "downloads"

        Row {
          width: parent.width
          spacing: Style.space(6)

          Text {
            width: Math.max(Style.space(80), parent.width - refreshStackBtn.width - openFolderBtn.width - closeDlBtn.width - Style.space(18))
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: shelfRoot.downloadsLabel
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
          }

          Item {
            id: refreshStackBtn
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(refreshText.implicitWidth) + Style.space(10)
            height: Style.space(24)

            Rectangle {
              anchors.fill: parent
              radius: Math.round(height / 2)
              color: refreshStackMa.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.16) : Util.alpha(Commons.Color.popups.text, 0.08)
            }

            Text {
              id: refreshText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: shelfRoot.refreshFilesText
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }

            MouseArea {
              id: refreshStackMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: shelfRoot.showPopoverTip(shelfRoot.refreshTipText, refreshStackBtn)
              onExited: shelfRoot.clearPopoverTip(refreshStackBtn)
              onClicked: shelfRoot.refreshDownloadsRequested()
            }
          }

          Item {
            id: openFolderBtn
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(folderBtnText.implicitWidth) + Style.space(10)
            height: Style.space(24)

            Rectangle {
              anchors.fill: parent
              radius: Math.round(height / 2)
              color: folderBtnMa.containsMouse ? Util.alpha(Commons.Color.accent, 0.25) : Util.alpha(Commons.Color.popups.text, 0.08)
            }

            Text {
              id: folderBtnText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: shelfRoot.openFolderText
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            MouseArea {
              id: folderBtnMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: shelfRoot.showPopoverTip(shelfRoot.openFolderTipText, openFolderBtn)
              onExited: shelfRoot.clearPopoverTip(openFolderBtn)
              onClicked: {
                shelfRoot.openDownloadsFolderRequested()
                shelfRoot.closePopovers()
              }
            }
          }

          Item {
            id: closeDlBtn
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(22)
            height: Style.space(22)

            Rectangle {
              anchors.fill: parent
              radius: Math.round(width / 2)
              color: closeDlMa.containsMouse ? Util.alpha(Commons.Color.urgent, 0.22) : Util.alpha(Commons.Color.popups.text, 0.08)
            }

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "×"
              color: closeDlMa.containsMouse ? Commons.Color.urgent : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: true
            }

            MouseArea {
              id: closeDlMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: shelfRoot.showPopoverTip(shelfRoot.closePopoverTipText, closeDlBtn)
              onExited: shelfRoot.clearPopoverTip(closeDlBtn)
              onClicked: shelfRoot.closePopovers()
            }
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(4)
          visible: shelfRoot.recentFiles && shelfRoot.recentFiles.length > 0

          Repeater {
            model: shelfRoot.recentFiles ? shelfRoot.recentFiles : []

            delegate: Item {
              required property var modelData
              width: popoverCol.width
              height: Style.space(34)

              Rectangle {
                anchors.fill: parent
                radius: Math.max(6, Style.cornerRadius - 2)
                color: fileRowMa.containsMouse ? Util.alpha(Commons.Color.accent, 0.14) : Util.alpha(Commons.Color.background, 0.45)

                Row {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(8)
                  spacing: Style.space(8)

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: shelfRoot.glyphForFileKind(modelData.kind)
                    color: modelData.kind === "image" ? Commons.Color.accent : Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.subtitle
                  }

                  Text {
                    width: Math.max(Style.space(60), parent.width - Math.round(ageTxt.implicitWidth) - Style.space(34))
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: String(modelData.name || "")
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideMiddle
                  }

                  Text {
                    id: ageTxt
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: shelfRoot.ageFormatter(modelData)
                    color: Util.alpha(Commons.Color.popups.text, 0.62)
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                  }
                }

                MouseArea {
                  id: fileRowMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    shelfRoot.openFileRequested(modelData.path)
                    shelfRoot.closePopovers()
                  }
                }
              }
            }
          }
        }

        Text {
          width: parent.width
          visible: !shelfRoot.recentFiles || shelfRoot.recentFiles.length === 0
          textFormat: Text.PlainText
          text: shelfRoot.emptyFilesText
          color: Util.alpha(Commons.Color.popups.text, 0.64)
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          horizontalAlignment: Text.AlignHCenter
          topPadding: Style.space(8)
          bottomPadding: Style.space(8)
        }
      }

      // ── CONTEXT MENU POPOVER ────────────────────────────────────────────────
      Column {
        width: parent.width
        spacing: Style.space(4)
        visible: shelfRoot.activePopover === "context" && !!shelfRoot.previewItem

        Row {
          width: parent.width
          height: Style.space(22)
          spacing: Style.space(6)

          Text {
            width: Math.max(Style.space(80), parent.width - closeCtxBtn.width - Style.space(6))
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: shelfRoot.previewItem ? shelfRoot.previewItem.name : ""
            color: Util.alpha(Commons.Color.popups.text, 0.68)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
            elide: Text.ElideRight
          }

          Item {
            id: closeCtxBtn
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(20)
            height: Style.space(20)

            Rectangle {
              anchors.fill: parent
              radius: Math.round(width / 2)
              color: closeCtxMa.containsMouse ? Util.alpha(Commons.Color.urgent, 0.22) : Util.alpha(Commons.Color.popups.text, 0.08)
            }

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "×"
              color: closeCtxMa.containsMouse ? Commons.Color.urgent : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            MouseArea {
              id: closeCtxMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: shelfRoot.showPopoverTip(shelfRoot.closePopoverTipText, closeCtxBtn)
              onExited: shelfRoot.clearPopoverTip(closeCtxBtn)
              onClicked: shelfRoot.closePopovers()
            }
          }
        }

        Repeater {
          model: {
            var it = shelfRoot.previewItem
            if (!it) return []
            var list = []
            if (it.windows && it.windows.length > 0) {
              list.push({ id: "focus", label: shelfRoot.focusWindowText, danger: false })
            }
            list.push({ id: "new", label: shelfRoot.launchNewText, danger: false })
            if (it.hasEntry || it.pinned) {
              list.push({ id: "pin", label: it.pinned ? shelfRoot.unpinAppText : shelfRoot.pinAppText, danger: false })
            }
            if (it.windows && it.windows.length > 0) {
              list.push({ id: "quit", label: shelfRoot.closeAllText, danger: true })
            }
            return list
          }

          delegate: Item {
            required property var modelData
            width: popoverCol.width
            height: Style.space(30)

            Rectangle {
              anchors.fill: parent
              radius: Math.max(6, Style.cornerRadius - 2)
              color: ctxMa.containsMouse
                ? (modelData.danger ? Util.alpha(Commons.Color.urgent, 0.2) : Util.alpha(Commons.Color.accent, 0.16))
                : "transparent"

              Text {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: modelData.label
                color: modelData.danger ? Commons.Color.urgent : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: modelData.id === "focus"
              }

              MouseArea {
                id: ctxMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  var it = shelfRoot.previewItem
                  if (!it) return
                  if (modelData.id === "focus" && it.windows && it.windows.length > 0) {
                    shelfRoot.focusWindowRequested(it.windows[0])
                  } else if (modelData.id === "new") {
                    shelfRoot.launchAppRequested(it)
                  } else if (modelData.id === "pin") {
                    shelfRoot.togglePinRequested(it)
                  } else if (modelData.id === "quit") {
                    shelfRoot.quitAppRequested(it)
                  }
                  shelfRoot.closePopovers()
                }
              }
            }
          }
        }
      }
    }
  }

  // ── LIVING GLASS DOCK PILL ──────────────────────────────────────────────────
  Rectangle {
    id: pill
    x: {
      if (shelfRoot.position === "left") return Style.space(6)
      if (shelfRoot.position === "right") return shelfRoot.width - width - Style.space(6)
      return Math.round((shelfRoot.width - width) / 2)
    }
    y: {
      if (shelfRoot.position === "top") return Style.space(6)
      if (shelfRoot.position === "bottom") return shelfRoot.height - height - Style.space(6)
      return Math.round((shelfRoot.height - height) / 2)
    }

    width: pillRow.implicitWidth + (shelfRoot.isVertical ? Style.space(18) : shelfRoot.padOuter * 2)
    height: pillRow.implicitHeight + (shelfRoot.isVertical ? shelfRoot.padOuter * 2 : Style.space(18))
    radius: Style.cornerRadius + Style.space(6)
    color: shelfRoot.glassy
      ? Util.alpha(Commons.Color.background, 0.78)
      : Util.alpha(Commons.Color.background, 0.36)
    border.width: Style.normalBorderWidth
    border.color: Util.alpha(Commons.Color.popups.border, shelfRoot.glassy ? 0.58 : 0.32)

    // Inner top frosted specular highlight
    Rectangle {
      anchors.top: parent.top
      anchors.topMargin: 1
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(Style.space(32), parent.width - Math.round(parent.radius * 2.2))
      height: 1
      color: Qt.rgba(1, 1, 1, shelfRoot.glassy ? 0.26 : 0.12)
    }

    HoverHandler {
      id: pillHoverHandler
      onHoveredChanged: {
        if (!hovered && shelfRoot.activePopover === "preview") {
          previewDismissTimer.restart()
        } else if (hovered) {
          previewDismissTimer.stop()
        }
      }
    }

    Grid {
      id: pillRow
      anchors.centerIn: parent
      columns: shelfRoot.isVertical ? 1 : 7
      rowSpacing: Style.space(6)
      columnSpacing: Style.space(6)

      // 1. Applications Launcher Button
      Item {
        id: appsBtnItem
        width: shelfRoot.isVertical ? shelfRoot.baseIconSize + Style.space(6) : shelfRoot.baseIconSize
        height: shelfRoot.isVertical ? shelfRoot.baseIconSize : shelfRoot.baseIconSize + Style.space(6)

        Rectangle {
          x: shelfRoot.position === "left" ? Style.space(6) : 0
          y: shelfRoot.position === "top" ? Style.space(6) : 0
          width: shelfRoot.baseIconSize
          height: shelfRoot.baseIconSize
          radius: Style.cornerRadius + 2
          color: appsBtnMa.containsMouse ? Util.alpha(Commons.Color.accent, 0.24) : Util.alpha(Commons.Color.foreground, 0.10)
          border.width: 1
          border.color: appsBtnMa.containsMouse ? Commons.Color.accent : Util.alpha(Commons.Color.popups.border, 0.42)

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{F003B}"
            color: Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Style.space(22)
          }
        }

        MouseArea {
          id: appsBtnMa
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: shelfRoot.setHoveredTooltip(shelfRoot.appsTooltipText, appsBtnItem, "Super + Space")
          onExited: if (shelfRoot.hoveredLabel === shelfRoot.appsTooltipText) shelfRoot.clearHoveredTooltip()
          onClicked: {
            shelfRoot.closePopovers()
            shelfRoot.launcherRequested()
          }
        }
      }

      // Frosted divider
      Item {
        width: shelfRoot.isVertical ? shelfRoot.baseIconSize : Style.space(6)
        height: shelfRoot.isVertical ? Style.space(6) : shelfRoot.baseIconSize

        Rectangle {
          anchors.centerIn: parent
          width: shelfRoot.isVertical ? Style.space(24) : 1
          height: shelfRoot.isVertical ? 1 : Style.space(24)
          color: Util.alpha(Commons.Color.popups.border, 0.48)
        }
      }

      // 2. Pinned + Running App Slots (HoverHandler prevents child MouseArea swallowing moves)
      Grid {
        id: appsSlotsRow
        columns: shelfRoot.isVertical ? 1 : Math.max(1, shelfRoot.dockItems ? shelfRoot.dockItems.length : 1)
        rowSpacing: shelfRoot.slotStep - shelfRoot.baseIconSize
        columnSpacing: shelfRoot.slotStep - shelfRoot.baseIconSize

        HoverHandler {
          id: slotsHoverHandler
          onHoveredChanged: {
            if (!hovered) {
              shelfRoot.hoveredSlotFloat = -1
            }
          }
          onPointChanged: {
            var pos = point.position
            var coord = shelfRoot.isVertical ? pos.y : pos.x
            shelfRoot.hoveredSlotFloat = (coord - shelfRoot.baseIconSize / 2) / shelfRoot.slotStep
          }
        }

        Repeater {
          model: shelfRoot.dockItems

          delegate: Item {
            id: slotItem
            required property var modelData
            required property int index

            readonly property real effMaxMag: Math.min(shelfRoot.maxMagScale, 1.24)
            readonly property real targetMag: {
              if (shelfRoot.hoveredSlotFloat >= 0) {
                return Model.parabolicScale(index - shelfRoot.hoveredSlotFloat, effMaxMag, 2.2)
              }
              if (shelfRoot.activePopover === "preview" && shelfRoot.previewKey === modelData.key) {
                return Math.min(effMaxMag, 1.18)
              }
              return 1.0
            }

            property real magScale: targetMag
            Behavior on magScale {
              NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
            }

            readonly property int liftPx: Math.round((magScale - 1.0) * shelfRoot.baseIconSize * 0.56)
            readonly property int maxLiftPx: Math.round((effMaxMag - 1.0) * shelfRoot.baseIconSize * 0.56)

            z: slotMa.containsMouse ? 20 : (modelData.active ? 2 : 1)
            width: shelfRoot.isVertical ? shelfRoot.baseIconSize + Style.space(6) : shelfRoot.baseIconSize
            height: shelfRoot.isVertical ? shelfRoot.baseIconSize : shelfRoot.baseIconSize + Style.space(6)

            // Icon lifts cleanly inward away from active edge without disturbing grid geometry
            Item {
              id: iconWrap
              width: Math.round(shelfRoot.baseIconSize * slotItem.magScale)
              height: Math.round(shelfRoot.baseIconSize * slotItem.magScale)
              x: {
                if (shelfRoot.position === "left") return Style.space(6) + slotItem.liftPx
                if (shelfRoot.position === "right") return slotItem.width - width - Style.space(6) - slotItem.liftPx
                return Math.round((slotItem.width - width) / 2)
              }
              y: {
                if (shelfRoot.position === "top") return Style.space(6) + slotItem.liftPx
                if (shelfRoot.position === "bottom") return slotItem.height - height - Style.space(6) - slotItem.liftPx
                return Math.round((slotItem.height - height) / 2)
              }

              Rectangle {
                anchors.fill: parent
                radius: Math.round(Style.cornerRadius * slotItem.magScale) + 2
                color: modelData.active
                  ? Util.alpha(Commons.Color.accent, 0.24)
                  : (slotMa.containsMouse ? Util.alpha(Commons.Color.foreground, 0.16) : Util.alpha(Commons.Color.foreground, 0.08))
                border.width: modelData.active ? 1.5 : 1
                border.color: modelData.active
                  ? Commons.Color.accent
                  : Util.alpha(Commons.Color.popups.border, slotMa.containsMouse ? 0.68 : 0.35)

                Image {
                  anchors.centerIn: parent
                  width: Math.round(parent.width * 0.68)
                  height: Math.round(parent.height * 0.68)
                  sourceSize: Qt.size(width * 2, height * 2)
                  fillMode: Image.PreserveAspectFit
                  smooth: true
                  source: modelData.iconSource ? modelData.iconSource : ""
                  visible: status === Image.Ready
                }

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData.glyph ? modelData.glyph : "\u{F05AF}"
                  color: modelData.active ? Commons.Color.accent : Commons.Color.foreground
                  font.family: Style.font.family
                  font.pixelSize: Math.round(Style.space(21) * slotItem.magScale)
                  visible: !modelData.iconSource
                }

                // Multi-window count pill badge
                Rectangle {
                  visible: modelData.count > 1
                  anchors.top: parent.top
                  anchors.right: parent.right
                  anchors.topMargin: -Style.space(3)
                  anchors.rightMargin: -Style.space(3)
                  width: Math.max(Style.space(16), Math.round(badgeTxt.implicitWidth) + Style.space(6))
                  height: Style.space(16)
                  radius: Math.round(height / 2)
                  color: Commons.Color.accent
                  border.width: 1
                  border.color: Commons.Color.background

                  Text {
                    id: badgeTxt
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: Commons.I18n.formatNumber(modelData.count)
                    color: Commons.Color.background
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }
              }
            }

            Timer {
              id: hoverPreviewTimer
              interval: 260
              repeat: false
              onTriggered: {
                if (slotMa.containsMouse && modelData.running) {
                  shelfRoot.showPreviewFor(modelData.key)
                }
              }
            }

            // Dedicated stationary hitbox covering resting slot and max magnification lift
            MouseArea {
              id: slotMa
              x: shelfRoot.isVertical
                ? (shelfRoot.position === "right" ? -slotItem.maxLiftPx - Style.space(2) : 0)
                : -Math.floor((shelfRoot.slotStep - shelfRoot.baseIconSize) / 2)
              y: shelfRoot.isVertical
                ? -Math.floor((shelfRoot.slotStep - shelfRoot.baseIconSize) / 2)
                : (shelfRoot.position === "top" ? 0 : -slotItem.maxLiftPx - Style.space(4))
              width: shelfRoot.isVertical
                ? slotItem.width + slotItem.maxLiftPx + Style.space(2)
                : shelfRoot.slotStep
              height: shelfRoot.isVertical
                ? shelfRoot.slotStep
                : slotItem.height + slotItem.maxLiftPx + Style.space(4)
              hoverEnabled: true
              acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
              cursorShape: Qt.PointingHandCursor
              onEntered: {
                previewDismissTimer.stop()
                var slotTip = modelData.count > 1
                  ? (modelData.name + " \u00b7 " + shelfRoot.windowCountFormatter(modelData.count))
                  : modelData.name
                shelfRoot.setHoveredTooltip(slotTip, slotItem, Model.shortcutForApp(modelData.key))
                if (modelData.running) hoverPreviewTimer.restart()
                else if (shelfRoot.activePopover === "preview") shelfRoot.closePopovers()
              }
              onExited: {
                hoverPreviewTimer.stop()
                if (shelfRoot.hoveredLabel && shelfRoot.hoveredLabel.indexOf(modelData.name) === 0) shelfRoot.clearHoveredTooltip()
              }
              onPressed: hoverPreviewTimer.stop()
              onClicked: function(mouse) {
                hoverPreviewTimer.stop()
                if (mouse.button === Qt.RightButton) {
                  shelfRoot.showContextFor(modelData.key)
                  return
                }
                if (mouse.button === Qt.MiddleButton) {
                  shelfRoot.launchAppRequested(modelData)
                  shelfRoot.closePopovers()
                  return
                }
                if (modelData.windows && modelData.windows.length > 0) {
                  if (modelData.windows.length > 1 && shelfRoot.activePopover !== "preview") {
                    shelfRoot.showPreviewFor(modelData.key)
                  } else {
                    shelfRoot.focusWindowRequested(modelData.windows[0])
                    shelfRoot.closePopovers()
                  }
                } else {
                  shelfRoot.launchAppRequested(modelData)
                  shelfRoot.closePopovers()
                }
              }
            }

            // Running / Active indicator dot adapted for edge orientation
            Rectangle {
              visible: modelData.running
              readonly property int pillLen: modelData.active ? Style.space(14) : Style.space(5)
              width: shelfRoot.isVertical ? Style.space(3) : pillLen
              height: shelfRoot.isVertical ? pillLen : Style.space(3)
              radius: 2
              color: modelData.active ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.78)

              x: {
                if (shelfRoot.position === "left") return 0
                if (shelfRoot.position === "right") return slotItem.width - width
                return Math.round((slotItem.width - width) / 2)
              }
              y: {
                if (shelfRoot.position === "top") return 0
                if (shelfRoot.position === "bottom") return slotItem.height - height
                return Math.round((slotItem.height - height) / 2)
              }

              Behavior on width {
                NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
              }
              Behavior on height {
                NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
              }
            }
          }
        }
      }

      // Frosted divider before Utilities & Stacks
      Item {
        width: shelfRoot.isVertical ? shelfRoot.baseIconSize : Style.space(6)
        height: shelfRoot.isVertical ? Style.space(6) : shelfRoot.baseIconSize

        Rectangle {
          anchors.centerIn: parent
          width: shelfRoot.isVertical ? Style.space(24) : 1
          height: shelfRoot.isVertical ? 1 : Style.space(24)
          color: Util.alpha(Commons.Color.popups.border, 0.48)
        }
      }

      // 3. Downloads & Captures Stack Button
      Item {
        id: dlBtnItem
        width: shelfRoot.isVertical ? shelfRoot.baseIconSize + Style.space(6) : shelfRoot.baseIconSize
        height: shelfRoot.isVertical ? shelfRoot.baseIconSize : shelfRoot.baseIconSize + Style.space(6)

        Rectangle {
          x: shelfRoot.position === "left" ? Style.space(6) : 0
          y: shelfRoot.position === "top" ? Style.space(6) : 0
          width: shelfRoot.baseIconSize
          height: shelfRoot.baseIconSize
          radius: Style.cornerRadius + 2
          color: (shelfRoot.activePopover === "downloads" || dlBtnMa.containsMouse)
            ? Util.alpha(Commons.Color.accent, 0.24)
            : Util.alpha(Commons.Color.foreground, 0.10)
          border.width: 1
          border.color: shelfRoot.activePopover === "downloads"
            ? Commons.Color.accent
            : Util.alpha(Commons.Color.popups.border, 0.42)

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{F024B}"
            color: shelfRoot.activePopover === "downloads" ? Commons.Color.accent : Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Style.space(20)
          }

          Rectangle {
            visible: shelfRoot.recentFiles && shelfRoot.recentFiles.length > 0
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: -Style.space(3)
            anchors.rightMargin: -Style.space(3)
            width: Math.max(Style.space(16), Math.round(dlBadgeTxt.implicitWidth) + Style.space(6))
            height: Style.space(16)
            radius: Math.round(height / 2)
            color: Commons.Color.accent
            border.width: 1
            border.color: Commons.Color.background

            Text {
              id: dlBadgeTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: Commons.I18n.formatNumber(shelfRoot.recentFiles ? shelfRoot.recentFiles.length : 0)
              color: Commons.Color.background
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }
        }

        MouseArea {
          id: dlBtnMa
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: shelfRoot.setHoveredTooltip(shelfRoot.downloadsTooltipText, dlBtnItem, "")
          onExited: if (shelfRoot.hoveredLabel === shelfRoot.downloadsTooltipText) shelfRoot.clearHoveredTooltip()
          onClicked: shelfRoot.toggleDownloadsPopover()
        }
      }

      // 4. Opro Settings Quick Launch Button
      Item {
        id: cfgBtnItem
        width: shelfRoot.isVertical ? shelfRoot.baseIconSize + Style.space(6) : shelfRoot.baseIconSize
        height: shelfRoot.isVertical ? shelfRoot.baseIconSize : shelfRoot.baseIconSize + Style.space(6)

        Rectangle {
          x: shelfRoot.position === "left" ? Style.space(6) : 0
          y: shelfRoot.position === "top" ? Style.space(6) : 0
          width: shelfRoot.baseIconSize
          height: shelfRoot.baseIconSize
          radius: Style.cornerRadius + 2
          color: cfgBtnMa.containsMouse ? Util.alpha(Commons.Color.accent, 0.24) : Util.alpha(Commons.Color.foreground, 0.10)
          border.width: 1
          border.color: cfgBtnMa.containsMouse ? Commons.Color.accent : Util.alpha(Commons.Color.popups.border, 0.42)

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\ue615"
            color: Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Style.space(19)
          }
        }

        MouseArea {
          id: cfgBtnMa
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: shelfRoot.setHoveredTooltip(shelfRoot.settingsTooltipText, cfgBtnItem, "Super + I")
          onExited: if (shelfRoot.hoveredLabel === shelfRoot.settingsTooltipText) shelfRoot.clearHoveredTooltip()
          onClicked: {
            shelfRoot.closePopovers()
            shelfRoot.settingsRequested()
          }
        }
      }

      // 5. Trash Folder Button
      Item {
        id: trashBtnItem
        width: shelfRoot.isVertical ? shelfRoot.baseIconSize + Style.space(6) : shelfRoot.baseIconSize
        height: shelfRoot.isVertical ? shelfRoot.baseIconSize : shelfRoot.baseIconSize + Style.space(6)

        Rectangle {
          x: shelfRoot.position === "left" ? Style.space(6) : 0
          y: shelfRoot.position === "top" ? Style.space(6) : 0
          width: shelfRoot.baseIconSize
          height: shelfRoot.baseIconSize
          radius: Style.cornerRadius + 2
          color: trashBtnMa.containsMouse ? Util.alpha(Commons.Color.foreground, 0.18) : Util.alpha(Commons.Color.foreground, 0.10)
          border.width: 1
          border.color: Util.alpha(Commons.Color.popups.border, 0.42)

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{F01B4}"
            color: Util.alpha(Commons.Color.foreground, 0.88)
            font.family: Style.font.family
            font.pixelSize: Style.space(19)
          }
        }

        MouseArea {
          id: trashBtnMa
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: shelfRoot.setHoveredTooltip(shelfRoot.trashTooltipText, trashBtnItem, "")
          onExited: if (shelfRoot.hoveredLabel === shelfRoot.trashTooltipText) shelfRoot.clearHoveredTooltip()
          onClicked: {
            shelfRoot.closePopovers()
            shelfRoot.trashRequested()
          }
        }
      }
    }
  }
}
