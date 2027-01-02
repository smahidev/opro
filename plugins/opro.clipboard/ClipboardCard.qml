import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ClipboardModel.js" as Model

Item {
  id: cardRoot

  property var historyItems: []
  property var pinnedMap: ({})
  property string activeCategory: "all"
  property string queryText: ""
  property int selectedIndex: 0
  property bool clearConfirmOpen: false
  property bool skipImageLoad: false

  Translations {
    id: clipStrings
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property var displayBundle: Model.buildDisplayItems(historyItems, pinnedMap, activeCategory, queryText)
  readonly property var filteredItems: displayBundle.items
  readonly property var counts: displayBundle.counts
  readonly property var selectedItem: (selectedIndex >= 0 && selectedIndex < filteredItems.length)
    ? filteredItems[selectedIndex]
    : null
  readonly property int unpinnedCount: Math.max(0, (counts.all || 0) - (counts.pinned || 0))

  signal pasteRequested(var row)
  signal copyRequested(var row)
  signal togglePinRequested(var row)
  signal openRequested(var row)
  signal deleteRequested(var row)
  signal clearUnpinnedRequested()
  signal closeRequested()

  function focusSearch() {
    searchInput.forceActiveFocus()
  }

  function resetState() {
    queryText = ""
    searchInput.text = ""
    activeCategory = "all"
    selectedIndex = 0
    clearConfirmOpen = false
  }

  function clampSelection() {
    if (filteredItems.length === 0) selectedIndex = 0
    else if (selectedIndex >= filteredItems.length) selectedIndex = filteredItems.length - 1
    else if (selectedIndex < 0) selectedIndex = 0
  }

  function stepSelection(delta) {
    if (filteredItems.length === 0) return
    var next = selectedIndex + delta
    if (next < 0) next = 0
    if (next >= filteredItems.length) next = filteredItems.length - 1
    selectedIndex = next
    clipsList.positionViewAtIndex(selectedIndex, ListView.Contain)
  }

  function cycleCategory(step) {
    var tabs = ["all", "pinned", "text", "images", "links"]
    var idx = tabs.indexOf(activeCategory)
    if (idx < 0) idx = 0
    activeCategory = tabs[(idx + step + tabs.length) % tabs.length]
    selectedIndex = 0
  }

  function kindBadgeLabel(kind) {
    if (kind === "image") return clipStrings.t("cb.badgeImage")
    if (kind === "color") return clipStrings.t("cb.badgeColor")
    if (kind === "link") return clipStrings.t("cb.badgeLink")
    return clipStrings.t("cb.badgeText")
  }

  function kindGlyph(kind) {
    if (kind === "image") return "\u{F02E9}"
    if (kind === "color") return "\u{F03D8}"
    if (kind === "link") return "\u{F0339}"
    return "\u{F0219}"
  }

  onFilteredItemsChanged: clampSelection()

  implicitWidth: Style.space(780)
  implicitHeight: Style.space(520)
  width: implicitWidth
  height: implicitHeight

  Rectangle {
    id: surface
    anchors.fill: parent
    radius: Style.cornerRadius + Style.space(6)
    color: Util.alpha(Commons.Color.popups.background, 0.93)
    border.width: Style.normalBorderWidth
    border.color: Util.alpha(Commons.Color.popups.border, 0.58)

    // Inner top frosted specular highlight
    Rectangle {
      anchors.top: parent.top
      anchors.topMargin: 1
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(Style.space(48), parent.width - Math.round(parent.radius * 2.2))
      height: 1
      color: Qt.rgba(1, 1, 1, 0.28)
    }

    Column {
      id: rootCol
      anchors.fill: parent
      anchors.margins: Style.space(16)
      spacing: Style.space(12)

      // ── TOP SEARCH HEADER ───────────────────────────────────────────────────
      Row {
        id: headerRow
        width: parent.width
        spacing: Style.space(8)

        Rectangle {
          id: hdrIconBox
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(36)
          height: Style.space(36)
          radius: Style.cornerRadius
          color: Util.alpha(Commons.Color.accent, 0.18)
          border.width: 1
          border.color: Util.alpha(Commons.Color.accent, 0.48)

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{F014C}"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.iconLarge
          }
        }

        Rectangle {
          id: searchBox
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(Style.space(160), headerRow.width - hdrIconBox.width - shortcutBadge.width - clearBtn.width - closeBtn.width - Style.space(32))
          height: Style.space(36)
          radius: Math.round(height / 2)
          color: Util.alpha(Commons.Color.background, 0.72)
          border.width: 1
          border.color: searchInput.activeFocus ? Commons.Color.accent : Util.alpha(Commons.Color.popups.border, 0.45)

          Row {
            anchors.fill: parent
            anchors.leftMargin: Style.space(12)
            anchors.rightMargin: Style.space(12)
            spacing: Style.space(8)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "\u{F0349}"
              color: Util.alpha(Commons.Color.popups.text, 0.60)
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }

            Item {
              width: Math.max(Style.space(60), parent.width - Style.space(26))
              height: parent.height

              TextInput {
                id: searchInput
                anchors.fill: parent
                horizontalAlignment: TextInput.AlignLeft
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: Commons.Color.popups.text
                selectionColor: Util.alpha(Commons.Color.accent, 0.4)
                selectedTextColor: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                onTextChanged: {
                  cardRoot.queryText = text
                  cardRoot.selectedIndex = 0
                }

                Keys.onPressed: function(event) {
                  var rk = Util.readingKey(event)
                  if (event.key === Qt.Key_Escape) {
                    if (cardRoot.clearConfirmOpen) cardRoot.clearConfirmOpen = false
                    else cardRoot.closeRequested()
                    event.accepted = true
                  } else if (event.key === Qt.Key_Down) {
                    cardRoot.stepSelection(1)
                    event.accepted = true
                  } else if (event.key === Qt.Key_Up) {
                    cardRoot.stepSelection(-1)
                    event.accepted = true
                  } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (cardRoot.clearConfirmOpen) cardRoot.clearUnpinnedRequested()
                    else if (cardRoot.selectedItem) cardRoot.pasteRequested(cardRoot.selectedItem)
                    event.accepted = true
                  } else if (event.key === Qt.Key_Tab || rk === "right") {
                    if (event.key === Qt.Key_Tab) {
                      cardRoot.cycleCategory(1)
                      event.accepted = true
                    }
                  } else if (event.key === Qt.Key_Backtab) {
                    cardRoot.cycleCategory(-1)
                    event.accepted = true
                  } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_P) {
                    if (cardRoot.selectedItem) cardRoot.togglePinRequested(cardRoot.selectedItem)
                    event.accepted = true
                  } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C && searchInput.selectedText === "") {
                    if (cardRoot.selectedItem) cardRoot.copyRequested(cardRoot.selectedItem)
                    event.accepted = true
                  } else if (event.key === Qt.Key_Delete && searchInput.text === "") {
                    if (cardRoot.selectedItem) cardRoot.deleteRequested(cardRoot.selectedItem)
                    event.accepted = true
                  }
                }
              }

              Text {
                anchors.fill: parent
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
                visible: searchInput.text.length === 0
                textFormat: Text.PlainText
                text: clipStrings.t("cb.searchPlaceholder")
                color: Util.alpha(Commons.Color.popups.text, 0.50)
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                elide: Text.ElideRight
              }
            }
          }
        }

        Rectangle {
          id: shortcutBadge
          anchors.verticalCenter: parent.verticalCenter
          width: Math.round(shortcutTxt.implicitWidth) + Style.space(14)
          height: Style.space(26)
          radius: Math.round(height / 2)
          color: Util.alpha(Commons.Color.popups.text, 0.08)
          border.width: 1
          border.color: Util.alpha(Commons.Color.popups.border, 0.38)

          Text {
            id: shortcutTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "Super + Shift + V"
            color: Util.alpha(Commons.Color.popups.text, 0.85)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }

        Item {
          id: clearBtn
          anchors.verticalCenter: parent.verticalCenter
          width: Math.round(clearTxt.implicitWidth) + Style.space(16)
          height: Style.space(26)
          opacity: cardRoot.unpinnedCount > 0 ? 1.0 : 0.45

          Rectangle {
            anchors.fill: parent
            radius: Math.round(height / 2)
            color: clearMa.containsMouse && cardRoot.unpinnedCount > 0
              ? Util.alpha(Commons.Color.urgent, 0.22)
              : Util.alpha(Commons.Color.popups.text, 0.08)
            border.width: 1
            border.color: clearMa.containsMouse && cardRoot.unpinnedCount > 0
              ? Util.alpha(Commons.Color.urgent, 0.65)
              : Util.alpha(Commons.Color.popups.border, 0.38)
          }

          Text {
            id: clearTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: clipStrings.t("cb.clear")
            color: clearMa.containsMouse && cardRoot.unpinnedCount > 0 ? Commons.Color.urgent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }

          MouseArea {
            id: clearMa
            anchors.fill: parent
            hoverEnabled: true
            enabled: cardRoot.unpinnedCount > 0
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: cardRoot.clearConfirmOpen = !cardRoot.clearConfirmOpen
          }
        }

        Item {
          id: closeBtn
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(26)
          height: Style.space(26)

          Rectangle {
            anchors.fill: parent
            radius: Math.round(height / 2)
            color: closeMa.containsMouse ? Util.alpha(Commons.Color.urgent, 0.24) : Util.alpha(Commons.Color.popups.text, 0.10)
            border.width: 1
            border.color: Util.alpha(Commons.Color.popups.border, 0.35)
          }

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "×"
            color: closeMa.containsMouse ? Commons.Color.urgent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          MouseArea {
            id: closeMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: cardRoot.closeRequested()
          }
        }
      }

      // ── CLEAR CONFIRMATION BANNER ───────────────────────────────────────────
      Rectangle {
        visible: cardRoot.clearConfirmOpen
        width: parent.width
        height: Style.space(42)
        radius: Style.cornerRadius
        color: Util.alpha(Commons.Color.urgent, 0.14)
        border.width: 1
        border.color: Util.alpha(Commons.Color.urgent, 0.58)

        Row {
          id: confirmBarRow
          anchors.fill: parent
          anchors.leftMargin: Style.space(12)
          anchors.rightMargin: Style.space(12)
          spacing: Style.space(10)

          Text {
            id: confirmMsgTxt
            width: Math.max(Style.space(120), confirmBarRow.width - confirmYesBtn.width - confirmNoBtn.width - Style.space(24))
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: clipStrings.t("cb.clearConfirm")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
            elide: Text.ElideRight
          }

          Item {
            id: confirmYesBtn
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(confirmYesTxt.implicitWidth) + Style.space(16)
            height: Style.space(26)

            Rectangle {
              anchors.fill: parent
              radius: Math.round(height / 2)
              color: confirmYesMa.containsMouse ? Commons.Color.urgent : Util.alpha(Commons.Color.urgent, 0.85)
            }

            Text {
              id: confirmYesTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: clipStrings.t("cb.confirmNow")
              color: "#ffffff"
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            MouseArea {
              id: confirmYesMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                cardRoot.clearConfirmOpen = false
                cardRoot.clearUnpinnedRequested()
              }
            }
          }

          Item {
            id: confirmNoBtn
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(confirmNoTxt.implicitWidth) + Style.space(16)
            height: Style.space(26)

            Rectangle {
              anchors.fill: parent
              radius: Math.round(height / 2)
              color: confirmNoMa.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.16) : Util.alpha(Commons.Color.popups.text, 0.08)
            }

            Text {
              id: confirmNoTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: clipStrings.t("cb.cancel")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            MouseArea {
              id: confirmNoMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: cardRoot.clearConfirmOpen = false
            }
          }
        }
      }

      // ── CATEGORY FILTER PILLS ───────────────────────────────────────────────
      Row {
        id: tabsRow
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: [
            { id: "all", label: clipStrings.t("cb.tabAll"), count: cardRoot.counts.all || 0 },
            { id: "pinned", label: clipStrings.t("cb.tabPinned"), count: cardRoot.counts.pinned || 0 },
            { id: "text", label: clipStrings.t("cb.tabText"), count: cardRoot.counts.text || 0 },
            { id: "images", label: clipStrings.t("cb.tabImages"), count: cardRoot.counts.images || 0 },
            { id: "links", label: clipStrings.t("cb.tabLinks"), count: cardRoot.counts.links || 0 }
          ]

          delegate: Item {
            required property var modelData
            readonly property bool selected: cardRoot.activeCategory === modelData.id
            width: Math.round(tabInner.implicitWidth) + Style.space(20)
            height: Style.space(28)

            Rectangle {
              anchors.fill: parent
              radius: Math.round(height / 2)
              color: selected
                ? Util.alpha(Commons.Color.accent, 0.24)
                : (tabMa.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.12) : Util.alpha(Commons.Color.popups.text, 0.06))
              border.width: 1
              border.color: selected ? Commons.Color.accent : Util.alpha(Commons.Color.popups.border, 0.35)
            }

            Row {
              id: tabInner
              anchors.centerIn: parent
              spacing: Style.space(5)

              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: modelData.label
                color: selected ? Commons.Color.accent : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: selected
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: Commons.I18n.formatNumber(modelData.count)
                color: selected ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.56)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }

            MouseArea {
              id: tabMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                cardRoot.activeCategory = modelData.id
                cardRoot.selectedIndex = 0
              }
            }
          }
        }
      }

      // ── MASTER-DETAIL SPLIT BODY ────────────────────────────────────────────
      Item {
        id: splitBody
        width: parent.width
        height: rootCol.height
          - headerRow.height
          - (cardRoot.clearConfirmOpen ? Style.space(42) + rootCol.spacing : 0)
          - tabsRow.height
          - footerRow.height
          - rootCol.spacing * (cardRoot.clearConfirmOpen ? 4 : 3)

        // Empty state
        Column {
          visible: cardRoot.filteredItems.length === 0
          anchors.centerIn: parent
          width: parent.width - Style.space(48)
          spacing: Style.space(6)

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: "\u{F014C}"
            color: Util.alpha(Commons.Color.accent, 0.72)
            font.family: Style.font.family
            font.pixelSize: Style.space(34)
          }

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: (cardRoot.counts.all || 0) === 0 ? clipStrings.t("cb.emptyTitle") : clipStrings.t("cb.noMatches")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          Text {
            visible: (cardRoot.counts.all || 0) === 0
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: clipStrings.t("cb.emptySub")
            color: Util.alpha(Commons.Color.popups.text, 0.62)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }

        // Left clip list + Right detail pane
        Row {
          visible: cardRoot.filteredItems.length > 0
          anchors.fill: parent
          spacing: Style.space(12)

          Rectangle {
            width: Style.space(306)
            height: parent.height
            radius: Style.cornerRadius + 2
            color: Util.alpha(Commons.Color.background, 0.56)
            border.width: 1
            border.color: Util.alpha(Commons.Color.popups.border, 0.36)
            clip: true

            ListView {
              id: clipsList
              anchors.fill: parent
              anchors.margins: Style.space(6)
              spacing: Style.space(4)
              model: cardRoot.filteredItems

              delegate: Item {
                id: clipRow
                required property var modelData
                required property int index
                readonly property bool selected: cardRoot.selectedIndex === index
                width: clipsList.width
                height: Style.space(52)

                Rectangle {
                  anchors.fill: parent
                  radius: Style.cornerRadius
                  color: selected
                    ? Util.alpha(Commons.Color.accent, 0.22)
                    : (rowMa.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.08) : "transparent")
                  border.width: selected ? 1 : 0
                  border.color: Util.alpha(Commons.Color.accent, 0.68)

                  MouseArea {
                    id: rowMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: cardRoot.selectedIndex = index
                    onDoubleClicked: cardRoot.pasteRequested(modelData)
                  }

                  Row {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(8)
                    anchors.rightMargin: Style.space(8)
                    spacing: Style.space(8)

                    // Leading Thumbnail / Color Swatch / Type Glyph
                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(32)
                      height: Style.space(32)
                      radius: Math.max(4, Style.cornerRadius - 2)
                      color: modelData.kind === "color"
                        ? modelData.colorHex
                        : Util.alpha(Commons.Color.popups.text, 0.08)
                      border.width: 1
                      border.color: Util.alpha(Commons.Color.popups.border, 0.45)
                      clip: true

                      Image {
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        source: (!cardRoot.skipImageLoad && modelData.type === "image" && modelData.path)
                          ? ("file://" + modelData.path)
                          : ""
                        visible: status === Image.Ready
                      }

                      Text {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: cardRoot.kindGlyph(modelData.kind)
                        color: modelData.kind === "link" ? Commons.Color.accent : Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Style.font.subtitle
                        visible: modelData.kind !== "color" && !(modelData.type === "image" && !cardRoot.skipImageLoad)
                      }
                    }

                    // Title + Subtitle
                    Column {
                      width: Math.max(Style.space(90), parent.width - Style.space(78))
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: 2

                      Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignLeft
                        textFormat: Text.PlainText
                        text: String(modelData.title || "")
                        color: Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Style.font.bodySmall
                        font.bold: true
                        elide: Text.ElideRight
                      }

                      Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignLeft
                        textFormat: Text.PlainText
                        text: String(modelData.subtitle || "")
                        color: Util.alpha(Commons.Color.popups.text, 0.62)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.caption
                        elide: Text.ElideRight
                      }
                    }

                    // Star Pin Button
                    Item {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(26)
                      height: Style.space(26)

                      Rectangle {
                        anchors.fill: parent
                        radius: Math.round(width / 2)
                        color: pinRowMa.containsMouse ? Util.alpha(Commons.Color.accent, 0.22) : "transparent"
                      }

                      Text {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: modelData.pinned ? "\u{F04CE}" : "\u{F04D2}"
                        color: modelData.pinned ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.45)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.subtitle
                      }

                      MouseArea {
                        id: pinRowMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cardRoot.togglePinRequested(modelData)
                      }
                    }
                  }
                }
              }
            }
          }

          // Right Preview & Action Pane
          Rectangle {
            width: Math.max(Style.space(220), parent.width - Style.space(306) - Style.space(12))
            height: parent.height
            radius: Style.cornerRadius + 2
            color: Util.alpha(Commons.Color.background, 0.56)
            border.width: 1
            border.color: Util.alpha(Commons.Color.popups.border, 0.36)

            Column {
              id: detailCol
              anchors.fill: parent
              anchors.margins: Style.space(12)
              spacing: Style.space(10)
              visible: !!cardRoot.selectedItem

              // Top metadata pills row
              Row {
                id: metaRow
                width: parent.width
                spacing: Style.space(6)

                Rectangle {
                  width: Math.round(kindTxt.implicitWidth) + Style.space(14)
                  height: Style.space(22)
                  radius: Math.round(height / 2)
                  color: Util.alpha(Commons.Color.accent, 0.20)
                  border.width: 1
                  border.color: Util.alpha(Commons.Color.accent, 0.45)

                  Text {
                    id: kindTxt
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: cardRoot.selectedItem ? cardRoot.kindBadgeLabel(cardRoot.selectedItem.kind) : ""
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                Rectangle {
                  visible: !!(cardRoot.selectedItem && cardRoot.selectedItem.pinned)
                  width: Math.round(pinBadgeTxt.implicitWidth) + Style.space(14)
                  height: Style.space(22)
                  radius: Math.round(height / 2)
                  color: Util.alpha(Commons.Color.popups.text, 0.10)

                  Text {
                    id: pinBadgeTxt
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: clipStrings.t("cb.badgePinned")
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: {
                    var s = cardRoot.selectedItem
                    if (!s) return ""
                    if (s.kind === "image") return s.mime
                    if (s.lineCount > 1) {
                      return clipStrings.t("cb.metaLines").replace("%1", Commons.I18n.formatNumber(s.lineCount))
                        + " · " + clipStrings.t("cb.metaChars").replace("%1", Commons.I18n.formatNumber(s.charCount))
                    }
                    return clipStrings.t("cb.metaChars").replace("%1", Commons.I18n.formatNumber(s.charCount))
                  }
                  color: Util.alpha(Commons.Color.popups.text, 0.62)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }
              }

              // Preview Canvas
              Item {
                width: parent.width
                height: Math.max(Style.space(100), detailCol.height - metaRow.height - actionBarRow.height - detailCol.spacing * 2)

                // Color Swatch + Readout Preview
                Column {
                  visible: !!(cardRoot.selectedItem && cardRoot.selectedItem.kind === "color")
                  anchors.fill: parent
                  spacing: Style.space(10)

                  Rectangle {
                    width: parent.width
                    height: Math.max(Style.space(96), parent.height - Style.space(62))
                    radius: Style.cornerRadius + 2
                    color: (cardRoot.selectedItem && cardRoot.selectedItem.colorHex) ? cardRoot.selectedItem.colorHex : Commons.Color.accent
                    border.width: 1
                    border.color: Util.alpha(Commons.Color.popups.border, 0.48)
                  }

                  Row {
                    width: parent.width
                    spacing: Style.space(8)

                    Rectangle {
                      width: Math.floor((parent.width - Style.space(8)) / 2)
                      height: Style.space(44)
                      radius: Style.cornerRadius
                      color: Util.alpha(Commons.Color.popups.text, 0.08)

                      Text {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: cardRoot.selectedItem ? cardRoot.selectedItem.colorHex : ""
                        color: Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Style.font.subtitle
                        font.bold: true
                      }
                    }

                    Rectangle {
                      width: Math.floor((parent.width - Style.space(8)) / 2)
                      height: Style.space(44)
                      radius: Style.cornerRadius
                      color: Util.alpha(Commons.Color.popups.text, 0.08)

                      Text {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: cardRoot.selectedItem ? cardRoot.selectedItem.rgbLabel : ""
                        color: Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body
                      }
                    }
                  }
                }

                // Image Preview
                Rectangle {
                  visible: !!(cardRoot.selectedItem && cardRoot.selectedItem.kind === "image")
                  anchors.fill: parent
                  radius: Style.cornerRadius
                  color: Util.alpha(Commons.Color.background, 0.5)
                  border.width: 1
                  border.color: Util.alpha(Commons.Color.popups.border, 0.3)
                  clip: true

                  Image {
                    id: bigImgPreview
                    anchors.fill: parent
                    anchors.margins: Style.space(8)
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    source: (!cardRoot.skipImageLoad && cardRoot.selectedItem && cardRoot.selectedItem.type === "image" && cardRoot.selectedItem.path)
                      ? ("file://" + cardRoot.selectedItem.path)
                      : ""
                    visible: status === Image.Ready
                  }

                  Column {
                    anchors.centerIn: parent
                    spacing: Style.space(6)
                    visible: bigImgPreview.status !== Image.Ready

                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      textFormat: Text.PlainText
                      text: "\u{F02E9}"
                      color: Commons.Color.accent
                      font.family: Style.font.family
                      font.pixelSize: Style.space(36)
                    }

                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      textFormat: Text.PlainText
                      text: cardRoot.selectedItem ? cardRoot.selectedItem.title : ""
                      color: Util.alpha(Commons.Color.popups.text, 0.72)
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                    }
                  }
                }

                // Text / Link Scrollable PlainText Preview
                Flickable {
                  visible: !!(cardRoot.selectedItem && cardRoot.selectedItem.kind !== "color" && cardRoot.selectedItem.kind !== "image")
                  anchors.fill: parent
                  contentWidth: width
                  contentHeight: previewBodyTxt.implicitHeight
                  clip: true

                  Text {
                    id: previewBodyTxt
                    width: parent.width
                    textFormat: Text.PlainText
                    text: cardRoot.selectedItem ? String(cardRoot.selectedItem.fullText || "") : ""
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    wrapMode: Text.WrapAnywhere
                  }
                }
              }

              // Bottom Action Buttons Row
              Row {
                id: actionBarRow
                width: parent.width
                spacing: Style.space(6)

                Repeater {
                  model: {
                    var s = cardRoot.selectedItem
                    if (!s) return []
                    var list = [
                      { id: "paste", label: clipStrings.t("cb.paste"), primary: true, danger: false },
                      { id: "copy", label: clipStrings.t("cb.copy"), primary: false, danger: false },
                      { id: "pin", label: s.pinned ? clipStrings.t("cb.unpin") : clipStrings.t("cb.pin"), primary: false, danger: false }
                    ]
                    if (s.kind === "link" || s.kind === "image") {
                      list.push({ id: "open", label: clipStrings.t("cb.open"), primary: false, danger: false })
                    }
                    list.push({ id: "delete", label: clipStrings.t("cb.delete"), primary: false, danger: true })
                    return list
                  }

                  delegate: Item {
                    required property var modelData
                    width: Math.round(actTxt.implicitWidth) + Style.space(18)
                    height: Style.space(28)

                    Rectangle {
                      anchors.fill: parent
                      radius: Math.round(height / 2)
                      color: {
                        if (modelData.primary) return actMa.containsMouse ? Commons.Color.accent : Util.alpha(Commons.Color.accent, 0.85)
                        if (modelData.danger) return actMa.containsMouse ? Util.alpha(Commons.Color.urgent, 0.25) : Util.alpha(Commons.Color.popups.text, 0.08)
                        return actMa.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.16) : Util.alpha(Commons.Color.popups.text, 0.08)
                      }
                      border.width: modelData.primary ? 0 : 1
                      border.color: modelData.danger && actMa.containsMouse
                        ? Util.alpha(Commons.Color.urgent, 0.65)
                        : Util.alpha(Commons.Color.popups.border, 0.35)
                    }

                    Text {
                      id: actTxt
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: modelData.label
                      color: modelData.primary
                        ? Commons.Color.background
                        : (modelData.danger && actMa.containsMouse ? Commons.Color.urgent : Commons.Color.popups.text)
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      font.bold: modelData.primary
                    }

                    MouseArea {
                      id: actMa
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                        var s = cardRoot.selectedItem
                        if (!s) return
                        if (modelData.id === "paste") cardRoot.pasteRequested(s)
                        else if (modelData.id === "copy") cardRoot.copyRequested(s)
                        else if (modelData.id === "pin") cardRoot.togglePinRequested(s)
                        else if (modelData.id === "open") cardRoot.openRequested(s)
                        else if (modelData.id === "delete") cardRoot.deleteRequested(s)
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }

      // ── FOOTER KEYBOARD HINTS ───────────────────────────────────────────────
      Row {
        id: footerRow
        width: parent.width
        spacing: Style.space(16)

        Repeater {
          model: [
            clipStrings.t("cb.hintNav"),
            clipStrings.t("cb.hintPaste"),
            clipStrings.t("cb.hintPin"),
            clipStrings.t("cb.hintCopy"),
            clipStrings.t("cb.hintEsc")
          ]

          delegate: Text {
            required property string modelData
            textFormat: Text.PlainText
            text: modelData
            color: Util.alpha(Commons.Color.popups.text, 0.62)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }
      }
    }
  }
}
