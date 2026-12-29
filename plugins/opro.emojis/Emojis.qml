import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "EmojiModel.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null
  property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  readonly property string stateDir: Quickshell.env("OPRO_STATE_DIR") || ((Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy")
  readonly property string recentsPath: stateDir + "/opro-emoji-recents.json"

  property bool opened: false
  property string activeCategory: "all"
  property string queryText: ""
  property int selectedIndex: 0
  property var allEmojis: Model.parseEmojis("[]")
  property bool loadedFromSystem: false
  property var recentEmojis: []
  property bool copiedNotice: false

  readonly property var displayedEmojis: Model.filterEmojis(root.allEmojis, root.recentEmojis, root.activeCategory, root.queryText, 1200)
  readonly property var selectedEntry: (selectedIndex >= 0 && selectedIndex < displayedEmojis.length)
    ? displayedEmojis[selectedIndex]
    : null

  Translations {
    id: emStrings
    directory: Qt.resolvedUrl("i18n")
  }

  FileView {
    path: root.omarchyPath + "/shell/plugins/emojis/emojis.json"
    printErrors: false
    onLoaded: {
      const parsed = Model.parseEmojis(text())
      if (parsed.length > root.allEmojis.length) {
        root.allEmojis = parsed
        root.loadedFromSystem = true
      }
    }
  }

  FileView {
    id: bundledEmojisFile
    path: Qt.resolvedUrl("emojis.json")
    printErrors: false
    onLoaded: {
      if (!root.loadedFromSystem) {
        const parsed = Model.parseEmojis(text())
        if (parsed.length > root.allEmojis.length) {
          root.allEmojis = parsed
        }
      }
    }
  }

  FileView {
    id: recentsFile
    path: root.recentsPath
    printErrors: false
    onLoaded: {
      try {
        const parsed = JSON.parse(String(text() || "[]"))
        if (Array.isArray(parsed)) root.recentEmojis = parsed
      } catch (e) {
      }
    }
  }

  Process {
    id: saveRecentsProc
    running: false
  }

  Timer {
    id: copiedResetTimer
    interval: 900
    repeat: false
    onTriggered: root.copiedNotice = false
  }

  function persistRecents(nextList) {
    const json = JSON.stringify(nextList)
    saveRecentsProc.command = [
      "bash", "-c",
      "mkdir -p \"$1\" && tmp=\"$1/.opro-emoji-recents.tmp\" && printf '%s' \"$2\" > \"$tmp\" && mv \"$tmp\" \"$1/opro-emoji-recents.json\"",
      "bash", root.stateDir, json
    ]
    saveRecentsProc.running = true
  }

  function recordEmoji(ch) {
    const next = Model.recordRecent(root.recentEmojis, ch, 24)
    root.recentEmojis = next
    persistRecents(next)
  }

  function open(_payload) {
    queryText = ""
    searchInput.text = ""
    copiedNotice = false
    if (activeCategory === "recent" && recentEmojis.length === 0) activeCategory = "all"
    selectedIndex = 0
    opened = true
    Qt.callLater(function() {
      emojiGrid.positionViewAtIndex(0, GridView.Contain)
      searchInput.forceActiveFocus()
    })
  }

  function close() {
    opened = false
  }

  function toggle() {
    if (opened) close()
    else open("{}")
  }

  function cycleCategory(delta) {
    const cats = ["recent", "all", "smileys", "people", "nature", "objects", "symbols"]
    let idx = cats.indexOf(activeCategory)
    if (idx < 0) idx = 1
    activeCategory = cats[((idx + delta) % cats.length + cats.length) % cats.length]
    selectedIndex = 0
    emojiGrid.positionViewAtIndex(0, GridView.Contain)
  }

  function stepSelection(delta) {
    const count = displayedEmojis.length
    if (count === 0) return
    let next = selectedIndex + delta
    if (next < 0) next = 0
    if (next >= count) next = count - 1
    selectedIndex = next
    emojiGrid.positionViewAtIndex(selectedIndex, GridView.Contain)
  }

  function insertSelected() {
    if (!selectedEntry || !selectedEntry.e) return
    const ch = String(selectedEntry.e)
    recordEmoji(ch)
    close()
    Util.execArgv([
      "bash", "-c",
      "if [ -x \"$1\" ]; then exec \"$1\" \"$2\"; fi; " +
      "command -v wl-copy >/dev/null 2>&1 && printf '%s' \"$2\" | wl-copy; " +
      "if command -v wtype >/dev/null 2>&1; then exec wtype \"$2\"; fi; " +
      "command -v notify-send >/dev/null 2>&1 && notify-send -t 1500 'Emoji copied' \"$2\"",
      "bash", root.omarchyPath + "/bin/omarchy-menu-emoji-insert", ch
    ])
  }

  function copySelected() {
    if (!selectedEntry || !selectedEntry.e) return
    const ch = String(selectedEntry.e)
    recordEmoji(ch)
    Util.execArgv(["bash", "-c", "printf '%s' \"$1\" | wl-copy", "bash", ch])
    copiedNotice = true
    copiedResetTimer.restart()
  }

  onDisplayedEmojisChanged: {
    if (displayedEmojis.length === 0) selectedIndex = 0
    else if (selectedIndex >= displayedEmojis.length) selectedIndex = displayedEmojis.length - 1
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "omarchy-emojis"

    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Commons.Color.menu.scrim, 0.50)
      opacity: root.opened ? 1 : 0
      Behavior on opacity {
        NumberAnimation { duration: Style.duration(root.opened ? 160 : 110); easing.type: Easing.OutCubic }
      }

      MouseArea {
        anchors.fill: parent
        onClicked: root.close()
      }
    }

    Rectangle {
      anchors.centerIn: surface
      width: surface.width + Style.space(12)
      height: surface.height + Style.space(12)
      radius: surface.radius + Style.space(4)
      color: Qt.rgba(0, 0, 0, 0.28)
      opacity: surface.opacity
      scale: surface.scale
    }

    Rectangle {
      id: surface
      anchors.centerIn: parent
      width: Math.min(Math.max(Style.space(400), parent.width - Style.space(64)), Style.space(528))
      height: Math.min(Math.max(Style.space(380), parent.height - Style.space(80)), Style.space(560))
      radius: Style.space(18)
      color: Util.alpha(Commons.Color.popups.background, 0.94)
      border.width: 1
      border.color: Util.alpha(Commons.Color.popups.border, 0.56)

      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1.0 : 0.96

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(root.opened ? 160 : 110); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(root.opened ? 160 : 110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }

      MouseArea { anchors.fill: parent }

      Rectangle {
        anchors.top: parent.top
        anchors.topMargin: 1
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(Style.space(48), parent.width - Math.round(parent.radius * 2.2))
        height: 1
        color: "#ffffff"
        opacity: 0.22
      }

      Item {
        anchors.fill: parent
        anchors.margins: Style.space(16)

        // 1. Search Header
        Item {
          id: headerBar
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          height: Style.space(36)

          Row {
            id: rightHdr
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              height: Style.space(22)
              width: scTxt.implicitWidth + Style.space(12)
              radius: Style.space(5)
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
              border.width: 1
              border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)

              Text {
                id: scTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "Super + ."
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 2)
                font.bold: true
              }
            }

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(28)
              height: Style.space(28)
              radius: Style.space(8)
              color: closeMa.containsMouse
                ? Util.alpha(Commons.Color.urgent, 0.24)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.07)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "×"
                color: closeMa.containsMouse ? Commons.Color.urgent : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }

              MouseArea {
                id: closeMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.close()
              }
            }
          }

          Rectangle {
            anchors.left: parent.left
            anchors.right: rightHdr.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(34)
            radius: Style.space(11)
            color: searchInput.activeFocus
              ? Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 0.54)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.07)
            border.width: 1
            border.color: searchInput.activeFocus
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.62)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

            Text {
              id: searchIcon
              anchors.left: parent.left
              anchors.leftMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "\u{F0349}"
              color: searchInput.activeFocus
                ? Commons.Color.accent
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }

            TextInput {
              id: searchInput
              anchors.left: searchIcon.right
              anchors.leftMargin: Style.space(8)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(10)
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              verticalAlignment: TextInput.AlignVCenter
              color: Commons.Color.popups.text
              selectionColor: Util.alpha(Commons.Color.accent, 0.35)
              selectedTextColor: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              clip: true
              onTextChanged: {
                root.queryText = text
                root.selectedIndex = 0
              }

              Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) {
                  if (searchInput.text.length > 0) searchInput.text = ""
                  else root.close()
                  event.accepted = true
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                  root.insertSelected()
                  event.accepted = true
                } else if (event.key === Qt.Key_C && (event.modifiers & Qt.ControlModifier)) {
                  root.copySelected()
                  event.accepted = true
                } else if (event.key === Qt.Key_Backtab) {
                  root.cycleCategory(-1)
                  event.accepted = true
                } else if (event.key === Qt.Key_Tab) {
                  root.cycleCategory(1)
                  event.accepted = true
                } else if (Util.readingKey(event) === Qt.Key_Left) {
                  root.stepSelection(-1)
                  event.accepted = true
                } else if (Util.readingKey(event) === Qt.Key_Right) {
                  root.stepSelection(1)
                  event.accepted = true
                } else if (event.key === Qt.Key_Up) {
                  root.stepSelection(-emojiGrid.colCount)
                  event.accepted = true
                } else if (event.key === Qt.Key_Down) {
                  root.stepSelection(emojiGrid.colCount)
                  event.accepted = true
                } else if (event.key === Qt.Key_PageUp) {
                  root.stepSelection(-emojiGrid.colCount * 4)
                  event.accepted = true
                } else if (event.key === Qt.Key_PageDown) {
                  root.stepSelection(emojiGrid.colCount * 4)
                  event.accepted = true
                }
              }

              Text {
                anchors.fill: parent
                verticalAlignment: TextInput.AlignVCenter
                visible: searchInput.text.length === 0
                textFormat: Text.PlainText
                text: emStrings.t("em.search")
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.48)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
            }
          }
        }

        // 2. Category Tabs Strip (scrollable horizontally if tight)
        Flickable {
          id: tabsFlick
          anchors.top: headerBar.bottom
          anchors.topMargin: Style.space(10)
          anchors.left: parent.left
          anchors.right: parent.right
          height: Style.space(28)
          contentWidth: tabsRow.implicitWidth
          contentHeight: height
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          Row {
            id: tabsRow
            height: tabsFlick.height
            spacing: Style.space(5)

            Repeater {
              model: [
                { id: "recent", label: emStrings.t("em.tabRecent") },
                { id: "all", label: emStrings.t("em.tabAll") },
                { id: "smileys", label: emStrings.t("em.tabSmileys") },
                { id: "people", label: emStrings.t("em.tabPeople") },
                { id: "nature", label: emStrings.t("em.tabNature") },
                { id: "objects", label: emStrings.t("em.tabObjects") },
                { id: "symbols", label: emStrings.t("em.tabSymbols") }
              ]
              delegate: Rectangle {
                id: catChip
                required property var modelData
                readonly property bool selected: root.activeCategory === modelData.id
                height: Style.space(26)
                width: catTxt.implicitWidth + Style.space(16)
                radius: Math.round(height / 2)
                color: selected
                  ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
                  : (catMa.containsMouse
                      ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
                      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05))
                border.width: 1
                border.color: selected
                  ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.54)
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

                Text {
                  id: catTxt
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: catChip.modelData.label
                  color: catChip.selected ? Commons.Color.accent : Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: catChip.selected
                }

                MouseArea {
                  id: catMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.activeCategory = catChip.modelData.id
                    root.selectedIndex = 0
                    searchInput.forceActiveFocus()
                  }
                }
              }
            }
          }
        }

        // 3. Bottom Live Inspector & Hints Bar
        Rectangle {
          id: inspectorBar
          anchors.bottom: parent.bottom
          anchors.left: parent.left
          anchors.right: parent.right
          height: Style.space(48)
          radius: Style.space(11)
          color: Util.alpha(Commons.Color.background, 0.45)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

          Row {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(12)
            anchors.right: copiedPill.visible ? copiedPill.left : parent.right
            anchors.rightMargin: copiedPill.visible ? Style.space(8) : Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(10)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.selectedEntry ? root.selectedEntry.e : "✨"
              font.family: Style.font.menuFamily
              font.pixelSize: Style.space(26)
            }

            Column {
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - Style.space(38)
              spacing: 1

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.selectedEntry ? (root.selectedEntry.title || root.selectedEntry.e) : ""
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                id: hintCol
                width: parent.width
                textFormat: Text.PlainText
                text: emStrings.t("em.hintBar")
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 2)
                elide: Text.ElideRight
              }
            }
          }

          Rectangle {
            id: copiedPill
            visible: root.copiedNotice
            anchors.right: parent.right
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(22)
            width: copiedLbl.implicitWidth + Style.space(14)
            radius: Math.round(height / 2)
            color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
            border.width: 1
            border.color: Commons.Color.accent

            Text {
              id: copiedLbl
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: emStrings.t("em.copied")
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 2)
              font.bold: true
            }
          }
        }

        // 4. Emoji & Symbol GridView
        Item {
          id: gridContainer
          anchors.top: tabsFlick.bottom
          anchors.topMargin: Style.space(10)
          anchors.bottom: inspectorBar.top
          anchors.bottomMargin: Style.space(10)
          anchors.left: parent.left
          anchors.right: parent.right

          GridView {
            id: emojiGrid
            readonly property int cellSize: Style.space(52)
            readonly property int colCount: Math.max(1, Math.floor(parent.width / cellSize))
            width: colCount * cellSize
            height: parent.height
            anchors.horizontalCenter: parent.horizontalCenter
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            cellWidth: cellSize
            cellHeight: cellSize
            model: root.displayedEmojis

            delegate: Rectangle {
              id: emCell
              required property var modelData
              required property int index
              readonly property bool selected: index === root.selectedIndex

              width: emojiGrid.cellWidth - Style.space(4)
              height: emojiGrid.cellHeight - Style.space(4)
              radius: Style.space(10)
              color: selected
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
                : (emMa.containsMouse
                    ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
                    : "transparent")
              border.width: selected ? 1.5 : 0
              border.color: Commons.Color.accent

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: emCell.modelData.e
                font.family: Style.font.menuFamily
                font.pixelSize: Style.space(26)
              }

              MouseArea {
                id: emMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.selectedIndex = emCell.index
                onClicked: {
                  root.selectedIndex = emCell.index
                  root.insertSelected()
                }
              }
            }
          }

          Text {
            visible: root.displayedEmojis.length === 0
            anchors.centerIn: parent
            width: parent.width - Style.space(24)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: (root.activeCategory === "recent" && root.queryText === "")
              ? emStrings.t("em.emptyRecent")
              : emStrings.t("em.emptyTitle")
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.62)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }
      }
    }
  }
}
