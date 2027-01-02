import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

RowLayout {
    id: hdr

    property string titleText: ""
    property string subtitleText: ""
    property string badgeText: ""
    property bool badgeVisible: false
    property color badgeColor: Qt.alpha(theme.accent, 0.20)
    property color badgeTextColor: theme.accent
    property int titleSize: 22
    property color mutedColor: Qt.alpha(theme.foreground, 0.65)
    default property alias actions: actionsRow.data

    Layout.fillWidth: true
    spacing: 12
    Accessible.role: Accessible.Heading
    Accessible.name: hdr.titleText

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        Label {
            Layout.fillWidth: true
            text: hdr.titleText
            textFormat: Text.PlainText
            font.pixelSize: hdr.titleSize
            font.weight: Font.Bold
            color: theme.foreground
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignLeft
        }

        Label {
            visible: hdr.subtitleText.length > 0
            Layout.fillWidth: true
            text: hdr.subtitleText
            textFormat: Text.PlainText
            font.pixelSize: 13
            color: hdr.mutedColor
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignLeft
        }
    }

    RowLayout {
        id: actionsRow
        spacing: 8
        Layout.alignment: Qt.AlignVCenter
    }

    OproPillBadge {
        visible: hdr.badgeVisible && hdr.badgeText.length > 0
        Layout.alignment: Qt.AlignVCenter
        labelText: hdr.badgeText
        badgeColor: hdr.badgeColor
        textColor: hdr.badgeTextColor
    }
}
