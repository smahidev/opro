import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DesktopMenuModel.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool menuOpen: false
  property var anchorScreen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
  property real rawClickX: 280
  property real rawClickY: 220
  property int selectedIndex: 0

  readonly property var menuItems: Model.getMenuItems()

  Translations {
    id: deskStrings
    directory: Qt.resolvedUrl("i18n")
  }

  function screenForFocusedMonitor() {
    const mon = Hyprland.focusedMonitor
    const screens = Quickshell.screens
    if (mon && mon.name) {
      for (let i = 0; i < screens.length; i++) {
        if (screens[i] && screens[i].name === mon.name) return screens[i]
      }
    }
    return screens.length > 0 ? screens[0] : null
  }

  function openAt(screenObj, xPos, yPos) {
    anchorScreen = screenObj || screenForFocusedMonitor()
    rawClickX = Number(xPos) || 0
    rawClickY = Number(yPos) || 0
    selectedIndex = 0
    menuOpen = true
    Qt.callLater(function() { menuKeyCatcher.forceActiveFocus() })
  }

  function open(_payload) {
    const scr = screenForFocusedMonitor()
    const sw = scr ? scr.width : 1280
    const sh = scr ? scr.height : 720
    openAt(scr, Math.round((sw - Style.space(276)) / 2), Math.round((sh - Style.space(320)) / 2))
  }

  function close() {
    menuOpen = false
  }

  function toggle() {
    if (menuOpen) close()
    else open("{}")
  }

  function triggerIndex(idx) {
    if (idx < 0 || idx >= menuItems.length) return
    const item = menuItems[idx]
    if (!item || item.type !== "action" || !Array.isArray(item.argv)) return
    close()
    Util.execArgv(item.argv)
  }

  ShellIpc {
    target: "desktop-menu"
    function open(): string { root.open("{}"); return "ok" }
    function close(): string { root.close(); return "ok" }
    function toggle(): string { root.toggle(); return "ok" }
    function ping(): string { return "ok" }
  }

  // Transparent bottom-layer desktop click catcher across every monitor
  Variants {
    model: Quickshell.screens

    PanelWindow {
      required property var modelData
      screen: modelData
      visible: !!modelData && !!modelData.name && modelData.name !== "FALLBACK" && modelData.width > 0 && modelData.height > 0
      color: "transparent"
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "opro-desktop-catcher"
      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: function(mouse) {
          if (mouse.button === Qt.RightButton) {
            root.openAt(modelData, mouse.x, mouse.y)
            mouse.accepted = true
          } else if (root.menuOpen) {
            root.close()
          }
        }
        onDoubleClicked: function(mouse) {
          if (mouse.button === Qt.LeftButton) {
            root.close()
            Util.execArgv(["omarchy-shell", "shell", "summon", "omarchy.image-picker", "{\"source\":\"backgrounds\"}"])
            mouse.accepted = true
          }
        }
      }
    }
  }

  // Frosted Floating Context Menu Overlay
  PanelWindow {
    id: menuWindow
    readonly property bool hasValidScreen: !!root.anchorScreen && !!root.anchorScreen.name && root.anchorScreen.name !== "FALLBACK" && root.anchorScreen.width > 0 && root.anchorScreen.height > 0
    visible: root.menuOpen && hasValidScreen
    screen: root.anchorScreen
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-desktop-menu"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.menuOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Binding {
      target: menuWindow.contentItem
      property: "LayoutMirroring.enabled"
      value: Commons.I18n.rightToLeft
    }
    Binding {
      target: menuWindow.contentItem
      property: "LayoutMirroring.childrenInherit"
      value: true
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onPressed: function(mouse) {
        if (mouse.button === Qt.RightButton) {
          root.openAt(root.anchorScreen, mouse.x, mouse.y)
        } else {
          root.close()
        }
      }
    }

    Item {
      id: menuKeyCatcher
      anchors.fill: parent
      focus: true

      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) {
        if (!root.menuOpen) return
        if (event.key === Qt.Key_Escape) {
          root.close()
          event.accepted = true
        } else if (event.key === Qt.Key_Up) {
          root.selectedIndex = Model.nextActionIndex(root.menuItems, root.selectedIndex, -1)
          event.accepted = true
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
          root.selectedIndex = Model.nextActionIndex(root.menuItems, root.selectedIndex, 1)
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          root.triggerIndex(root.selectedIndex)
          event.accepted = true
        }
      }
    }

    readonly property point placedPos: {
      const sw = menuWindow.width > 1 ? menuWindow.width : 1920
      const sh = menuWindow.height > 1 ? menuWindow.height : 1080
      const p = Model.clampPosition(root.rawClickX, root.rawClickY, menuCard.width, menuCard.height, sw, sh, Style.space(48), Style.space(52), Style.space(14))
      return Qt.point(p.x, p.y)
    }

    Rectangle {
      anchors.centerIn: menuCard
      width: menuCard.width + Style.space(10)
      height: menuCard.height + Style.space(10)
      radius: menuCard.radius + Style.space(4)
      color: Qt.rgba(0, 0, 0, 0.28)
      opacity: menuCard.opacity
      scale: menuCard.scale
    }

    Rectangle {
      id: menuCard
      x: menuWindow.placedPos.x
      y: menuWindow.placedPos.y
      width: Style.space(276)
      height: menuCol.implicitHeight + Style.space(14)
      radius: Style.space(14)
      color: Util.alpha(Commons.Color.popups.background, 0.94)
      border.width: 1
      border.color: Util.alpha(Commons.Color.popups.border, 0.56)

      opacity: root.menuOpen ? 1 : 0
      scale: root.menuOpen ? 1.0 : 0.96

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(root.menuOpen ? 140 : 95); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(root.menuOpen ? 140 : 95); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }

      MouseArea { anchors.fill: parent }

      // Top glass specular highlight
      Rectangle {
        anchors.top: parent.top
        anchors.topMargin: 1
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(Style.space(48), parent.width - Math.round(parent.radius * 2.2))
        height: 1
        color: "#ffffff"
        opacity: 0.22
      }

      Column {
        id: menuCol
        anchors.fill: parent
        anchors.margins: Style.space(7)
        spacing: Style.space(2)

        Repeater {
          model: root.menuItems
          delegate: Item {
            id: menuSlot
            required property var modelData
            required property int index
            readonly property bool isSep: modelData.type === "separator"
            readonly property bool selected: !isSep && index === root.selectedIndex

            width: menuCol.width
            height: isSep ? Style.space(9) : Style.space(32)

            Rectangle {
              visible: menuSlot.isSep
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(8)
              height: 1
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
            }

            Rectangle {
              visible: !menuSlot.isSep
              anchors.fill: parent
              radius: Style.space(9)
              color: {
                if (!menuSlot.selected && !rowMa.containsMouse) return "transparent"
                return menuSlot.modelData.urgent
                  ? Util.alpha(Commons.Color.urgent, 0.20)
                  : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.20)
              }
              border.width: (menuSlot.selected || rowMa.containsMouse) ? 1 : 0
              border.color: menuSlot.modelData.urgent
                ? Util.alpha(Commons.Color.urgent, 0.50)
                : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)

              Item {
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)

                Text {
                  id: rowIcon
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(18)
                  horizontalAlignment: Text.AlignHCenter
                  textFormat: Text.PlainText
                  text: menuSlot.modelData.icon || ""
                  color: menuSlot.modelData.urgent ? Commons.Color.urgent : Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }

                Text {
                  id: rowSc
                  visible: !!(menuSlot.modelData.shortcut && menuSlot.modelData.shortcut.length > 0)
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: menuSlot.modelData.shortcut || ""
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.52)
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 2)
                }

                Text {
                  anchors.left: rowIcon.right
                  anchors.leftMargin: Style.space(9)
                  anchors.right: rowSc.visible ? rowSc.left : parent.right
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: menuSlot.isSep ? "" : deskStrings.t(menuSlot.modelData.labelKey)
                  color: menuSlot.modelData.urgent && (menuSlot.selected || rowMa.containsMouse)
                    ? Commons.Color.urgent
                    : Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: menuSlot.selected
                  elide: Text.ElideRight
                }
              }

              MouseArea {
                id: rowMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.selectedIndex = menuSlot.index
                onClicked: root.triggerIndex(menuSlot.index)
              }
            }
          }
        }
      }
    }
  }
}
