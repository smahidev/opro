import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ShortcutsModel.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  property string activePreset: "hybrid"
  property string activeCategory: "all"
  property string queryText: ""
  property var customShortcuts: []

  readonly property string configDir: Quickshell.env("OPRO_CONFIG_DIR") || ((Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/opro")

  Translations {
    id: scStrings
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property var rawShortcuts: Model.getShortcuts(root.activePreset, root.customShortcuts)
  readonly property var bundle: Model.filterShortcuts(rawShortcuts, root.activeCategory, root.queryText, function(k) { return scStrings.t(k) })
  readonly property var filteredShortcuts: bundle.items
  readonly property var counts: bundle.counts

  FileView {
    id: presetFile
    path: root.configDir + "/opro-preset"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      const txt = String(text() || "").trim().toLowerCase()
      if (txt === "hybrid" || txt === "macos" || txt === "windows") root.activePreset = txt
    }
  }

  FileView {
    id: customShortcutsFile
    path: (Quickshell.env("XDG_CONFIG_HOME") || ((Quickshell.env("HOME") || "") + "/.config")) + "/hypr/opro-gestures.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.customShortcuts = Model.parseCustomShortcuts(text())
    onLoadFailed: root.customShortcuts = []
  }

  function open(_payload) {
    customShortcutsFile.reload()
    queryText = ""
    searchInput.text = ""
    activeCategory = "all"
    opened = true
    Qt.callLater(function() { searchInput.forceActiveFocus() })
  }

  function close() {
    opened = false
  }

  function toggle() {
    if (opened) close()
    else open("{}")
  }

  function cycleCategory(delta) {
    const cats = ["all", "essentials", "windows", "workspaces", "capture", "suite"]
    if (root.customShortcuts.length > 0) cats.push("custom")
    let idx = cats.indexOf(activeCategory)
    if (idx < 0) idx = 0
    activeCategory = cats[((idx + delta) % cats.length + cats.length) % cats.length]
  }

  function runShortcutItem(item) {
    if (!item || !Array.isArray(item.argv) || item.argv.length === 0) return
    close()
    Util.execArgv(item.argv)
  }

  function presetDisplayName() {
    if (activePreset === "macos") return scStrings.t("sc.presetMacos")
    if (activePreset === "windows") return scStrings.t("sc.presetWindows")
    return scStrings.t("sc.presetHybrid")
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "opro-shortcuts"

    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Commons.Color.menu.scrim, 0.56)
      opacity: root.opened ? 1 : 0
      Behavior on opacity {
        NumberAnimation { duration: Style.duration(root.opened ? 170 : 110); easing.type: Easing.OutCubic }
      }

      MouseArea {
        anchors.fill: parent
        onClicked: root.close()
      }
    }

    // Soft shadow halo
    Rectangle {
      anchors.centerIn: surface
      width: surface.width + Style.space(14)
      height: surface.height + Style.space(14)
      radius: surface.radius + Style.space(4)
      color: Qt.rgba(0, 0, 0, 0.30)
      opacity: surface.opacity
      scale: surface.scale
    }

    Rectangle {
      id: surface
      anchors.centerIn: parent
      width: Math.min(Math.max(Style.space(520), parent.width - Style.space(80)), Style.space(960))
      height: Math.min(Math.max(Style.space(420), parent.height - Style.space(80)), Style.space(640))
      radius: Style.space(18)
      color: Util.alpha(Commons.Color.popups.background, 0.93)
      border.width: 1
      border.color: Util.alpha(Commons.Color.popups.border, 0.56)

      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1.0 : 0.965
      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true

      Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: root.opened
        onActivated: {
          if (searchInput.text.length > 0) searchInput.text = ""
          else root.close()
        }
      }

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(root.opened ? 170 : 110); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(root.opened ? 170 : 110); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }

      MouseArea { anchors.fill: parent }

      // Top glass sheen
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
        anchors.fill: parent
        anchors.margins: Style.space(18)

        // 1. Header Bar
        Item {
          id: headerBar
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          height: Style.space(40)

          Row {
            id: leftTitleRow
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(8)

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(32)
              height: Style.space(32)
              radius: Style.space(9)
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
              border.width: 1
              border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.44)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u{F030C}"
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.subtitle
              }
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: scStrings.t("sc.title")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              height: Style.space(22)
              width: presetTxt.implicitWidth + Style.space(14)
              radius: Math.round(height / 2)
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
              border.width: 1
              border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)

              Text {
                id: presetTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.presetDisplayName()
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
                font.bold: true
              }
            }
          }

          Rectangle {
            id: closeBtn
            anchors.right: parent.right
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
              onClicked: root.close()
            }
          }

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: leftTitleRow.right
            anchors.leftMargin: Style.space(14)
            anchors.right: closeBtn.left
            anchors.rightMargin: Style.space(10)
            height: Style.space(34)
            radius: Style.space(11)
            color: searchInput.activeFocus
              ? Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 0.55)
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
              onTextChanged: root.queryText = text

              Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) {
                  if (searchInput.text.length > 0) searchInput.text = ""
                  else root.close()
                  event.accepted = true
                } else if (event.key === Qt.Key_Backtab) {
                  root.cycleCategory(-1)
                  event.accepted = true
                } else if (event.key === Qt.Key_Tab) {
                  root.cycleCategory(1)
                  event.accepted = true
                }
              }

              Text {
                anchors.fill: parent
                verticalAlignment: TextInput.AlignVCenter
                visible: searchInput.text.length === 0
                textFormat: Text.PlainText
                text: scStrings.t("sc.searchPlaceholder")
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.48)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
            }
          }
        }

        // 2. Category Tabs Flow
        Flow {
          id: tabsRow
          anchors.top: headerBar.bottom
          anchors.topMargin: Style.space(12)
          anchors.left: parent.left
          anchors.right: parent.right
          spacing: Style.space(6)

          Repeater {
            model: [
              { id: "all", label: scStrings.t("sc.tabAll"), count: root.counts.all || 0 },
              { id: "essentials", label: scStrings.t("sc.tabEssentials"), count: root.counts.essentials || 0 },
              { id: "windows", label: scStrings.t("sc.tabWindows"), count: root.counts.windows || 0 },
              { id: "workspaces", label: scStrings.t("sc.tabWorkspaces"), count: root.counts.workspaces || 0 },
              { id: "capture", label: scStrings.t("sc.tabCapture"), count: root.counts.capture || 0 },
              { id: "suite", label: scStrings.t("sc.tabSuite"), count: root.counts.suite || 0 },
              { id: "custom", label: scStrings.t("sc.tabCustom"), count: root.counts.custom || 0 }
            ]
            delegate: Rectangle {
              id: tabPill
              required property var modelData
              readonly property bool selected: root.activeCategory === modelData.id
              visible: modelData.id !== "custom" || root.customShortcuts.length > 0
              width: visible ? tabPillRow.implicitWidth + Style.space(20) : 0
              height: Style.space(28)
              radius: Math.round(height / 2)
              color: selected
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
                : (tabMa.containsMouse
                    ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.11)
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05))
              border.width: 1
              border.color: selected
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.54)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

              Row {
                id: tabPillRow
                anchors.centerIn: parent
                spacing: Style.space(6)
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: tabPill.modelData.label
                  color: tabPill.selected ? Commons.Color.accent : Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: tabPill.selected
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: Commons.I18n.formatNumber(tabPill.modelData.count)
                  color: tabPill.selected
                    ? Commons.Color.accent
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.55)
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                }
              }

              MouseArea {
                id: tabMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.activeCategory = tabPill.modelData.id
                  searchInput.forceActiveFocus()
                }
              }
            }
          }
        }

        // 3. Footer Hint Line
        Text {
          id: footerTxt
          anchors.bottom: parent.bottom
          anchors.left: parent.left
          anchors.right: parent.right
          height: Style.space(22)
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: scStrings.t("sc.footer")
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        // 4. 2-Column Shortcut Cards Grid
        GridView {
          id: scGrid
          anchors.top: tabsRow.bottom
          anchors.topMargin: Style.space(12)
          anchors.bottom: footerTxt.top
          anchors.bottomMargin: Style.space(10)
          anchors.left: parent.left
          anchors.right: parent.right
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          model: root.filteredShortcuts
          readonly property int colCount: width >= Style.space(620) ? 2 : 1
          cellWidth: Math.floor(width / colCount)
          cellHeight: Style.space(78)

          delegate: Item {
            id: scSlot
            required property var modelData
            readonly property bool canRun: Array.isArray(modelData.argv) && modelData.argv.length > 0
            width: scGrid.cellWidth
            height: scGrid.cellHeight

            Rectangle {
              anchors.fill: parent
              anchors.margins: Style.space(4)
              radius: Style.space(11)
              color: scSlot.canRun && scMa.containsMouse
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.14)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
              border.width: 1
              border.color: scSlot.canRun && scMa.containsMouse
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

              Row {
                anchors.fill: parent
                anchors.leftMargin: Style.space(12)
                anchors.rightMargin: Style.space(12)
                spacing: Style.space(10)

                Column {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width - capsFlow.width - Style.space(10)
                  spacing: Style.space(2)

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: scSlot.modelData.title
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                    elide: Text.ElideRight
                  }

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: scSlot.modelData.subtitle
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.66)
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    elide: Text.ElideRight
                  }
                }

                Flow {
                  id: capsFlow
                  anchors.verticalCenter: parent.verticalCenter
                  readonly property real maxCapsW: Math.min(parent.width * 0.48, Style.space(240))
                  readonly property real estimatedCapsW: {
                    var list = scSlot.modelData.keyList || []
                    var w = scSlot.modelData.inStudio ? Style.space(58) : 0
                    for (var i = 0; i < list.length; i++) {
                      w += Math.max(Style.space(22), String(list[i]).length * Style.space(6.5) + Style.space(12)) + Style.space(3)
                    }
                    return w
                  }
                  width: Math.min(maxCapsW, Math.max(Style.space(34), estimatedCapsW))
                  spacing: Style.space(3)

                  Rectangle {
                    visible: !!scSlot.modelData.inStudio
                    height: Style.space(20)
                    width: studioChipTxt.implicitWidth + Style.space(10)
                    radius: Style.space(6)
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
                    border.width: 1
                    border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.22)
                    Text {
                      id: studioChipTxt
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: scStrings.t("sc.inStudio")
                      color: Commons.Color.popups.muted
                      font.family: Style.font.family
                      font.pixelSize: Math.max(8, Style.font.caption - 2)
                    }
                  }

                  Repeater {
                    model: scSlot.modelData.keyList || []
                    delegate: Rectangle {
                      id: capBox
                      required property string modelData
                      height: Style.space(20)
                      width: Math.min(capsFlow.maxCapsW, Math.max(Style.space(22), capTxt.implicitWidth + Style.space(10)))
                      radius: Style.space(6)
                      color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.15)
                      border.width: 1
                      border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.40)

                      Text {
                        id: capTxt
                        anchors.centerIn: parent
                        width: parent.width - Style.space(8)
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: capBox.modelData
                        color: Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Math.max(8, Style.font.caption - 2)
                        font.bold: true
                      }
                    }
                  }
                }
              }

              MouseArea {
                id: scMa
                anchors.fill: parent
                hoverEnabled: true
                enabled: scSlot.canRun
                cursorShape: scSlot.canRun ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.runShortcutItem(scSlot.modelData)
              }
            }
          }
        }

        // Empty state
        Text {
          visible: root.filteredShortcuts.length === 0
          anchors.centerIn: scGrid
          textFormat: Text.PlainText
          text: scStrings.t("sc.empty")
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }
    }
  }
}
