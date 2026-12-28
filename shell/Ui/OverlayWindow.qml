import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
  id: root

  property bool shown: false
  property int shownKeyboardFocus: WlrKeyboardFocus.Exclusive

  visible: shown
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: shown ? shownKeyboardFocus : WlrKeyboardFocus.None

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
}
