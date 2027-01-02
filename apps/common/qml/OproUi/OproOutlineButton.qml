import QtQuick
import QtQuick.Controls

Button {
    id: btn

    property bool activeChoice: false
    property bool destructive: false
    property int buttonHeight: 34
    property int minButtonWidth: 0

    readonly property color dangerColor: (theme.colors && theme.colors.red) ? theme.colors.red : "#f7768e"
    readonly property color inactiveText: btn.destructive
        ? btn.dangerColor
        : (btn.enabled ? theme.foreground : Qt.alpha(theme.foreground, 0.45))

    flat: !btn.activeChoice
    highlighted: btn.activeChoice
    leftPadding: 14
    rightPadding: 14
    topPadding: 6
    bottomPadding: 6
    Accessible.name: btn.text
    Accessible.checked: btn.checked || btn.activeChoice

    contentItem: Label {
        id: lbl
        text: btn.text
        textFormat: Text.PlainText
        font.pixelSize: 12
        font.weight: btn.activeChoice ? Font.DemiBold : Font.Medium
        color: btn.activeChoice ? theme.accentForeground : btn.inactiveText
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    background: Rectangle {
        implicitHeight: btn.buttonHeight
        implicitWidth: Math.max(btn.minButtonWidth, lbl.implicitWidth + btn.leftPadding + btn.rightPadding)
        radius: Math.min(8, theme.radius)
        opacity: btn.enabled ? 1.0 : 0.55
        color: btn.activeChoice
            ? (btn.down ? Qt.darker(theme.accent, 1.12) : (btn.hovered ? Qt.lighter(theme.accent, 1.08) : theme.accent))
            : (btn.down
                ? Qt.alpha(theme.foreground, 0.14)
                : (btn.hovered ? Qt.alpha(theme.foreground, 0.08) : Qt.alpha(theme.foreground, 0.03)))
        border.width: btn.activeFocus ? 2 : (btn.activeChoice ? 0 : 1)
        border.color: btn.activeFocus
            ? (btn.activeChoice ? theme.foreground : theme.accent)
            : (btn.destructive
                ? Qt.alpha(btn.dangerColor, 0.48)
                : Qt.alpha(theme.foreground, 0.16))
    }
}
