import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: pillWrap

  property string icon: "\u{F057E}"
  property string message: ""
  property int value: 0
  property int maxValue: 100
  property bool hasProgress: true
  property bool isMuted: false
  property bool mediaOsd: false
  property bool animateBar: true

  readonly property color badgeAccent: isMuted ? Commons.Color.urgent : Commons.Color.accent
  readonly property int pillHeight: Style.space(52)
  readonly property int padH: Style.space(12)
  readonly property int badgeSize: Style.space(34)
  readonly property int gap: Style.space(12)
  readonly property int progressWidth: Style.space(156)
  readonly property int maxMessageWidth: mediaOsd ? Style.space(320) : Style.space(200)
  readonly property int valueWidth: Math.ceil(valueMetrics.advanceWidth)
  readonly property int messageWidth: Math.min(Math.ceil(messageMetrics.advanceWidth), maxMessageWidth)
  readonly property int textColWidth: hasProgress
    ? Math.max(valueWidth, Math.ceil(messageMetrics.advanceWidth))
    : messageWidth

  readonly property int contentWidth: hasProgress
    ? badgeSize + gap + progressWidth + gap + textColWidth
    : (message === "" ? badgeSize : badgeSize + gap + messageWidth)

  implicitWidth: pill.width + Style.space(20)
  implicitHeight: pill.height + Style.space(20)
  width: implicitWidth
  height: implicitHeight

  TextMetrics {
    id: messageMetrics
    font.family: Style.font.family
    font.bold: true
    font.pixelSize: Style.font.body
    text: pillWrap.message
  }

  TextMetrics {
    id: valueMetrics
    font: messageMetrics.font
    text: Commons.I18n.formatNumber(100) + "%"
  }

  // Subtle frosted halo behind the pill
  Rectangle {
    anchors.centerIn: pill
    width: pill.width + Style.space(6)
    height: pill.height + Style.space(6)
    radius: height / 2
    color: Qt.rgba(0, 0, 0, 0.24)
  }

  Rectangle {
    id: pill
    anchors.centerIn: parent
    width: pillWrap.padH + pillWrap.contentWidth + pillWrap.padH
    height: pillWrap.pillHeight
    radius: height / 2
    color: Util.alpha(Commons.Color.background, 0.88)
    border.width: 1
    border.color: Qt.rgba(
      Commons.Color.popups.text.r,
      Commons.Color.popups.text.g,
      Commons.Color.popups.text.b,
      0.18
    )
    clip: true

    // Top inner glass sheen (inset past both rounded caps)
    Rectangle {
      anchors.top: parent.top
      anchors.topMargin: 1
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(Style.space(24), parent.width - Math.round(parent.radius * 2.2))
      height: 1
      radius: 0.5
      color: "#ffffff"
      opacity: 0.16
    }

    Row {
      anchors.fill: parent
      anchors.leftMargin: pillWrap.padH
      anchors.rightMargin: pillWrap.padH
      spacing: pillWrap.gap

      // Circular accent icon badge
      Rectangle {
        width: pillWrap.badgeSize
        height: pillWrap.badgeSize
        radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        color: Qt.rgba(pillWrap.badgeAccent.r, pillWrap.badgeAccent.g, pillWrap.badgeAccent.b, 0.22)
        border.width: 1
        border.color: Qt.rgba(pillWrap.badgeAccent.r, pillWrap.badgeAccent.g, pillWrap.badgeAccent.b, 0.45)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: pillWrap.icon
          color: pillWrap.badgeAccent
          font.family: Style.font.family
          font.pixelSize: Style.font.title
        }
      }

      // Animated progress bar
      Rectangle {
        visible: pillWrap.hasProgress
        width: pillWrap.progressWidth
        height: Style.space(8)
        radius: height / 2
        anchors.verticalCenter: parent.verticalCenter
        color: Qt.rgba(
          Commons.Color.popups.text.r,
          Commons.Color.popups.text.g,
          Commons.Color.popups.text.b,
          0.16
        )

        Rectangle {
          anchors.left: parent.left
          height: parent.height
          radius: height / 2
          width: pillWrap.hasProgress && pillWrap.maxValue > 0
            ? Math.max(pillWrap.value > 0 ? height : 0, parent.width * (pillWrap.value / pillWrap.maxValue))
            : 0
          color: pillWrap.badgeAccent

          Behavior on width {
            enabled: pillWrap.animateBar
            NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
          }
        }
      }

      // Percentage / status text
      Text {
        textFormat: Text.PlainText
        visible: pillWrap.message !== ""
        width: pillWrap.hasProgress ? pillWrap.textColWidth : pillWrap.messageWidth
        horizontalAlignment: pillWrap.hasProgress ? Text.AlignRight : Text.AlignLeft
        anchors.verticalCenter: parent.verticalCenter
        text: pillWrap.message
        font: messageMetrics.font
        color: pillWrap.isMuted ? Commons.Color.urgent : Commons.Color.popups.text
        elide: Text.ElideRight
        maximumLineCount: 1
      }
    }
  }
}
