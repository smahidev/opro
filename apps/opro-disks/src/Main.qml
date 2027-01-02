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
        property var analyzerFilterField: null
        property var driveSearchField: null
    }

    id: win
    objectName: "mainWindow"
    width: 1180
    height: 760
    minimumWidth: 640
    minimumHeight: 420
    visible: true
    title: qsTr("Opro Disks")
    color: theme.background

    readonly property bool compact: width < 820

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property bool typing: activeFocusItem !== null
        && (activeFocusItem instanceof TextField
            || activeFocusItem instanceof TextArea
            || activeFocusItem instanceof TextInput)
    readonly property bool anyModalOpen: luksDialog.opened
        || formatDialog.opened
        || trashDialog.opened
        || flashDialog.opened
        || trimDialog.opened
        || helpDialog.opened

    readonly property color panelColor: Qt.tint(theme.background, Qt.alpha(theme.foreground, theme.light ? 0.04 : 0.05))
    readonly property color cardColor: Qt.tint(theme.background, Qt.alpha(theme.foreground, theme.light ? 0.06 : 0.08))
    readonly property color borderColor: Qt.alpha(theme.foreground, 0.14)
    readonly property color mutedColor: Qt.alpha(theme.foreground, 0.62)
    readonly property color dangerColor: theme.colors.red ? theme.colors.red : "#f7768e"
    readonly property color okColor: theme.colors.green ? theme.colors.green : "#73daca"
    readonly property color warnColor: theme.colors.yellow ? theme.colors.yellow : "#e0af68"
    readonly property color accentAltColor: theme.colors.magenta ? theme.colors.magenta : "#bb9af7"

    readonly property int tabIndex: {
        switch (backend.activeTab) {
        case "drives": return 1
        case "analyzer": return 2
        case "health": return 3
        case "flasher": return 4
        default: return 0
        }
    }

    function fmtInt(val, _lang) {
        return Number(val).toLocaleString(Qt.locale(), "f", 0)
    }

    function fmtBytes(bytes) {
        const b = Number(bytes || 0)
        if (b <= 0) return "0 B"
        if (b < 1024) return win.fmtInt(b, translator.language) + " B"
        if (b < 1048576) return (b / 1024.0).toLocaleString(Qt.locale(), "f", 1) + " KiB"
        if (b < 1073741824) return (b / 1048576.0).toLocaleString(Qt.locale(), "f", 1) + " MiB"
        if (b < 1099511627776) return (b / 1073741824.0).toLocaleString(Qt.locale(), "f", 1) + " GiB"
        return (b / 1099511627776.0).toLocaleString(Qt.locale(), "f", 2) + " TiB"
    }

    function focusSearchField() {
        if (backend.activeTab === "analyzer")
            (oproControls.analyzerFilterField || win.oproDummyControl).forceActiveFocus();
        else if (backend.activeTab === "drives")
            (oproControls.driveSearchField || win.oproDummyControl).forceActiveFocus();
    }

    function segmentColorFor(part, index) {
        if (part.isSystem)
            return theme.accent
        if (part.isLuks || part.isCrypt)
            return win.accentAltColor
        if (part.mounted)
            return win.okColor
        const palette = [
            theme.colors.cyan ? theme.colors.cyan : "#7dcfff",
            win.warnColor,
            Qt.alpha(theme.foreground, 0.28)
        ]
        return palette[index % palette.length]
    }

    property string driveFilter: ""

    function matchingDrives() {
        const needle = win.driveFilter.trim().toLowerCase()
        if (!needle)
            return backend.drives
        return backend.drives.filter(function(d) {
            return String(d.model || "").toLowerCase().indexOf(needle) >= 0
                || String(d.path || "").toLowerCase().indexOf(needle) >= 0
                || String(d.transport || "").toLowerCase().indexOf(needle) >= 0
        })
    }

    component OutlineButton: OproOutlineButton { buttonHeight: 34 }
    component AccentButton: OproAccentButton { buttonHeight: 34 }
    component PillBadge: OproPillBadge {}

    Connections {
        target: filePicker
        function onPicked(requestId, path) {
            if (requestId === "pickAnalyzeDir")
                backend.scanDirectory(path)
            else if (requestId === "pickIsoImage")
                backend.setFlashImage(path)
        }
        function onFailed(requestId, error) {
            if (requestId === "pickAnalyzeDir" || requestId === "pickIsoImage")
                backend.showNotice(error, true)
        }
    }

    Item {
        id: root
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // Left Navigation Sidebar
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
                            source: "qrc:/opro-disks.svg"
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
                                text: qsTr("Opro Disks")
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
                                text: backend.rootUsedPercent > 0
                                    ? qsTr("%1% root used").arg(win.fmtInt(backend.rootUsedPercent, translator.language))
                                    : qsTr("%Ln drives", "", backend.driveCount)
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
                            { key: "drives", title: qsTr("Drives & Partitions"), icon: "\u25a3", count: backend.driveCount },
                            { key: "analyzer", title: qsTr("Storage Analyzer"), icon: "\u25d4", count: backend.analyzerAllCount },
                            { key: "health", title: qsTr("Health & SMART"), icon: "\u2665", count: backend.driveCount },
                            { key: "flasher", title: qsTr("USB Flasher"), icon: "\u238b", count: backend.removableCount }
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

                    // Live Storage Summary Card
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
                                    text: qsTr("Root Volume")
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                    horizontalAlignment: Text.AlignLeft
                                }
                                PillBadge {
                                    labelText: win.fmtInt(backend.rootUsedPercent, translator.language) + "%"
                                    badgeColor: backend.rootUsedPercent >= 88
                                        ? Qt.alpha(win.dangerColor, 0.22)
                                        : (backend.rootUsedPercent >= 75 ? Qt.alpha(win.warnColor, 0.22) : Qt.alpha(win.okColor, 0.20))
                                    textColor: backend.rootUsedPercent >= 88
                                        ? win.dangerColor
                                        : (backend.rootUsedPercent >= 75 ? win.warnColor : win.okColor)
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Mounted Volumes")
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                    horizontalAlignment: Text.AlignLeft
                                }
                                Label {
                                    text: win.fmtInt(backend.mountedVolumeCount, translator.language)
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

            // Main Content Column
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
                                            titleText: qsTr("Disks & Storage Overview")
                                            subtitleText: qsTr("Inspect physical drives, manage LUKS & mounts, analyze disk usage, check SMART health, and flash USB ISOs")
                                            badgeVisible: backend.busy || backend.analyzerScanning
                                            badgeText: qsTr("Working...")
                                            mutedColor: win.mutedColor
                                        }

                                        // 4 Metric Summary Cards
                                        GridLayout {
                                            Layout.fillWidth: true
                                            columns: win.width < 1100 ? 2 : 4
                                            columnSpacing: 12
                                            rowSpacing: 12

                                            OproCard {
                                                Layout.fillHeight: true
                                                Layout.alignment: Qt.AlignTop
                                                Label { text: qsTr("Root Storage"); textFormat: Text.PlainText; font.pixelSize: 12; color: win.mutedColor }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: win.fmtInt(backend.rootUsedPercent, translator.language) + "%"
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 20
                                                    font.weight: Font.Bold
                                                    color: backend.rootUsedPercent >= 88 ? win.dangerColor : theme.accent
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: backend.rootSummaryText.length > 0 ? backend.rootSummaryText : qsTr("Scanning...")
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
                                                Label { text: qsTr("Physical Drives"); textFormat: Text.PlainText; font.pixelSize: 12; color: win.mutedColor }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("%Ln drives", "", backend.driveCount)
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 20
                                                    font.weight: Font.Bold
                                                    color: win.okColor
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("%Ln volumes", "", backend.mountedVolumeCount)
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    elide: Text.ElideRight
                                                }
                                                Item { Layout.fillHeight: true }
                                            }

                                            OproCard {
                                                Layout.fillHeight: true
                                                Layout.alignment: Qt.AlignTop
                                                Label { text: qsTr("Drive Thermal"); textFormat: Text.PlainText; font.pixelSize: 12; color: win.mutedColor }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: backend.hottestDriveTempC > 0
                                                        ? qsTr("%1 °C").arg(win.fmtInt(backend.hottestDriveTempC, translator.language))
                                                        : qsTr("N/A")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 20
                                                    font.weight: Font.Bold
                                                    color: backend.hottestDriveTempC >= 70 ? win.dangerColor : win.accentAltColor
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: backend.smartctlAvailable ? qsTr("smartctl ready") : qsTr("NVMe sysfs telemetry")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    elide: Text.ElideRight
                                                }
                                                Item { Layout.fillHeight: true }
                                            }

                                            OproCard {
                                                Layout.fillHeight: true
                                                Layout.alignment: Qt.AlignTop
                                                Label { text: qsTr("Removable USB"); textFormat: Text.PlainText; font.pixelSize: 12; color: win.mutedColor }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: win.fmtInt(backend.removableCount, translator.language)
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 20
                                                    font.weight: Font.Bold
                                                    color: backend.removableCount > 0 ? win.okColor : win.mutedColor
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: backend.removableCount > 0 ? qsTr("Ready to flash or eject") : qsTr("No USB media attached")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    elide: Text.ElideRight
                                                }
                                                Item { Layout.fillHeight: true }
                                            }
                                        }

                                        // Quick Actions Card
                                        OproCard {
                                            Label {
                                                text: qsTr("Quick Actions")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 14
                                                font.weight: Font.DemiBold
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                AccentButton {
                                                    text: qsTr("Manage Partitions")
                                                    onClicked: backend.activeTab = "drives"
                                                }
                                                OutlineButton {
                                                    text: qsTr("Analyze Storage")
                                                    onClicked: backend.activeTab = "analyzer"
                                                }
                                                OutlineButton {
                                                    text: qsTr("Health & TRIM")
                                                    onClicked: backend.activeTab = "health"
                                                }
                                                OutlineButton {
                                                    text: qsTr("Flash USB ISO")
                                                    onClicked: backend.activeTab = "flasher"
                                                }
                                            }
                                        }

                                        // Physical Drives Summary Card
                                        OproCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Connected Drives")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 14
                                                    font.weight: Font.DemiBold
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                OutlineButton {
                                                    text: qsTr("Inspect All")
                                                    onClicked: backend.activeTab = "drives"
                                                }
                                            }
                                            Repeater {
                                                model: backend.drives
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: ovDrvRow.implicitHeight + 20
                                                    radius: Math.min(8, theme.radius)
                                                    color: win.cardColor
                                                    border.width: 1
                                                    border.color: win.borderColor

                                                    RowLayout {
                                                        id: ovDrvRow
                                                        anchors.fill: parent
                                                        anchors.margins: 10
                                                        spacing: 12
                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 2
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: modelData.model + " (" + modelData.path + ")"
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 13
                                                                font.weight: Font.DemiBold
                                                                elide: Text.ElideRight
                                                                horizontalAlignment: Text.AlignLeft
                                                            }
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: modelData.mediaKind + " · " + modelData.sizeText
                                                                    + " · " + qsTr("%Ln partitions", "", modelData.partitionCount)
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 12
                                                                color: win.mutedColor
                                                                elide: Text.ElideRight
                                                                horizontalAlignment: Text.AlignLeft
                                                            }
                                                        }
                                                        PillBadge {
                                                            visible: modelData.tempC > 0
                                                            labelText: qsTr("%1 °C").arg(win.fmtInt(modelData.tempC, translator.language))
                                                        }
                                                        PillBadge {
                                                            readonly property bool emptyRemovable: modelData.removable && Number(modelData.sizeBytes || 0) === 0
                                                            labelText: modelData.hasSystemMount
                                                                ? qsTr("System")
                                                                : (emptyRemovable
                                                                    ? qsTr("Empty Slot")
                                                                    : (modelData.removable ? qsTr("Removable") : qsTr("Internal")))
                                                            badgeColor: modelData.hasSystemMount
                                                                ? Qt.alpha(theme.accent, 0.20)
                                                                : (emptyRemovable
                                                                    ? Qt.alpha(theme.foreground, 0.08)
                                                                    : Qt.alpha(win.okColor, 0.20))
                                                            textColor: modelData.hasSystemMount
                                                                ? theme.accent
                                                                : (emptyRemovable ? win.mutedColor : win.okColor)
                                                        }
                                                        OutlineButton {
                                                            text: qsTr("Open")
                                                            onClicked: {
                                                                backend.selectDrive(modelData.path)
                                                                backend.activeTab = "drives"
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                            Label {
                                                visible: backend.driveCount === 0
                                                text: qsTr("No block storage devices detected.")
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
                    // TAB 1: DRIVES & PARTITIONS
                    // =========================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 1 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.margins: win.compact ? 10 : 20
                                    spacing: 12

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Drives & Partitions")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 22
                                                font.weight: Font.Bold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Inspect partition layout, mounts, LUKS encryption, or non-system volumes")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 13
                                                color: win.mutedColor
                                                wrapMode: Text.Wrap
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }
                                        TextField {
                                            id: driveSearchField
                                            objectName: "driveSearchField"
                                            Component.onCompleted: oproControls.driveSearchField = driveSearchField
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Filter drives...")
                                            Accessible.name: placeholderText
                                            text: win.driveFilter
                                            onTextChanged: win.driveFilter = text
                                        }
                                    }

                                    // Drive Selector Strip
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10
                                        Repeater {
                                            model: win.matchingDrives()
                                            delegate: Rectangle {
                                                required property var modelData
                                                readonly property bool isSel: backend.selectedDrivePath === modelData.path
                                                Layout.fillWidth: true
                                                implicitHeight: drvBtnCol.implicitHeight + 20
                                                radius: Math.min(8, theme.radius)
                                                color: isSel ? Qt.alpha(theme.accent, theme.light ? 0.14 : 0.18) : win.panelColor
                                                border.width: 1
                                                border.color: isSel ? theme.accent : win.borderColor

                                                ColumnLayout {
                                                    id: drvBtnCol
                                                    anchors.fill: parent
                                                    anchors.margins: 10
                                                    spacing: 4
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 6
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.model
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                            color: isSel ? theme.accent : theme.foreground
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        PillBadge {
                                                            labelText: modelData.noMedia ? qsTr("No Media") : modelData.sizeText
                                                        }
                                                    }
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 6
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.path + " · " + modelData.mediaKind
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 11
                                                            color: win.mutedColor
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        OutlineButton {
                                                            visible: (modelData.removable || modelData.hotplug || modelData.transport === "usb")
                                                                && !modelData.hasSystemMount && !modelData.noMedia
                                                            buttonHeight: 26
                                                            leftPadding: 10
                                                            rightPadding: 10
                                                            text: qsTr("Eject")
                                                            onClicked: backend.ejectDrive(modelData.path)
                                                        }
                                                    }
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    z: -1
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: backend.selectDrive(modelData.path)
                                                }
                                            }
                                        }
                                    }

                                    // Proportional Partition Map Card
                                    OproCard {
                                        visible: backend.selectedDrivePath.length > 0
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Partition Map: %1").arg(backend.selectedDrive.path || "")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 14
                                                font.weight: Font.DemiBold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                text: backend.selectedDrive.sizeText || ""
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 44
                                            spacing: 4
                                            Repeater {
                                                model: backend.selectedDrive.partitions || []
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    required property int index
                                                    readonly property real driveTotal: Math.max(1, Number(backend.selectedDrive.sizeBytes || 1))
                                                    readonly property real ratio: Math.max(0.11, Number(modelData.sizeBytes || 0) / driveTotal)
                                                    readonly property bool selectedPart: backend.selectedPartitionPath === modelData.path
                                                    visible: !modelData.isCrypt
                                                    Layout.fillHeight: true
                                                    Layout.fillWidth: true
                                                    Layout.preferredWidth: Math.max(40, Math.round(ratio * 1000))
                                                    radius: Math.min(6, theme.radius)
                                                    color: Qt.alpha(win.segmentColorFor(modelData, index), selectedPart ? 0.34 : 0.18)
                                                    border.width: selectedPart ? 2 : 1
                                                    border.color: selectedPart ? theme.accent : win.segmentColorFor(modelData, index)

                                                    ColumnLayout {
                                                        anchors.fill: parent
                                                        anchors.margins: 5
                                                        spacing: 1
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.name
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 11
                                                            font.weight: Font.DemiBold
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignHCenter
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: (modelData.fstype || "raw") + " · " + modelData.sizeText
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 10
                                                            color: win.mutedColor
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignHCenter
                                                        }
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: backend.selectPartition(modelData.path)
                                                    }
                                                }
                                            }
                                            Label {
                                                visible: !backend.selectedDrive.partitions || backend.selectedDrive.partitions.length === 0
                                                text: qsTr("No partitions on this device.")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                            }
                                        }
                                    }

                                    // Partitions List + Actions
                                    ListView {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        clip: true
                                        spacing: 8
                                        model: backend.selectedDrive.partitions || []

                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool selectedPart: backend.selectedPartitionPath === modelData.path
                                            width: ListView.view.width
                                            implicitHeight: partCol.implicitHeight + 24
                                            radius: Math.min(8, theme.radius)
                                            color: selectedPart ? Qt.alpha(theme.accent, theme.light ? 0.08 : 0.12) : win.panelColor
                                            border.width: 1
                                            border.color: selectedPart ? theme.accent : win.borderColor

                                            ColumnLayout {
                                                id: partCol
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 8

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Flow {
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            Label {
                                                                text: (modelData.isCrypt ? "↳ " : "") + modelData.path
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 13
                                                                font.weight: Font.DemiBold
                                                            }
                                                            PillBadge {
                                                                visible: (modelData.fstype || "").length > 0
                                                                labelText: modelData.fstype
                                                            }
                                                            PillBadge {
                                                                visible: (modelData.label || "").length > 0
                                                                labelText: modelData.label
                                                            }
                                                            PillBadge {
                                                                visible: modelData.isSystem
                                                                labelText: qsTr("System Protected")
                                                                badgeColor: Qt.alpha(theme.accent, 0.20)
                                                                textColor: theme.accent
                                                            }
                                                            PillBadge {
                                                                visible: modelData.mounted
                                                                labelText: modelData.mountpoint
                                                                badgeColor: Qt.alpha(win.okColor, 0.18)
                                                                textColor: win.okColor
                                                            }
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.sizeText
                                                                + (modelData.usagePercent > 0
                                                                    ? (" · " + qsTr("%1 used (%2%)").arg(modelData.usedText).arg(win.fmtInt(modelData.usagePercent, translator.language)))
                                                                    : "")
                                                                + (modelData.uuid ? (" · UUID " + modelData.uuid) : "")
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 11
                                                            color: win.mutedColor
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }

                                                    // Partition Controls
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 6
                                                        OutlineButton {
                                                            visible: modelData.mounted && modelData.mountpoint !== "[SWAP]"
                                                            text: qsTr("Open")
                                                            onClicked: backend.openMountpoint(modelData.mountpoint)
                                                        }
                                                        AccentButton {
                                                            visible: !modelData.mounted && !modelData.isLuks && modelData.sizeBytes > 0
                                                            text: qsTr("Mount")
                                                            onClicked: backend.mountPartition(modelData.path)
                                                        }
                                                        OutlineButton {
                                                            visible: modelData.mounted && !modelData.isSystem
                                                            text: qsTr("Unmount")
                                                            onClicked: backend.unmountPartition(modelData.path)
                                                        }
                                                        AccentButton {
                                                            visible: modelData.isLuks && !modelData.luksUnlocked
                                                            text: qsTr("Unlock LUKS")
                                                            onClicked: {
                                                                luksDialog.targetDevice = modelData.path
                                                                luksDialog.open()
                                                            }
                                                        }
                                                        OutlineButton {
                                                            visible: modelData.isLuks && modelData.luksUnlocked && !modelData.isSystem
                                                            text: qsTr("Lock LUKS")
                                                            onClicked: backend.lockLuks(modelData.path)
                                                        }
                                                        OutlineButton {
                                                            visible: !modelData.mounted && !modelData.isSystem && !modelData.luksUnlocked && !modelData.isCrypt
                                                            destructive: true
                                                            text: qsTr("Format...")
                                                            onClicked: {
                                                                formatDialog.targetDevice = modelData.path
                                                                formatDialog.targetShortName = modelData.name
                                                                formatDialog.open()
                                                            }
                                                        }
                                                    }
                                                }

                                                Rectangle {
                                                    visible: modelData.usagePercent > 0
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 6
                                                    radius: 3
                                                    color: Qt.alpha(theme.foreground, 0.10)
                                                    Rectangle {
                                                        width: Math.max(6, Math.round(parent.width * Math.min(100, modelData.usagePercent) / 100.0))
                                                        height: parent.height
                                                        radius: 3
                                                        color: modelData.usagePercent >= 88 ? win.dangerColor : theme.accent
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                z: -1
                                                onClicked: backend.selectPartition(modelData.path)
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // =========================================================
                    // TAB 2: STORAGE ANALYZER
                    // =========================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 2 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.margins: win.compact ? 10 : 20
                                    spacing: 12

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Storage Usage Analyzer")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 22
                                                font.weight: Font.Bold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Explore largest folders and caches on disk with safe move-to-Trash cleanup")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 13
                                                color: win.mutedColor
                                                elide: Text.ElideRight
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            OutlineButton {
                                                text: qsTr("Browse Folder...")
                                                onClicked: filePicker.pickDirectory("pickAnalyzeDir", qsTr("Choose Folder to Analyze"), backend.analyzerPath)
                                            }
                                            OutlineButton {
                                                text: qsTr("Up")
                                                enabled: backend.analyzerPath !== "/"
                                                onClicked: backend.navigateUp()
                                            }
                                            AccentButton {
                                                visible: !backend.analyzerScanning
                                                text: qsTr("Rescan")
                                                onClicked: backend.scanDirectory(backend.analyzerPath)
                                            }
                                            OutlineButton {
                                                visible: backend.analyzerScanning
                                                destructive: true
                                                text: qsTr("Cancel")
                                                onClicked: backend.cancelScan()
                                            }
                                        }
                                    }

                                    // Breadcrumb + Filter Bar
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Repeater {
                                                model: backend.analyzerBreadcrumbs
                                                delegate: OutlineButton {
                                                    required property var modelData
                                                    buttonHeight: 28
                                                    leftPadding: 10
                                                    rightPadding: 10
                                                    text: modelData.label
                                                    onClicked: backend.scanDirectory(modelData.path)
                                                }
                                            }
                                            PillBadge {
                                                labelText: backend.analyzerTotalText.length > 0 ? backend.analyzerTotalText : "0 B"
                                                badgeColor: Qt.alpha(theme.accent, 0.20)
                                                textColor: theme.accent
                                            }
                                        }
                                        TextField {
                                            id: analyzerFilterField
                                            objectName: "analyzerFilterField"
                                            Component.onCompleted: oproControls.analyzerFilterField = analyzerFilterField
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Filter folders...")
                                            text: backend.analyzerFilter
                                            onTextChanged: backend.analyzerFilter = text
                                        }
                                    }

                                    // Cache & Cleanup Insights Strip
                                    OproCard {
                                        visible: backend.cacheInsights.length > 0
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("System & User Caches")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                            }
                                            Label {
                                                text: qsTr("Quick cleanup entry points")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 11
                                                color: win.mutedColor
                                            }
                                        }
                                        GridLayout {
                                            Layout.fillWidth: true
                                            columns: win.compact ? 2 : 3
                                            columnSpacing: 8
                                            rowSpacing: 8
                                            Repeater {
                                                model: backend.cacheInsights
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: cCol.implicitHeight + 16
                                                    radius: Math.min(8, theme.radius)
                                                    color: win.cardColor
                                                    border.width: 1
                                                    border.color: win.borderColor

                                                    ColumnLayout {
                                                        id: cCol
                                                        anchors.fill: parent
                                                        anchors.margins: 8
                                                        spacing: 4
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.label
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            font.weight: Font.DemiBold
                                                            elide: Text.ElideRight
                                                        }
                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: modelData.sizeText
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 13
                                                                font.weight: Font.Bold
                                                                color: theme.accent
                                                            }
                                                            OutlineButton {
                                                                buttonHeight: 26
                                                                leftPadding: 8
                                                                rightPadding: 8
                                                                text: modelData.kind === "store" ? qsTr("Clean") : qsTr("Explore")
                                                                onClicked: {
                                                                    if (modelData.kind === "store")
                                                                        backend.openStoreForCleanup()
                                                                    else
                                                                        backend.scanDirectory(modelData.path)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Directory Entries List
                                    ListView {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        clip: true
                                        spacing: 6
                                        model: backend.analyzerEntries

                                        delegate: Rectangle {
                                            required property var modelData
                                            width: ListView.view.width
                                            implicitHeight: anRow.implicitHeight + 20
                                            radius: Math.min(8, theme.radius)
                                            color: win.panelColor
                                            border.width: 1
                                            border.color: win.borderColor

                                            ColumnLayout {
                                                id: anRow
                                                anchors.fill: parent
                                                anchors.margins: 10
                                                spacing: 8

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    PillBadge {
                                                        Layout.preferredWidth: 54
                                                        labelText: win.fmtInt(modelData.percent, translator.language) + "%"
                                                        badgeColor: modelData.percent >= 35
                                                            ? Qt.alpha(win.warnColor, 0.22)
                                                            : Qt.alpha(theme.accent, 0.18)
                                                        textColor: modelData.percent >= 35 ? win.warnColor : theme.accent
                                                    }
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 4
                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: modelData.name
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 13
                                                                font.weight: Font.DemiBold
                                                                elide: Text.ElideRight
                                                                horizontalAlignment: Text.AlignLeft
                                                            }
                                                            Label {
                                                                text: modelData.sizeText
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 13
                                                                font.weight: Font.Bold
                                                                color: theme.foreground
                                                            }
                                                        }
                                                        Rectangle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: 5
                                                            radius: 2
                                                            color: Qt.alpha(theme.foreground, 0.10)
                                                            Rectangle {
                                                                width: Math.max(4, Math.round(parent.width * Math.min(100, modelData.percent) / 100.0))
                                                                height: parent.height
                                                                radius: 2
                                                                color: modelData.percent >= 35 ? win.warnColor : theme.accent
                                                            }
                                                        }
                                                    }
                                                }

                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    OutlineButton {
                                                        buttonHeight: 28
                                                        visible: modelData.isDir
                                                        text: qsTr("Explore")
                                                        onClicked: backend.scanDirectory(modelData.path)
                                                    }
                                                    OutlineButton {
                                                        buttonHeight: 28
                                                        text: qsTr("Open")
                                                        onClicked: backend.openPath(modelData.path)
                                                    }
                                                    OutlineButton {
                                                        buttonHeight: 28
                                                        readonly property var protectedDotdirs: [".config", ".local", ".ssh", ".gnupg", ".mozilla", ".gemini", ".pki", ".var"]
                                                        readonly property bool isProtected: protectedDotdirs.indexOf(modelData.name) >= 0 && backend.analyzerPath.split("/").filter(Boolean).length <= 2
                                                        visible: !isProtected
                                                        destructive: true
                                                        text: qsTr("Trash")
                                                        onClicked: {
                                                            trashDialog.targetPath = modelData.path
                                                            trashDialog.targetName = modelData.name
                                                            trashDialog.targetSizeText = modelData.sizeText
                                                            trashDialog.open()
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
                    // TAB 3: HEALTH & SMART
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
                                    spacing: 16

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
                                                    text: qsTr("Drive Health & Maintenance")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 22
                                                    font.weight: Font.Bold
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Read NVMe/hwmon temperatures, request on-demand SMART checks, run SSD TRIM, and inspect Btrfs usage")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 13
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                OutlineButton {
                                                    text: qsTr("Btrfs Usage")
                                                    visible: backend.btrfsAvailable
                                                    onClicked: backend.queryBtrfsUsage("/")
                                                }
                                                AccentButton {
                                                    text: qsTr("Run SSD TRIM")
                                                    onClicked: trimDialog.open()
                                                }
                                            }
                                        }

                                        OproCard {
                                            visible: !backend.smartctlAvailable
                                            borderColor: Qt.alpha(win.warnColor, 0.50)
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("smartctl (smartmontools) is not installed. NVMe sysfs telemetry is still active; install smartmontools for full SMART wear reports.")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.warnColor
                                                    wrapMode: Text.Wrap
                                                }
                                                AccentButton {
                                                    text: qsTr("Install smartmontools")
                                                    onClicked: backend.installSmartmontools()
                                                }
                                            }
                                        }

                                        Repeater {
                                            model: backend.healthDrives
                                            delegate: OproCard {
                                                required property var modelData
                                                readonly property var report: backend.smartReports[modelData.path] || ({})
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Flow {
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            Label {
                                                                text: modelData.model + " (" + modelData.path + ")"
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 14
                                                                font.weight: Font.DemiBold
                                                            }
                                                            PillBadge {
                                                                labelText: modelData.mediaKind
                                                            }
                                                            PillBadge {
                                                                visible: modelData.tempC > 0
                                                                labelText: qsTr("%1 °C").arg(win.fmtInt(modelData.tempC, translator.language))
                                                                badgeColor: modelData.tempC >= 70 ? Qt.alpha(win.dangerColor, 0.22) : Qt.alpha(win.okColor, 0.20)
                                                                textColor: modelData.tempC >= 70 ? win.dangerColor : win.okColor
                                                            }
                                                            PillBadge {
                                                                visible: modelData.trimSupported
                                                                labelText: qsTr("TRIM")
                                                            }
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: [
                                                                modelData.firmware ? qsTr("FW %1").arg(modelData.firmware) : "",
                                                                modelData.scheduler ? qsTr("Scheduler %1").arg(modelData.scheduler) : "",
                                                                modelData.serial ? qsTr("Serial %1").arg(modelData.serial) : modelData.transport
                                                            ].filter(function(x) { return x.length > 0 }).join(" · ")
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedColor
                                                            elide: Text.ElideRight
                                                        }
                                                    }

                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 8
                                                        OutlineButton {
                                                            visible: !backend.smartctlAvailable || Number(modelData.sizeBytes || 0) === 0
                                                            enabled: false
                                                            text: qsTr("Inspect SMART")
                                                        }
                                                        AccentButton {
                                                            visible: backend.smartctlAvailable && Number(modelData.sizeBytes || 0) > 0
                                                            text: qsTr("Inspect SMART")
                                                            onClicked: backend.inspectSmart(modelData.path)
                                                        }
                                                    }
                                                }

                                                Rectangle {
                                                    visible: !!report.valid
                                                    Layout.fillWidth: true
                                                    implicitHeight: smRow.implicitHeight + 20
                                                    radius: Math.min(8, theme.radius)
                                                    color: win.cardColor
                                                    border.width: 1
                                                    border.color: report.passed ? Qt.alpha(win.okColor, 0.45) : Qt.alpha(win.dangerColor, 0.55)

                                                    Flow {
                                                        id: smRow
                                                        anchors.fill: parent
                                                        anchors.margins: 10
                                                        spacing: 12
                                                        PillBadge {
                                                            labelText: report.passed ? qsTr("SMART Passed") : qsTr("SMART Failed")
                                                            badgeColor: report.passed ? Qt.alpha(win.okColor, 0.22) : Qt.alpha(win.dangerColor, 0.22)
                                                            textColor: report.passed ? win.okColor : win.dangerColor
                                                        }
                                                        Label {
                                                            visible: report.powerOnHours >= 0
                                                            text: qsTr("Power-On: %1 hrs").arg(win.fmtInt(report.powerOnHours, translator.language))
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                        }
                                                        Label {
                                                            visible: report.wearPercent >= 0
                                                            text: qsTr("Wear Used: %1%").arg(win.fmtInt(report.wearPercent, translator.language))
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                        }
                                                        Label {
                                                            visible: (report.dataWrittenText || "").length > 0
                                                            text: qsTr("Written: %1").arg(report.dataWrittenText)
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                        }
                                                        Label {
                                                            visible: report.mediaErrors >= 0
                                                            text: qsTr("Media Errors: %1").arg(win.fmtInt(report.mediaErrors, translator.language))
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        OproCard {
                                            visible: backend.btrfsUsageText.length > 0
                                            Label {
                                                text: qsTr("Btrfs Filesystem Allocation")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 14
                                                font.weight: Font.DemiBold
                                            }
                                            TextArea {
                                                Layout.fillWidth: true
                                                readOnly: true
                                                selectByMouse: true
                                                text: backend.btrfsUsageText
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

                    // =========================================================
                    // TAB 4: USB FLASHER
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
                                    spacing: 16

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
                                                text: qsTr("Bootable USB & ISO Flasher")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 22
                                                font.weight: Font.Bold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Verify SHA-256 and write .iso or .img images exclusively to removable USB drives")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 13
                                                color: win.mutedColor
                                                wrapMode: Text.Wrap
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }

                                        // Safety Notice Card
                                        OproCard {
                                            borderColor: Qt.alpha(win.okColor, 0.45)
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                PillBadge {
                                                    labelText: qsTr("Safety Lock")
                                                    badgeColor: Qt.alpha(win.okColor, 0.22)
                                                    textColor: win.okColor
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Internal NVMe/SATA system disks are strictly filtered out and blocked in backend validation.")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    wrapMode: Text.Wrap
                                                }
                                            }
                                        }

                                        // Step 1: Choose ISO / IMG
                                        OproCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("1. Select Disk Image (.iso / .img)")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 14
                                                    font.weight: Font.DemiBold
                                                }
                                                AccentButton {
                                                    text: qsTr("Browse Image...")
                                                    enabled: !backend.flashInProgress
                                                    onClicked: filePicker.pickFile("pickIsoImage", qsTr("Choose Disk Image (.iso or .img)"), backend.analyzerPath)
                                                }
                                            }
                                            Flow {
                                                visible: backend.flashImageName.length > 0
                                                Layout.fillWidth: true
                                                spacing: 10
                                                PillBadge {
                                                    labelText: backend.flashImageName
                                                    badgeColor: Qt.alpha(theme.accent, 0.20)
                                                    textColor: theme.accent
                                                }
                                                PillBadge {
                                                    labelText: backend.flashImageSizeText
                                                }
                                                Label {
                                                    width: Math.min(implicitWidth, parent.width)
                                                    text: backend.flashHashing
                                                        ? qsTr("Computing SHA-256 checksum...")
                                                        : (backend.flashImageSha256.length > 0 ? qsTr("SHA-256: %1").arg(backend.flashImageSha256) : "")
                                                    textFormat: Text.PlainText
                                                    font.family: "monospace"
                                                    font.pixelSize: 11
                                                    color: win.mutedColor
                                                    elide: Text.ElideMiddle
                                                }
                                            }
                                            OproEmptyState {
                                                visible: backend.flashImageName.length === 0
                                                titleText: qsTr("No disk image selected yet.")
                                                surfaceColor: win.panelColor
                                                borderColor: win.borderColor
                                                mutedColor: win.mutedColor
                                            }
                                        }

                                        // Step 2: Select Target USB Drive
                                        OproCard {
                                            Label {
                                                text: qsTr("2. Select Removable USB Target")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 14
                                                font.weight: Font.DemiBold
                                            }
                                            Repeater {
                                                model: backend.removableDrives
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    readonly property bool selectedUsb: backend.flashTargetDevice === modelData.path
                                                    Layout.fillWidth: true
                                                    implicitHeight: usbRow.implicitHeight + 20
                                                    radius: Math.min(8, theme.radius)
                                                    color: selectedUsb ? Qt.alpha(theme.accent, theme.light ? 0.14 : 0.18) : win.cardColor
                                                    border.width: 1
                                                    border.color: selectedUsb ? theme.accent : win.borderColor

                                                    RowLayout {
                                                        id: usbRow
                                                        anchors.fill: parent
                                                        anchors.margins: 10
                                                        spacing: 10
                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 2
                                                            Label {
                                                                text: modelData.model + " (" + modelData.path + ")"
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 13
                                                                font.weight: Font.DemiBold
                                                            }
                                                            Label {
                                                                text: modelData.sizeText + " · " + modelData.transport.toUpperCase()
                                                                    + (modelData.serial ? (" · " + modelData.serial) : "")
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 12
                                                                color: win.mutedColor
                                                            }
                                                        }
                                                        PillBadge {
                                                            labelText: selectedUsb ? qsTr("Selected") : qsTr("Select")
                                                            badgeColor: selectedUsb ? theme.accent : Qt.alpha(theme.foreground, 0.10)
                                                            textColor: selectedUsb ? theme.accentForeground : theme.foreground
                                                        }
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        enabled: !backend.flashInProgress
                                                        onClicked: backend.setFlashTargetDevice(modelData.path)
                                                    }
                                                }
                                            }
                                            Label {
                                                visible: backend.removableCount === 0
                                                text: qsTr("Plug in a writable USB flash drive with media inserted to enable flashing.")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                wrapMode: Text.Wrap
                                            }
                                        }

                                        // Step 3: Flash Progress & Trigger
                                        OproCard {
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 4
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: backend.flashInProgress
                                                            ? qsTr("Writing image... %1%").arg(win.fmtInt(backend.flashProgressPercent, translator.language))
                                                            : (backend.flashProgressPercent === 100 ? qsTr("Write complete") : qsTr("3. Review & Write Image"))
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 14
                                                        font.weight: Font.DemiBold
                                                        wrapMode: Text.Wrap
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        visible: backend.flashInProgress || backend.flashBytesWritten > 0
                                                        text: backend.flashSpeedText.length > 0
                                                            ? qsTr("Written %1 · Speed %2").arg(win.fmtBytes(backend.flashBytesWritten)).arg(backend.flashSpeedText)
                                                            : qsTr("Preparing write stream...")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        wrapMode: Text.Wrap
                                                    }
                                                }
                                                AccentButton {
                                                    accentColor: win.dangerColor
                                                    enabled: backend.flashImagePath.length > 0
                                                        && backend.flashTargetDevice.length > 0
                                                        && !backend.flashInProgress
                                                        && !backend.flashHashing
                                                    text: qsTr("Write Image to USB...")
                                                    onClicked: flashDialog.open()
                                                }
                                            }
                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 8
                                                radius: 4
                                                color: Qt.alpha(theme.foreground, 0.10)
                                                Rectangle {
                                                    width: Math.round(parent.width * Math.min(100, backend.flashProgressPercent) / 100.0)
                                                    height: parent.height
                                                    radius: 4
                                                    color: backend.flashProgressPercent === 100 ? win.okColor : theme.accent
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
                                text: qsTr("Live Disk Command Output")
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
        id: luksDialog
        objectName: "luksDialog"
        property string targetDevice: ""
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 440
        padding: 20
        title: qsTr("Unlock Encrypted Partition")
        Material.elevation: 0

        onOpened: {
            luksPassField.text = ""
            luksPassField.forceActiveFocus()
        }

        header: OproDialogHeader { titleText: luksDialog.title; rightToLeft: win.rightToLeft }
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
            spacing: 10
            Label {
                Layout.fillWidth: true
                text: qsTr("Enter LUKS passphrase for %1 (passed via stdin, never logged):").arg(luksDialog.targetDevice)
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: win.mutedColor
                wrapMode: Text.Wrap
            }
            TextField {
                id: luksPassField
                Layout.fillWidth: true
                echoMode: TextInput.Password
                placeholderText: qsTr("Passphrase")
            }
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            OutlineButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Cancel")
                onClicked: luksDialog.close()
            }
            AccentButton {
                text: qsTr("Unlock")
                enabled: luksPassField.text.length > 0
                onClicked: {
                    const dev = luksDialog.targetDevice
                    const pass = luksPassField.text
                    luksPassField.text = ""
                    luksDialog.close()
                    backend.unlockLuks(dev, pass)
                }
            }
        }
    }

    Dialog {
        id: formatDialog
        objectName: "formatDialog"
        property string targetDevice: ""
        property string targetShortName: ""
        property string selectedFs: "ext4"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 460
        padding: 20
        title: qsTr("Format Partition")
        Material.elevation: 0

        onOpened: {
            selectedFs = "ext4"
            formatLabelField.text = ""
            formatConfirmField.text = ""
            formatLabelField.forceActiveFocus()
        }

        header: OproDialogHeader { titleText: formatDialog.title; rightToLeft: win.rightToLeft }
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
            spacing: 10
            Label {
                Layout.fillWidth: true
                text: qsTr("Formatting %1 will permanently erase all data on this partition.").arg(formatDialog.targetDevice)
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: win.dangerColor
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: ["ext4", "btrfs", "exfat", "vfat"]
                    delegate: OutlineButton {
                        required property string modelData
                        text: modelData
                        activeChoice: formatDialog.selectedFs === modelData
                        onClicked: formatDialog.selectedFs = modelData
                    }
                }
            }
            TextField {
                id: formatLabelField
                Layout.fillWidth: true
                placeholderText: qsTr("Volume Label (optional)")
            }
            TextField {
                id: formatConfirmField
                Layout.fillWidth: true
                placeholderText: qsTr("Type %1 to confirm").arg(formatDialog.targetShortName)
            }
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            OutlineButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Cancel")
                onClicked: formatDialog.close()
            }
            AccentButton {
                accentColor: win.dangerColor
                text: qsTr("Format")
                enabled: formatConfirmField.text.trim() === formatDialog.targetShortName
                onClicked: {
                    const dev = formatDialog.targetDevice
                    const fs = formatDialog.selectedFs
                    const lbl = formatLabelField.text.trim()
                    const conf = formatConfirmField.text.trim()
                    formatDialog.close()
                    backend.formatPartition(dev, fs, lbl, conf)
                }
            }
        }
    }

    Dialog {
        id: trashDialog
        objectName: "trashDialog"
        property string targetPath: ""
        property string targetName: ""
        property string targetSizeText: ""
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 440
        padding: 20
        title: qsTr("Move to Trash?")
        Material.elevation: 0

        header: OproDialogHeader { titleText: trashDialog.title; rightToLeft: win.rightToLeft }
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
            text: qsTr("Move '%1' (%2) to Trash?\n\nPath: %3").arg(trashDialog.targetName, trashDialog.targetSizeText, trashDialog.targetPath)
            textFormat: Text.PlainText
            font.pixelSize: 12
            wrapMode: Text.Wrap
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            OutlineButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Cancel")
                onClicked: trashDialog.close()
            }
            AccentButton {
                accentColor: win.dangerColor
                text: qsTr("Move to Trash")
                onClicked: {
                    const p = trashDialog.targetPath
                    trashDialog.close()
                    backend.moveToTrash(p)
                }
            }
        }
    }

    Dialog {
        id: flashDialog
        objectName: "flashDialog"
        readonly property string shortTargetName: {
            const parts = backend.flashTargetDevice.split("/")
            return parts.length > 0 ? parts[parts.length - 1] : ""
        }
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 460
        padding: 20
        title: qsTr("Confirm USB Image Write")
        Material.elevation: 0

        onOpened: {
            flashConfirmField.text = ""
            flashConfirmField.forceActiveFocus()
        }

        header: OproDialogHeader { titleText: flashDialog.title; rightToLeft: win.rightToLeft }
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
            spacing: 10
            Label {
                Layout.fillWidth: true
                text: qsTr("All existing partitions and files on %1 will be overwritten by '%2'.").arg(backend.flashTargetDevice, backend.flashImageName)
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: win.dangerColor
                wrapMode: Text.Wrap
            }
            TextField {
                id: flashConfirmField
                Layout.fillWidth: true
                placeholderText: qsTr("Type %1 to confirm").arg(flashDialog.shortTargetName)
            }
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            OutlineButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Cancel")
                onClicked: flashDialog.close()
            }
            AccentButton {
                accentColor: win.dangerColor
                text: qsTr("Write Image")
                enabled: flashConfirmField.text.trim() === flashDialog.shortTargetName
                onClicked: {
                    const conf = flashConfirmField.text.trim()
                    flashDialog.close()
                    backend.flashIsoToUsb(conf)
                }
            }
        }
    }

    Dialog {
        id: trimDialog
        objectName: "trimDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 440
        padding: 20
        title: qsTr("Run SSD TRIM?")
        Material.elevation: 0

        header: OproDialogHeader { titleText: trimDialog.title; rightToLeft: win.rightToLeft }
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
            text: qsTr("Run 'fstrim -av' via pkexec to discard unused blocks across mounted SSD/NVMe filesystems?")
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
                onClicked: trimDialog.close()
            }
            AccentButton {
                text: qsTr("Run TRIM")
                onClicked: {
                    trimDialog.close()
                    backend.runTrim()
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
                    { key: "1 – 5", desc: qsTr("Switch between Overview, Drives, Analyzer, Health, USB Flasher") },
                    { key: "/ or Ctrl+F", desc: qsTr("Focus drive or folder filter input") },
                    { key: "R", desc: qsTr("Refresh drives, usage, and disk health") },
                    { key: "L", desc: qsTr("Toggle live output log drawer") },
                    { key: "Esc", desc: qsTr("Close open dialog, log drawer, or unfocus input") },
                    { key: "?", desc: qsTr("Show keyboard shortcuts") },
                    { key: "Q / Ctrl+Q", desc: qsTr("Quit Opro Disks") }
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
    Shortcut { sequence: "2"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "drives" }
    Shortcut { sequence: "3"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "analyzer" }
    Shortcut { sequence: "4"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "health" }
    Shortcut { sequence: "5"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "flasher" }
    Shortcut { sequence: "/"; enabled: !win.typing && !win.anyModalOpen; onActivated: win.focusSearchField() }
    Shortcut { sequence: "Ctrl+F"; onActivated: win.focusSearchField() }
    Shortcut { sequence: "L"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.logDrawerOpen = !backend.logDrawerOpen }
    Shortcut { sequence: "R"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.refreshAll() }
    Shortcut { sequence: "?"; enabled: !win.typing && !win.anyModalOpen; onActivated: helpDialog.open() }
    Shortcut { sequence: "Q"; enabled: !win.typing && !win.anyModalOpen; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (luksDialog.opened) { luksDialog.close(); return }
            if (formatDialog.opened) { formatDialog.close(); return }
            if (trashDialog.opened) { trashDialog.close(); return }
            if (flashDialog.opened) { flashDialog.close(); return }
            if (trimDialog.opened) { trimDialog.close(); return }
            if (helpDialog.opened) { helpDialog.close(); return }
            if (backend.logDrawerOpen) { backend.logDrawerOpen = false; return }
            if (win.typing)
                sidebar.forceActiveFocus()
        }
    }
}
