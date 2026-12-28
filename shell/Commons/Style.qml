pragma Singleton

import QtQuick

QtObject {
  id: root

  property bool reduceMotion: false
  property int cornerRadius: 12
  property int normalBorderWidth: 1
  property var easeOut: Easing.OutCubic

  readonly property QtObject bar: QtObject {
    property int size: 36
    property int sizeVertical: 42
    property int height: 36
  }

  readonly property QtObject font: QtObject {
    property string family: "JetBrainsMono Nerd Font"
    property string monoFamily: "JetBrainsMono Nerd Font"
    property int size: 12
  }

  function space(n) {
    return Math.round(Number(n || 0))
  }

  function duration(ms) {
    return reduceMotion ? 0 : Math.max(0, Math.round(Number(ms || 0)))
  }
}
