import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

Button {
    id: btn

    property color accentColor: theme.accent
    property int buttonHeight: 36
    property int minButtonWidth: 0

    highlighted: true
    leftPadding: 16
    rightPadding: 16
    topPadding: 6
    bottomPadding: 6
    Material.roundedScale: theme.radius

    contentItem: Label {
        id: lbl
        text: btn.text
        textFormat: Text.PlainText
        font.pixelSize: 13
        font.weight: Font.DemiBold
        color: theme.accentForeground
        opacity: btn.enabled ? 1.0 : 0.72
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    background: Rectangle {
        implicitHeight: btn.buttonHeight
        implicitWidth: Math.max(btn.minButtonWidth, lbl.implicitWidth + btn.leftPadding + btn.rightPadding)
        radius: Math.min(8, theme.radius)
        color: !btn.enabled
            ? Qt.alpha(btn.accentColor, 0.36)
            : (btn.down ? Qt.darker(btn.accentColor, 1.14) : (btn.hovered ? Qt.lighter(btn.accentColor, 1.08) : btn.accentColor))
        border.width: btn.activeFocus ? 1 : 0
        border.color: btn.activeFocus ? theme.foreground : "transparent"
    }
}
