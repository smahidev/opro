import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Notifications
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "NotificationsModel.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool doNotDisturb: false
  property int nextSerial: 1
  property var liveToasts: []
  property var historyItems: []
  property var refs: ({})
  property var expiryMap: ({})

  readonly property string stateBaseDir: {
    var envDir = Quickshell.env("OPRO_STATE_DIR")
    if (envDir && envDir.length > 0) return envDir
    var st = Quickshell.env("XDG_STATE_HOME")
    var cfg = Quickshell.env("OPRO_CONFIG_DIR") || ""
    var modeDir = cfg.endsWith("/omarchy") ? "/omarchy" : "/opro"
    if (st && st.length > 0) return st + modeDir
    return (Quickshell.env("HOME") || "") + "/.local/state" + modeDir
  }
  readonly property string notifDir: stateBaseDir + "/notifications"
  readonly property string barPosition: (shell && shell.bar && shell.bar.position) ? String(shell.bar.position) : "top"
  readonly property bool barAtBottom: barPosition === "bottom"

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function atomicWrite(fileName, jsonText) {
    var path = root.notifDir + "/" + fileName
    var tmp = root.notifDir + "/." + fileName + ".tmp"
    writeProc.command = [
      "bash", "-c",
      "mkdir -p \"$1\" && printf '%s\\n' \"$2\" > \"$3\" && mv -f \"$3\" \"$4\"",
      "bash", root.notifDir, jsonText, tmp, path
    ]
    writeProc.running = false
    writeProc.running = true
  }

  function persistState() {
    var liveJson = JSON.stringify(root.liveToasts.map(function(t) {
      return {
        key: t.key, originalId: t.originalId, app: t.app,
        summary: t.summary, body: t.body, glyph: t.glyph,
        urgency: t.urgency, ts: t.ts
      }
    }))
    var histJson = JSON.stringify(root.historyItems)
    var quietJson = JSON.stringify({ doNotDisturb: root.doNotDisturb, dnd: root.doNotDisturb })
    persistProc.command = [
      "bash", "-c",
      "mkdir -p \"$1\" && " +
      "printf '%s\\n' \"$2\" > \"$1/.live.json.tmp\" && mv -f \"$1/.live.json.tmp\" \"$1/live.json\" && " +
      "printf '%s\\n' \"$3\" > \"$1/.history.json.tmp\" && mv -f \"$1/.history.json.tmp\" \"$1/history.json\" && " +
      "printf '%s\\n' \"$4\" > \"$1/.quiet.json.tmp\" && mv -f \"$1/.quiet.json.tmp\" \"$1/quiet.json\"",
      "bash", root.notifDir, liveJson, histJson, quietJson
    ]
    persistProc.running = false
    persistProc.running = true
  }

  Process { id: writeProc }
  Process { id: persistProc }

  FileView {
    id: quietFile
    path: root.notifDir + "/quiet.json"
    printErrors: false
    onLoaded: {
      try {
        var q = JSON.parse(String(text() || "{}"))
        if (q && typeof q.doNotDisturb === "boolean") root.doNotDisturb = q.doNotDisturb
        else if (q && typeof q.dnd === "boolean") root.doNotDisturb = q.dnd
      } catch (e) {}
    }
  }

  FileView {
    id: histFile
    path: root.notifDir + "/history.json"
    printErrors: false
    onLoaded: {
      try {
        var parsed = JSON.parse(String(text() || "[]"))
        if (Array.isArray(parsed)) root.historyItems = Model.trimHistory(parsed, 50)
      } catch (e) {}
    }
  }

  function extractActions(n) {
    var out = []
    if (!n || !n.actions) return out
    var cap = Math.min(n.actions.length, 4)
    for (var i = 0; i < cap; i++) {
      var a = n.actions[i]
      var id = String((a && a.identifier) || "")
      if (!id || id === "default") continue
      out.push({
        identifier: id,
        label: Model.sanitizeText((a && a.text) || id, 32)
      })
    }
    return out
  }

  function keyForOriginalId(origId) {
    if (!origId) return ""
    for (var i = 0; i < root.liveToasts.length; i++) {
      if (root.liveToasts[i].originalId === origId) return root.liveToasts[i].key
    }
    return ""
  }

  function handleNotification(notification) {
    if (!notification) return
    var existingKey = keyForOriginalId(notification.id || 0)
    var key = existingKey || ("opro-n-" + (root.nextSerial++))
    notification.tracked = true

    var rec = Model.buildRecord({
      id: notification.id || 0,
      appName: notification.appName || strings.t("nt.system"),
      summary: notification.summary || "",
      body: notification.body || "",
      urgency: notification.urgency
    }, key, Date.now())

    var dur = Model.timeoutMsFor(rec.urgency, notification.expireTimeout)
    rec.actions = extractActions(notification)
    rec.timeoutMs = dur
    rec.hovered = false
    rec.expiresAt = dur > 0 ? (Date.now() + dur) : 0

    var nextRefs = Object.assign({}, root.refs)
    nextRefs[key] = notification
    root.refs = nextRefs

    // Watch sender-side close
    try {
      notification.closed.connect(function() {
        root.removeToast(key, false)
      })
    } catch (e) {}

    // Always append to history so Drawer sees it even under DND
    var nextHist = [ {
      key: rec.key, originalId: rec.originalId, app: rec.app,
      summary: rec.summary, body: rec.body, glyph: rec.glyph,
      urgency: rec.urgency, ts: rec.ts
    } ].concat(root.historyItems.filter(function(h) { return h && h.key !== key }))
    root.historyItems = Model.trimHistory(nextHist, 50)

    if (!root.doNotDisturb) {
      var filtered = root.liveToasts.filter(function(t) { return t.key !== key })
      filtered.unshift(rec)
      if (filtered.length > 5) filtered = filtered.slice(0, 5)
      root.liveToasts = filtered
    }
    persistState()
  }

  function removeToast(key, closeSender) {
    var next = root.liveToasts.filter(function(t) { return t.key !== key })
    if (next.length !== root.liveToasts.length) root.liveToasts = next
    var ref = root.refs[key]
    if (ref) {
      var nextRefs = Object.assign({}, root.refs)
      delete nextRefs[key]
      root.refs = nextRefs
      if (closeSender && typeof ref.dismiss === "function") {
        try { ref.dismiss() } catch (e) {}
      }
    }
    persistState()
  }

  function setHovered(key, hovered) {
    var next = root.liveToasts.slice()
    var changed = false
    for (var i = 0; i < next.length; i++) {
      if (next[i].key === key && next[i].hovered !== hovered) {
        var copy = Object.assign({}, next[i])
        copy.hovered = hovered
        if (!hovered && copy.timeoutMs > 0) copy.expiresAt = Date.now() + copy.timeoutMs
        next[i] = copy
        changed = true
      }
    }
    if (changed) root.liveToasts = next
  }

  function invokeAction(key, actionId) {
    var ref = root.refs[key]
    if (ref && ref.actions) {
      for (var i = 0; i < ref.actions.length; i++) {
        if (String(ref.actions[i].identifier) === String(actionId)) {
          try { ref.actions[i].invoke() } catch (e) {}
          break
        }
      }
    }
    removeToast(key, true)
  }

  function dismissAll() {
    var refsCopy = root.refs
    root.liveToasts = []
    root.historyItems = []
    root.refs = ({})
    for (var k in refsCopy) {
      if (refsCopy[k] && typeof refsCopy[k].dismiss === "function") {
        try { refsCopy[k].dismiss() } catch (e) {}
      }
    }
    persistState()
  }

  function dismissOne() {
    if (root.liveToasts.length > 0) {
      removeToast(root.liveToasts[0].key, true)
    }
  }

  function actTop() {
    if (root.liveToasts.length === 0) return
    var top = root.liveToasts[0]
    var ref = root.refs[top.key]
    if (ref && ref.actions) {
      for (var i = 0; i < ref.actions.length; i++) {
        if (String(ref.actions[i].identifier) === "default") {
          try { ref.actions[i].invoke() } catch (e) {}
          removeToast(top.key, true)
          return
        }
      }
    }
    removeToast(top.key, true)
  }

  function setDnd(on) {
    var next = !!on
    if (root.doNotDisturb === next) return
    root.doNotDisturb = next
    if (next) root.liveToasts = []
    persistState()
  }

  // Expiry timer runs strictly only while non-sticky toasts are visible.
  Timer {
    id: expiryTimer
    interval: 400
    repeat: true
    running: root.liveToasts.length > 0
    onTriggered: {
      var now = Date.now()
      var expiredKeys = []
      for (var i = 0; i < root.liveToasts.length; i++) {
        var t = root.liveToasts[i]
        if (!t.hovered && t.expiresAt > 0 && now >= t.expiresAt) {
          expiredKeys.push(t.key)
        }
      }
      for (var j = 0; j < expiredKeys.length; j++) {
        root.removeToast(expiredKeys[j], false)
      }
    }
  }

  NotificationServer {
    id: server
    keepOnReload: false
    imageSupported: true
    actionsSupported: true
    bodyMarkupSupported: true
    bodyHyperlinksSupported: false
    persistenceSupported: true
    onNotification: function(notification) { root.handleNotification(notification) }
  }

  ShellIpc {
    target: "notifications"
    function ping(): string { return "ok" }
    function isDnd(): string { return root.doNotDisturb ? "on" : "off" }
    function toggleDnd(): string { root.setDnd(!root.doNotDisturb); return root.doNotDisturb ? "on" : "off" }
    function setDnd(value: string): string {
      var v = String(value || "").toLowerCase()
      root.setDnd(v === "1" || v === "true" || v === "on" || v === "yes")
      return root.doNotDisturb ? "on" : "off"
    }
    function dismissOne(): string { root.dismissOne(); return "ok" }
    function dismissAll(): string { root.dismissAll(); return "ok" }
    function act(): string { root.actTop(); return "ok" }
    function showHistory(): string {
      if (root.shell && typeof root.shell.toggle === "function") root.shell.toggle("opro.drawer")
      return "ok"
    }
  }

  // Strictly unmapped when idle or under DND so fullscreen games keep direct scanout.
  PanelWindow {
    id: toastWin
    visible: root.liveToasts.length > 0 && !root.doNotDisturb
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-notifications"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
      top: !root.barAtBottom
      bottom: root.barAtBottom
      right: true
    }
    margins {
      top: root.barAtBottom ? 0 : Style.space(48)
      bottom: root.barAtBottom ? Style.space(56) : 0
      right: Style.space(14)
    }

    implicitWidth: Style.space(356)
    implicitHeight: toastCol.implicitHeight + Style.space(8)

    Column {
      id: toastCol
      width: parent.width
      spacing: Style.space(8)

      // Stack header with Clear All when 2+ toasts are shown
      Rectangle {
        visible: root.liveToasts.length >= 2
        anchors.right: parent.right
        implicitWidth: clearRow.implicitWidth + Style.space(16)
        height: Style.space(24)
        radius: height / 2
        color: clearMouse.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.28)
          : Commons.Color.popups.background
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)

        Row {
          id: clearRow
          anchors.centerIn: parent
          spacing: Style.space(5)
          Text {
            textFormat: Text.PlainText
            text: strings.t("nt.clearAll")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Math.max(10, Style.font.caption)
            font.bold: true
          }
        }

        MouseArea {
          id: clearMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.dismissAll()
        }
      }

      Repeater {
        model: root.liveToasts

        delegate: Rectangle {
          id: card
          required property var modelData
          readonly property bool isCritical: modelData.urgency === 2
          readonly property color accentCol: isCritical ? Commons.Color.urgent : Commons.Color.accent

          width: toastCol.width
          implicitHeight: cardInner.implicitHeight + Style.space(20)
          height: implicitHeight
          radius: Style.space(12)
          color: Commons.Color.popups.background
          border.width: 1
          border.color: isCritical
            ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.55)
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)

          // Left urgency/accent rail
          Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.leftMargin: Style.space(4)
            anchors.topMargin: Style.space(10)
            anchors.bottomMargin: Style.space(10)
            width: Style.space(3)
            radius: 2
            color: card.accentCol
          }

          HoverHandler {
            onHoveredChanged: root.setHovered(card.modelData.key, hovered)
          }

          Column {
            id: cardInner
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: Style.space(15)
            anchors.rightMargin: Style.space(12)
            anchors.topMargin: Style.space(10)
            spacing: Style.space(6)

            Row {
              width: parent.width
              spacing: Style.space(8)

              Rectangle {
                width: Style.space(24)
                height: Style.space(24)
                radius: Style.space(7)
                anchors.verticalCenter: parent.verticalCenter
                color: Qt.rgba(card.accentCol.r, card.accentCol.g, card.accentCol.b, 0.18)

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: card.modelData.glyph || "\u{F009A}"
                  color: card.accentCol
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }
              }

              Column {
                width: Math.max(Style.space(80), parent.width - Style.space(58))
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: card.modelData.app
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.62)
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  font.bold: true
                  elide: Text.ElideRight
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: card.modelData.summary
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                  elide: Text.ElideRight
                }
              }

              Rectangle {
                width: Style.space(22)
                height: Style.space(22)
                radius: width / 2
                anchors.top: parent.top
                color: closeMa.containsMouse
                  ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)
                  : "transparent"

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "\u2715"
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.68)
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                }

                MouseArea {
                  id: closeMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.removeToast(card.modelData.key, true)
                }
              }
            }

            Text {
              visible: String(card.modelData.body || "").length > 0
              width: parent.width
              wrapMode: Text.WordWrap
              maximumLineCount: 3
              elide: Text.ElideRight
              textFormat: Text.PlainText
              text: card.modelData.body
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.80)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            Flow {
              visible: Array.isArray(card.modelData.actions) && card.modelData.actions.length > 0
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: card.modelData.actions || []
                delegate: Rectangle {
                  id: actPill
                  required property var modelData
                  implicitWidth: actLbl.implicitWidth + Style.space(16)
                  height: Style.space(24)
                  radius: Style.space(6)
                  color: actMa.containsMouse
                    ? Qt.rgba(card.accentCol.r, card.accentCol.g, card.accentCol.b, 0.30)
                    : Qt.rgba(card.accentCol.r, card.accentCol.g, card.accentCol.b, 0.16)
                  border.width: 1
                  border.color: Qt.rgba(card.accentCol.r, card.accentCol.g, card.accentCol.b, 0.40)

                  Text {
                    id: actLbl
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: actPill.modelData.label
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Math.max(10, Style.font.caption - 1)
                    font.bold: true
                  }

                  MouseArea {
                    id: actMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.invokeAction(card.modelData.key, actPill.modelData.identifier)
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
