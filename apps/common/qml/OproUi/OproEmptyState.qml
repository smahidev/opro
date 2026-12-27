import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: emptyBox

    property string iconText: ""
    property string titleText: ""
    property string subtitleText: ""
    property string actionLabel: ""
    property bool accentAction: false
    property color surfaceColor: Qt.tint(theme.background, Qt.alpha(theme.foreground, theme.light ? 0.04 : 0.05))
    property color borderColor: Qt.alpha(theme.foreground, 0.14)
    property color mutedColor: Qt.alpha(theme.foreground, 0.65)

    signal actionClicked()

    Layout.fillWidth: true
    implicitHeight: emptyCol.implicitHeight + 36
    radius: Math.min(10, theme.radius)
    color: emptyBox.surfaceColor
    border.width: 1
    border.color: emptyBox.borderColor

    ColumnLayout {
        id: emptyCol
        anchors.fill: parent
        anchors.margins: 18
        spacing: 6

        Label {
            visible: emptyBox.iconText.length > 0
            Layout.fillWidth: true
            text: emptyBox.iconText
            textFormat: Text.PlainText
            font.pixelSize: 22
            color: emptyBox.mutedColor
            horizontalAlignment: Text.AlignHCenter
        }

        Label {
            visible: emptyBox.titleText.length > 0
            Layout.fillWidth: true
            text: emptyBox.titleText
            textFormat: Text.PlainText
            font.pixelSize: 13
            font.weight: Font.DemiBold
            color: theme.foreground
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
        }

        Label {
            visible: emptyBox.subtitleText.length > 0
            Layout.fillWidth: true
            text: emptyBox.subtitleText
            textFormat: Text.PlainText
            font.pixelSize: 12
            color: emptyBox.mutedColor
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
        }

        OproAccentButton {
            visible: emptyBox.actionLabel.length > 0 && emptyBox.accentAction
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 4
            text: emptyBox.actionLabel
            buttonHeight: 34
            onClicked: emptyBox.actionClicked()
        }

        OproOutlineButton {
            visible: emptyBox.actionLabel.length > 0 && !emptyBox.accentAction
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 4
            text: emptyBox.actionLabel
            buttonHeight: 32
            onClicked: emptyBox.actionClicked()
        }
    }
}
