pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
  id: root

  property bool reduceMotion: false
  property int cornerRadius: 12
  property int gapsOut: 5
  property int normalBorderWidth: 1
  property int fontBaseSize: 12
  property real spacingScale: 1.0
  readonly property real fontScale: Math.max(1 / 12, fontBaseSize / 12)
  readonly property real effectiveSpacingScale: spacingScale * fontScale
  readonly property string shellSettingsPath: {
    var configured = Quickshell.env("OPRO_CONFIG_DIR")
    if (configured && configured.length > 0) return configured + "/opro-shell-settings.toml"
    var xdg = Quickshell.env("XDG_CONFIG_HOME") || ((Quickshell.env("HOME") || "") + "/.config")
    return xdg + "/opro/opro-shell-settings.toml"
  }

  function loadShellSettings(text) {
    var match = String(text || "").match(/^\s*base-size\s*=\s*(\d+)/m)
    if (match) {
      var size = Number(match[1])
      if (isFinite(size)) root.fontBaseSize = Math.max(9, Math.min(20, Math.round(size)))
    }
  }

  property FileView _shellSettingsWatcher: FileView {
    path: root.shellSettingsPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadShellSettings(text())
    onLoadFailed: root.fontBaseSize = 12
    onFileChanged: reload()
  }

  readonly property var easeOut: [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]

  function spaceReal(px) {
    var n = Number(px)
    if (!isFinite(n) || n <= 0) return 0
    return n * effectiveSpacingScale
  }

  function space(px) {
    var n = spaceReal(px)
    if (n <= 0) return 0
    return Math.max(1, Math.round(n))
  }

  function fontPx(mult) {
    return Math.max(1, Math.round(fontBaseSize * mult))
  }

  function duration(ms) {
    return reduceMotion ? 0 : Math.max(0, Math.round(Number(ms || 0)))
  }

  readonly property QtObject spacing: QtObject {
    readonly property real scale: root.effectiveSpacingScale
    readonly property int hairline: root.space(1)
    readonly property int xxs: root.space(2)
    readonly property int xs: root.space(3)
    readonly property int sm: root.space(4)
    readonly property int md: root.space(6)
    readonly property int lg: root.space(8)
    readonly property int xl: root.space(10)
    readonly property int xxl: root.space(12)
    readonly property int xxxl: root.space(14)
    readonly property int huge: root.space(18)

    readonly property int controlGap: root.space(8)
    readonly property int controlPaddingX: root.space(10)
    readonly property int controlPaddingY: root.space(6)
    readonly property int inputPaddingY: root.space(7)
    readonly property int controlHeight: root.space(28)
    readonly property int popupRowHeight: root.space(28)
    readonly property int rowGap: root.space(8)
    readonly property int rowPaddingX: root.space(12)
    readonly property int labelGap: root.space(4)
    readonly property int panelGap: root.space(14)
    readonly property int panelPadding: root.space(18)
    readonly property int popupPadding: root.space(14)
  }

  readonly property QtObject bar: QtObject {
    property int size: 36
    property int sizeHorizontal: 26
    property int sizeVertical: 28
    property int height: 36
    readonly property int iconSlot: root.space(27)
    readonly property int iconCanvas: root.space(16)
    readonly property int iconFont: root.space(13)
    readonly property int iconSize: root.space(12)
    readonly property int statusSlot: root.space(21)
  }

  readonly property QtObject font: QtObject {
    property string family: "JetBrainsMono Nerd Font"
    property string monoFamily: "JetBrainsMono Nerd Font"
    readonly property string resolvedFamily: family
    readonly property string menuFamily: {
      var override = Quickshell.env("OPRO_MENU_FONT")
      return (override && override.length > 0) ? override : family
    }
    readonly property int baseSize: root.fontBaseSize
    property int size: 12

    readonly property int caption:      root.fontPx(0.833)   // 10
    readonly property int bodySmall:    root.fontPx(0.917)   // 11
    readonly property int body:         root.fontPx(1.0)     // 12
    readonly property int subtitle:     root.fontPx(1.083)   // 13
    readonly property int title:        root.fontPx(1.167)   // 14
    readonly property int heading:      root.fontPx(1.333)   // 16
    readonly property int display:      root.fontPx(2.0)     // 24
    readonly property int displayLarge: root.fontPx(2.333)   // 28

    readonly property int iconSmall:    bodySmall
    readonly property int icon:         title
    readonly property int iconLarge:    root.fontPx(1.5)     // 18
  }
}
