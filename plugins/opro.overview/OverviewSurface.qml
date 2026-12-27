import QtQuick
import qs.Commons
import qs.Commons as Commons
import "OverviewModel.js" as Model

Item {
  id: surfaceRoot

  property var workspacesList: []
  property int nextFreeWorkspaceId: 2
  property var windowItems: []
  property int workspaceFilterId: 0
  property string searchText: ""
  property int selectedIndex: 0
  property bool enableLiveCapture: true

  property string titleText: "Mission Control"
  property string allWorkspacesText: "All"
  property string desktopPattern: "Desktop %1"
  property string newWorkspaceText: "New"
  property string searchPlaceholderText: "Filter windows…"
  property string countLabelText: "0 open"
  property string emptyTitleText: "This workspace is clear"
  property string emptySubText: "Open Opro Launcher or switch to another desktop"
  property string openLauncherText: "Open Opro Launcher"
  property string activeText: "Active"
  property string wsTagPattern: "WS %1"
  property string hintNavText: "Navigate"
  property string hintFocusText: "Focus"
  property string hintDesktopText: "Desktop"
  property string hintMoveText: "Move WS"
  property string hintCloseText: "Close"
  property string hintDoneText: "Done"

  signal workspaceFilterSelected(int wsId)
  signal workspaceActivateRequested(int wsId)
  signal newWorkspaceRequested(int wsId)
  signal searchEdited(string nextQuery)
  signal focusWindowRequested(var item)
  signal moveWindowRequested(var item, int deltaWs)
  signal closeWindowRequested(var item)
  signal launcherRequested()
  signal closeRequested()

  readonly property int cardWidth: Style.space(288)
  readonly property int cardHeight: Style.space(208)
  readonly property int cardGap: Style.space(14)
  readonly property int maxStageWidth: Math.max(cardWidth, width - Style.space(64))
  readonly property int cols: Model.computeColumns(windowItems.length, maxStageWidth, cardWidth, cardGap)
  readonly property int gridWidth: cols * cardWidth + Math.max(0, cols - 1) * cardGap
  readonly property int rowsCount: Math.max(1, Math.ceil(Math.max(1, windowItems.length) / cols))
  readonly property int desiredGridHeight: rowsCount * cardHeight + Math.max(0, rowsCount - 1) * cardGap

  readonly property var selectedWindow: (windowItems.length > 0 && selectedIndex >= 0 && selectedIndex < windowItems.length)
    ? windowItems[selectedIndex]
    : null

  onWindowItemsChanged: {
    if (windowItems.length === 0) selectedIndex = 0
    else if (selectedIndex >= windowItems.length) selectedIndex = windowItems.length - 1
  }

  onSearchTextChanged: {
    if (filterInput.text !== searchText) filterInput.text = searchText
  }

  function focusSurface() {
    filterInput.forceActiveFocus()
  }

  function resetState() {
    searchText = ""
    filterInput.text = ""
    selectedIndex = 0
  }

  function moveGridSelection(delta) {
    if (windowItems.length === 0) return
    var next = selectedIndex + delta
    if (next < 0) next = 0
    else if (next >= windowItems.length) next = windowItems.length - 1
    selectedIndex = next
    var row = Math.floor(next / cols)
    var targetTop = row * (cardHeight + cardGap)
    var targetBottom = targetTop + cardHeight
    if (targetTop < cardsFlick.contentY) cardsFlick.contentY = targetTop
    else if (targetBottom > cardsFlick.contentY + cardsFlick.height) cardsFlick.contentY = targetBottom - cardsFlick.height
  }

  component Keycap: Rectangle {
    id: kc
    required property string labelText
    width: Math.max(Style.space(20), kcTxt.implicitWidth + Style.space(10))
    height: Style.space(19)
    radius: Style.space(5)
    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.09)
    border.width: 1
    border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)

    Text {
      id: kcTxt
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: kc.labelText
      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.74)
      font.family: Style.font.family
      font.pixelSize: Math.max(9, Style.font.caption - 1)
      font.bold: true
    }
  }

  // Click background scrim to dismiss
  MouseArea {
    anchors.fill: parent
    onClicked: surfaceRoot.closeRequested()
  }

  // 1. Top Frosted Header & Workspace Strip
  Rectangle {
    id: topBar
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.topMargin: Style.space(20)
    anchors.leftMargin: Style.space(28)
    anchors.rightMargin: Style.space(28)
    height: Style.space(58)
    radius: Style.space(16)
    color: Util.alpha(Commons.Color.background, 0.88)
    border.width: 1
    border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)

    MouseArea { anchors.fill: parent }

    // Inset top sheen
    Rectangle {
      anchors.top: parent.top
      anchors.topMargin: 1
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(Style.space(48), parent.width - Math.round(parent.radius * 2.2))
      height: 1
      color: "#ffffff"
      opacity: 0.16
    }

    // Left title & open count pill
    Row {
      id: leftGroup
      anchors.left: parent.left
      anchors.leftMargin: Style.space(18)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(10)

      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(30)
        height: Style.space(30)
        radius: Style.space(8)
        color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "\u{F056F}"
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
        }
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: surfaceRoot.titleText
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: cntTxt.implicitWidth + Style.space(14)
        height: Style.space(21)
        radius: height / 2
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

        Text {
          id: cntTxt
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: surfaceRoot.countLabelText
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
          font.family: Style.font.family
          font.pixelSize: Math.max(9, Style.font.caption - 1)
          font.bold: true
        }
      }
    }

    // Center workspace pills
    Row {
      id: wsStrip
      anchors.centerIn: parent
      spacing: Style.space(6)

      // "All" pill
      Rectangle {
        readonly property bool selected: surfaceRoot.workspaceFilterId === 0
        anchors.verticalCenter: parent.verticalCenter
        width: allTxt.implicitWidth + Style.space(20)
        height: Style.space(30)
        radius: height / 2
        color: selected
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
          : (allMouse.containsMouse
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06))
        border.width: 1
        border.color: selected ? Commons.Color.accent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

        Text {
          id: allTxt
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: surfaceRoot.allWorkspacesText
          color: parent.selected ? Commons.Color.accent : Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: parent.selected
        }

        MouseArea {
          id: allMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: surfaceRoot.workspaceFilterSelected(0)
        }
      }

      Repeater {
        model: surfaceRoot.workspacesList

        delegate: Rectangle {
          id: wsPill
          required property var modelData
          readonly property bool filtered: surfaceRoot.workspaceFilterId === modelData.id
          readonly property bool isCurrentWs: !!modelData.active
          readonly property bool occupied: modelData.windowCount > 0

          anchors.verticalCenter: parent.verticalCenter
          width: wsPillRow.implicitWidth + Style.space(18)
          height: Style.space(30)
          radius: height / 2
          color: filtered
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
            : (wsMouse.containsMouse
                ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, isCurrentWs ? 0.10 : 0.05))
          border.width: 1
          border.color: filtered
            ? Commons.Color.accent
            : (isCurrentWs
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.50)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12))

          Row {
            id: wsPillRow
            anchors.centerIn: parent
            spacing: Style.space(5)

            Rectangle {
              visible: wsPill.occupied || wsPill.isCurrentWs
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(6)
              height: Style.space(6)
              radius: width / 2
              color: wsPill.isCurrentWs || wsPill.filtered
                ? Commons.Color.accent
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.45)
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: surfaceRoot.desktopPattern.replace("%1", String(wsPill.modelData.id))
              color: wsPill.filtered
                ? Commons.Color.accent
                : (wsPill.occupied || wsPill.isCurrentWs
                    ? Commons.Color.popups.text
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.55))
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: wsPill.filtered || wsPill.isCurrentWs
            }
          }

          MouseArea {
            id: wsMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (surfaceRoot.workspaceFilterId === wsPill.modelData.id) {
                surfaceRoot.workspaceActivateRequested(wsPill.modelData.id)
              } else {
                surfaceRoot.workspaceFilterSelected(wsPill.modelData.id)
              }
            }
            onDoubleClicked: surfaceRoot.workspaceActivateRequested(wsPill.modelData.id)
          }
        }
      }

      // "+ New" workspace pill
      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: newWsRow.implicitWidth + Style.space(16)
        height: Style.space(30)
        radius: height / 2
        color: newWsMouse.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)

        Row {
          id: newWsRow
          anchors.centerIn: parent
          spacing: Style.space(4)
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "+"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: surfaceRoot.newWorkspaceText
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }

        MouseArea {
          id: newWsMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: surfaceRoot.newWorkspaceRequested(surfaceRoot.nextFreeWorkspaceId)
        }
      }
    }

    // Right compact search pill + Esc close button
    Row {
      anchors.right: parent.right
      anchors.rightMargin: Style.space(16)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(8)

      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(184)
        height: Style.space(32)
        radius: height / 2
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.07)
        border.width: 1
        border.color: filterInput.activeFocus
          ? Commons.Color.accent
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

        Text {
          id: sIcon
          anchors.left: parent.left
          anchors.leftMargin: Style.space(11)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "\u{F0349}"
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Item {
          anchors.left: sIcon.right
          anchors.leftMargin: Style.space(7)
          anchors.right: parent.right
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          height: Style.space(22)

          Text {
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            visible: filterInput.text.length === 0
            textFormat: Text.PlainText
            text: surfaceRoot.searchPlaceholderText
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.45)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          TextInput {
            id: filterInput
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            color: Commons.Color.popups.text
            selectionColor: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.35)
            selectedTextColor: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            clip: true
            focus: true
            onTextEdited: surfaceRoot.searchEdited(text)

            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) {
                event.accepted = true
                if (filterInput.text.length > 0) {
                  filterInput.text = ""
                  surfaceRoot.searchEdited("")
                } else {
                  surfaceRoot.closeRequested()
                }
              } else if (event.key === Qt.Key_Left) {
                if (filterInput.text.length === 0 || filterInput.cursorPosition === 0) {
                  event.accepted = true
                  surfaceRoot.moveGridSelection(-1)
                }
              } else if (event.key === Qt.Key_Right) {
                if (filterInput.text.length === 0 || filterInput.cursorPosition === filterInput.text.length) {
                  event.accepted = true
                  surfaceRoot.moveGridSelection(1)
                }
              } else if (event.key === Qt.Key_Up) {
                event.accepted = true
                surfaceRoot.moveGridSelection(-surfaceRoot.cols)
              } else if (event.key === Qt.Key_Down) {
                event.accepted = true
                surfaceRoot.moveGridSelection(surfaceRoot.cols)
              } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                event.accepted = true
                if (surfaceRoot.selectedWindow) {
                  surfaceRoot.focusWindowRequested(surfaceRoot.selectedWindow)
                } else if (surfaceRoot.workspaceFilterId > 0) {
                  surfaceRoot.workspaceActivateRequested(surfaceRoot.workspaceFilterId)
                }
              } else if (event.key === Qt.Key_BracketLeft && surfaceRoot.selectedWindow) {
                event.accepted = true
                surfaceRoot.moveWindowRequested(surfaceRoot.selectedWindow, -1)
              } else if (event.key === Qt.Key_BracketRight && surfaceRoot.selectedWindow) {
                event.accepted = true
                surfaceRoot.moveWindowRequested(surfaceRoot.selectedWindow, 1)
              } else if (event.key === Qt.Key_Delete && surfaceRoot.selectedWindow) {
                event.accepted = true
                surfaceRoot.closeWindowRequested(surfaceRoot.selectedWindow)
              } else if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9 && filterInput.text.length === 0) {
                event.accepted = true
                surfaceRoot.workspaceFilterSelected(event.key - Qt.Key_0)
              }
            }
          }
        }
      }

      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: closePillTxt.implicitWidth + Style.space(16)
        height: Style.space(32)
        radius: height / 2
        color: escBtnMouse.containsMouse
          ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

        Text {
          id: closePillTxt
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "Esc"
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        MouseArea {
          id: escBtnMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: surfaceRoot.closeRequested()
        }
      }
    }
  }

  // 2. Main Mission Control Grid Stage
  Item {
    id: stageArea
    anchors.top: topBar.bottom
    anchors.bottom: bottomHintPill.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.topMargin: Style.space(20)
    anchors.bottomMargin: Style.space(16)
    anchors.leftMargin: Style.space(28)
    anchors.rightMargin: Style.space(28)

    // Empty workspace card
    Rectangle {
      visible: surfaceRoot.windowItems.length === 0
      anchors.centerIn: parent
      width: Math.min(Style.space(420), parent.width - Style.space(32))
      height: emptyCol.implicitHeight + Style.space(48)
      radius: Style.space(18)
      color: Util.alpha(Commons.Color.background, 0.88)
      border.width: 1
      border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)

      MouseArea { anchors.fill: parent }

      Column {
        id: emptyCol
        anchors.centerIn: parent
        width: parent.width - Style.space(48)
        spacing: Style.space(10)

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: "\u{F056F}"
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.displayLarge + Style.space(8)
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: surfaceRoot.emptyTitleText
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.title
          font.bold: true
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: surfaceRoot.emptySubText
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }

        Item { width: 1; height: Style.space(4) }

        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          width: launchBtnTxt.implicitWidth + Style.space(28)
          height: Style.space(34)
          radius: height / 2
          color: Commons.Color.accent

          Text {
            id: launchBtnTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: surfaceRoot.openLauncherText
            color: Commons.Color.accent.hslLightness > 0.55 ? "#11131a" : "#ffffff"
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: surfaceRoot.launcherRequested()
          }
        }
      }
    }

    // Scrollable window grid centered smoothly inside stage
    Flickable {
      id: cardsFlick
      visible: surfaceRoot.windowItems.length > 0
      width: surfaceRoot.gridWidth + Style.space(12)
      height: Math.min(stageArea.height, surfaceRoot.desiredGridHeight + Style.space(12))
      anchors.centerIn: parent
      contentWidth: width
      contentHeight: cardsGrid.implicitHeight + Style.space(12)
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height

      Grid {
        id: cardsGrid
        anchors.horizontalCenter: parent.horizontalCenter
        y: Style.space(6)
        columns: surfaceRoot.cols
        columnSpacing: surfaceRoot.cardGap
        rowSpacing: surfaceRoot.cardGap

        Repeater {
          model: surfaceRoot.windowItems

          delegate: Item {
            id: cellWrap
            required property var modelData
            required property int index
            readonly property bool selected: index === surfaceRoot.selectedIndex
            width: surfaceRoot.cardWidth
            height: surfaceRoot.cardHeight

            Rectangle {
              id: winCard
              anchors.fill: parent
              radius: Style.space(14)
          scale: cellWrap.selected ? 1.015 : 1.0
          color: cellWrap.selected
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
            : Util.alpha(Commons.Color.background, 0.88)
          border.width: cellWrap.selected ? 2 : 1
          border.color: cellWrap.selected
            ? Commons.Color.accent
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)

          Behavior on scale {
            NumberAnimation { duration: Style.duration(130); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
          }

          MouseArea {
            id: ovCardMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: surfaceRoot.selectedIndex = cellWrap.index
            onClicked: surfaceRoot.focusWindowRequested(cellWrap.modelData)
          }

          Column {
            anchors.fill: parent
            anchors.margins: Style.space(9)
            spacing: Style.space(8)

            // Preview area (live ScreencopyView or glass app card)
            Rectangle {
              id: previewBox
              width: parent.width
              height: Style.space(140)
              radius: Style.space(10)
              clip: true
              gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0.11, 0.15, 0.25, 0.90) }
                GradientStop { position: 1.0; color: Qt.rgba(0.07, 0.09, 0.16, 0.94) }
              }
              border.width: 1
              border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

              // Fallback app hero visual
              Column {
                anchors.centerIn: parent
                spacing: Style.space(6)
                opacity: ovLiveLoader.item && ovLiveLoader.item.hasFrame ? 0 : 1

                Rectangle {
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: Style.space(48)
                  height: Style.space(48)
                  radius: Style.space(12)
                  color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
                  border.width: 1
                  border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.36)

                  Image {
                    id: heroImg
                    anchors.centerIn: parent
                    width: Style.space(28)
                    height: Style.space(28)
                    source: cellWrap.modelData.iconSource || ""
                    sourceSize: Qt.size(56, 56)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    asynchronous: true
                    visible: source !== "" && status === Image.Ready
                  }

                  Text {
                    anchors.centerIn: parent
                    visible: heroImg.status !== Image.Ready
                    textFormat: Text.PlainText
                    text: cellWrap.modelData.fallbackGlyph || "\u{F05AF}"
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.displayLarge + Style.space(2)
                  }
                }

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: previewBox.width - Style.space(32)
                  horizontalAlignment: Text.AlignHCenter
                  textFormat: Text.PlainText
                  text: String(cellWrap.modelData.appId || "")
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }

              // Live Wayland window preview
              Loader {
                id: ovLiveLoader
                anchors.fill: parent
                active: surfaceRoot.enableLiveCapture && !!cellWrap.modelData.waylandToplevel
                source: active ? Qt.resolvedUrl("LiveThumbnail.qml") : ""
                onLoaded: {
                  if (item) item.captureObj = cellWrap.modelData.waylandToplevel
                }
              }

              // Top-left workspace + active pills
              Row {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: Style.space(7)
                spacing: Style.space(5)

                Rectangle {
                  width: ovWsTxt.implicitWidth + Style.space(12)
                  height: Style.space(19)
                  radius: height / 2
                  color: Qt.rgba(0.05, 0.07, 0.12, 0.80)
                  border.width: 1
                  border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.20)

                  Text {
                    id: ovWsTxt
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: surfaceRoot.wsTagPattern.replace("%1", String(Math.max(1, cellWrap.modelData.workspaceId || 1)))
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    font.bold: true
                  }
                }

                Rectangle {
                  visible: !!cellWrap.modelData.active
                  width: ovActTxt.implicitWidth + Style.space(12)
                  height: Style.space(19)
                  radius: height / 2
                  color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.88)

                  Text {
                    id: ovActTxt
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: surfaceRoot.activeText
                    color: Commons.Color.accent.hslLightness > 0.55 ? "#11131a" : "#ffffff"
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    font.bold: true
                  }
                }
              }

              // Top-right floating move/close actions on selected/hovered card
              Row {
                visible: cellWrap.selected || ovCardMouse.containsMouse || ovPrevMouse.containsMouse || ovNextMouse.containsMouse || ovCloseMouse.containsMouse
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: Style.space(7)
                spacing: Style.space(4)

                Rectangle {
                  width: Style.space(22)
                  height: Style.space(22)
                  radius: width / 2
                  color: ovPrevMouse.containsMouse ? Commons.Color.accent : Qt.rgba(0.05, 0.07, 0.12, 0.82)
                  border.width: 1
                  border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.24)
                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "\u2190"
                    color: "#ffffff"
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    font.bold: true
                  }
                  MouseArea {
                    id: ovPrevMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: surfaceRoot.moveWindowRequested(cellWrap.modelData, -1)
                  }
                }

                Rectangle {
                  width: Style.space(22)
                  height: Style.space(22)
                  radius: width / 2
                  color: ovNextMouse.containsMouse ? Commons.Color.accent : Qt.rgba(0.05, 0.07, 0.12, 0.82)
                  border.width: 1
                  border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.24)
                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "\u2192"
                    color: "#ffffff"
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    font.bold: true
                  }
                  MouseArea {
                    id: ovNextMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: surfaceRoot.moveWindowRequested(cellWrap.modelData, 1)
                  }
                }

                Rectangle {
                  width: Style.space(22)
                  height: Style.space(22)
                  radius: width / 2
                  color: ovCloseMouse.containsMouse ? Commons.Color.urgent : Qt.rgba(0.05, 0.07, 0.12, 0.82)
                  border.width: 1
                  border.color: ovCloseMouse.containsMouse ? Commons.Color.urgent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.24)
                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "\u00D7"
                    color: "#ffffff"
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                  }
                  MouseArea {
                    id: ovCloseMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: surfaceRoot.closeWindowRequested(cellWrap.modelData)
                  }
                }
              }
            }

            // Bottom window metadata row
            Row {
              width: parent.width
              height: Style.space(38)
              spacing: Style.space(9)

              Item {
                width: Style.space(24)
                height: Style.space(24)
                anchors.verticalCenter: parent.verticalCenter

                Image {
                  id: footImg
                  anchors.fill: parent
                  source: cellWrap.modelData.iconSource || ""
                  sourceSize: Qt.size(48, 48)
                  fillMode: Image.PreserveAspectFit
                  smooth: true
                  asynchronous: true
                  visible: source !== "" && status === Image.Ready
                }

                Text {
                  anchors.centerIn: parent
                  visible: footImg.status !== Image.Ready
                  textFormat: Text.PlainText
                  text: cellWrap.modelData.fallbackGlyph || "\u{F05AF}"
                  color: cellWrap.selected ? Commons.Color.accent : Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.subtitle
                }
              }

              Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Style.space(33)
                spacing: 0

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: String(cellWrap.modelData.title || "")
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                  elide: Text.ElideRight
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: String(cellWrap.modelData.appId || "")
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  elide: Text.ElideRight
                }
              }
            }
          }
        }
          }
        }
      }
    }
  }

  // 3. Bottom Frosted Hint Pill
  Rectangle {
    id: bottomHintPill
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Style.space(20)
    anchors.horizontalCenter: parent.horizontalCenter
    width: hintRow.implicitWidth + Style.space(32)
    height: Style.space(36)
    radius: height / 2
    color: Util.alpha(Commons.Color.background, 0.88)
    border.width: 1
    border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)

    MouseArea { anchors.fill: parent }

    Row {
      id: hintRow
      anchors.centerIn: parent
      spacing: Style.space(16)

      Row {
        spacing: Style.space(5)
        Keycap { labelText: "\u2190\u2191\u2193\u2192" }
        Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: surfaceRoot.hintNavText; color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65); font.family: Style.font.family; font.pixelSize: Math.max(9, Style.font.caption - 1) }
      }
      Row {
        spacing: Style.space(5)
        Keycap { labelText: "\u21B5" }
        Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: surfaceRoot.hintFocusText; color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65); font.family: Style.font.family; font.pixelSize: Math.max(9, Style.font.caption - 1) }
      }
      Row {
        spacing: Style.space(5)
        Keycap { labelText: "1\u20139" }
        Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: surfaceRoot.hintDesktopText; color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65); font.family: Style.font.family; font.pixelSize: Math.max(9, Style.font.caption - 1) }
      }
      Row {
        spacing: Style.space(5)
        Keycap { labelText: "[ ]" }
        Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: surfaceRoot.hintMoveText; color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65); font.family: Style.font.family; font.pixelSize: Math.max(9, Style.font.caption - 1) }
      }
      Row {
        spacing: Style.space(5)
        Keycap { labelText: "Del" }
        Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: surfaceRoot.hintCloseText; color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65); font.family: Style.font.family; font.pixelSize: Math.max(9, Style.font.caption - 1) }
      }
      Row {
        spacing: Style.space(5)
        Keycap { labelText: "Esc" }
        Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: surfaceRoot.hintDoneText; color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65); font.family: Style.font.family; font.pixelSize: Math.max(9, Style.font.caption - 1) }
      }
    }
  }
}
