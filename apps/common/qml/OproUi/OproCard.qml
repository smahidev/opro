import QtQuick
import QtQuick.Layouts

Rectangle {
    id: card

    default property alias content: cardCol.data
    property int cardPadding: 14
    property int cardSpacing: 10
    property color surfaceColor: Qt.tint(theme.background, Qt.alpha(theme.foreground, theme.light ? 0.04 : 0.05))
    property color borderColor: Qt.alpha(theme.foreground, 0.14)

    Layout.fillWidth: true
    implicitHeight: cardCol.implicitHeight + card.cardPadding * 2
    radius: Math.min(10, theme.radius)
    color: card.surfaceColor
    border.width: 1
    border.color: card.borderColor

    ColumnLayout {
        id: cardCol
        anchors.fill: parent
        anchors.margins: card.cardPadding
        spacing: card.cardSpacing
    }
}
