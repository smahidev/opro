import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import OproUi 1.0

ApplicationWindow {
    readonly property QtObject oproDummyControl: QtObject {
        property bool activeFocus: false
        property bool checked: false
        property string text: ""
        function forceActiveFocus() {}
        function selectAll() {}
    }

    QtObject {
        id: oproControls
        property var streamSearchField: null
    }

    id: win
    objectName: "mainWindow"
    width: 1180
    height: 760
    minimumWidth: 640
    minimumHeight: 420
    visible: true
    title: qsTr("Opro Audio")
    color: theme.background

    readonly property bool compact: width < 820

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    onActiveChanged: backend.windowActive = active

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property bool typing: activeFocusItem !== null
        && (activeFocusItem instanceof TextField
            || activeFocusItem instanceof TextArea
            || activeFocusItem instanceof TextInput)
    readonly property bool anyModalOpen: restartDialog.opened || helpDialog.opened

    readonly property color panelColor: Qt.tint(theme.background, Qt.alpha(theme.foreground, theme.light ? 0.04 : 0.05))
    readonly property color cardColor: Qt.tint(theme.background, Qt.alpha(theme.foreground, theme.light ? 0.06 : 0.08))
    readonly property color borderColor: Qt.alpha(theme.foreground, 0.14)
    readonly property color mutedColor: Qt.alpha(theme.foreground, 0.62)
    readonly property color dangerColor: theme.colors.red ? theme.colors.red : "#f7768e"
    readonly property color okColor: theme.colors.green ? theme.colors.green : "#73daca"
    readonly property color warnColor: theme.colors.yellow ? theme.colors.yellow : "#e0af68"
    readonly property color accentAltColor: theme.colors.magenta ? theme.colors.magenta : "#bb9af7"

    readonly property int maxVolSlider: backend.allowBoost ? 150 : 100

    readonly property int tabIndex: {
        switch (backend.activeTab) {
        case "apps": return 1
        case "devices": return 2
        case "profiles": return 3
        case "studio": return 4
        default: return 0
        }
    }

    function fmtInt(val, _lang) {
        return Number(val).toLocaleString(Qt.locale(), "f", 0)
    }

    function focusSearchField() {
        if (backend.activeTab === "apps")
            (oproControls.streamSearchField || win.oproDummyControl).forceActiveFocus();
    }

    component OutlineButton: OproOutlineButton { buttonHeight: 34 }
    component AccentButton: OproAccentButton { buttonHeight: 34 }
    component PillBadge: OproPillBadge {}

    Item {
        id: root
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // Left Sidebar
            Rectangle {
                id: sidebar
                Layout.preferredWidth: win.compact ? 54 : Math.min(244, Math.max(176, win.width * 0.24))
                Layout.fillHeight: true
                color: win.panelColor

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: win.compact ? 6 : 14
                    spacing: 10

                    GridLayout {
                        Layout.fillWidth: true
                        columns: win.compact ? 1 : 3
                        columnSpacing: 10
                        rowSpacing: 6
                        Image {
                            Layout.alignment: Qt.AlignHCenter
                            source: "qrc:/opro-audio.svg"
                            sourceSize.width: 28
                            sourceSize.height: 28
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                        }
                        ColumnLayout {
                            visible: !win.compact
                            Layout.fillWidth: true
                            spacing: 1
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Opro Audio")
                                textFormat: Text.PlainText
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                fontSizeMode: Text.HorizontalFit
                                minimumPixelSize: 11
                                horizontalAlignment: Text.AlignLeft
                                elide: Text.ElideRight
                            }
                            Label {
                                Layout.fillWidth: true
                                text: backend.defaultSinkMuted
                                    ? qsTr("Output Muted")
                                    : qsTr("Volume %1%").arg(win.fmtInt(backend.defaultSinkVolume, translator.language))
                                textFormat: Text.PlainText
                                font.pixelSize: 11
                                color: win.mutedColor
                                horizontalAlignment: Text.AlignLeft
                                elide: Text.ElideRight
                            }
                        }
                        OutlineButton {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 34
                            Layout.preferredHeight: 34
                            text: "?"
                            leftPadding: 6
                            rightPadding: 6
                            topPadding: 4
                            bottomPadding: 4
                            ToolTip.visible: hovered && win.compact
                            ToolTip.text: qsTr("Keyboard Shortcuts")
                            onClicked: helpDialog.open()
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: win.borderColor
                    }

                    ListView {
                        id: navList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 4
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                        model: [
                            { key: "overview", title: qsTr("Overview"), icon: "\u25eb", count: -1 },
                            { key: "apps", title: qsTr("App Mixer"), icon: "\u266b", count: backend.totalPlaybackCount + backend.totalRecordingCount },
                            { key: "devices", title: qsTr("Devices"), icon: "\u25c9", count: backend.sinkCount + backend.sourceCount },
                            { key: "profiles", title: qsTr("Profiles & BT"), icon: "\u21cc", count: backend.cardCount },
                            { key: "studio", title: qsTr("Studio & Engine"), icon: "\u2699", count: -1 }
                        ]
                        delegate: Rectangle {
                            id: navItem
                            required property var modelData
                            required property int index
                            readonly property bool selected: backend.activeTab === modelData.key
                            objectName: "nav_" + modelData.key
                            activeFocusOnTab: true
                            width: ListView.view.width
                            height: 40
                            radius: Math.min(8, theme.radius)
                            color: selected
                                ? Qt.alpha(theme.accent, theme.light ? 0.16 : 0.20)
                                : (navMouse.containsMouse ? Qt.alpha(theme.foreground, 0.06) : "transparent")
                            border.width: (selected || navItem.activeFocus) ? (navItem.activeFocus ? 2 : 1) : 0
                            border.color: navItem.activeFocus ? theme.accent : (selected ? Qt.alpha(theme.accent, 0.55) : "transparent")
                            Accessible.role: Accessible.PageTab
                            Accessible.name: modelData.title
                            Accessible.selectable: true
                            Accessible.selected: navItem.selected
                            Accessible.focusable: true
                            Keys.onReturnPressed: backend.activeTab = navItem.modelData.key
                            Keys.onEnterPressed: backend.activeTab = navItem.modelData.key
                            Keys.onSpacePressed: backend.activeTab = navItem.modelData.key
                            Keys.onUpPressed: {
                                if (navItem.index > 0) {
                                    const nextIdx = navItem.index - 1
                                    navList.currentIndex = nextIdx
                                    backend.activeTab = navList.model[nextIdx].key
                                    const nextItem = navList.itemAtIndex(nextIdx)
                                    if (nextItem) nextItem.forceActiveFocus()
                                }
                            }
                            Keys.onDownPressed: {
                                if (navItem.index + 1 < navList.count) {
                                    const nextIdx = navItem.index + 1
                                    navList.currentIndex = nextIdx
                                    backend.activeTab = navList.model[nextIdx].key
                                    const nextItem = navList.itemAtIndex(nextIdx)
                                    if (nextItem) nextItem.forceActiveFocus()
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: win.compact ? 0 : 12
                                anchors.rightMargin: win.compact ? 0 : 10
                                spacing: win.compact ? 0 : 8
                                Label {
                                    Layout.preferredWidth: win.compact ? -1 : 18
                                    Layout.fillWidth: win.compact
                                    text: navItem.modelData.icon
                                    textFormat: Text.PlainText
                                    font.pixelSize: win.compact ? 17 : 14
                                    color: navItem.selected ? theme.accent : win.mutedColor
                                    horizontalAlignment: Text.AlignHCenter
                                }
                                Label {
                                    visible: !win.compact
                                    Layout.fillWidth: true
                                    text: navItem.modelData.title
                                    fontSizeMode: Text.HorizontalFit
                                    minimumPixelSize: 9
                                    textFormat: Text.PlainText
                                    font.pixelSize: 13
                                    font.weight: navItem.selected ? Font.DemiBold : Font.Normal
                                    color: navItem.selected ? theme.accent : theme.foreground
                                    horizontalAlignment: Text.AlignLeft
                                    elide: Text.ElideRight
                                }
                                PillBadge {
                                    visible: navItem.modelData.count >= 0 && !win.compact
                                    labelText: win.fmtInt(Math.max(0, navItem.modelData.count), translator.language)
                                    badgeColor: navItem.selected ? theme.accent : Qt.alpha(theme.foreground, 0.10)
                                    textColor: navItem.selected ? theme.accentForeground : win.mutedColor
                                }
                            }
                            Rectangle {
                                visible: win.compact && navItem.modelData.count > 0
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: 6
                                width: 6
                                height: 6
                                radius: 3
                                color: theme.accent
                            }
                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: backend.activeTab = navItem.modelData.key
                            }
                            ToolTip.visible: navMouse.containsMouse && win.compact
                            ToolTip.text: navItem.modelData.title
                        }
                    }

                    // Live PipeWire Status Summary Card
                    Rectangle {
                        visible: !win.compact
                        Layout.fillWidth: true
                        implicitHeight: sideStatusCol.implicitHeight + 20
                        radius: Math.min(8, theme.radius)
                        color: win.cardColor
                        border.width: 1
                        border.color: win.borderColor

                        ColumnLayout {
                            id: sideStatusCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 6
                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("PipeWire")
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                    horizontalAlignment: Text.AlignLeft
                                }
                                PillBadge {
                                    labelText: backend.serverConnected ? qsTr("Active") : qsTr("Offline")
                                    badgeColor: backend.serverConnected ? Qt.alpha(win.okColor, 0.20) : Qt.alpha(win.dangerColor, 0.20)
                                    textColor: backend.serverConnected ? win.okColor : win.dangerColor
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Latency")
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                    horizontalAlignment: Text.AlignLeft
                                }
                                Label {
                                    text: qsTr("%1 ms").arg(backend.estimatedLatencyMs)
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: theme.foreground
                                }
                            }
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: win.compact ? 1 : 2
                        columnSpacing: 6
                        rowSpacing: 6
                        OutlineButton {
                            Layout.fillWidth: true
                            leftPadding: win.compact ? 4 : 12
                            rightPadding: win.compact ? 4 : 12
                            text: win.compact ? "\u21bb" : qsTr("Refresh")
                            ToolTip.visible: hovered && win.compact
                            ToolTip.text: qsTr("Refresh")
                            onClicked: backend.refreshAll()
                        }
                        OutlineButton {
                            Layout.fillWidth: true
                            leftPadding: win.compact ? 4 : 12
                            rightPadding: win.compact ? 4 : 12
                            text: win.compact ? "\u2630" : qsTr("Live Log")
                            ToolTip.visible: hovered && win.compact
                            ToolTip.text: qsTr("Live Log")
                            activeChoice: backend.logDrawerOpen
                            onClicked: backend.logDrawerOpen = !backend.logDrawerOpen
                        }
                    }
                }
            }

            Rectangle {
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                color: win.borderColor
            }

            // Main Workspace Column
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Transient Status Banner
                OproStatusBanner {
                    messageText: backend.statusBanner
                    isError: backend.statusBannerError
                    dismissLabel: qsTr("Dismiss")
                    okColor: win.okColor
                    errorColor: win.dangerColor
                    borderColor: win.borderColor
                    onDismissed: backend.clearBanner()
                }

                StackLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: win.tabIndex

                    // =========================================================
                    // TAB 0: OVERVIEW
                    // =========================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 0 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            ScrollView {
                                contentWidth: availableWidth
                                ColumnLayout {
                                    width: parent.width
                                    spacing: 16

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: win.compact ? 10 : 20
                                        Layout.bottomMargin: 24
                                        spacing: 16

                                        OproSectionHeader {
                                            titleText: qsTr("Audio Mixer & Studio Overview")
                                            subtitleText: qsTr("Control master & per-app PipeWire volumes, route streams between speakers and headsets, test microphones, and tune codecs")
                                            badgeVisible: backend.busy
                                            badgeText: qsTr("Updating...")
                                            mutedColor: win.mutedColor
                                        }

                                        // 4 Metric Cards
                                        GridLayout {
                                            Layout.fillWidth: true
                                            columns: win.width < 1100 ? 2 : 4
                                            columnSpacing: 12
                                            rowSpacing: 12

                                            OproCard {
                                                Layout.fillHeight: true
                                                Layout.alignment: Qt.AlignTop
                                                Label { text: qsTr("Default Output"); textFormat: Text.PlainText; font.pixelSize: 12; color: win.mutedColor }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: backend.defaultSinkMuted
                                                        ? qsTr("Muted")
                                                        : win.fmtInt(backend.defaultSinkVolume, translator.language) + "%"
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 20
                                                    font.weight: Font.Bold
                                                    color: backend.defaultSinkMuted ? win.dangerColor : theme.accent
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: backend.defaultSinkDescription.length > 0 ? backend.defaultSinkDescription : qsTr("No output device")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Item { Layout.fillHeight: true }
                                            }

                                            OproCard {
                                                Layout.fillHeight: true
                                                Layout.alignment: Qt.AlignTop
                                                Label { text: qsTr("Default Input"); textFormat: Text.PlainText; font.pixelSize: 12; color: win.mutedColor }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: backend.defaultSourceMuted
                                                        ? qsTr("Muted")
                                                        : win.fmtInt(backend.defaultSourceVolume, translator.language) + "%"
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 20
                                                    font.weight: Font.Bold
                                                    color: backend.defaultSourceMuted ? win.dangerColor : win.okColor
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: backend.defaultSourceDescription.length > 0 ? backend.defaultSourceDescription : qsTr("No input device")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Item { Layout.fillHeight: true }
                                            }

                                            OproCard {
                                                Layout.fillHeight: true
                                                Layout.alignment: Qt.AlignTop
                                                Label { text: qsTr("Active Streams"); textFormat: Text.PlainText; font.pixelSize: 12; color: win.mutedColor }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("%Ln streams", "", backend.totalPlaybackCount + backend.totalRecordingCount)
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 20
                                                    font.weight: Font.Bold
                                                    color: win.accentAltColor
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("%1 playback · %2 capture")
                                                        .arg(win.fmtInt(backend.totalPlaybackCount, translator.language))
                                                        .arg(win.fmtInt(backend.totalRecordingCount, translator.language))
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Item { Layout.fillHeight: true }
                                            }

                                            OproCard {
                                                Layout.fillHeight: true
                                                Layout.alignment: Qt.AlignTop
                                                Label { text: qsTr("Audio Clock"); textFormat: Text.PlainText; font.pixelSize: 12; color: win.mutedColor }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: backend.serverConnected
                                                        ? qsTr("%1 ms").arg(backend.estimatedLatencyMs)
                                                        : qsTr("Offline")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 20
                                                    font.weight: Font.Bold
                                                    color: backend.serverConnected ? win.okColor : win.mutedColor
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: backend.serverConnected
                                                        ? qsTr("%1 Hz · %2 samples")
                                                            .arg(win.fmtInt(backend.forceRate > 0 ? backend.forceRate : backend.clockRate, translator.language))
                                                            .arg(win.fmtInt(backend.forceQuantum > 0 ? backend.forceQuantum : backend.clockQuantum, translator.language))
                                                        : qsTr("PipeWire unavailable")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Item { Layout.fillHeight: true }
                                            }
                                        }

                                        // Master Faders + Live Mic Meter Card
                                        OproCard {
                                            Label {
                                                text: qsTr("Master Output & Microphone Level")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 14
                                                font.weight: Font.DemiBold
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Master Output")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 13
                                                        elide: Text.ElideRight
                                                    }
                                                    PillBadge {
                                                        Layout.preferredWidth: 58
                                                        labelText: win.fmtInt(backend.defaultSinkVolume, translator.language) + "%"
                                                    }
                                                }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    from: 0
                                                    to: win.maxVolSlider
                                                    stepSize: 1
                                                    value: backend.defaultSinkVolume
                                                    enabled: backend.defaultSinkName.length > 0
                                                    onMoved: backend.setSinkVolume(backend.defaultSinkName, Math.round(value))
                                                }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    OutlineButton {
                                                        text: backend.defaultSinkMuted ? qsTr("Unmute") : qsTr("Mute")
                                                        destructive: backend.defaultSinkMuted
                                                        enabled: backend.defaultSinkName.length > 0
                                                        onClicked: backend.toggleDefaultSinkMute()
                                                    }
                                                    OutlineButton {
                                                        text: qsTr("Test Chime")
                                                        enabled: backend.defaultSinkName.length > 0
                                                        onClicked: backend.playTestTone(backend.defaultSinkName, "stereo")
                                                    }
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Microphone Gain")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 13
                                                        elide: Text.ElideRight
                                                    }
                                                    PillBadge {
                                                        Layout.preferredWidth: 58
                                                        labelText: win.fmtInt(backend.defaultSourceVolume, translator.language) + "%"
                                                    }
                                                }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    from: 0
                                                    to: win.maxVolSlider
                                                    stepSize: 1
                                                    value: backend.defaultSourceVolume
                                                    enabled: backend.defaultSourceName.length > 0
                                                    onMoved: backend.setSourceVolume(backend.defaultSourceName, Math.round(value))
                                                }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    OutlineButton {
                                                        text: backend.defaultSourceMuted ? qsTr("Unmute") : qsTr("Mute")
                                                        destructive: backend.defaultSourceMuted
                                                        enabled: backend.defaultSourceName.length > 0
                                                        onClicked: backend.setSourceMute(backend.defaultSourceName, !backend.defaultSourceMuted)
                                                    }
                                                    OutlineButton {
                                                        text: backend.micMeterEnabled ? qsTr("Meter On") : qsTr("Meter Off")
                                                        enabled: backend.serverConnected && backend.defaultSourceName.length > 0
                                                        activeChoice: backend.micMeterEnabled && enabled
                                                        onClicked: backend.micMeterEnabled = !backend.micMeterEnabled
                                                    }
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Live Input Peak")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                    }
                                                    Label {
                                                        Layout.preferredWidth: 58
                                                        text: win.fmtInt(Math.round(backend.micPeakLevel * 100), translator.language) + "%"
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignRight
                                                    }
                                                }
                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 8
                                                    radius: 4
                                                    color: Qt.alpha(theme.foreground, 0.10)
                                                    Rectangle {
                                                        width: Math.round(parent.width * Math.min(1.0, Math.max(0.0, backend.micPeakLevel)))
                                                        height: parent.height
                                                        radius: 4
                                                        color: backend.micPeakLevel > 0.85
                                                            ? win.dangerColor
                                                            : (backend.micPeakLevel > 0.60 ? win.warnColor : win.okColor)
                                                    }
                                                }
                                            }
                                        }

                                        // Quick Output Switcher + App Jump Card
                                        OproCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Quick Output Switcher")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 14
                                                    font.weight: Font.DemiBold
                                                }
                                                AccentButton {
                                                    text: qsTr("Open App Mixer")
                                                    onClicked: backend.activeTab = "apps"
                                                }
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Repeater {
                                                    model: backend.sinks
                                                    delegate: OutlineButton {
                                                        required property var modelData
                                                        text: modelData.description
                                                        activeChoice: !!modelData.isDefault
                                                        onClicked: backend.setDefaultSink(modelData.name)
                                                    }
                                                }
                                            }
                                            Label {
                                                visible: backend.sinkCount === 0
                                                text: qsTr("No output devices detected.")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // =========================================================
                    // TAB 1: APP MIXER
                    // =========================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 1 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            ScrollView {
                                contentWidth: availableWidth
                                ColumnLayout {
                                    width: parent.width
                                    spacing: 14

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: win.compact ? 10 : 20
                                        Layout.bottomMargin: 24
                                        spacing: 14

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Per-App Volume & Routing")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 22
                                                    font.weight: Font.Bold
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Adjust individual app volumes and move playback or recording streams between audio devices on the fly")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 13
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                CheckBox {
                                                    text: qsTr("Boost (150%)")
                                                    checked: backend.allowBoost
                                                    onToggled: backend.allowBoost = checked
                                                }
                                                TextField {
                                                    id: streamSearchField
                                                    objectName: "streamSearchField"
                                                    Component.onCompleted: oproControls.streamSearchField = streamSearchField
                                                    width: Math.min(220, parent.width)
                                                    placeholderText: qsTr("Filter apps or titles...")
                                                    Accessible.name: placeholderText
                                                    text: backend.streamFilter
                                                    onTextChanged: backend.streamFilter = text
                                                }
                                            }
                                        }

                                        // Playback Streams Card
                                        OproCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Playback Applications")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 14
                                                    font.weight: Font.DemiBold
                                                }
                                                PillBadge {
                                                    labelText: win.fmtInt(backend.totalPlaybackCount, translator.language)
                                                }
                                            }

                                            Repeater {
                                                model: backend.playbackStreams
                                                delegate: Rectangle {
                                                    id: pbCard
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: pbCol.implicitHeight + 20
                                                    radius: Math.min(8, theme.radius)
                                                    color: win.cardColor
                                                    border.width: 1
                                                    border.color: win.borderColor

                                                    ColumnLayout {
                                                        id: pbCol
                                                        anchors.fill: parent
                                                        anchors.margins: 10
                                                        spacing: 8

                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            RowLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 8
                                                                ColumnLayout {
                                                                    Layout.fillWidth: true
                                                                    spacing: 2
                                                                    Flow {
                                                                        Layout.fillWidth: true
                                                                        spacing: 6
                                                                        Label {
                                                                            text: pbCard.modelData.appName
                                                                            textFormat: Text.PlainText
                                                                            font.pixelSize: 13
                                                                            font.weight: Font.DemiBold
                                                                        }
                                                                        PillBadge {
                                                                            visible: (pbCard.modelData.sampleSpec || "").length > 0
                                                                            labelText: pbCard.modelData.sampleSpec
                                                                        }
                                                                        PillBadge {
                                                                            visible: !!pbCard.modelData.corked
                                                                            labelText: qsTr("Paused")
                                                                        }
                                                                    }
                                                                    Label {
                                                                        Layout.fillWidth: true
                                                                        text: pbCard.modelData.mediaTitle || pbCard.modelData.binary || ""
                                                                        textFormat: Text.PlainText
                                                                        font.pixelSize: 12
                                                                        color: win.mutedColor
                                                                        elide: Text.ElideRight
                                                                        visible: text.length > 0
                                                                    }
                                                                }
                                                                PillBadge {
                                                                    Layout.preferredWidth: 54
                                                                    labelText: win.fmtInt(pbCard.modelData.volumePercent, translator.language) + "%"
                                                                }
                                                                OutlineButton {
                                                                    text: pbCard.modelData.mute ? qsTr("Unmute") : qsTr("Mute")
                                                                    destructive: !!pbCard.modelData.mute
                                                                    onClicked: backend.setPlaybackMute(pbCard.modelData.index, !pbCard.modelData.mute)
                                                                }
                                                            }
                                                            Slider {
                                                                Layout.fillWidth: true
                                                                from: 0
                                                                to: win.maxVolSlider
                                                                stepSize: 1
                                                                value: pbCard.modelData.volumePercent
                                                                onMoved: backend.setPlaybackVolume(pbCard.modelData.index, Math.round(value))
                                                            }
                                                        }

                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            Label {
                                                                text: qsTr("Route to:")
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 11
                                                                color: win.mutedColor
                                                            }
                                                            Flow {
                                                                Layout.fillWidth: true
                                                                spacing: 6
                                                                Repeater {
                                                                    model: backend.sinks
                                                                    delegate: OutlineButton {
                                                                        required property var modelData
                                                                        buttonHeight: 28
                                                                        leftPadding: 10
                                                                        rightPadding: 10
                                                                        text: modelData.description
                                                                        activeChoice: pbCard.modelData.deviceName === modelData.name
                                                                        onClicked: backend.movePlaybackStream(pbCard.modelData.index, modelData.name)
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            OproEmptyState {
                                                visible: backend.playbackStreams.length === 0
                                                titleText: qsTr("No active playback streams match the current filter.")
                                                surfaceColor: win.panelColor
                                                borderColor: win.borderColor
                                                mutedColor: win.mutedColor
                                            }
                                        }

                                        // Recording Streams Card
                                        OproCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Recording Applications")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 14
                                                    font.weight: Font.DemiBold
                                                }
                                                PillBadge {
                                                    labelText: win.fmtInt(backend.totalRecordingCount, translator.language)
                                                }
                                            }

                                            Repeater {
                                                model: backend.recordingStreams
                                                delegate: Rectangle {
                                                    id: recCard
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: recCol.implicitHeight + 20
                                                    radius: Math.min(8, theme.radius)
                                                    color: win.cardColor
                                                    border.width: 1
                                                    border.color: win.borderColor

                                                    ColumnLayout {
                                                        id: recCol
                                                        anchors.fill: parent
                                                        anchors.margins: 10
                                                        spacing: 8

                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            RowLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 8
                                                                ColumnLayout {
                                                                    Layout.fillWidth: true
                                                                    spacing: 2
                                                                    Label {
                                                                        text: recCard.modelData.appName
                                                                        textFormat: Text.PlainText
                                                                        font.pixelSize: 13
                                                                        font.weight: Font.DemiBold
                                                                    }
                                                                    Label {
                                                                        Layout.fillWidth: true
                                                                        text: recCard.modelData.mediaTitle || recCard.modelData.binary || ""
                                                                        textFormat: Text.PlainText
                                                                        font.pixelSize: 12
                                                                        color: win.mutedColor
                                                                        elide: Text.ElideRight
                                                                        visible: text.length > 0
                                                                    }
                                                                }
                                                                PillBadge {
                                                                    Layout.preferredWidth: 54
                                                                    labelText: win.fmtInt(recCard.modelData.volumePercent, translator.language) + "%"
                                                                }
                                                                OutlineButton {
                                                                    text: recCard.modelData.mute ? qsTr("Unmute") : qsTr("Mute")
                                                                    destructive: !!recCard.modelData.mute
                                                                    onClicked: backend.setRecordingMute(recCard.modelData.index, !recCard.modelData.mute)
                                                                }
                                                            }
                                                            Slider {
                                                                Layout.fillWidth: true
                                                                from: 0
                                                                to: win.maxVolSlider
                                                                stepSize: 1
                                                                value: recCard.modelData.volumePercent
                                                                onMoved: backend.setRecordingVolume(recCard.modelData.index, Math.round(value))
                                                            }
                                                        }

                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            Label {
                                                                text: qsTr("Capture from:")
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 11
                                                                color: win.mutedColor
                                                            }
                                                            Flow {
                                                                Layout.fillWidth: true
                                                                spacing: 6
                                                                Repeater {
                                                                    model: backend.sources
                                                                    delegate: OutlineButton {
                                                                        required property var modelData
                                                                        buttonHeight: 28
                                                                        leftPadding: 10
                                                                        rightPadding: 10
                                                                        text: modelData.description
                                                                        activeChoice: recCard.modelData.deviceName === modelData.name
                                                                        onClicked: backend.moveRecordingStream(recCard.modelData.index, modelData.name)
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            OproEmptyState {
                                                visible: backend.recordingStreams.length === 0
                                                titleText: qsTr("No active recording streams match the current filter.")
                                                surfaceColor: win.panelColor
                                                borderColor: win.borderColor
                                                mutedColor: win.mutedColor
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // =========================================================
                    // TAB 2: OUTPUT & INPUT DEVICES
                    // =========================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 2 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            ScrollView {
                                contentWidth: availableWidth
                                ColumnLayout {
                                    width: parent.width
                                    spacing: 14

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: win.compact ? 10 : 20
                                        Layout.bottomMargin: 24
                                        spacing: 14

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Output & Input Devices")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 22
                                                    font.weight: Font.Bold
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Switch default speakers and microphones, select physical ports, and run left/right speaker checks")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 13
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                            }
                                            CheckBox {
                                                text: qsTr("Show Monitor Sources")
                                                checked: backend.showMonitors
                                                onToggled: backend.showMonitors = checked
                                            }
                                        }

                                        OproCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Output Devices (Sinks)")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 14
                                                    font.weight: Font.DemiBold
                                                }
                                                PillBadge { labelText: qsTr("%Ln outputs", "", backend.sinkCount) }
                                            }

                                            Repeater {
                                                model: backend.sinks
                                                delegate: Rectangle {
                                                    id: sinkCard
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: sinkCol.implicitHeight + 20
                                                    radius: Math.min(8, theme.radius)
                                                    color: sinkCard.modelData.isDefault ? Qt.alpha(theme.accent, theme.light ? 0.10 : 0.14) : win.cardColor
                                                    border.width: 1
                                                    border.color: sinkCard.modelData.isDefault ? theme.accent : win.borderColor

                                                    ColumnLayout {
                                                        id: sinkCol
                                                        anchors.fill: parent
                                                        anchors.margins: 10
                                                        spacing: 8

                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            ColumnLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 2
                                                                RowLayout {
                                                                    spacing: 8
                                                                    Label {
                                                                        text: sinkCard.modelData.description
                                                                        textFormat: Text.PlainText
                                                                        font.pixelSize: 13
                                                                        font.weight: Font.DemiBold
                                                                    }
                                                                    PillBadge {
                                                                        visible: !!sinkCard.modelData.isDefault
                                                                        labelText: qsTr("Default")
                                                                        badgeColor: theme.accent
                                                                        textColor: theme.accentForeground
                                                                    }
                                                                    PillBadge {
                                                                        visible: (sinkCard.modelData.bus || "").length > 0
                                                                        labelText: String(sinkCard.modelData.bus || "").toUpperCase()
                                                                    }
                                                                }
                                                                Label {
                                                                    Layout.fillWidth: true
                                                                    text: sinkCard.modelData.name + (sinkCard.modelData.sampleSpec ? (" · " + sinkCard.modelData.sampleSpec) : "")
                                                                    textFormat: Text.PlainText
                                                                    font.pixelSize: 11
                                                                    color: win.mutedColor
                                                                    elide: Text.ElideRight
                                                                }
                                                            }
                                                        }

                                                        Flow {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            OutlineButton {
                                                                visible: !sinkCard.modelData.isDefault
                                                                text: qsTr("Set Default")
                                                                onClicked: backend.setDefaultSink(sinkCard.modelData.name)
                                                            }
                                                            OutlineButton {
                                                                text: qsTr("Test L")
                                                                onClicked: backend.playTestTone(sinkCard.modelData.name, "left")
                                                            }
                                                            OutlineButton {
                                                                text: qsTr("Test R")
                                                                onClicked: backend.playTestTone(sinkCard.modelData.name, "right")
                                                            }
                                                        }

                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            Slider {
                                                                Layout.fillWidth: true
                                                                from: 0
                                                                to: win.maxVolSlider
                                                                stepSize: 1
                                                                value: sinkCard.modelData.volumePercent
                                                                onMoved: backend.setSinkVolume(sinkCard.modelData.name, Math.round(value))
                                                            }
                                                            RowLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 8
                                                                PillBadge {
                                                                    Layout.preferredWidth: 54
                                                                    labelText: win.fmtInt(sinkCard.modelData.volumePercent, translator.language) + "%"
                                                                }
                                                                Item { Layout.fillWidth: true }
                                                                OutlineButton {
                                                                    text: sinkCard.modelData.mute ? qsTr("Unmute") : qsTr("Mute")
                                                                    destructive: !!sinkCard.modelData.mute
                                                                    onClicked: backend.setSinkMute(sinkCard.modelData.name, !sinkCard.modelData.mute)
                                                                }
                                                            }
                                                        }

                                                        Flow {
                                                            visible: (sinkCard.modelData.ports || []).length > 1
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            Repeater {
                                                                model: sinkCard.modelData.ports || []
                                                                delegate: OutlineButton {
                                                                    required property var modelData
                                                                    buttonHeight: 28
                                                                    text: modelData.description
                                                                    activeChoice: sinkCard.modelData.activePort === modelData.name
                                                                    enabled: modelData.available !== false
                                                                    onClicked: backend.setSinkPort(sinkCard.modelData.name, modelData.name)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        OproCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Input Devices (Microphones)")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 14
                                                    font.weight: Font.DemiBold
                                                }
                                                PillBadge { labelText: qsTr("%Ln inputs", "", backend.sourceCount) }
                                            }

                                            Repeater {
                                                model: backend.sources
                                                delegate: Rectangle {
                                                    id: srcCard
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: srcCol.implicitHeight + 20
                                                    radius: Math.min(8, theme.radius)
                                                    color: srcCard.modelData.isDefault ? Qt.alpha(win.okColor, theme.light ? 0.10 : 0.12) : win.cardColor
                                                    border.width: 1
                                                    border.color: srcCard.modelData.isDefault ? win.okColor : win.borderColor

                                                    ColumnLayout {
                                                        id: srcCol
                                                        anchors.fill: parent
                                                        anchors.margins: 10
                                                        spacing: 8

                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            ColumnLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 2
                                                                RowLayout {
                                                                    spacing: 8
                                                                    Label {
                                                                        text: srcCard.modelData.description
                                                                        textFormat: Text.PlainText
                                                                        font.pixelSize: 13
                                                                        font.weight: Font.DemiBold
                                                                    }
                                                                    PillBadge {
                                                                        visible: !!srcCard.modelData.isDefault
                                                                        labelText: qsTr("Default")
                                                                        badgeColor: Qt.alpha(win.okColor, 0.22)
                                                                        textColor: win.okColor
                                                                    }
                                                                    PillBadge {
                                                                        visible: !!srcCard.modelData.isMonitor
                                                                        labelText: qsTr("Monitor")
                                                                    }
                                                                }
                                                                Label {
                                                                    Layout.fillWidth: true
                                                                    text: srcCard.modelData.name
                                                                    textFormat: Text.PlainText
                                                                    font.pixelSize: 11
                                                                    color: win.mutedColor
                                                                    elide: Text.ElideRight
                                                                }
                                                            }
                                                        }

                                                        Flow {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            OutlineButton {
                                                                visible: !srcCard.modelData.isDefault
                                                                text: qsTr("Set Default")
                                                                onClicked: backend.setDefaultSource(srcCard.modelData.name)
                                                            }
                                                        }

                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            Slider {
                                                                Layout.fillWidth: true
                                                                from: 0
                                                                to: win.maxVolSlider
                                                                stepSize: 1
                                                                value: srcCard.modelData.volumePercent
                                                                onMoved: backend.setSourceVolume(srcCard.modelData.name, Math.round(value))
                                                            }
                                                            RowLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 8
                                                                PillBadge {
                                                                    Layout.preferredWidth: 54
                                                                    labelText: win.fmtInt(srcCard.modelData.volumePercent, translator.language) + "%"
                                                                }
                                                                Item { Layout.fillWidth: true }
                                                                OutlineButton {
                                                                    text: srcCard.modelData.mute ? qsTr("Unmute") : qsTr("Mute")
                                                                    destructive: !!srcCard.modelData.mute
                                                                    onClicked: backend.setSourceMute(srcCard.modelData.name, !srcCard.modelData.mute)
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
                    }
                }

                    // =========================================================
                    // TAB 3: HARDWARE PROFILES & BLUETOOTH CODECS
                    // =========================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 3 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            ScrollView {
                                contentWidth: availableWidth
                                ColumnLayout {
                                    width: parent.width
                                    spacing: 14

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: win.compact ? 10 : 20
                                        Layout.bottomMargin: 24
                                        spacing: 14

                                        RowLayout {
                                            Layout.fillWidth: true
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Hardware Profiles & Bluetooth Codecs")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 22
                                                    font.weight: Font.Bold
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Switch ALSA duplex/HDMI profiles, choose Bluetooth A2DP/LDAC/AAC/HFP modes, and calibrate A/V lip-sync latency offsets")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 13
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                            }
                                            PillBadge { labelText: qsTr("%Ln cards", "", backend.cardCount) }
                                        }

                                        Repeater {
                                            model: backend.cards
                                            delegate: OproCard {
                                                id: hwCard
                                                required property var modelData
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        RowLayout {
                                                            spacing: 8
                                                            Label {
                                                                text: hwCard.modelData.description
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 14
                                                                font.weight: Font.DemiBold
                                                            }
                                                            PillBadge {
                                                                labelText: hwCard.modelData.isBluetooth ? qsTr("Bluetooth") : String(hwCard.modelData.bus || "audio").toUpperCase()
                                                                badgeColor: hwCard.modelData.isBluetooth ? Qt.alpha(theme.accent, 0.20) : Qt.alpha(theme.foreground, 0.10)
                                                                textColor: hwCard.modelData.isBluetooth ? theme.accent : theme.foreground
                                                            }
                                                            PillBadge {
                                                                visible: (hwCard.modelData.codecBadge || "").length > 0
                                                                labelText: hwCard.modelData.codecBadge
                                                                badgeColor: Qt.alpha(win.okColor, 0.20)
                                                                textColor: win.okColor
                                                            }
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: qsTr("Active: %1").arg(hwCard.modelData.activeProfileDesc || hwCard.modelData.activeProfile)
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedColor
                                                            elide: Text.ElideRight
                                                        }
                                                    }
                                                }

                                                Flow {
                                                    id: profilesFlow
                                                    property bool showUnavailable: false
                                                    readonly property var allProfiles: hwCard.modelData.profiles || []
                                                    readonly property int unavailableCount: {
                                                        let n = 0
                                                        for (let i = 0; i < allProfiles.length; i++) {
                                                            if (allProfiles[i].available === false && !allProfiles[i].active)
                                                                n++
                                                        }
                                                        return n
                                                    }
                                                    readonly property var visibleProfiles: {
                                                        if (showUnavailable)
                                                            return allProfiles
                                                        const out = []
                                                        for (let i = 0; i < allProfiles.length; i++) {
                                                            const p = allProfiles[i]
                                                            if (p.available !== false || p.active)
                                                                out.push(p)
                                                        }
                                                        return out
                                                    }
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    Repeater {
                                                        model: profilesFlow.visibleProfiles
                                                        delegate: OutlineButton {
                                                            required property var modelData
                                                            buttonHeight: 30
                                                            text: modelData.codec
                                                                ? (modelData.codec + " · " + modelData.description)
                                                                : modelData.description
                                                            activeChoice: !!modelData.active
                                                            enabled: modelData.available !== false
                                                            onClicked: backend.setCardProfile(hwCard.modelData.name, modelData.name)
                                                        }
                                                    }
                                                    OutlineButton {
                                                        visible: profilesFlow.unavailableCount > 0
                                                        buttonHeight: 30
                                                        text: profilesFlow.showUnavailable
                                                            ? qsTr("Hide unavailable")
                                                            : qsTr("Show unavailable (%1)").arg(profilesFlow.unavailableCount)
                                                        onClicked: profilesFlow.showUnavailable = !profilesFlow.showUnavailable
                                                    }
                                                }

                                                ColumnLayout {
                                                    visible: (hwCard.modelData.ports || []).length > 0
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    Repeater {
                                                        model: hwCard.modelData.ports || []
                                                        delegate: ColumnLayout {
                                                            required property var modelData
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            RowLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 8
                                                                Label {
                                                                    Layout.fillWidth: true
                                                                    text: qsTr("Latency Offset (%1)").arg(modelData.description)
                                                                    textFormat: Text.PlainText
                                                                    font.pixelSize: 12
                                                                    color: win.mutedColor
                                                                    elide: Text.ElideRight
                                                                }
                                                                PillBadge {
                                                                    labelText: qsTr("%1 ms").arg(win.fmtInt(modelData.latencyOffsetMs, translator.language))
                                                                }
                                                            }
                                                            Flow {
                                                                Layout.fillWidth: true
                                                                spacing: 6
                                                                OutlineButton {
                                                                    buttonHeight: 28
                                                                    text: "-10 ms"
                                                                    onClicked: backend.setCardPortLatencyOffset(hwCard.modelData.name, modelData.name, Math.max(-500, modelData.latencyOffsetMs - 10))
                                                                }
                                                                OutlineButton {
                                                                    buttonHeight: 28
                                                                    text: "+10 ms"
                                                                    onClicked: backend.setCardPortLatencyOffset(hwCard.modelData.name, modelData.name, Math.min(1000, modelData.latencyOffsetMs + 10))
                                                                }
                                                                OutlineButton {
                                                                    buttonHeight: 28
                                                                    text: qsTr("Reset")
                                                                    onClicked: backend.setCardPortLatencyOffset(hwCard.modelData.name, modelData.name, 0)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Label {
                                            visible: backend.cardCount === 0
                                            text: qsTr("No audio cards reported.")
                                            textFormat: Text.PlainText
                                            font.pixelSize: 12
                                            color: win.mutedColor
                                        }
                                    }
                                }
                            }
                    }
                }

                    // =========================================================
                    // TAB 4: STUDIO & ENGINE
                    // =========================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 4 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            ScrollView {
                                contentWidth: availableWidth
                                ColumnLayout {
                                    width: parent.width
                                    spacing: 14

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: win.compact ? 10 : 20
                                        Layout.bottomMargin: 24
                                        spacing: 14

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("PipeWire Studio & Audio Engine")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 22
                                                font.weight: Font.Bold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Tune PipeWire sample rate and buffer quantum for ultra-low latency or stability, launch EasyEffects EQ/DSP, or restart the audio stack")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 13
                                                color: win.mutedColor
                                                wrapMode: Text.Wrap
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }

                                        OproCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        text: backend.serverName.length > 0 ? backend.serverName : qsTr("PipeWire Daemon")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 14
                                                        font.weight: Font.DemiBold
                                                    }
                                                    Label {
                                                        text: backend.sampleSpec.length > 0 ? backend.sampleSpec : qsTr("Adaptive sample clock")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                    }
                                                }
                                                PillBadge {
                                                    labelText: qsTr("Est. %1 ms").arg(backend.estimatedLatencyMs)
                                                    badgeColor: Qt.alpha(theme.accent, 0.20)
                                                    textColor: theme.accent
                                                }
                                            }
                                        }

                                        OproCard {
                                            Label {
                                                text: qsTr("Sample Rate Override (clock.force-rate)")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 14
                                                font.weight: Font.DemiBold
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Repeater {
                                                    model: [
                                                        { val: 0, label: qsTr("Auto") },
                                                        { val: 44100, label: "44.1 kHz" },
                                                        { val: 48000, label: "48 kHz" },
                                                        { val: 88200, label: "88.2 kHz" },
                                                        { val: 96000, label: "96 kHz" },
                                                        { val: 192000, label: "192 kHz" }
                                                    ]
                                                    delegate: OutlineButton {
                                                        required property var modelData
                                                        text: modelData.label
                                                        activeChoice: backend.forceRate === modelData.val
                                                        onClicked: backend.setClockForceRate(modelData.val)
                                                    }
                                                }
                                            }
                                        }

                                        OproCard {
                                            Label {
                                                text: qsTr("Buffer Quantum (clock.force-quantum)")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 14
                                                font.weight: Font.DemiBold
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Repeater {
                                                    model: [
                                                        { val: 0, label: qsTr("Auto") },
                                                        { val: 64, label: "64 (Low)" },
                                                        { val: 128, label: "128" },
                                                        { val: 256, label: "256" },
                                                        { val: 512, label: "512" },
                                                        { val: 1024, label: "1024 (Safe)" },
                                                        { val: 2048, label: "2048" }
                                                    ]
                                                    delegate: OutlineButton {
                                                        required property var modelData
                                                        text: modelData.label
                                                        activeChoice: backend.forceQuantum === modelData.val
                                                        onClicked: backend.setClockForceQuantum(modelData.val)
                                                    }
                                                }
                                            }
                                        }

                                        OproCard {
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("DSP Equalizer & Microphone Noise Suppression")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 14
                                                        font.weight: Font.DemiBold
                                                        wrapMode: Text.Wrap
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: backend.easyeffectsAvailable
                                                            ? qsTr("EasyEffects is installed for multiband EQ, compressor, and RNNoise DSP.")
                                                            : qsTr("Install EasyEffects from Opro Store for parametric EQ, compressor, and noise suppression.")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        wrapMode: Text.Wrap
                                                    }
                                                }
                                                AccentButton {
                                                    text: backend.easyeffectsAvailable ? qsTr("Open EasyEffects") : qsTr("Install EasyEffects")
                                                    onClicked: backend.launchOrInstallEasyEffects()
                                                }
                                            }
                                        }

                                        OproCard {
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Reset User Audio Stack")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 14
                                                        font.weight: Font.DemiBold
                                                        wrapMode: Text.Wrap
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Restart pipewire, pipewire-pulse, and wireplumber user services if Bluetooth or audio devices stall.")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        wrapMode: Text.Wrap
                                                    }
                                                }
                                                OutlineButton {
                                                    destructive: true
                                                    text: qsTr("Restart Audio Stack...")
                                                    onClicked: restartDialog.open()
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }
                }

                // =========================================================
                // COLLAPSIBLE LIVE COMMAND LOG DRAWER
                // =========================================================
                Rectangle {
                    visible: backend.logDrawerOpen
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: win.borderColor
                }
                Rectangle {
                    visible: backend.logDrawerOpen
                    Layout.fillWidth: true
                    Layout.preferredHeight: 196
                    color: win.panelColor

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Live Audio Command Output")
                                textFormat: Text.PlainText
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                            OutlineButton {
                                buttonHeight: 28
                                text: qsTr("Clear")
                                onClicked: backend.clearLiveLog()
                            }
                            OutlineButton {
                                buttonHeight: 28
                                text: qsTr("Close")
                                onClicked: backend.logDrawerOpen = false
                            }
                        }
                        ScrollView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            TextArea {
                                readOnly: true
                                selectByMouse: true
                                text: backend.liveLogText.length > 0 ? backend.liveLogText : qsTr("Command output will appear here.")
                                textFormat: TextEdit.PlainText
                                font.family: "monospace"
                                font.pixelSize: 12
                                color: theme.foreground
                                background: Rectangle {
                                    color: win.cardColor
                                    radius: Math.min(6, theme.radius)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // DIALOGS
    // =========================================================================

    Dialog {
        id: restartDialog
        objectName: "restartDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 440
        padding: 20
        title: qsTr("Restart Audio Services?")
        Material.elevation: 0

        header: OproDialogHeader { titleText: restartDialog.title; rightToLeft: win.rightToLeft }
        background: Rectangle {
            color: theme.background
            radius: Math.min(10, theme.radius)
            border.width: 1
            border.color: win.borderColor
        }
        contentItem: Label {
            Accessible.role: Accessible.Dialog
            Accessible.name: title
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            text: qsTr("Restart PipeWire, pipewire-pulse, and WirePlumber user services? Active audio streams will pause briefly.")
            textFormat: Text.PlainText
            font.pixelSize: 13
            wrapMode: Text.Wrap
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            OutlineButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Cancel")
                onClicked: restartDialog.close()
            }
            AccentButton {
                accentColor: win.dangerColor
                text: qsTr("Restart")
                onClicked: {
                    restartDialog.close()
                    backend.restartAudioStack()
                }
            }
        }
    }

    Dialog {
        id: helpDialog
        objectName: "helpDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 500
        padding: 20
        title: qsTr("Keyboard Shortcuts")
        Material.elevation: 0

        header: OproDialogHeader { titleText: helpDialog.title; rightToLeft: win.rightToLeft }
        background: Rectangle {
            color: theme.background
            radius: Math.min(10, theme.radius)
            border.width: 1
            border.color: win.borderColor
        }
        contentItem: ColumnLayout {
            Accessible.role: Accessible.Dialog
            Accessible.name: title
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            spacing: 8
            Repeater {
                model: [
                    { key: "1 – 5", desc: qsTr("Switch between Overview, App Mixer, Devices, Profiles & BT, Studio") },
                    { key: "/ or Ctrl+F", desc: qsTr("Focus stream filter input") },
                    { key: "M", desc: qsTr("Toggle mute on the default output device") },
                    { key: "R", desc: qsTr("Refresh PipeWire devices, streams, and profiles") },
                    { key: "L", desc: qsTr("Toggle live output log drawer") },
                    { key: "Esc", desc: qsTr("Close open dialog, log drawer, or unfocus input") },
                    { key: "?", desc: qsTr("Show keyboard shortcuts") },
                    { key: "Q / Ctrl+Q", desc: qsTr("Quit Opro Audio") }
                ]
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 12
                    PillBadge {
                        Layout.preferredWidth: 108
                        labelText: modelData.key
                    }
                    Label {
                        Layout.fillWidth: true
                        text: modelData.desc
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignLeft
                    }
                }
            }
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            AccentButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Close")
                onClicked: helpDialog.close()
            }
        }
    }

    // =========================================================================
    // WINDOW SHORTCUTS
    // =========================================================================
    Shortcut { sequence: "1"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "overview" }
    Shortcut { sequence: "2"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "apps" }
    Shortcut { sequence: "3"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "devices" }
    Shortcut { sequence: "4"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "profiles" }
    Shortcut { sequence: "5"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "studio" }
    Shortcut { sequence: "/"; enabled: !win.typing && !win.anyModalOpen; onActivated: win.focusSearchField() }
    Shortcut { sequence: "Ctrl+F"; onActivated: win.focusSearchField() }
    Shortcut { sequence: "M"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.toggleDefaultSinkMute() }
    Shortcut { sequence: "L"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.logDrawerOpen = !backend.logDrawerOpen }
    Shortcut { sequence: "R"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.refreshAll() }
    Shortcut { sequence: "?"; enabled: !win.typing && !win.anyModalOpen; onActivated: helpDialog.open() }
    Shortcut { sequence: "Q"; enabled: !win.typing && !win.anyModalOpen; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (restartDialog.opened) { restartDialog.close(); return }
            if (helpDialog.opened) { helpDialog.close(); return }
            if (backend.logDrawerOpen) { backend.logDrawerOpen = false; return }
            if (win.typing)
                sidebar.forceActiveFocus()
        }
    }
}
