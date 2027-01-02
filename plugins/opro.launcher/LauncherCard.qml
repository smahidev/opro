import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: cardRoot

  property string queryText: ""
  property string activeCategory: "all"
  property var calcResult: null
  property var resultItems: []
  property int selectedIndex: 0
  property int maxCardWidth: 620
  property bool pointerArmed: false

  property string placeholderText: "Search apps, windows, commands, or math..."
  property string tabAllText: "All"
  property string tabAppsText: "Apps"
  property string tabWindowsText: "Windows"
  property string tabCommandsText: "Commands"
  property string tabFilesText: "Files"
  property string tabHintText: "Tab"
  property string escHintText: "Esc"
  property string calcCopyHintText: "Press Enter to copy"
  property string emptyTitleText: "No matching results"
  property string emptySubtitleText: "Try a different keyword, = for math, w for windows, > commands, or f files"
  property string footerNavigateText: "Navigate"
  property string footerOpenText: "Open"
  property string footerFilterText: "Filter"
  property string footerMathText: "Math"
  property string footerCommandsText: "Commands"
  property string footerFilesText: "Files"
  property string footerCloseText: "Close"

  signal queryEdited(string nextQuery)
  signal categorySelected(string nextCategory)
  signal activated(var item)
  signal closeRequested()

  readonly property var categoryList: ["all", "apps", "windows", "commands", "files"]
  readonly property bool onlyCalcItem: !!calcResult && resultItems.length === 1 && resultItems[0].kind === "calc"
  readonly property int rowHeight: Style.space(48)
  readonly property int rowGap: Style.space(4)
  readonly property int maxListHeight: Style.space(330)
  readonly property int contentListHeight: onlyCalcItem
    ? 0
    : (resultItems.length > 0
        ? Math.min(maxListHeight, resultItems.length * (rowHeight + rowGap) - rowGap + Style.space(6))
        : Style.space(104))

  readonly property int innerWidth: Math.min(Style.space(620), maxCardWidth)
  readonly property int calcBannerHeight: calcResult ? Style.space(68) + Style.space(10) : 0
  readonly property int listBlockHeight: onlyCalcItem ? 0 : (contentListHeight + Style.space(14))
  readonly property int totalCardHeight: Style.space(56) + 1 + Style.space(40) + calcBannerHeight + listBlockHeight + 1 + Style.space(34)

  implicitWidth: innerWidth + Style.space(24)
  implicitHeight: totalCardHeight + Style.space(24)
  width: implicitWidth
  height: implicitHeight

  onQueryTextChanged: {
    if (searchInput.text !== queryText) searchInput.text = queryText
  }

  onResultItemsChanged: {
    if (resultItems.length === 0) selectedIndex = 0
    else if (selectedIndex >= resultItems.length) selectedIndex = 0
  }

  function focusSearch() {
    searchInput.forceActiveFocus()
    searchInput.selectAll()
  }

  function resetInput() {
    pointerArmed = false
    queryText = ""
    searchInput.text = ""
    selectedIndex = 0
  }

  function cycleCategory(step) {
    var idx = categoryList.indexOf(activeCategory)
    if (idx < 0) idx = 0
    var nextIdx = (idx + step + categoryList.length) % categoryList.length
    categorySelected(categoryList[nextIdx])
  }

  function moveSelection(delta) {
    if (resultItems.length === 0) return
    var next = selectedIndex + delta
    if (next < 0) next = resultItems.length - 1
    else if (next >= resultItems.length) next = 0
    selectedIndex = next
    resultsList.positionViewAtIndex(next, ListView.Contain)
  }

  function activateCurrent() {
    if (resultItems.length === 0) return
    var idx = Math.max(0, Math.min(selectedIndex, resultItems.length - 1))
    activated(resultItems[idx])
  }

  function handleKeyEvent(event) {
    if (event.key === Qt.Key_Escape) {
      event.accepted = true
      closeRequested()
      return true
    }
    if (event.key === Qt.Key_Down || (event.key === Qt.Key_N && (event.modifiers & Qt.ControlModifier))) {
      event.accepted = true
      pointerArmed = false
      moveSelection(1)
      return true
    }
    if (event.key === Qt.Key_Up || (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier))) {
      event.accepted = true
      pointerArmed = false
      moveSelection(-1)
      return true
    }
    if (event.key === Qt.Key_Tab) {
      event.accepted = true
      cycleCategory(1)
      return true
    }
    if (event.key === Qt.Key_Backtab) {
      event.accepted = true
      cycleCategory(-1)
      return true
    }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      event.accepted = true
      activateCurrent()
      return true
    }
    if (event.key === Qt.Key_Home && resultItems.length > 0) {
      event.accepted = true
      pointerArmed = false
      selectedIndex = 0
      resultsList.positionViewAtIndex(0, ListView.Contain)
      return true
    }
    if (event.key === Qt.Key_End && resultItems.length > 0) {
      event.accepted = true
      pointerArmed = false
      selectedIndex = resultItems.length - 1
      resultsList.positionViewAtIndex(selectedIndex, ListView.Contain)
      return true
    }
    if (event.key === Qt.Key_PageDown && resultItems.length > 0) {
      event.accepted = true
      pointerArmed = false
      moveSelection(6)
      return true
    }
    if (event.key === Qt.Key_PageUp && resultItems.length > 0) {
      event.accepted = true
      pointerArmed = false
      moveSelection(-6)
      return true
    }
    return false
  }

  component Keycap: Rectangle {
    id: kc
    required property string labelText
    width: Math.max(Style.space(20), kcLabel.implicitWidth + Style.space(10))
    height: Style.space(19)
    radius: Style.space(5)
    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.09)
    border.width: 1
    border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)

    Text {
      id: kcLabel
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: kc.labelText
      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
      font.family: Style.font.family
      font.pixelSize: Math.max(9, Style.font.caption - 1)
      font.bold: true
    }
  }

  component TabPill: Rectangle {
    id: tp
    required property string catId
    required property string labelText
    readonly property bool selected: cardRoot.activeCategory === catId
    activeFocusOnTab: true
    width: tpText.implicitWidth + Style.space(20)
    height: Style.space(25)
    radius: height / 2
    color: tp.selected
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
      : (tpMouse.containsMouse
          ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
          : "transparent")
    border.width: tp.activeFocus ? 2 : 1
    border.color: tp.activeFocus
      ? Commons.Color.accent
      : (tp.selected
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.55)
          : "transparent")
    Accessible.role: Accessible.PageTab
    Accessible.name: tp.labelText
    Accessible.selectable: true
    Accessible.selected: tp.selected
    Accessible.focusable: true
    Keys.onReturnPressed: {
      cardRoot.categorySelected(tp.catId)
      cardRoot.focusSearch()
    }
    Keys.onEnterPressed: {
      cardRoot.categorySelected(tp.catId)
      cardRoot.focusSearch()
    }
    Keys.onSpacePressed: {
      cardRoot.categorySelected(tp.catId)
      cardRoot.focusSearch()
    }

    Behavior on color {
      ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
    }

    Text {
      id: tpText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: tp.labelText
      color: tp.selected
        ? Commons.Color.accent
        : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.70)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: tp.selected
    }

    MouseArea {
      id: tpMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        cardRoot.categorySelected(tp.catId)
        cardRoot.focusSearch()
      }
    }
  }

  // Soft outer shadow halo
  Rectangle {
    anchors.centerIn: modal
    width: modal.width + Style.space(12)
    height: modal.height + Style.space(12)
    radius: modal.radius + Style.space(4)
    color: Qt.rgba(0, 0, 0, 0.28)
  }

  // Main frosted-glass Spotlight / Raycast card
  Rectangle {
    id: modal
    anchors.centerIn: parent
    width: cardRoot.innerWidth
    height: cardRoot.totalCardHeight
    radius: Style.space(16)
    color: Util.alpha(Commons.Color.background, 0.90)
    border.width: 1
    border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)
    Accessible.role: Accessible.Dialog
    Accessible.name: cardRoot.placeholderText

    // Absorb clicks inside the modal so the scrim MouseArea never closes it
    MouseArea {
      anchors.fill: parent
    }

    // Top inner glass sheen (inset well past rounded corners)
    Rectangle {
      anchors.top: parent.top
      anchors.topMargin: 1
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(Style.space(48), parent.width - Math.round(parent.radius * 2.2))
      height: 1
      radius: 0.5
      color: "#ffffff"
      opacity: 0.16
    }

    Column {
      anchors.fill: parent
      spacing: 0

      // 1. Search header (56px)
      Item {
        width: parent.width
        height: Style.space(56)

        Text {
          id: searchIcon
          anchors.left: parent.left
          anchors.leftMargin: Style.space(18)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "\u{F0349}"
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.displayLarge
        }

        Item {
          anchors.left: searchIcon.right
          anchors.leftMargin: Style.space(12)
          anchors.right: headerRight.left
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          height: Style.space(34)

          Text {
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            visible: searchInput.text.length === 0
            textFormat: Text.PlainText
            text: cardRoot.placeholderText
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.44)
            font.family: Style.font.family
            font.pixelSize: Style.font.title
            elide: Text.ElideRight
          }

          TextInput {
            id: searchInput
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            color: Commons.Color.popups.text
            selectionColor: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.38)
            selectedTextColor: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.title
            clip: true
            focus: true
            Accessible.role: Accessible.EditableText
            Accessible.name: cardRoot.placeholderText
            onTextEdited: cardRoot.queryEdited(text)
            Keys.onPressed: function(event) {
              cardRoot.handleKeyEvent(event)
            }
          }
        }

        Row {
          id: headerRight
          anchors.right: parent.right
          anchors.rightMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Rectangle {
            id: clearBtn
            visible: searchInput.text.length > 0
            anchors.verticalCenter: parent.verticalCenter
            activeFocusOnTab: true
            width: Style.space(22)
            height: Style.space(22)
            radius: width / 2
            color: clearMouse.containsMouse
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
            border.width: clearBtn.activeFocus ? 2 : 0
            border.color: Commons.Color.accent
            Accessible.role: Accessible.Button
            Accessible.name: "Clear"
            Accessible.focusable: true
            Keys.onReturnPressed: { cardRoot.queryEdited(""); searchInput.text = ""; cardRoot.focusSearch() }
            Keys.onEnterPressed: { cardRoot.queryEdited(""); searchInput.text = ""; cardRoot.focusSearch() }
            Keys.onSpacePressed: { cardRoot.queryEdited(""); searchInput.text = ""; cardRoot.focusSearch() }

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u00D7"
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }

            MouseArea {
              id: clearMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                cardRoot.queryEdited("")
                searchInput.text = ""
                cardRoot.focusSearch()
              }
            }
          }

          Keycap {
            anchors.verticalCenter: parent.verticalCenter
            labelText: cardRoot.escHintText
          }
        }
      }

      // Header hairline
      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
      }

      // 2. Category tab bar (40px)
      Item {
        width: parent.width
        height: Style.space(40)

        Row {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(14)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(6)

          TabPill { catId: "all"; labelText: cardRoot.tabAllText }
          TabPill { catId: "apps"; labelText: cardRoot.tabAppsText }
          TabPill { catId: "windows"; labelText: cardRoot.tabWindowsText }
          TabPill { catId: "commands"; labelText: cardRoot.tabCommandsText }
          TabPill { catId: "files"; labelText: cardRoot.tabFilesText }
        }

        Row {
          anchors.right: parent.right
          anchors.rightMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(5)

          Keycap { labelText: cardRoot.tabHintText }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: cardRoot.footerFilterText
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.48)
            font.family: Style.font.family
            font.pixelSize: Math.max(9, Style.font.caption - 1)
          }
        }
      }

      // 3. Optional inline calculator hero banner
      Item {
        visible: !!cardRoot.calcResult
        width: parent.width
        height: visible ? Style.space(68) + Style.space(10) : 0

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.leftMargin: Style.space(14)
          anchors.rightMargin: Style.space(14)
          anchors.top: parent.top
          height: Style.space(68)
          radius: Style.space(12)
          color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, calcMouse.containsMouse ? 0.22 : 0.16)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
          Accessible.role: Accessible.Button
          Accessible.name: cardRoot.calcResult ? ("= " + String(cardRoot.calcResult.formatted || "")) : ""
          Accessible.description: cardRoot.calcCopyHintText

          Column {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(16)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width * 0.48
            spacing: Style.space(2)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: cardRoot.calcResult ? String(cardRoot.calcResult.expr || "") : ""
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: "\u{F00EC}  " + cardRoot.calcCopyHintText
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          Text {
            anchors.right: parent.right
            anchors.rightMargin: Style.space(18)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width * 0.46
            horizontalAlignment: Text.AlignRight
            textFormat: Text.PlainText
            text: cardRoot.calcResult ? ("= " + String(cardRoot.calcResult.formatted || "")) : ""
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.displayLarge + Style.space(4)
            font.bold: true
            elide: Text.ElideLeft
          }

          MouseArea {
            id: calcMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (cardRoot.resultItems.length > 0 && cardRoot.resultItems[0].kind === "calc") {
                cardRoot.activated(cardRoot.resultItems[0])
              }
            }
          }
        }
      }

      // 4. Results list (with empty state)
      Item {
        visible: !cardRoot.onlyCalcItem
        width: parent.width
        height: cardRoot.listBlockHeight

        // Empty state
        Column {
          visible: cardRoot.resultItems.length === 0
          anchors.centerIn: parent
          width: parent.width - Style.space(48)
          spacing: Style.space(6)

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: "\u{F0349}"
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.28)
            font.family: Style.font.family
            font.pixelSize: Style.font.displayLarge + Style.space(4)
          }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: cardRoot.emptyTitleText
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: cardRoot.emptySubtitleText
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }

        ListView {
          id: resultsList
          visible: cardRoot.resultItems.length > 0
          anchors.fill: parent
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(10)
          anchors.topMargin: Style.space(4)
          anchors.bottomMargin: Style.space(10)
          model: cardRoot.resultItems
          spacing: cardRoot.rowGap
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height
          Accessible.role: Accessible.List
          Accessible.name: cardRoot.activeCategory

          delegate: Rectangle {
            id: rowItem
            required property var modelData
            required property int index
            readonly property bool selected: index === cardRoot.selectedIndex

            width: resultsList.width
            height: cardRoot.rowHeight
            radius: Style.space(10)
            color: rowItem.selected
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20)
              : (rowMouse.containsMouse
                  ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
                  : "transparent")
            border.width: 1
            border.color: rowItem.selected
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
              : "transparent"
            Accessible.role: Accessible.ListItem
            Accessible.name: String(rowItem.modelData.title || "")
            Accessible.description: String(rowItem.modelData.subtitle || "")
            Accessible.selectable: true
            Accessible.selected: rowItem.selected

            Behavior on color {
              ColorAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic }
            }

            // Left icon box (real desktop icon with Nerd Font fallback)
            Rectangle {
              id: iconBox
              anchors.left: parent.left
              anchors.leftMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(32)
              height: Style.space(32)
              radius: Style.space(8)
              color: rowItem.selected
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

              Image {
                id: rowIconImg
                anchors.centerIn: parent
                width: Style.space(22)
                height: Style.space(22)
                source: rowItem.modelData.iconSource || ""
                sourceSize: Qt.size(44, 44)
                fillMode: Image.PreserveAspectFit
                smooth: true
                asynchronous: true
                visible: source !== "" && status === Image.Ready
              }

              Text {
                anchors.centerIn: parent
                visible: rowIconImg.status !== Image.Ready
                textFormat: Text.PlainText
                text: rowItem.modelData.glyph || "\u{F003B}"
                color: rowItem.selected || rowItem.modelData.badgeAccent
                  ? Commons.Color.accent
                  : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.subtitle
              }
            }

            // Middle title + subtitle
            Column {
              anchors.left: iconBox.right
              anchors.leftMargin: Style.space(12)
              anchors.right: rowTrailing.left
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(1)

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: String(rowItem.modelData.title || "")
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: rowItem.selected || rowItem.modelData.kind === "calc"
                elide: Text.ElideRight
              }

              Text {
                visible: String(rowItem.modelData.subtitle || "").length > 0
                width: parent.width
                textFormat: Text.PlainText
                text: String(rowItem.modelData.subtitle || "")
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.62)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }

            // Right category badge + Enter keycap on selected row
            Row {
              id: rowTrailing
              anchors.right: parent.right
              anchors.rightMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: badgeTxt.implicitWidth + Style.space(12)
                height: Style.space(20)
                radius: height / 2
                color: rowItem.modelData.badgeAccent
                  ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

                Text {
                  id: badgeTxt
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: String(rowItem.modelData.badge || "")
                  color: rowItem.modelData.badgeAccent
                    ? Commons.Color.accent
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.68)
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  font.bold: rowItem.modelData.badgeAccent
                }
              }

              Keycap {
                visible: rowItem.selected
                anchors.verticalCenter: parent.verticalCenter
                labelText: "\u21B5"
              }
            }

            MouseArea {
              id: rowMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onPositionChanged: {
                cardRoot.pointerArmed = true
                cardRoot.selectedIndex = rowItem.index
              }
              onEntered: {
                if (cardRoot.pointerArmed) cardRoot.selectedIndex = rowItem.index
              }
              onClicked: {
                cardRoot.selectedIndex = rowItem.index
                cardRoot.activated(rowItem.modelData)
              }
            }
          }
        }
      }

      // Footer hairline
      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
      }

      // 5. Keyboard shortcut footer (34px)
      Item {
        width: parent.width
        height: Style.space(34)

        Row {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(10)

          Row {
            spacing: Style.space(5)
            Keycap { labelText: "\u2191\u2193" }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: cardRoot.footerNavigateText
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
            }
          }

          Row {
            spacing: Style.space(5)
            Keycap { labelText: "\u21B5" }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: cardRoot.footerOpenText
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
            }
          }

          Row {
            spacing: Style.space(5)
            Keycap { labelText: "=" }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: cardRoot.footerMathText
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
            }
          }

          Row {
            spacing: Style.space(5)
            Keycap { labelText: ">" }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: cardRoot.footerCommandsText
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
            }
          }

          Row {
            spacing: Style.space(5)
            Keycap { labelText: "f" }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: cardRoot.footerFilesText
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
            }
          }
        }

        Row {
          anchors.right: parent.right
          anchors.rightMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(5)
          Keycap { labelText: cardRoot.escHintText }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: cardRoot.footerCloseText
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
            font.family: Style.font.family
            font.pixelSize: Math.max(9, Style.font.caption - 1)
          }
        }
      }
    }
  }
}
