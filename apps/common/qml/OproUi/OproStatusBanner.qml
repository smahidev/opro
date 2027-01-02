import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: banner

    property string messageText: ""
    property bool isError: false
    property string tone: ""
    property string dismissLabel: "\u2715"
    property bool showDismiss: true
    property bool showBusy: false
    property bool framed: false
    property color okColor: (theme.colors && theme.colors.green) ? theme.colors.green : "#9ece6a"
    property color warnColor: (theme.colors && theme.colors.yellow) ? theme.colors.yellow : "#e0af68"
    property color errorColor: (theme.colors && theme.colors.red) ? theme.colors.red : "#f7768e"
    property color borderColor: Qt.alpha(theme.foreground, 0.14)

    readonly property color accentTone: {
        var t = banner.tone.toLowerCase()
        if (t === "error" || (t === "" && banner.isError))
            return banner.errorColor
        if (t === "warn")
            return banner.warnColor
        if (t === "info")
            return theme.accent
        return banner.okColor
    }

    signal dismissed()

    Layout.fillWidth: true
    spacing: 0
    visible: banner.messageText.length > 0 || banner.showBusy
    Accessible.role: Accessible.AlertMessage
    Accessible.name: banner.messageText

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: bannerRow.implicitHeight + (banner.framed ? 12 : 16)
        radius: banner.framed ? Math.min(4, theme.radius) : 0
        color: Qt.alpha(banner.accentTone, 0.15)
        border.width: banner.framed ? 1 : 0
        border.color: banner.framed ? Qt.alpha(banner.accentTone, 0.45) : "transparent"

        RowLayout {
            id: bannerRow
            anchors.fill: parent
            anchors.leftMargin: banner.framed ? 10 : 18
            anchors.rightMargin: banner.framed ? 8 : 12
            anchors.topMargin: banner.framed ? 6 : 8
            anchors.bottomMargin: banner.framed ? 6 : 8
            spacing: 10

            BusyIndicator {
                visible: banner.showBusy
                running: banner.showBusy
                Layout.preferredWidth: 16
                Layout.preferredHeight: 16
            }

            Label {
                Layout.fillWidth: true
                text: banner.messageText
                textFormat: Text.PlainText
                font.pixelSize: banner.framed ? 12 : 13
                font.weight: banner.framed ? Font.DemiBold : Font.Normal
                color: (banner.isError && !banner.framed) ? banner.errorColor : theme.foreground
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignLeft
            }

            OproOutlineButton {
                visible: banner.showDismiss && banner.messageText.length > 0
                text: banner.dismissLabel
                buttonHeight: banner.framed ? 28 : 32
                minButtonWidth: banner.dismissLabel.length <= 2 ? 32 : 76
                Accessible.name: banner.dismissLabel === "\u2715" ? "Dismiss" : banner.dismissLabel
                onClicked: banner.dismissed()
            }
        }
    }

    Rectangle {
        visible: !banner.framed
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        color: banner.borderColor
    }
}
