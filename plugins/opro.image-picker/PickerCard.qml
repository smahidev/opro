import QtQuick
import QtQuick.Effects
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PickerModel.js" as Model

Item {
  id: cardRoot

  required property var strings
  property string mode: "themes"
  property var themeItems: []
  property var themeFamilyItems: []
  property var wallpaperItems: []
  property var genericItems: []
  property string activeThemeSlug: ""
  property string activeWallpaperPath: ""
  property bool overlayOpen: false
  property bool deleteConfirmOpen: false
  property string pendingDeleteName: ""

  property string themeFilter: "all"
  property string wallpaperScope: "current"
  property string queryText: ""
  property int selectedIndex: 0
  property int confirmButtonIndex: 1
  property string inspectorThemeMode: ""

  // Floating inline frosted tooltip state
  property string tipText: ""
  property string tipShortcut: ""
  property real tipX: 0
  property real tipY: 0
  property real tipH: 0
  property var tipTarget: null

  signal modeSwitchRequested(string nextMode)
  signal applyRequested(var item)
  signal applyThemeVariantRequested(var item, string variantMode)
  signal nextWallpaperRequested()
  signal deleteRequested(var item)
  signal deleteConfirmed()
  signal deleteCanceled()
  signal settingsRequested()
  signal closeRequested()

  readonly property var themeBundle: Model.filterThemeFamilies(
    (themeFamilyItems && themeFamilyItems.length > 0) ? themeFamilyItems : themeItems,
    themeFilter,
    queryText
  )
  readonly property var wallpaperBundle: Model.filterWallpapers(wallpaperItems, wallpaperScope, queryText)
  readonly property var displayedItems: {
    if (mode === "themes") return themeBundle.items
    if (mode === "backgrounds") return wallpaperBundle.items
    var list = Array.isArray(genericItems) ? genericItems : []
    var needle = String(queryText || "").trim().toLowerCase()
    if (!needle) return list
    var out = []
    for (var i = 0; i < list.length; i++) {
      var g = list[i]
      if (!g) continue
      var hay = (String(g.title || "") + " " + String(g.fileName || "")).toLowerCase()
      if (hay.indexOf(needle) !== -1) out.push(g)
    }
    return out
  }

  readonly property var selectedItem: (selectedIndex >= 0 && selectedIndex < displayedItems.length)
    ? displayedItems[selectedIndex]
    : null
  readonly property string activeInspectorModeKey: {
    if (mode !== "themes" || !selectedItem) return "dark"
    if (inspectorThemeMode === "light" || inspectorThemeMode === "dark") return inspectorThemeMode
    if (selectedItem.activeMode === "light" || selectedItem.activeMode === "dark") return selectedItem.activeMode
    return (selectedItem.dark && selectedItem.dark.exists) ? "dark" : "light"
  }
  readonly property var activeInspectorVariant: {
    if (mode !== "themes" || !selectedItem) return null
    if (selectedItem.dark && selectedItem.light) {
      return activeInspectorModeKey === "light" ? selectedItem.light : selectedItem.dark
    }
    return selectedItem
  }
  readonly property bool selectedCanDelete: mode === "themes" && Model.canDeleteTheme(selectedItem)

  onSelectedItemChanged: {
    if (mode === "themes" && selectedItem) {
      inspectorThemeMode = (selectedItem.activeMode === "light" || selectedItem.activeMode === "dark")
        ? selectedItem.activeMode
        : ((selectedItem.dark && selectedItem.dark.exists) ? "dark" : "light")
    } else {
      inspectorThemeMode = ""
    }
  }

  onDisplayedItemsChanged: {
    if (displayedItems.length === 0) selectedIndex = 0
    else if (selectedIndex >= displayedItems.length) selectedIndex = displayedItems.length - 1
    else if (selectedIndex < 0) selectedIndex = 0
  }

  onOverlayOpenChanged: {
    if (!overlayOpen) clearInlineTip(null)
  }

  function showInlineTip(item, label, shortcut) {
    if (!item || !label) { clearInlineTip(null); return }
    tipTarget = item
    tipText = String(label || "")
    tipShortcut = String(shortcut || "")
    var pt = item.mapToItem(surface, item.width / 2, 0)
    tipX = pt.x
    tipY = pt.y
    tipH = item.height
    inlineTipTimer.restart()
  }

  function clearInlineTip(item) {
    if (item && tipTarget !== item) return
    inlineTipTimer.stop()
    tipTarget = null
    tipText = ""
    tipShortcut = ""
  }

  function resetForOpen(nextMode, selectedImage) {
    queryText = ""
    searchInput.text = ""
    clearInlineTip(null)
    confirmButtonIndex = 1
    if (nextMode === "themes") themeFilter = "all"
    else if (nextMode === "backgrounds") wallpaperScope = "current"
    var idx = Model.findActiveIndex(displayedItems, nextMode, activeThemeSlug, activeWallpaperPath, selectedImage || "")
    selectedIndex = idx
    Qt.callLater(function() {
      galleryGrid.positionViewAtIndex(cardRoot.selectedIndex, GridView.Contain)
      searchInput.forceActiveFocus()
    })
  }

  function syncActiveSelection(selectedImage) {
    var idx = Model.findActiveIndex(displayedItems, mode, activeThemeSlug, activeWallpaperPath, selectedImage || "")
    selectedIndex = idx
    Qt.callLater(function() {
      galleryGrid.positionViewAtIndex(cardRoot.selectedIndex, GridView.Contain)
    })
  }

  function focusSearch() {
    searchInput.forceActiveFocus()
  }

  function moveSelection(dir) {
    if (displayedItems.length === 0) return
    var cols = Math.max(1, galleryGrid.colCount)
    selectedIndex = Model.stepGridIndex(selectedIndex, displayedItems.length, cols, dir)
    galleryGrid.positionViewAtIndex(selectedIndex, GridView.Contain)
  }

  function triggerApply() {
    if (!selectedItem) return
    if (mode === "themes" && selectedItem.dark && selectedItem.light) {
      applyThemeVariantRequested(selectedItem, activeInspectorModeKey)
    } else {
      applyRequested(selectedItem)
    }
  }

  function splitKeys(shortcut) {
    var raw = String(shortcut || "").trim()
    if (!raw) return []
    return raw.split(/\s*\+\s*/).filter(function(k) { return k.length > 0 })
  }

  Timer {
    id: inlineTipTimer
    interval: 340
    repeat: false
  }

  component KeycapStrip: Row {
    id: kStrip
    property string shortcutText: ""
    property var keyTokens: cardRoot.splitKeys(shortcutText)
    property color capFill: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
    property color capBorder: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.44)
    property color capTextColor: Commons.Color.popups.text
    spacing: Style.space(3)
    visible: keyTokens.length > 0

    Repeater {
      model: kStrip.keyTokens
      delegate: Rectangle {
        id: keyCap
        required property string modelData
        width: Math.max(Style.space(18), capLbl.implicitWidth + Style.space(8))
        height: Style.space(18)
        radius: Style.space(4)
        color: kStrip.capFill
        border.width: 1
        border.color: kStrip.capBorder

        Text {
          id: capLbl
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: keyCap.modelData
          color: kStrip.capTextColor
          font.family: Style.font.family
          font.pixelSize: Math.max(9, Style.font.caption - 2)
          font.bold: true
        }
      }
    }
  }

  component PillChip: Item {
    id: pChip
    property string labelText: ""
    property int countNum: -1
    property bool activePill: false
    property string tipLabel: ""
    property string tipKeys: ""
    signal activated()

    width: Math.round(chipRow.implicitWidth) + Style.space(22)
    height: Style.space(28)

    Rectangle {
      anchors.fill: parent
      radius: Math.round(height / 2)
      color: pChip.activePill
        ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
        : (chipMa.containsMouse
            ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.11)
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05))
      border.width: 1
      border.color: pChip.activePill
        ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.56)
        : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

      Behavior on color {
        ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
      }
    }

    Row {
      id: chipRow
      anchors.centerIn: parent
      spacing: Style.space(6)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: pChip.labelText
        color: pChip.activePill ? Commons.Color.accent : Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: pChip.activePill
      }

      Text {
        visible: pChip.countNum >= 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: Commons.I18n.formatNumber(pChip.countNum)
        color: pChip.activePill
          ? Commons.Color.accent
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
        font.family: Style.font.family
        font.pixelSize: Math.max(9, Style.font.caption - 1)
      }
    }

    MouseArea {
      id: chipMa
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (pChip.tipLabel) cardRoot.showInlineTip(pChip, pChip.tipLabel, pChip.tipKeys)
      onExited: if (pChip.tipLabel) cardRoot.clearInlineTip(pChip)
      onClicked: {
        pChip.activated()
        cardRoot.focusSearch()
      }
    }
  }

  // Outer soft drop shadow halo
  Rectangle {
    anchors.centerIn: surface
    width: surface.width + Style.space(14)
    height: surface.height + Style.space(14)
    radius: surface.radius + Style.space(4)
    color: Qt.rgba(0, 0, 0, 0.30)
  }

  // Main frosted-glass Studio card
  Rectangle {
    id: surface
    anchors.fill: parent
    radius: Style.space(20)
    color: Util.alpha(Commons.Color.popups.background, 0.92)
    border.width: 1
    border.color: Util.alpha(Commons.Color.popups.border, 0.54)

    // Absorb clicks so scrim never closes clicks inside the studio
    MouseArea { anchors.fill: parent }

    // Top inner glass specular highlight
    Rectangle {
      anchors.top: parent.top
      anchors.topMargin: 1
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(Style.space(64), parent.width - Math.round(parent.radius * 2.2))
      height: 1
      color: "#ffffff"
      opacity: 0.22
    }

    Item {
      id: contentFrame
      anchors.fill: parent
      anchors.margins: Style.space(18)

      // ── 1. HEADER BAR ───────────────────────────────────────────────────────
      Item {
        id: headerBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: Style.space(44)

        // Left: Segmented Themes / Wallpapers Mode Switcher
        Rectangle {
          id: modeSwitcher
          visible: cardRoot.mode !== "generic"
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: modeSwitchRow.implicitWidth + Style.space(8)
          height: Style.space(36)
          radius: Style.space(12)
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

          Row {
            id: modeSwitchRow
            anchors.centerIn: parent
            spacing: Style.space(4)

            Repeater {
              model: [
                { id: "themes", icon: "\u{F03D8}", label: cardRoot.strings.t("ip.themesTab"), tip: cardRoot.strings.t("ip.themesTabTip"), sc: "Super + Ctrl + T" },
                { id: "backgrounds", icon: "\u{F02E9}", label: cardRoot.strings.t("ip.wallpapersTab"), tip: cardRoot.strings.t("ip.wallpapersTabTip"), sc: "Super + Ctrl + Space" }
              ]
              delegate: Rectangle {
                id: modeSeg
                required property var modelData
                readonly property bool isCurrent: cardRoot.mode === modelData.id
                width: modeSegRow.implicitWidth + Style.space(18)
                height: Style.space(28)
                radius: Style.space(9)
                color: isCurrent
                  ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
                  : (modeSegMa.containsMouse
                      ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.09)
                      : "transparent")
                border.width: 1
                border.color: isCurrent
                  ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.56)
                  : "transparent"

                Behavior on color {
                  ColorAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic }
                }

                Row {
                  id: modeSegRow
                  anchors.centerIn: parent
                  spacing: Style.space(6)

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: modeSeg.modelData.icon
                    color: modeSeg.isCurrent ? Commons.Color.accent : Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                  }

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: modeSeg.modelData.label
                    color: modeSeg.isCurrent ? Commons.Color.accent : Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    font.bold: modeSeg.isCurrent
                  }
                }

                MouseArea {
                  id: modeSegMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: cardRoot.showInlineTip(modeSeg, modeSeg.modelData.tip, modeSeg.modelData.sc)
                  onExited: cardRoot.clearInlineTip(modeSeg)
                  onClicked: {
                    if (!modeSeg.isCurrent) cardRoot.modeSwitchRequested(modeSeg.modelData.id)
                    cardRoot.focusSearch()
                  }
                }
              }
            }
          }
        }

        // Right: Item count badge + Opro Settings + Close button
        Row {
          id: headerActionsRow
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(28)
            width: countLbl.implicitWidth + Style.space(18)
            radius: Math.round(height / 2)
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
            border.width: 1
            border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

            Text {
              id: countLbl
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: cardRoot.strings.tn("ip.itemsCount", cardRoot.displayedItems.length).arg(Commons.I18n.formatNumber(cardRoot.displayedItems.length))
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.78)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          Rectangle {
            id: settingsIconBtn
            visible: cardRoot.mode !== "generic"
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(32)
            height: Style.space(32)
            radius: Style.space(10)
            color: settingsMa.containsMouse
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.07)
            border.width: 1
            border.color: settingsMa.containsMouse
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.50)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0493}"
              color: settingsMa.containsMouse ? Commons.Color.accent : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }

            MouseArea {
              id: settingsMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: cardRoot.showInlineTip(settingsIconBtn, cardRoot.strings.t("ip.settingsTip"), "Super + I")
              onExited: cardRoot.clearInlineTip(settingsIconBtn)
              onClicked: cardRoot.settingsRequested()
            }
          }

          Rectangle {
            id: closeIconBtn
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(32)
            height: Style.space(32)
            radius: Style.space(10)
            color: closeMa.containsMouse
              ? Util.alpha(Commons.Color.urgent, 0.24)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.07)
            border.width: 1
            border.color: closeMa.containsMouse
              ? Util.alpha(Commons.Color.urgent, 0.55)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0156}"
              color: closeMa.containsMouse ? Commons.Color.urgent : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }

            MouseArea {
              id: closeMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: cardRoot.showInlineTip(closeIconBtn, cardRoot.strings.t("ip.closeTip"), "Esc")
              onExited: cardRoot.clearInlineTip(closeIconBtn)
              onClicked: cardRoot.closeRequested()
            }
          }
        }

        // Center: Search pill filling the space between mode switcher and action icons
        Rectangle {
          id: searchBox
          anchors.verticalCenter: parent.verticalCenter
          anchors.left: modeSwitcher.visible ? modeSwitcher.right : parent.left
          anchors.leftMargin: modeSwitcher.visible ? Style.space(10) : 0
          anchors.right: headerActionsRow.left
          anchors.rightMargin: Style.space(10)
          height: Style.space(36)
          radius: Style.space(12)
          color: searchInput.activeFocus
            ? Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 0.56)
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.07)
          border.width: 1
          border.color: searchInput.activeFocus
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.65)
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

          Text {
            id: searchGlyph
            anchors.left: parent.left
            anchors.leftMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{F0349}"
            color: searchInput.activeFocus
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Item {
            anchors.left: searchGlyph.right
            anchors.leftMargin: Style.space(8)
            anchors.right: clearQueryBtn.visible ? clearQueryBtn.left : parent.right
            anchors.rightMargin: Style.space(10)
            anchors.top: parent.top
            anchors.bottom: parent.bottom

            TextInput {
              id: searchInput
              anchors.fill: parent
              verticalAlignment: TextInput.AlignVCenter
              color: Commons.Color.popups.text
              selectionColor: Util.alpha(Commons.Color.accent, 0.35)
              selectedTextColor: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              clip: true
              onTextChanged: {
                cardRoot.queryText = text
                cardRoot.selectedIndex = 0
              }

              Keys.onPressed: function(event) {
                if (cardRoot.deleteConfirmOpen) {
                  if (event.key === Qt.Key_Escape) {
                    cardRoot.deleteCanceled()
                    event.accepted = true
                  } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (cardRoot.confirmButtonIndex === 0) cardRoot.deleteConfirmed()
                    else cardRoot.deleteCanceled()
                    event.accepted = true
                  } else if (Util.readingKey(event) === Qt.Key_Left || Util.readingKey(event) === Qt.Key_Right || event.key === Qt.Key_Tab) {
                    cardRoot.confirmButtonIndex = cardRoot.confirmButtonIndex === 0 ? 1 : 0
                    event.accepted = true
                  }
                  return
                }

                if (event.key === Qt.Key_Escape) {
                  if (searchInput.text.length > 0) {
                    searchInput.text = ""
                  } else {
                    cardRoot.closeRequested()
                  }
                  event.accepted = true
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                  cardRoot.triggerApply()
                  event.accepted = true
                } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                  if (cardRoot.mode === "themes") cardRoot.modeSwitchRequested("backgrounds")
                  else if (cardRoot.mode === "backgrounds") cardRoot.modeSwitchRequested("themes")
                  event.accepted = true
                } else if (event.key === Qt.Key_Delete && cardRoot.selectedCanDelete) {
                  cardRoot.deleteRequested(cardRoot.selectedItem)
                  event.accepted = true
                } else if (Util.readingKey(event) === Qt.Key_Left) {
                  cardRoot.moveSelection("left")
                  event.accepted = true
                } else if (Util.readingKey(event) === Qt.Key_Right) {
                  cardRoot.moveSelection("right")
                  event.accepted = true
                } else if (event.key === Qt.Key_Up) {
                  cardRoot.moveSelection("up")
                  event.accepted = true
                } else if (event.key === Qt.Key_Down) {
                  cardRoot.moveSelection("down")
                  event.accepted = true
                } else if (event.key === Qt.Key_Home) {
                  cardRoot.moveSelection("home")
                  event.accepted = true
                } else if (event.key === Qt.Key_End) {
                  cardRoot.moveSelection("end")
                  event.accepted = true
                }
              }

              Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: searchInput.text.length === 0
                textFormat: Text.PlainText
                text: cardRoot.mode === "themes"
                  ? cardRoot.strings.t("ip.searchThemes")
                  : (cardRoot.mode === "backgrounds"
                      ? cardRoot.strings.t("ip.searchWallpapers")
                      : cardRoot.strings.t("ip.searchGeneric"))
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.48)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
            }
          }

          Rectangle {
            id: clearQueryBtn
            visible: searchInput.text.length > 0
            anchors.right: parent.right
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(20)
            height: Style.space(20)
            radius: Math.round(height / 2)
            color: clearQueryMa.containsMouse
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "×"
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            MouseArea {
              id: clearQueryMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                searchInput.text = ""
                cardRoot.focusSearch()
              }
            }
          }
        }
      }

      // ── 2. FILTER / SCOPE STRIP ─────────────────────────────────────────────
      Item {
        id: filterBar
        visible: cardRoot.mode !== "generic"
        anchors.top: headerBar.bottom
        anchors.topMargin: Style.space(10)
        anchors.left: parent.left
        anchors.right: parent.right
        height: visible ? Style.space(30) : 0

        // Theme Filters
        Row {
          visible: cardRoot.mode === "themes"
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(6)

          Repeater {
            model: [
              { id: "all", label: cardRoot.strings.t("ip.filterAll"), count: cardRoot.themeBundle.counts.all },
              { id: "opro", label: cardRoot.strings.t("ip.filterOpro"), count: cardRoot.themeBundle.counts.opro },
              { id: "omarchy", label: cardRoot.strings.t("ip.filterOmarchy"), count: cardRoot.themeBundle.counts.omarchy }
            ]
            delegate: PillChip {
              required property var modelData
              labelText: modelData.label
              countNum: modelData.count
              activePill: cardRoot.themeFilter === modelData.id
              onActivated: {
                cardRoot.themeFilter = modelData.id
                cardRoot.selectedIndex = 0
              }
            }
          }
        }

        // Wallpaper Scope Pills
        Row {
          visible: cardRoot.mode === "backgrounds"
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(6)

          Repeater {
            model: [
              { id: "current", label: cardRoot.strings.t("ip.scopeCurrent"), count: cardRoot.wallpaperBundle.counts.current },
              { id: "all", label: cardRoot.strings.t("ip.scopeAllOpro"), count: cardRoot.wallpaperBundle.counts.all }
            ]
            delegate: PillChip {
              required property var modelData
              labelText: modelData.label
              countNum: modelData.count
              activePill: cardRoot.wallpaperScope === modelData.id
              onActivated: {
                cardRoot.wallpaperScope = modelData.id
                cardRoot.selectedIndex = 0
              }
            }
          }
        }

        // Next Wallpaper Quick Pill (Wallpapers mode right side)
        Rectangle {
          id: nextBgPill
          visible: cardRoot.mode === "backgrounds"
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: nextBgRow.implicitWidth + Style.space(22)
          height: Style.space(28)
          radius: Math.round(height / 2)
          color: nextBgMa.containsMouse
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.07)
          border.width: 1
          border.color: nextBgMa.containsMouse
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.50)
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

          Row {
            id: nextBgRow
            anchors.centerIn: parent
            spacing: Style.space(6)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "\u{F04AD}"
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: cardRoot.strings.t("ip.nextWallpaper")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          MouseArea {
            id: nextBgMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: cardRoot.showInlineTip(nextBgPill, cardRoot.strings.t("ip.nextWallpaperTip"), "")
            onExited: cardRoot.clearInlineTip(nextBgPill)
            onClicked: cardRoot.nextWallpaperRequested()
          }
        }
      }

      // ── 3. BOTTOM KEYCAP FOOTER ─────────────────────────────────────────────
      Row {
        id: footerBar
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: Style.space(26)
        spacing: Style.space(16)

        Repeater {
          model: {
            var hints = [
              cardRoot.strings.t("ip.hintNav"),
              cardRoot.strings.t("ip.hintApply")
            ]
            if (cardRoot.mode !== "generic") hints.push(cardRoot.strings.t("ip.hintSwitch"))
            if (cardRoot.selectedCanDelete) hints.push(cardRoot.strings.t("ip.hintDelete"))
            hints.push(cardRoot.strings.t("ip.hintEsc"))
            return hints
          }
          delegate: Text {
            required property string modelData
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: modelData
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }
      }

      // ── 4. MAIN GALLERY GRID + LIVE INSPECTOR SPLIT ─────────────────────────
      Item {
        id: bodyArea
        anchors.top: filterBar.visible ? filterBar.bottom : headerBar.bottom
        anchors.topMargin: Style.space(12)
        anchors.bottom: footerBar.top
        anchors.bottomMargin: Style.space(10)
        anchors.left: parent.left
        anchors.right: parent.right

        readonly property bool showInspector: width >= Style.space(760)
        readonly property int inspectorW: showInspector ? Math.min(Style.space(348), Math.round(width * 0.35)) : 0
        readonly property int gridW: showInspector ? (width - inspectorW - Style.space(14)) : width

        // Left Thumbnail Grid
        Item {
          id: gridPanel
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          anchors.left: parent.left
          width: bodyArea.gridW

          GridView {
            id: galleryGrid
            anchors.fill: parent
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: cardRoot.displayedItems
            readonly property int colCount: Math.max(2, Math.min(3, Math.floor((width + 2) / Style.space(178))))
            cellWidth: Math.floor(width / colCount)
            cellHeight: Math.round(cellWidth * (cardRoot.mode === "themes" ? 0.78 : 0.66))

            delegate: Item {
              id: tileSlot
              required property var modelData
              required property int index

              readonly property bool selected: index === cardRoot.selectedIndex
              readonly property bool isThemeMode: cardRoot.mode === "themes"
              readonly property var darkVariant: (isThemeMode && modelData.dark) ? modelData.dark : modelData
              readonly property var lightVariant: (isThemeMode && modelData.light) ? modelData.light : modelData
              readonly property string activeVariantMode: isThemeMode ? String(modelData.activeMode || "") : ""
              readonly property string imgPath: isThemeMode
                ? String((darkVariant && (darkVariant.thumbnailPath || darkVariant.wallpaperPath)) || modelData.thumbnailPath || modelData.wallpaperPath || "")
                : String(modelData.thumbnailPath || modelData.filePath || "")
              readonly property string lightImgPath: isThemeMode
                ? String((lightVariant && (lightVariant.thumbnailPath || lightVariant.wallpaperPath)) || imgPath)
                : ""
              readonly property bool sharedThemeImg: isThemeMode && imgPath.length > 0 && imgPath === lightImgPath
              readonly property string resTier: isThemeMode ? "" : Model.resolutionTier(modelData.width, modelData.height)
              readonly property string cardTitle: isThemeMode
                ? Model.sanitizeLabel(modelData.name)
                : Model.sanitizeLabel(modelData.title)

              width: galleryGrid.cellWidth
              height: galleryGrid.cellHeight

              Rectangle {
                id: tileCard
                anchors.fill: parent
                anchors.margins: Style.space(5)
                radius: Style.space(13)
                color: tileSlot.isThemeMode
                  ? ((tileSlot.darkVariant && tileSlot.darkVariant.background) || Commons.Color.background)
                  : Util.alpha(Commons.Color.background, 0.72)
                border.width: tileSlot.selected ? 2 : 1
                border.color: tileSlot.selected
                  ? Commons.Color.accent
                  : (tileMa.containsMouse
                      ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.34)
                      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14))

                Rectangle {
                  id: tileMask
                  anchors.fill: parent
                  anchors.margins: 1
                  radius: Style.space(12)
                  visible: false
                  layer.enabled: cardRoot.overlayOpen
                }

                Item {
                  anchors.fill: parent
                  anchors.margins: 1
                  layer.enabled: cardRoot.overlayOpen
                  layer.smooth: true
                  layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: tileMask
                    maskThresholdMin: 0.3
                    maskSpreadAtMin: 0.3
                  }

                  // Non-theme image surface (wallpapers / generic)
                  Rectangle {
                    visible: !tileSlot.isThemeMode
                    anchors.fill: parent
                    color: Commons.Color.background
                  }

                  Image {
                    id: tileImg
                    visible: !tileSlot.isThemeMode
                    anchors.fill: parent
                    source: !tileSlot.isThemeMode && tileSlot.imgPath ? Util.fileUrl(tileSlot.imgPath) : ""
                    sourceSize.width: 480
                    sourceSize.height: 270
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity {
                      NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
                    }
                  }

                  // Split 50/50 Dark (Left) | Light (Right) Preview Canvas (Theme Mode)
                  Item {
                    visible: tileSlot.isThemeMode
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: tileCaptionBar.top

                    // Shared single decode when Dark & Light use the same wallpaper (avoids 2x 5K decode)
                    Image {
                      visible: tileSlot.sharedThemeImg
                      anchors.fill: parent
                      source: tileSlot.sharedThemeImg ? Util.fileUrl(tileSlot.imgPath) : ""
                      sourceSize.width: 480
                      sourceSize.height: 270
                      fillMode: Image.PreserveAspectCrop
                      asynchronous: true
                      smooth: true
                    }

                    // Left half: Dark Variant
                    Item {
                      anchors.top: parent.top
                      anchors.bottom: parent.bottom
                      anchors.left: parent.left
                      width: Math.floor(parent.width / 2)
                      clip: true

                      Rectangle {
                        visible: !tileSlot.sharedThemeImg
                        anchors.fill: parent
                        color: (tileSlot.darkVariant && tileSlot.darkVariant.background) || "#11131a"
                      }

                      Image {
                        visible: !tileSlot.sharedThemeImg
                        anchors.fill: parent
                        source: !tileSlot.sharedThemeImg && tileSlot.imgPath ? Util.fileUrl(tileSlot.imgPath) : ""
                        sourceSize.width: 320
                        sourceSize.height: 180
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                      }

                      Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: Style.space(12)
                        color: Util.alpha((tileSlot.darkVariant && tileSlot.darkVariant.background) || "#11131a", 0.78)
                        Rectangle {
                          anchors.left: parent.left
                          anchors.leftMargin: Style.space(7)
                          anchors.verticalCenter: parent.verticalCenter
                          width: Style.space(16)
                          height: Style.space(4)
                          radius: 2
                          color: (tileSlot.darkVariant && tileSlot.darkVariant.accent) || "#5e9eff"
                        }
                      }

                      Rectangle {
                        anchors.fill: parent
                        color: Qt.rgba(1, 1, 1, leftHalfMa.containsMouse ? 0.08 : 0.0)
                      }

                      MouseArea {
                        id: leftHalfMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: {
                          cardRoot.selectedIndex = tileSlot.index
                          cardRoot.inspectorThemeMode = "dark"
                          cardRoot.showInlineTip(tileCard, cardRoot.strings.t("ip.applyDark"), "")
                        }
                        onExited: cardRoot.clearInlineTip(tileCard)
                        onClicked: {
                          cardRoot.selectedIndex = tileSlot.index
                          cardRoot.inspectorThemeMode = "dark"
                          cardRoot.applyThemeVariantRequested(modelData, "dark")
                        }
                      }
                    }

                    // Right half: Light Variant
                    Item {
                      anchors.top: parent.top
                      anchors.bottom: parent.bottom
                      anchors.right: parent.right
                      width: parent.width - Math.floor(parent.width / 2)
                      clip: true

                      Rectangle {
                        visible: !tileSlot.sharedThemeImg
                        anchors.fill: parent
                        color: (tileSlot.lightVariant && tileSlot.lightVariant.background) || "#f4f7fc"
                      }

                      Image {
                        visible: !tileSlot.sharedThemeImg
                        anchors.fill: parent
                        source: !tileSlot.sharedThemeImg && tileSlot.lightImgPath ? Util.fileUrl(tileSlot.lightImgPath) : ""
                        sourceSize.width: 320
                        sourceSize.height: 180
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                      }

                      Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: Style.space(12)
                        color: Util.alpha((tileSlot.lightVariant && tileSlot.lightVariant.background) || "#f4f7fc", 0.80)
                        Rectangle {
                          anchors.right: parent.right
                          anchors.rightMargin: Style.space(7)
                          anchors.verticalCenter: parent.verticalCenter
                          width: Style.space(16)
                          height: Style.space(4)
                          radius: 2
                          color: (tileSlot.lightVariant && tileSlot.lightVariant.accent) || "#1d63eb"
                        }
                      }

                      Rectangle {
                        anchors.fill: parent
                        color: Qt.rgba(0, 0, 0, rightHalfMa.containsMouse ? 0.06 : 0.0)
                      }

                      MouseArea {
                        id: rightHalfMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: {
                          cardRoot.selectedIndex = tileSlot.index
                          cardRoot.inspectorThemeMode = "light"
                          cardRoot.showInlineTip(tileCard, cardRoot.strings.t("ip.applyLight"), "")
                        }
                        onExited: cardRoot.clearInlineTip(tileCard)
                        onClicked: {
                          cardRoot.selectedIndex = tileSlot.index
                          cardRoot.inspectorThemeMode = "light"
                          cardRoot.applyThemeVariantRequested(modelData, "light")
                        }
                      }
                    }

                    // Crisp 1px vertical split line
                    Rectangle {
                      x: Math.floor(parent.width / 2)
                      anchors.top: parent.top
                      anchors.bottom: parent.bottom
                      width: 1
                      color: Qt.rgba(1, 1, 1, 0.35)
                    }
                  }

                  // Top-left Active or Opro badge pill
                  Rectangle {
                    visible: Boolean(modelData.isActive) || (tileSlot.isThemeMode && Boolean(modelData.isOpro))
                    anchors.top: parent.top
                    anchors.topMargin: tileSlot.isThemeMode ? Style.space(18) : Style.space(8)
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(8)
                    height: Style.space(19)
                    width: badgeTxt.implicitWidth + Style.space(12)
                    radius: Math.round(height / 2)
                    color: Boolean(modelData.isActive)
                      ? Util.alpha(Commons.Color.accent, 0.92)
                      : Qt.rgba(0.06, 0.08, 0.14, 0.78)
                    border.width: 1
                    border.color: Boolean(modelData.isActive)
                      ? Qt.rgba(1, 1, 1, 0.35)
                      : Qt.rgba(1, 1, 1, 0.22)

                    Text {
                      id: badgeTxt
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: Boolean(modelData.isActive)
                        ? cardRoot.strings.t("ip.badgeActive")
                        : cardRoot.strings.t("ip.badgeOpro")
                      color: Boolean(modelData.isActive) ? Commons.Color.background : "#eef2fa"
                      font.family: Style.font.family
                      font.pixelSize: Math.max(9, Style.font.caption - 2)
                      font.bold: true
                    }
                  }

                  // Top-right Resolution Tier pill (5K / 4K / QHD / FHD)
                  Rectangle {
                    visible: !tileSlot.isThemeMode && tileSlot.resTier.length > 0
                    anchors.top: parent.top
                    anchors.topMargin: Style.space(8)
                    anchors.right: parent.right
                    anchors.rightMargin: Style.space(8)
                    height: Style.space(18)
                    width: tierLbl.implicitWidth + Style.space(10)
                    radius: Math.round(height / 2)
                    color: Qt.rgba(0.05, 0.07, 0.12, 0.72)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.18)

                    Text {
                      id: tierLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: tileSlot.resTier
                      color: "#f4f7fc"
                      font.family: Style.font.family
                      font.pixelSize: Math.max(9, Style.font.caption - 2)
                      font.bold: true
                    }
                  }

                  // Bottom Frosted Caption Bar
                  Rectangle {
                    id: tileCaptionBar
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: tileSlot.isThemeMode ? Style.space(44) : Style.space(30)
                    color: tileSlot.isThemeMode
                      ? Util.alpha(Commons.Color.popups.background, 0.90)
                      : Qt.rgba(0.04, 0.06, 0.10, 0.74)

                    Rectangle {
                      anchors.top: parent.top
                      anchors.left: parent.left
                      anchors.right: parent.right
                      height: 1
                      color: tileSlot.isThemeMode
                        ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
                        : Qt.rgba(1, 1, 1, 0.14)
                    }

                    Row {
                      anchors.fill: parent
                      anchors.leftMargin: Style.space(9)
                      anchors.rightMargin: Style.space(9)
                      spacing: Style.space(6)

                      Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - (tileModeRow.visible ? tileModeRow.width + Style.space(6) : 0)
                        spacing: 1

                        Text {
                          width: parent.width
                          textFormat: Text.PlainText
                          text: tileSlot.cardTitle
                          color: tileSlot.isThemeMode ? Commons.Color.popups.text : "#f4f7fc"
                          font.family: Style.font.family
                          font.pixelSize: Style.font.caption
                          font.bold: true
                          elide: Text.ElideRight
                        }

                        Text {
                          visible: tileSlot.isThemeMode
                          width: parent.width
                          textFormat: Text.PlainText
                          text: tileSlot.isThemeMode
                            ? cardRoot.strings.tn("ip.wallpapersCount", modelData.wallpaperCount || 0).arg(Commons.I18n.formatNumber(modelData.wallpaperCount || 0))
                            : ""
                          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
                          font.family: Style.font.family
                          font.pixelSize: Math.max(9, Style.font.caption - 2)
                          elide: Text.ElideRight
                        }
                      }

                      // Interactive Dark | Light Segmented Mode Buttons (Theme Mode)
                      Row {
                        id: tileModeRow
                        visible: tileSlot.isThemeMode
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.space(4)

                        Repeater {
                          model: tileSlot.isThemeMode
                            ? [
                                { key: "dark", label: cardRoot.strings.t("ip.badgeDark"), acc: (tileSlot.darkVariant && tileSlot.darkVariant.accent) || "#5e9eff" },
                                { key: "light", label: cardRoot.strings.t("ip.badgeLight"), acc: (tileSlot.lightVariant && tileSlot.lightVariant.accent) || "#1d63eb" }
                              ]
                            : []
                          delegate: Rectangle {
                            id: tileModeBtn
                            required property var modelData
                            readonly property bool isModeActive: Boolean(tileSlot.modelData.isActive) && tileSlot.activeVariantMode === modelData.key
                            width: modeBtnLbl.implicitWidth + Style.space(10)
                            height: Style.space(22)
                            radius: Style.space(6)
                            color: isModeActive
                              ? modelData.acc
                              : (modeBtnMa.containsMouse
                                  ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)
                                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08))
                            border.width: 1
                            border.color: isModeActive
                              ? Qt.rgba(1, 1, 1, 0.30)
                              : (modeBtnMa.containsMouse ? modelData.acc : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14))

                            Text {
                              id: modeBtnLbl
                              anchors.centerIn: parent
                              textFormat: Text.PlainText
                              text: tileModeBtn.modelData.label
                              color: isModeActive
                                ? ((tileModeBtn.modelData.key === "light") ? "#ffffff" : "#0b0e14")
                                : Commons.Color.popups.text
                              font.family: Style.font.family
                              font.pixelSize: Math.max(9, Style.font.caption - 2)
                              font.bold: isModeActive
                            }

                            MouseArea {
                              id: modeBtnMa
                              anchors.fill: parent
                              hoverEnabled: true
                              cursorShape: Qt.PointingHandCursor
                              onEntered: {
                                cardRoot.selectedIndex = tileSlot.index
                                cardRoot.inspectorThemeMode = tileModeBtn.modelData.key
                              }
                              onClicked: {
                                cardRoot.selectedIndex = tileSlot.index
                                cardRoot.inspectorThemeMode = tileModeBtn.modelData.key
                                cardRoot.applyThemeVariantRequested(tileSlot.modelData, tileModeBtn.modelData.key)
                              }
                            }
                          }
                        }
                      }
                    }
                  }
                }

                MouseArea {
                  id: tileMa
                  visible: !tileSlot.isThemeMode
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    if (cardRoot.selectedIndex === tileSlot.index) {
                      cardRoot.triggerApply()
                    } else {
                      cardRoot.selectedIndex = tileSlot.index
                      cardRoot.focusSearch()
                    }
                  }
                  onDoubleClicked: {
                    cardRoot.selectedIndex = tileSlot.index
                    cardRoot.triggerApply()
                  }
                }
              }
            }
          }

          // Empty state
          Column {
            anchors.centerIn: parent
            width: Math.min(parent.width - Style.space(40), Style.space(340))
            spacing: Style.space(8)
            visible: cardRoot.displayedItems.length === 0

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              text: cardRoot.mode === "backgrounds" ? "\u{F02E9}" : "\u{F03D8}"
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.space(34)
            }

            Text {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: cardRoot.strings.t("ip.emptyTitle")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }

            Text {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: cardRoot.strings.t("ip.emptySub")
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
          }
        }

        // Right Live Frosted Inspector Pane
        Rectangle {
          id: inspectorPanel
          visible: bodyArea.showInspector
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          anchors.right: parent.right
          width: bodyArea.inspectorW
          radius: Style.space(15)
          color: Util.alpha(Commons.Color.background, 0.44)
          border.width: 1
          border.color: Util.alpha(Commons.Color.popups.border, 0.34)

          Item {
            id: inspInner
            anchors.fill: parent
            anchors.margins: Style.space(14)

            // 1. Live Desktop Preview Card (16:10)
            Rectangle {
              id: previewStage
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.right: parent.right
              height: Math.round(width * 0.62)
              radius: Style.space(12)
              color: (cardRoot.mode === "themes" && cardRoot.activeInspectorVariant)
                ? (cardRoot.activeInspectorVariant.background || Commons.Color.background)
                : Commons.Color.background
              border.width: 1
              border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)

              Rectangle {
                id: stageMask
                anchors.fill: parent
                anchors.margins: 1
                radius: Style.space(11)
                visible: false
                layer.enabled: cardRoot.overlayOpen
              }

              Item {
                anchors.fill: parent
                anchors.margins: 1
                layer.enabled: cardRoot.overlayOpen
                layer.smooth: true
                layer.effect: MultiEffect {
                  maskEnabled: true
                  maskSource: stageMask
                  maskThresholdMin: 0.3
                  maskSpreadAtMin: 0.3
                }

                Image {
                  anchors.fill: parent
                  source: {
                    if (cardRoot.mode === "themes") {
                      var v = cardRoot.activeInspectorVariant
                      var p = v ? v.wallpaperPath : ""
                      return p ? Util.fileUrl(p) : ""
                    }
                    var s = cardRoot.selectedItem
                    if (!s) return ""
                    var sp = s.filePath || s.thumbnailPath
                    return sp ? Util.fileUrl(sp) : ""
                  }
                  sourceSize.width: 640
                  sourceSize.height: 400
                  fillMode: Image.PreserveAspectCrop
                  asynchronous: true
                  smooth: true
                }

                // Miniature Opro Frosted Desktop Overlay (Themes Mode)
                Item {
                  id: miniDesktop
                  visible: cardRoot.mode === "themes" && !!cardRoot.activeInspectorVariant
                  anchors.fill: parent
                  readonly property var th: cardRoot.activeInspectorVariant || ({})
                  readonly property string thBg: th.background || "#11131a"
                  readonly property string thSurface: th.surface || thBg
                  readonly property string thFg: th.foreground || "#eef2fa"
                  readonly property string thAccent: th.accent || "#5e9eff"
                  readonly property string thSec: th.secondary || thAccent
                  readonly property string thTert: th.tertiary || thAccent
                  readonly property string thRed: th.red || "#ff6b7a"
                  readonly property string thYellow: th.yellow || "#f5c451"
                  readonly property string thGreen: th.green || "#34d399"

                  // Mini Top Glass Bar
                  Rectangle {
                    anchors.top: parent.top
                    anchors.topMargin: Style.space(8)
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width - Style.space(20)
                    height: Style.space(18)
                    radius: height / 2
                    color: Util.alpha(miniDesktop.thBg, 0.80)
                    border.width: 1
                    border.color: Util.alpha(miniDesktop.thFg, 0.24)

                    Row {
                      anchors.left: parent.left
                      anchors.leftMargin: Style.space(7)
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(4)

                      Rectangle { width: Style.space(14); height: Style.space(7); radius: 3.5; color: miniDesktop.thAccent }
                      Rectangle { width: Style.space(7); height: Style.space(7); radius: 3.5; color: Util.alpha(miniDesktop.thFg, 0.28) }
                      Rectangle { width: Style.space(7); height: Style.space(7); radius: 3.5; color: Util.alpha(miniDesktop.thFg, 0.28) }
                    }

                    Rectangle {
                      anchors.centerIn: parent
                      width: Style.space(38)
                      height: Style.space(8)
                      radius: 4
                      color: Util.alpha(miniDesktop.thFg, 0.14)
                    }

                    Row {
                      anchors.right: parent.right
                      anchors.rightMargin: Style.space(7)
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(3)
                      Rectangle { width: Style.space(6); height: Style.space(6); radius: 3; color: miniDesktop.thSec }
                      Rectangle { width: Style.space(12); height: Style.space(6); radius: 3; color: Util.alpha(miniDesktop.thFg, 0.45) }
                    }
                  }

                  // Mini Frosted Application Window
                  Rectangle {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: Style.space(2)
                    width: Math.round(parent.width * 0.68)
                    height: Math.round(parent.height * 0.50)
                    radius: Style.space(9)
                    color: Util.alpha(miniDesktop.thSurface, 0.90)
                    border.width: 1.5
                    border.color: Util.alpha(miniDesktop.thAccent, 0.72)

                    Row {
                      anchors.top: parent.top
                      anchors.topMargin: Style.space(8)
                      anchors.left: parent.left
                      anchors.leftMargin: Style.space(10)
                      spacing: Style.space(4)
                      Rectangle { width: 6; height: 6; radius: 3; color: miniDesktop.thRed }
                      Rectangle { width: 6; height: 6; radius: 3; color: miniDesktop.thYellow }
                      Rectangle { width: 6; height: 6; radius: 3; color: miniDesktop.thGreen }
                    }

                    Column {
                      anchors.left: parent.left
                      anchors.leftMargin: Style.space(12)
                      anchors.right: parent.right
                      anchors.rightMargin: Style.space(12)
                      anchors.bottom: parent.bottom
                      anchors.bottomMargin: Style.space(10)
                      spacing: Style.space(6)

                      Rectangle { width: parent.width * 0.55; height: Style.space(7); radius: 3.5; color: Util.alpha(miniDesktop.thFg, 0.85) }
                      Rectangle { width: parent.width * 0.82; height: Style.space(5); radius: 2.5; color: Util.alpha(miniDesktop.thFg, 0.32) }
                      Row {
                        spacing: Style.space(6)
                        Rectangle { width: Style.space(40); height: Style.space(11); radius: 5.5; color: miniDesktop.thAccent }
                        Rectangle { width: Style.space(32); height: Style.space(11); radius: 5.5; color: Util.alpha(miniDesktop.thSec, 0.45) }
                        Rectangle { width: Style.space(28); height: Style.space(11); radius: 5.5; color: Util.alpha(miniDesktop.thTert, 0.45) }
                      }
                    }
                  }

                  // Mini Floating Glass Dock
                  Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Style.space(7)
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: dockIconsRow.implicitWidth + Style.space(14)
                    height: Style.space(18)
                    radius: Style.space(7)
                    color: Util.alpha(miniDesktop.thBg, 0.78)
                    border.width: 1
                    border.color: Util.alpha(miniDesktop.thFg, 0.24)

                    Row {
                      id: dockIconsRow
                      anchors.centerIn: parent
                      spacing: Style.space(5)
                      Repeater {
                        model: [miniDesktop.thAccent, miniDesktop.thSec, miniDesktop.thTert, miniDesktop.thYellow, miniDesktop.thFg]
                        delegate: Rectangle {
                          required property string modelData
                          width: Style.space(9)
                          height: Style.space(9)
                          radius: 2.5
                          color: modelData
                        }
                      }
                    }
                  }
                }
              }
            }

            // 2. Title, Mode Toggle & Metadata
            Column {
              id: inspMeta
              anchors.top: previewStage.bottom
              anchors.topMargin: Style.space(12)
              anchors.left: parent.left
              anchors.right: parent.right
              spacing: Style.space(6)

              Row {
                width: parent.width
                spacing: Style.space(8)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width - (inspModeSwitch.visible ? inspModeSwitch.width + Style.space(8) : 0)
                  textFormat: Text.PlainText
                  text: {
                    var s = cardRoot.selectedItem
                    if (!s) return ""
                    return Model.sanitizeLabel(cardRoot.mode === "themes" ? s.name : s.title)
                  }
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.title
                  font.bold: true
                  elide: Text.ElideRight
                }

                Row {
                  id: inspModeSwitch
                  visible: cardRoot.mode === "themes" && !!cardRoot.selectedItem && !!cardRoot.selectedItem.dark
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(4)

                  Repeater {
                    model: [
                      { key: "dark", label: cardRoot.strings.t("ip.badgeDark") },
                      { key: "light", label: cardRoot.strings.t("ip.badgeLight") }
                    ]
                    delegate: PillChip {
                      required property var modelData
                      labelText: modelData.label
                      activePill: cardRoot.activeInspectorModeKey === modelData.key
                      onActivated: cardRoot.inspectorThemeMode = modelData.key
                    }
                  }
                }
              }

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: {
                  var s = cardRoot.selectedItem
                  if (!s) return ""
                  if (cardRoot.mode === "themes") {
                    var origin = s.isOpro ? cardRoot.strings.t("ip.oproFlagship") : cardRoot.strings.t("ip.omarchyTheme")
                    var tone = cardRoot.activeInspectorModeKey === "light" ? cardRoot.strings.t("ip.badgeLight") : cardRoot.strings.t("ip.badgeDark")
                    var cnt = cardRoot.strings.tn("ip.wallpapersCount", s.wallpaperCount || 0).arg(Commons.I18n.formatNumber(s.wallpaperCount || 0))
                    return origin + " · " + tone + " · " + cnt
                  }
                  var res = Model.resolutionLabel(s.width, s.height)
                  var thName = s.themeName ? Model.sanitizeLabel(s.themeName) : ""
                  if (res && thName) return res + " · " + thName
                  return res || thName || Model.sanitizeLabel(s.fileName)
                }
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }

            // 3. 5-Swatch Interactive Palette Strip (Themes Mode)
            Column {
              visible: cardRoot.mode === "themes" && !!cardRoot.activeInspectorVariant
              anchors.top: inspMeta.bottom
              anchors.topMargin: Style.space(14)
              anchors.left: parent.left
              anchors.right: parent.right
              spacing: Style.space(7)

              Text {
                textFormat: Text.PlainText
                text: cardRoot.strings.t("ip.paletteTitle")
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.62)
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
                font.bold: true
              }

              Row {
                width: parent.width
                spacing: Style.space(6)

                Repeater {
                  model: {
                    var s = cardRoot.activeInspectorVariant
                    if (!s || cardRoot.mode !== "themes") return []
                    return [
                      { name: cardRoot.strings.t("ip.paletteBg"), hex: s.background || "#11131a" },
                      { name: cardRoot.strings.t("ip.paletteSurface"), hex: s.surface || "#191d28" },
                      { name: cardRoot.strings.t("ip.paletteAccent"), hex: s.accent || "#5e9eff" },
                      { name: cardRoot.strings.t("ip.paletteSecondary"), hex: s.secondary || "#34d399" },
                      { name: cardRoot.strings.t("ip.paletteText"), hex: s.foreground || "#eef2fa" }
                    ]
                  }
                  delegate: Item {
                    id: swatchCol
                    required property var modelData
                    width: Math.floor((inspInner.width - Style.space(24)) / 5)
                    height: Style.space(42)

                    Rectangle {
                      id: swatchBox
                      width: parent.width
                      height: Style.space(24)
                      radius: Style.space(7)
                      color: swatchCol.modelData.hex
                      border.width: 1
                      border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.24)
                    }

                    Text {
                      anchors.top: swatchBox.bottom
                      anchors.topMargin: Style.space(3)
                      width: parent.width
                      horizontalAlignment: Text.AlignHCenter
                      textFormat: Text.PlainText
                      text: swatchCol.modelData.name
                      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
                      font.family: Style.font.family
                      font.pixelSize: Math.max(9, Style.font.caption - 2)
                      elide: Text.ElideRight
                    }

                    MouseArea {
                      anchors.fill: parent
                      hoverEnabled: true
                      onEntered: cardRoot.showInlineTip(swatchCol, swatchCol.modelData.name + " " + swatchCol.modelData.hex.toUpperCase(), "")
                      onExited: cardRoot.clearInlineTip(swatchCol)
                    }
                  }
                }
              }
            }

            // 4. Bottom Action Buttons
            Row {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              spacing: Style.space(8)
              visible: !!cardRoot.selectedItem

              // Primary CTA
              Rectangle {
                id: applyCta
                readonly property bool isAlreadyActive: {
                  if (!cardRoot.selectedItem || cardRoot.mode === "generic") return false
                  if (cardRoot.mode === "themes" && cardRoot.selectedItem.dark) {
                    return Boolean(cardRoot.selectedItem.isActive)
                      && cardRoot.selectedItem.activeMode === cardRoot.activeInspectorModeKey
                  }
                  return Boolean(cardRoot.selectedItem.isActive)
                }
                width: parent.width - (secondaryCta.visible ? secondaryCta.width + Style.space(8) : 0)
                height: Style.space(36)
                radius: Style.space(11)
                color: applyCtaMa.containsMouse
                  ? Commons.Color.accent
                  : Util.alpha(Commons.Color.accent, isAlreadyActive ? 0.76 : 0.90)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.25)

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: {
                    if (cardRoot.mode === "themes") {
                      if (applyCta.isAlreadyActive) return cardRoot.strings.t("ip.activeThemeBtn")
                      return cardRoot.activeInspectorModeKey === "light"
                        ? cardRoot.strings.t("ip.applyLight")
                        : cardRoot.strings.t("ip.applyDark")
                    }
                    if (cardRoot.mode === "backgrounds") {
                      return applyCta.isAlreadyActive ? cardRoot.strings.t("ip.activeWallpaperBtn") : cardRoot.strings.t("ip.setWallpaper")
                    }
                    return cardRoot.strings.t("ip.selectImage")
                  }
                  color: Commons.Color.background
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                }

                MouseArea {
                  id: applyCtaMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: cardRoot.triggerApply()
                }
              }

              // Secondary Action (Remove custom theme, or Jump to Wallpapers, or Next Wallpaper)
              Rectangle {
                id: secondaryCta
                visible: cardRoot.mode !== "generic"
                width: secCtaTxt.implicitWidth + Style.space(22)
                height: Style.space(36)
                radius: Style.space(11)
                color: cardRoot.selectedCanDelete && secCtaMa.containsMouse
                  ? Util.alpha(Commons.Color.urgent, 0.24)
                  : (secCtaMa.containsMouse
                      ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
                      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08))
                border.width: 1
                border.color: cardRoot.selectedCanDelete && secCtaMa.containsMouse
                  ? Util.alpha(Commons.Color.urgent, 0.58)
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)

                Text {
                  id: secCtaTxt
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: cardRoot.selectedCanDelete
                    ? cardRoot.strings.t("ip.removeTheme")
                    : (cardRoot.mode === "themes" ? cardRoot.strings.t("ip.browseWallpapers") : cardRoot.strings.t("ip.nextWallpaper"))
                  color: cardRoot.selectedCanDelete && secCtaMa.containsMouse
                    ? Commons.Color.urgent
                    : Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                }

                MouseArea {
                  id: secCtaMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: {
                    if (cardRoot.selectedCanDelete) {
                      cardRoot.showInlineTip(secondaryCta, cardRoot.strings.t("ip.removeThemeTip"), "Del")
                    } else if (cardRoot.mode === "themes") {
                      cardRoot.showInlineTip(secondaryCta, cardRoot.strings.t("ip.browseWallpapersTip"), "Tab")
                    } else {
                      cardRoot.showInlineTip(secondaryCta, cardRoot.strings.t("ip.nextWallpaperTip"), "")
                    }
                  }
                  onExited: cardRoot.clearInlineTip(secondaryCta)
                  onClicked: {
                    if (cardRoot.selectedCanDelete) cardRoot.deleteRequested(cardRoot.selectedItem)
                    else if (cardRoot.mode === "themes") cardRoot.modeSwitchRequested("backgrounds")
                    else cardRoot.nextWallpaperRequested()
                  }
                }
              }
            }
          }
        }
      }
    }

    // ── DELETE CUSTOM THEME CONFIRMATION MODAL ────────────────────────────────
    Rectangle {
      visible: cardRoot.deleteConfirmOpen
      anchors.fill: parent
      radius: surface.radius
      color: Util.alpha(Commons.Color.background, 0.72)
      z: 90

      MouseArea { anchors.fill: parent; onClicked: {} }

      Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - Style.space(48), Style.space(380))
        height: delModalCol.implicitHeight + Style.space(36)
        radius: Style.space(16)
        color: Util.alpha(Commons.Color.popups.background, 0.96)
        border.width: 1
        border.color: Util.alpha(Commons.Color.urgent, 0.55)

        Column {
          id: delModalCol
          anchors.fill: parent
          anchors.margins: Style.space(18)
          spacing: Style.space(14)

          Text {
            width: parent.width
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: cardRoot.strings.t("ip.deleteConfirm").arg(Model.sanitizeLabel(cardRoot.pendingDeleteName))
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(10)

            Rectangle {
              width: Style.space(132)
              height: Style.space(34)
              radius: Style.space(10)
              color: cardRoot.confirmButtonIndex === 0 || delYesMa.containsMouse
                ? Commons.Color.urgent
                : Util.alpha(Commons.Color.urgent, 0.78)
              border.width: cardRoot.confirmButtonIndex === 0 ? 2 : 0
              border.color: "#ffffff"

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: cardRoot.strings.t("ip.confirmDelete")
                color: "#ffffff"
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }

              MouseArea {
                id: delYesMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: cardRoot.deleteConfirmed()
              }
            }

            Rectangle {
              width: Style.space(116)
              height: Style.space(34)
              radius: Style.space(10)
              color: cardRoot.confirmButtonIndex === 1 || delNoMa.containsMouse
                ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
              border.width: cardRoot.confirmButtonIndex === 1 ? 1.5 : 1
              border.color: cardRoot.confirmButtonIndex === 1
                ? Commons.Color.accent
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.20)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: cardRoot.strings.t("ip.cancel")
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }

              MouseArea {
                id: delNoMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: cardRoot.deleteCanceled()
              }
            }
          }
        }
      }
    }

    // ── FLOATING INLINE FROSTED TOOLTIP ───────────────────────────────────────
    TextMetrics {
      id: inlineTipMetrics
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.weight: Font.Medium
      text: cardRoot.tipText
    }

    Rectangle {
      id: inlineTipBubble
      readonly property bool shown: cardRoot.overlayOpen && cardRoot.tipText !== "" && !inlineTipTimer.running
      visible: opacity > 0
      opacity: shown ? 1 : 0
      scale: shown ? 1.0 : 0.96
      z: 120
      width: Math.min(surface.width - Style.space(16), inlineTipRow.implicitWidth + Style.space(18))
      height: Math.max(Style.space(26), inlineTipRow.implicitHeight + Style.space(10))
      radius: Style.space(8)
      color: Commons.Color.tooltip.background
      border.width: 1
      border.color: Commons.Color.tooltip.border
      x: Math.max(Style.space(8), Math.min(surface.width - width - Style.space(8), Math.round(cardRoot.tipX - width / 2)))
      y: cardRoot.tipY < height + Style.space(12)
        ? Math.min(surface.height - height - Style.space(8), Math.round(cardRoot.tipY + cardRoot.tipH + Style.space(6)))
        : Math.max(Style.space(8), Math.round(cardRoot.tipY - height - Style.space(6)))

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
            surface.width - Style.space(40) - (inlineTipKeys.visible ? inlineTipKeys.implicitWidth + Style.space(12) : 0)
          )
          textFormat: Text.PlainText
          text: cardRoot.tipText
          color: Commons.Color.tooltip.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.weight: Font.Medium
          elide: Text.ElideRight
        }

        KeycapStrip {
          id: inlineTipKeys
          anchors.verticalCenter: parent.verticalCenter
          shortcutText: cardRoot.tipShortcut
          capFill: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20)
          capBorder: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
          capTextColor: Commons.Color.tooltip.text
        }
      }
    }
  }
}
