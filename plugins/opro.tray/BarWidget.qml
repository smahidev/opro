import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Services.SystemTray
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../opro.bar" as OproPopup
import "TrayModel.js" as Model

BarWidget {
  id: root
  moduleName: "opro.tray"

  property bool trayMenuOpen: false
  property var activeTrayItem: null
  property var activeTrayAnchor: null
  property var submenuStack: []
  property bool menuLevelSettling: false

  readonly property var hiddenIds: (settings && Array.isArray(settings.hidden)) ? settings.hidden : []
  readonly property var visibleItems: Model.filterItems(SystemTray.items ? SystemTray.items.values : [], hiddenIds)
  readonly property bool hasItems: visibleItems.length > 0
  readonly property color fgColor: root.bar ? root.bar.barForeground : Commons.Color.bar.text
  readonly property bool isMacos: root.bar && root.bar.presetStyle === "macos"
  readonly property bool isWindows: root.bar && root.bar.presetStyle === "windows"

  readonly property int submenuDepth: submenuStack.length
  readonly property string currentTitle: submenuDepth > 0 ? String(submenuStack[submenuDepth - 1].title || "") : ""
  readonly property var currentChildren: submenuDepth > 0
    ? submenuStack[submenuDepth - 1].opener.children
    : trayMenuOpener.children

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  Component {
    id: submenuOpenerComponent
    QsMenuOpener {}
  }

  Timer {
    id: menuLevelSettleTimer
    interval: 220
    onTriggered: root.menuLevelSettling = false
  }

  function settleMenuLevel() {
    menuLevelSettling = true
    menuLevelSettleTimer.restart()
  }

  function resetTrayMenu() {
    menuLevelSettling = false
    menuLevelSettleTimer.stop()
    if (menuFlick) menuFlick.contentY = 0
    var openers = submenuStack
    submenuStack = []
    for (var i = openers.length - 1; i >= 0; i--) {
      try { openers[i].opener.destroy() } catch (e) {}
    }
  }

  function enterSubmenu(entry, title) {
    var opener = submenuOpenerComponent.createObject(root, { menu: entry })
    if (!opener) return
    var next = submenuStack.slice()
    next.push({ opener: opener, title: Model.sanitizeText(title, 64) })
    submenuStack = next
    settleMenuLevel()
  }

  function leaveSubmenu() {
    if (submenuStack.length === 0) return
    var next = submenuStack.slice()
    var top = next.pop()
    submenuStack = next
    try { top.opener.destroy() } catch (e) {}
    settleMenuLevel()
  }

  function close() {
    trayMenuOpen = false
    resetTrayMenu()
    activeTrayItem = null
    activeTrayAnchor = null
  }

  function openItemMenu(item, anchorItem, mouse) {
    if (!item) return
    if (!item.menu) {
      if (typeof item.display === "function" && anchorItem && anchorItem.QsWindow && anchorItem.QsWindow.contentItem) {
        var pt = anchorItem.QsWindow.contentItem.mapFromItem(anchorItem, mouse.x, mouse.y)
        item.display(anchorItem.QsWindow.window, pt.x, pt.y)
      }
      return
    }
    resetTrayMenu()
    activeTrayItem = item
    activeTrayAnchor = anchorItem
    trayMenuOpen = true
  }

  QsMenuOpener {
    id: trayMenuOpener
    menu: root.activeTrayItem ? root.activeTrayItem.menu : null
  }

  implicitWidth: hasItems ? trayPill.implicitWidth : 0
  implicitHeight: hasItems ? trayPill.implicitHeight : 0
  visible: hasItems

  Rectangle {
    id: trayPill
    anchors.centerIn: parent
    readonly property int slotSize: Style.space(22)
    implicitWidth: root.vertical
      ? Math.max(Style.space(26), (root.barSize || Style.space(32)) - Style.space(6))
      : (itemsFlow.implicitWidth + Style.space(10))
    implicitHeight: root.vertical
      ? (itemsFlow.implicitHeight + Style.space(10))
      : (root.isWindows ? Style.space(32) : (root.isMacos ? Style.space(22) : Math.max(Style.space(24), (root.barSize || Style.space(34)) - Style.space(10))))
    width: implicitWidth
    height: implicitHeight
    radius: root.isWindows ? Style.space(6) : height / 2
    color: root.isMacos
      ? "transparent"
      : Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.06)
    border.width: root.isMacos ? 0 : 1
    border.color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.11)

    Flow {
      id: itemsFlow
      anchors.centerIn: parent
      flow: root.vertical ? Flow.TopToBottom : Flow.LeftToRight
      spacing: Style.space(4)

      Repeater {
        model: root.visibleItems

        delegate: Rectangle {
          id: trayBtn
          required property var modelData
          readonly property string iconUrl: String(modelData && modelData.icon ? modelData.icon : "")
          readonly property bool symbolic: Model.isSymbolicIcon(iconUrl)
          readonly property bool isActiveMenu: root.trayMenuOpen && root.activeTrayItem === modelData

          width: trayPill.slotSize
          height: trayPill.slotSize
          radius: Style.space(6)
          color: (isActiveMenu || btnMouse.containsMouse)
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, isActiveMenu ? 0.24 : 0.16)
            : "transparent"
          scale: btnMouse.pressed ? 0.92 : 1.0

          Behavior on scale {
            NumberAnimation { duration: Style.duration(100); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
          }

          Image {
            id: trayImg
            anchors.centerIn: parent
            width: Style.space(15)
            height: Style.space(15)
            fillMode: Image.PreserveAspectFit
            source: trayBtn.iconUrl
            sourceSize.width: Math.round(Style.space(15) * (Screen.devicePixelRatio || 1))
            sourceSize.height: Math.round(Style.space(15) * (Screen.devicePixelRatio || 1))
            visible: status === Image.Ready && !trayBtn.symbolic
            layer.enabled: status === Image.Ready && trayBtn.symbolic
          }

          Rectangle {
            anchors.fill: trayImg
            color: root.fgColor
            visible: trayImg.status === Image.Ready && trayBtn.symbolic
            layer.enabled: visible
            layer.effect: MultiEffect {
              maskEnabled: true
              maskSource: trayImg
              maskThresholdMin: 0.5
              maskSpreadAtMin: 1.0
            }
          }

          Text {
            anchors.centerIn: parent
            visible: trayImg.status !== Image.Ready
            textFormat: Text.PlainText
            text: Model.fallbackGlyph(trayBtn.modelData)
            color: root.fgColor
            font.family: Style.font.family
            font.pixelSize: Style.space(13)
          }

          MouseArea {
            id: btnMouse
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: {
              if (root.bar && typeof root.bar.showTooltip === "function") {
                var tip = Model.trayTooltip(trayBtn.modelData) || strings.t("tr.tooltip")
                root.bar.showTooltip(trayBtn, tip, "")
              }
            }
            onExited: {
              if (root.bar && typeof root.bar.hideTooltip === "function") {
                root.bar.hideTooltip(trayBtn)
              }
            }
            onClicked: function(mouse) {
              var it = trayBtn.modelData
              if (!it) return
              if (mouse.button === Qt.RightButton || it.onlyMenu) {
                if (root.trayMenuOpen && root.activeTrayItem === it) root.close()
                else root.openItemMenu(it, trayBtn, mouse)
              } else if (typeof it.activate === "function") {
                root.close()
                it.activate()
              }
            }
          }
        }
      }
    }
  }

  OproPopup.PopupCard {
    id: menuPopup
    anchorItem: root.activeTrayAnchor || root
    bar: root.bar
    owner: root
    open: root.trayMenuOpen
    contentWidth: menuPopup.fittedContentWidth(Style.space(236))
    contentHeight: menuPopup.fittedContentHeight(Math.min(menuCol.implicitHeight + Style.space(4), Style.space(340)))

    Column {
      id: menuCol
      width: parent.width
      spacing: Style.space(4)

      // Header row (item title or submenu back button)
      Rectangle {
        width: parent.width
        height: Style.space(28)
        radius: Style.space(6)
        color: backMouse.containsMouse && root.submenuDepth > 0
          ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
          : "transparent"

        Row {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(6)
          anchors.rightMargin: Style.space(6)
          spacing: Style.space(6)

          Text {
            visible: root.submenuDepth > 0
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u2039"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          Text {
            width: Math.max(Style.space(60), parent.width - (root.submenuDepth > 0 ? Style.space(18) : 0))
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.submenuDepth > 0
              ? root.currentTitle
              : Model.trayTooltip(root.activeTrayItem)
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }
        }

        MouseArea {
          id: backMouse
          anchors.fill: parent
          enabled: root.submenuDepth > 0
          hoverEnabled: true
          cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: root.leaveSubmenu()
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
      }

      Flickable {
        id: menuFlick
        width: parent.width
        height: Math.min(entriesCol.implicitHeight, Style.space(296))
        contentWidth: width
        contentHeight: entriesCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: entriesCol
          width: menuFlick.width
          spacing: Style.space(2)

          Repeater {
            model: root.currentChildren

            delegate: Item {
              id: entryWrap
              required property var modelData
              readonly property bool isSep: Boolean(modelData && modelData.isSeparator)
              readonly property bool isSub: Boolean(modelData && modelData.hasChildren)
              readonly property bool isEnabled: Boolean(modelData && modelData.enabled !== false)
              width: entriesCol.width
              height: isSep ? Style.space(9) : Style.space(28)

              Rectangle {
                visible: entryWrap.isSep
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(6)
                anchors.rightMargin: Style.space(6)
                height: 1
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
              }

              Rectangle {
                visible: !entryWrap.isSep
                anchors.fill: parent
                radius: Style.space(6)
                color: (entryMouse.containsMouse && entryWrap.isEnabled)
                  ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20)
                  : "transparent"

                Row {
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(8)
                  spacing: Style.space(8)

                  Text {
                    width: Style.space(12)
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: (entryWrap.modelData && entryWrap.modelData.checkState === Qt.Checked) ? "\u2713" : ""
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }

                  Text {
                    width: Math.max(Style.space(40), parent.width - Style.space(20) - (entryWrap.isSub ? Style.space(16) : 0))
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: Model.sanitizeText(entryWrap.modelData ? entryWrap.modelData.text : "", 80)
                    color: entryWrap.isEnabled
                      ? Commons.Color.popups.text
                      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.42)
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                  }

                  Text {
                    visible: entryWrap.isSub
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: "\u203a"
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                  }
                }

                MouseArea {
                  id: entryMouse
                  anchors.fill: parent
                  enabled: !entryWrap.isSep && entryWrap.isEnabled
                  hoverEnabled: true
                  cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                  onClicked: {
                    if (root.menuLevelSettling) return
                    var e = entryWrap.modelData
                    if (!e) return
                    if (e.hasChildren) {
                      root.enterSubmenu(e, e.text)
                    } else if (typeof e.triggered === "function") {
                      e.triggered()
                      root.close()
                    }
                  }
                }
              }
            }
          }

          Text {
            visible: !root.currentChildren || root.currentChildren.length === 0
            width: entriesCol.width
            padding: Style.space(10)
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: strings.t("tr.emptyMenu")
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.55)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
