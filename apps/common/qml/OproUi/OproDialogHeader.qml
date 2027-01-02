import QtQuick
import QtQuick.Controls

Item {
    id: hdr

    property string titleText: ""
    property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft

    LayoutMirroring.enabled: hdr.rightToLeft
    LayoutMirroring.childrenInherit: true
    implicitHeight: 52
    Accessible.role: Accessible.Heading
    Accessible.name: hdr.titleText

    Label {
        anchors.fill: parent
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        anchors.topMargin: 16
        text: hdr.titleText
        textFormat: Text.PlainText
        font.pixelSize: 17
        font.weight: Font.DemiBold
        color: theme.foreground
        horizontalAlignment: Text.AlignLeft
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
