import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "BarModel.js" as BarModel

Item {
  id: root

  // Host-injected properties matching Opro's bar contract.
  property var barWidgetRegistry: fallbackBarWidgetRegistry
  property var pluginRegistry: null
  property var barConfig: ({})
  property var shell: null
  property var manifest: null

  QtObject {
    id: fallbackBarWidgetRegistry
    property var widgets: ({})
    property int revision: 0
    function metadataFor(id) { return null }
  }

  readonly property bool sessionLocked: !!(root.shell && root.shell.sessionLocked)
  property bool barHidden: false
  property string home: Quickshell.env("HOME")
  property string stateHome: Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")

  readonly property string position: BarModel.normalizePosition(barConfig ? barConfig.position : "top")
  readonly property bool vertical: position === "left" || position === "right"
  readonly property string presetStyle: BarModel.normalizeStyle(barConfig ? barConfig.style : "hybrid")
  readonly property bool isMacos: presetStyle === "macos"
  readonly property bool isWindows: presetStyle === "windows"
  readonly property bool isHybrid: presetStyle === "hybrid"
  readonly property string backgroundMode: BarModel.normalizeBackground(barConfig ? barConfig.background : "glassy")
  readonly property bool transparent: backgroundMode === "none"
  readonly property bool glassy: backgroundMode === "glassy"
  readonly property bool floatingStyle: isHybrid && !!(barConfig ? (barConfig.floating !== false) : true)

  readonly property int barSize: vertical
    ? Math.max(Style.bar.sizeVertical, Style.space(36))
    : (isWindows ? Style.space(44) : (isMacos ? Style.space(30) : Style.space(36)))
  readonly property int outerMargin: floatingStyle && !barHidden ? Style.space(8) : 0
  readonly property int pillRadius: floatingStyle ? Style.space(14) : 0

  readonly property var layoutConfig: BarModel.normalizeLayout(barConfig ? barConfig.layout : null)
  property var screenBarSizes: ({})

  property string fontFamily: Style.font.family
  property color themeForeground: Commons.Color.bar.text
  property color foreground: themeForeground
  property color barForeground: themeForeground
  property color background: Commons.Color.bar.background
  property color urgent: Commons.Color.bar.active
  property bool foregroundAnimationEnabled: true
  property bool traySectionDragActive: false
  property bool traySectionPopoutOpen: false

  property var activePopout: null
  property var popoutKeyboardOwner: null
  property var clickTargets: []
  property var popoutCard: null
  property var widgetRegistryInstances: []

  // Shared tooltip state rendered in a small popup above the hovered widget.
  property var tooltipTarget: null
  property string tooltipText: ""
  property string tooltipShortcut: ""
  property var tooltipKeys: []

  onActivePopoutChanged: {
    if (activePopout) hideTooltip(null)
  }

  function barSizeFor(screenName) {
    return root.barSize + root.outerMargin
  }

  function drawn() {
    return panels.instances.length > 0 && widgetRegistryInstances.length > 0
  }

  function registerClickTarget(target) {
    if (!target || clickTargets.indexOf(target) !== -1) return
    var next = clickTargets.slice()
    next.push(target)
    clickTargets = next
  }

  function unregisterClickTarget(target) {
    var idx = clickTargets.indexOf(target)
    if (idx === -1) return
    var next = clickTargets.slice()
    next.splice(idx, 1)
    clickTargets = next
  }

  function requestPopout(owner) {
    if (activePopout === owner) return
    if (activePopout) {
      if ("closeForPopoutSwitch" in activePopout) activePopout.closeForPopoutSwitch()
      else if ("close" in activePopout) activePopout.close()
    }
    activePopout = owner
  }

  function releasePopout(owner) {
    if (popoutKeyboardOwner === owner) popoutKeyboardOwner = null
    if (activePopout === owner) activePopout = null
  }

  function setPopoutKeyboard(owner, active) {
    if (active) popoutKeyboardOwner = owner
    else if (popoutKeyboardOwner === owner) popoutKeyboardOwner = null
  }

  function notePopoutCard(card) {
    popoutCard = card || null
  }

  function popoutCardFor(owner) {
    return popoutCard
  }

  function switchPanelFrom(owner, direction) {
    return false
  }

  function targetBelongsToWindow(target, win) {
    if (!target || !win) return false
    var w = target.QsWindow ? target.QsWindow.window : null
    return w === win
  }

  function moduleWidgets(id) {
    var wanted = BarModel.canonicalWidgetId(id)
    var out = []
    for (var i = 0; i < widgetRegistryInstances.length; i++) {
      var rec = widgetRegistryInstances[i]
      if (rec && rec.moduleName === wanted && rec.item) out.push(rec.item)
    }
    return out
  }

  function registerWidgetInstance(moduleName, item) {
    if (!item) return
    var next = widgetRegistryInstances.slice()
    next.push({ moduleName: moduleName, item: item })
    widgetRegistryInstances = next
  }

  function unregisterWidgetInstance(item) {
    var next = []
    for (var i = 0; i < widgetRegistryInstances.length; i++) {
      if (widgetRegistryInstances[i] && widgetRegistryInstances[i].item !== item) {
        next.push(widgetRegistryInstances[i])
      }
    }
    widgetRegistryInstances = next
  }

  function showTooltip(target, text, shortcut) {
    var spec = BarModel.parseTooltipSpec(text, shortcut)
    if (!target || !spec.label) {
      hideTooltip(target)
      return
    }
    tooltipTarget = target
    tooltipText = spec.label
    tooltipShortcut = spec.shortcut
    tooltipKeys = spec.keys
    tooltipShowTimer.restart()
  }

  function hideTooltip(target) {
    if (target && tooltipTarget && target !== tooltipTarget) return
    tooltipShowTimer.stop()
    tooltipTarget = null
    tooltipText = ""
    tooltipShortcut = ""
    tooltipKeys = []
  }

  function run(command) {
    var cmd = String(command || "").trim()
    if (!cmd) return
    Util.execDetached(cmd)
  }

  function resolvedComponent(entry) {
    var id = BarModel.canonicalWidgetId(BarModel.entryId(entry))
    if (!id || !barWidgetRegistry || !barWidgetRegistry.widgets) return null
    var rec = barWidgetRegistry.widgets[id]
    return rec && rec.component ? rec.component : null
  }

  function resolvedMetadata(entry) {
    var id = BarModel.canonicalWidgetId(BarModel.entryId(entry))
    if (!id || !barWidgetRegistry || typeof barWidgetRegistry.metadataFor !== "function") return null
    return barWidgetRegistry.metadataFor(id)
  }

  function isFirstPartyWidget(entry) {
    var meta = resolvedMetadata(entry)
    return !!(meta && meta.firstParty === true)
  }

  Timer {
    id: tooltipShowTimer
    interval: 260
  }

  // Watch Opro's bar visibility toggle file.
  FileView {
    id: barOffWatcher
    path: (Quickshell.env("OPRO_STATE_DIR") || (root.stateHome + "/opro")) + "/toggles/bar-off"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.barHidden = true
    onLoadFailed: root.barHidden = false
  }

  component WidgetSlot: Item {
    id: slot
    required property var entry
    required property string fixedEdge
    required property bool inTraySection
    property real maxSlotWidth: -1

    readonly property string moduleName: BarModel.canonicalWidgetId(BarModel.entryId(entry))
    readonly property var moduleSettings: BarModel.entrySettings(entry)
    readonly property var widgetComponent: {
      var rev = root.barWidgetRegistry ? root.barWidgetRegistry.revision : 0
      var _ = root.barWidgetRegistry ? root.barWidgetRegistry.widgets : null
      return root.resolvedComponent(entry)
    }
    readonly property var activeItem: loader.item
    readonly property bool itemShown: !!activeItem && activeItem.visible

    // Never bind slot.visible to activeItem.visible — in Qt Quick a child's
    // .visible inherits its parent's, creating a permanently-hidden cycle.
    // Collapse hidden slots via dimensions + clipping instead.
    implicitWidth: itemShown ? (root.vertical ? root.barSize : activeItem.implicitWidth) : 0
    implicitHeight: itemShown ? (root.vertical ? activeItem.implicitHeight : root.barSize) : 0
    width: implicitWidth
    height: implicitHeight
    clip: !itemShown

    Loader {
      id: loader
      active: slot.widgetComponent !== null
      sourceComponent: slot.widgetComponent
      width: slot.activeItem ? (root.vertical ? root.barSize : slot.activeItem.implicitWidth) : 0
      height: slot.activeItem ? (root.vertical ? slot.activeItem.implicitHeight : root.barSize) : 0
      anchors.centerIn: parent
      onLoaded: {
        slot.inject()
        Qt.callLater(slot.inject)
        if (loader.item) root.registerWidgetInstance(slot.moduleName, loader.item)
      }
      onItemChanged: {
        if (item) slot.inject()
      }
      Component.onDestruction: {
        if (loader.item) root.unregisterWidgetInstance(loader.item)
      }
    }

    onModuleSettingsChanged: inject()
    onFixedEdgeChanged: inject()
    onInTraySectionChanged: inject()
    onMaxSlotWidthChanged: inject()

    function inject() {
      var target = loader.item
      if (!target) return
      if ("fixedEdge" in target) target.fixedEdge = slot.fixedEdge
      if ("inTraySection" in target) target.inTraySection = slot.inTraySection
      if ("bar" in target) target.bar = root
      if ("moduleName" in target) target.moduleName = slot.moduleName
      if ("settings" in target) target.settings = slot.moduleSettings
      if ("maxSlotWidth" in target) target.maxSlotWidth = slot.maxSlotWidth
    }
  }

  component SectionRow: Loader {
    id: sectionLoader
    required property var entries
    required property string sectionEdge
    property bool usePillBg: false
    property real spacingPx: Style.space(4)
    property real maxSectionWidth: -1

    readonly property bool hasEntries: !!entries && entries.length > 0
    visible: hasEntries
    clip: maxSectionWidth > 0
    width: item ? (maxSectionWidth > 0 ? Math.min(item.implicitWidth, maxSectionWidth) : item.implicitWidth) : 0
    height: item ? item.implicitHeight : 0

    sourceComponent: root.vertical ? verticalSection : horizontalSection

    Component {
      id: horizontalSection
      Row {
        id: hRow
        spacing: 0
        Repeater {
          id: hRep
          model: sectionLoader.entries
          delegate: Item {
            id: slotWrap
            required property var modelData
            required property int index
            readonly property bool shown: innerSlot.itemShown
            readonly property real gapBefore: {
              var _count = hRep.count
              if (!shown) return 0
              for (var i = 0; i < index; i++) {
                var prev = hRep.itemAt(i)
                if (prev && prev.shown) return sectionLoader.spacingPx
              }
              return 0
            }
            implicitWidth: shown ? (gapBefore + innerSlot.implicitWidth) : 0
            implicitHeight: innerSlot.implicitHeight
            width: implicitWidth
            height: implicitHeight

            WidgetSlot {
              id: innerSlot
              x: slotWrap.gapBefore
              entry: slotWrap.modelData
              fixedEdge: BarModel.slotEdge(sectionLoader.entries.length, slotWrap.index, sectionLoader.sectionEdge, "end", "start")
              inTraySection: false
              maxSlotWidth: {
                var _count = hRep.count
                if (sectionLoader.maxSectionWidth <= 0) return -1
                var used = slotWrap.gapBefore
                for (var i = 0; i < slotWrap.index; i++) {
                  var prev = hRep.itemAt(i)
                  if (prev && prev.shown) used += prev.implicitWidth
                }
                return Math.max(0, Math.floor(sectionLoader.maxSectionWidth - used))
              }
            }
          }
        }
      }
    }

    Component {
      id: verticalSection
      Column {
        id: vCol
        spacing: 0
        Repeater {
          id: vRep
          model: sectionLoader.entries
          delegate: Item {
            id: vSlotWrap
            required property var modelData
            required property int index
            readonly property bool shown: vInnerSlot.itemShown
            readonly property real gapBefore: {
              var _count = vRep.count
              if (!shown) return 0
              for (var i = 0; i < index; i++) {
                var prev = vRep.itemAt(i)
                if (prev && prev.shown) return sectionLoader.spacingPx
              }
              return 0
            }
            implicitWidth: vInnerSlot.implicitWidth
            implicitHeight: shown ? (gapBefore + vInnerSlot.implicitHeight) : 0
            width: implicitWidth
            height: implicitHeight

            WidgetSlot {
              id: vInnerSlot
              y: vSlotWrap.gapBefore
              entry: vSlotWrap.modelData
              fixedEdge: BarModel.slotEdge(sectionLoader.entries.length, vSlotWrap.index, sectionLoader.sectionEdge, "end", "start")
              inTraySection: false
            }
          }
        }
      }
    }
  }

  Variants {
    id: panels
    model: Quickshell.screens

    delegate: Component {
      PanelWindow {
        id: barWindow
        required property var modelData
        screen: modelData
      visible: !root.sessionLocked

      anchors {
        top: root.position === "top" || root.vertical
        bottom: root.position === "bottom" || root.vertical
        left: root.position === "left" || !root.vertical
        right: root.position === "right" || !root.vertical
      }

      implicitWidth: root.vertical ? root.barSize + root.outerMargin * 2 : 0
      implicitHeight: root.vertical ? 0 : root.barSize + root.outerMargin * 2
      exclusiveZone: root.barHidden ? 0 : root.barSize + root.outerMargin
      color: "transparent"

      WlrLayershell.namespace: "opro-bar"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: root.popoutKeyboardOwner ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

      Item {
        id: barFrame
        anchors.fill: parent
        anchors.topMargin: root.position === "top" ? root.outerMargin : (root.vertical ? root.outerMargin : 0)
        anchors.bottomMargin: root.position === "bottom" ? root.outerMargin : (root.vertical ? root.outerMargin : 0)
        anchors.leftMargin: root.position === "left" ? root.outerMargin : (!root.vertical ? root.outerMargin : 0)
        anchors.rightMargin: root.position === "right" ? root.outerMargin : (!root.vertical ? root.outerMargin : 0)
        opacity: root.barHidden ? 0 : 1
        visible: opacity > 0

        Behavior on opacity {
          NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic }
        }

        TapHandler {
          id: barClickAway
          acceptedButtons: Qt.AllButtons
          gesturePolicy: TapHandler.ReleaseWithinBounds
          property var popoutAtPress: null
          onPressedChanged: {
            if (pressed) popoutAtPress = root.activePopout
          }
          onTapped: function(eventPoint, button) {
            var owner = barClickAway.popoutAtPress
            barClickAway.popoutAtPress = null
            if (!owner) return
            if (root.activePopout !== owner) return
            if ("closeForPopoutSwitch" in owner) owner.closeForPopoutSwitch()
            else if ("close" in owner) owner.close()
            else root.releasePopout(owner)
          }
        }

        // Main bar surface with subtle glass tint and crisp 1px hairline border.
        Rectangle {
          id: barSurface
          anchors.fill: parent
          radius: root.pillRadius
          color: {
            if (root.transparent) return "transparent"
            if (root.glassy) return Qt.rgba(Commons.Color.bar.background.r, Commons.Color.bar.background.g, Commons.Color.bar.background.b, Math.min(Commons.Color.bar.background.a, 0.78))
            return Commons.Color.bar.background
          }
          border.width: root.transparent ? 0 : (root.floatingStyle ? 1 : 0)
          border.color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, root.glassy ? 0.20 : 0.12)

          Behavior on color {
            ColorAnimation { duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
          }

          // Edge-to-edge hairline divider for macOS (bottom) and Windows 11 (top)
          Rectangle {
            visible: !root.transparent && !root.floatingStyle && !root.vertical
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: root.position === "bottom" ? parent.top : undefined
            anchors.bottom: root.position === "top" ? parent.bottom : undefined
            height: 1
            color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, root.isWindows ? 0.18 : 0.14)
          }

          // Subtle top-edge inner glass sheen for floating Hybrid island bar.
          Rectangle {
            visible: root.glassy && root.floatingStyle && !root.transparent
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: root.pillRadius > 0 ? root.pillRadius : 1
            anchors.rightMargin: root.pillRadius > 0 ? root.pillRadius : 1
            height: 1
            color: Qt.rgba(1, 1, 1, 0.14)
          }

          // Mount only the active orientation so widgets (and IPC handlers) never double-instantiate.
          Loader {
            anchors.fill: parent
            sourceComponent: root.vertical ? verticalBarLayout : horizontalBarLayout
          }

          Component {
            id: horizontalBarLayout
            Item {
              id: barLayout
              anchors.fill: parent
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(8)

              readonly property real sideBudget: Math.max(Style.space(80), Math.floor((barLayout.width - centerIsland.width) / 2 - Style.space(12)))

              SectionRow {
                id: leftRow
                z: 1
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                entries: BarModel.sectionEntries(root.layoutConfig, "left")
                sectionEdge: "start"
                spacingPx: Style.space(6)
                maxSectionWidth: barLayout.sideBudget
              }

              // Center group with subtle Dynamic Island pill framing in Hybrid mode.
              Rectangle {
                id: centerIsland
                z: 2
                anchors.centerIn: parent
                width: centerGroup.implicitWidth + (root.isHybrid ? Style.space(4) : 0)
                height: root.isHybrid ? Math.max(Style.space(26), root.barSize - Style.space(8)) : root.barSize
                radius: height / 2
                color: root.isHybrid
                  ? Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.08)
                  : "transparent"
                border.width: root.isHybrid ? 1 : 0
                border.color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.14)

                Behavior on width {
                  NumberAnimation { duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
                }

                // Subtle top inner sheen on Dynamic Island capsule
                Rectangle {
                  visible: root.isHybrid && root.glassy && !root.transparent
                  anchors.top: parent.top
                  anchors.topMargin: 1
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: Math.max(Style.space(24), parent.width - Math.round(parent.radius * 2))
                  height: 1
                  color: Qt.rgba(1, 1, 1, 0.14)
                }

                Row {
                  id: centerGroup
                  anchors.centerIn: parent
                  spacing: 0

                  SectionRow {
                    id: centerBeginSec
                    anchors.verticalCenter: parent.verticalCenter
                    entries: BarModel.sectionEntries(root.layoutConfig, "centerBegin")
                    sectionEdge: "end"
                    spacingPx: Style.space(4)
                  }

                  Item {
                    width: (centerBeginSec.width > 0 && centerSec.width > 0) ? Style.space(6) : 0
                    height: 1
                  }

                  SectionRow {
                    id: centerSec
                    anchors.verticalCenter: parent.verticalCenter
                    entries: BarModel.sectionEntries(root.layoutConfig, "center")
                    sectionEdge: "center"
                    spacingPx: Style.space(4)
                  }

                  Item {
                    width: ((centerBeginSec.width > 0 || centerSec.width > 0) && centerEndSec.width > 0) ? Style.space(6) : 0
                    height: 1
                  }

                  SectionRow {
                    id: centerEndSec
                    anchors.verticalCenter: parent.verticalCenter
                    entries: BarModel.sectionEntries(root.layoutConfig, "centerEnd")
                    sectionEdge: "start"
                    spacingPx: Style.space(4)
                  }
                }
              }

              SectionRow {
                id: rightRow
                z: 1
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                entries: BarModel.sectionEntries(root.layoutConfig, "right")
                sectionEdge: "end"
                spacingPx: Style.space(4)
              }
            }
          }

          Component {
            id: verticalBarLayout
            Item {
              anchors.fill: parent
              anchors.topMargin: Style.space(8)
              anchors.bottomMargin: Style.space(8)

              SectionRow {
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                entries: BarModel.sectionEntries(root.layoutConfig, "left")
                sectionEdge: "start"
                spacingPx: Style.space(4)
              }

              Column {
                anchors.centerIn: parent
                spacing: 0

                SectionRow {
                  id: centerBeginV
                  anchors.horizontalCenter: parent.horizontalCenter
                  entries: BarModel.sectionEntries(root.layoutConfig, "centerBegin")
                  sectionEdge: "end"
                  spacingPx: Style.space(4)
                }

                Item {
                  width: 1
                  height: (centerBeginV.height > 0 && centerV.height > 0) ? Style.space(6) : 0
                }

                SectionRow {
                  id: centerV
                  anchors.horizontalCenter: parent.horizontalCenter
                  entries: BarModel.sectionEntries(root.layoutConfig, "center")
                  sectionEdge: "center"
                  spacingPx: Style.space(4)
                }

                Item {
                  width: 1
                  height: ((centerBeginV.height > 0 || centerV.height > 0) && centerEndV.height > 0) ? Style.space(6) : 0
                }

                SectionRow {
                  id: centerEndV
                  anchors.horizontalCenter: parent.horizontalCenter
                  entries: BarModel.sectionEntries(root.layoutConfig, "centerEnd")
                  sectionEdge: "start"
                  spacingPx: Style.space(4)
                }
              }

              SectionRow {
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                entries: BarModel.sectionEntries(root.layoutConfig, "right")
                sectionEdge: "end"
                spacingPx: Style.space(4)
              }
            }
          }
        }
      }
    }
  }
  }

  // Shared shortcut-aware frosted hover tooltip popup.
  TextMetrics {
    id: tipTextMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    font.weight: Font.Medium
    text: root.tooltipText
  }

  PopupWindow {
    id: tooltipPopup
    visible: root.tooltipText !== "" && root.tooltipTarget !== null && !tooltipShowTimer.running
    color: "transparent"
    implicitWidth: Math.min(Style.space(420), tooltipRow.implicitWidth + Style.space(20))
    implicitHeight: Math.max(Style.space(28), tooltipRow.implicitHeight + Style.space(12))

    anchor {
      window: root.tooltipTarget && root.tooltipTarget.QsWindow ? root.tooltipTarget.QsWindow.window : null
      adjustment: PopupAdjustment.Slide
      edges: Edges.Top | Edges.Left
      gravity: Edges.Bottom | Edges.Right
      rect.width: 1
      rect.height: 1
      onAnchoring: {
        if (!root.tooltipTarget) return
        var win = root.tooltipTarget.QsWindow ? root.tooltipTarget.QsWindow.window : null
        if (!win) return
        var lx = 0
        var ly = 0
        if (root.vertical) {
          lx = root.position === "right"
            ? (-tooltipPopup.implicitWidth - Style.space(6))
            : (root.tooltipTarget.width + Style.space(6))
          ly = root.tooltipTarget.height / 2 - tooltipPopup.implicitHeight / 2
        } else {
          lx = root.tooltipTarget.width / 2 - tooltipPopup.implicitWidth / 2
          ly = root.position === "bottom"
            ? (-tooltipPopup.implicitHeight - Style.space(6))
            : (root.tooltipTarget.height + Style.space(6))
        }
        var pt = win.contentItem.mapFromItem(root.tooltipTarget, lx, ly)
        if (root.vertical) {
          tooltipPopup.anchor.rect.x = Math.round(pt.x)
          tooltipPopup.anchor.rect.y = Math.round(Math.max(Style.space(6), Math.min(pt.y, win.height - tooltipPopup.implicitHeight - Style.space(6))))
        } else {
          tooltipPopup.anchor.rect.x = Math.round(Math.max(Style.space(6), Math.min(pt.x, win.width - tooltipPopup.implicitWidth - Style.space(6))))
          tooltipPopup.anchor.rect.y = Math.round(pt.y)
        }
      }
    }

    Rectangle {
      anchors.fill: parent
      radius: Math.max(Style.space(7), Math.min(Style.cornerRadius, Style.space(10)))
      color: Commons.Color.tooltip.background
      border.width: 1
      border.color: Commons.Color.tooltip.border
      opacity: tooltipPopup.visible ? 1 : 0
      scale: tooltipPopup.visible ? 1.0 : 0.96

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(130); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }

      // Top inner frosted sheen
      Rectangle {
        anchors.top: parent.top
        anchors.topMargin: 1
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(Style.space(20), parent.width - Math.round(parent.radius * 2))
        height: 1
        color: "#ffffff"
        opacity: 0.16
      }

      Row {
        id: tooltipRow
        anchors.centerIn: parent
        spacing: Style.space(8)

        Text {
          id: tooltipLabel
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(Math.ceil(tipTextMetrics.advanceWidth) + 2, Style.space(260))
          textFormat: Text.PlainText
          text: root.tooltipText
          color: Commons.Color.tooltip.text
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.weight: Font.Medium
          elide: Text.ElideRight
          maximumLineCount: 1
        }

        Rectangle {
          visible: root.tooltipKeys.length > 0
          anchors.verticalCenter: parent.verticalCenter
          width: 1
          height: Style.space(12)
          color: Qt.rgba(Commons.Color.tooltip.text.r, Commons.Color.tooltip.text.g, Commons.Color.tooltip.text.b, 0.22)
        }

        Row {
          visible: root.tooltipKeys.length > 0
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(3)

          Repeater {
            model: root.tooltipKeys

            delegate: Row {
              required property string modelData
              required property int index
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(3)

              Text {
                visible: index > 0
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "+"
                color: Qt.rgba(Commons.Color.tooltip.text.r, Commons.Color.tooltip.text.g, Commons.Color.tooltip.text.b, 0.48)
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
              }

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: Style.space(18)
                width: Math.max(Style.space(18), kbdTxt.implicitWidth + Style.space(10))
                radius: Style.space(5)
                color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
                border.width: 1
                border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)

                Text {
                  id: kbdTxt
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData
                  color: Commons.Color.tooltip.text
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  font.bold: true
                }
              }
            }
          }
        }
      }
    }
  }
}
