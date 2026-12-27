import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    objectName: "mainWindow"
    width: 1160
    height: 760
    minimumWidth: 940
    minimumHeight: 620
    visible: true
    title: qsTr("Opro Backup")
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property bool typing: activeFocusItem !== null
        && (activeFocusItem instanceof TextField
            || activeFocusItem instanceof TextArea
            || activeFocusItem instanceof TextInput)
    readonly property bool anyModalOpen: createSnapshotDialog.opened
        || snapshotDiffDialog.opened
        || inspectBackupDialog.opened
        || confirmRestoreDialog.opened
        || confirmDeleteDialog.opened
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
        case "snapshots": return 1
        case "desktop": return 2
        case "sync": return 3
        default: return 0
        }
    }

    function fmtInt(val, _lang) {
        return Number(val).toLocaleString(Qt.locale(), "f", 0)
    }

    function fmtBytes(bytes, _lang) {
        const b = Number(bytes)
        if (!isFinite(b) || b <= 0)
            return qsTr("0 B")
        if (b < 1024)
            return qsTr("%1 B").arg(Number(b).toLocaleString(Qt.locale(), "f", 0))
        if (b < 1048576)
            return qsTr("%1 KiB").arg(Number(b / 1024.0).toLocaleString(Qt.locale(), "f", 1))
        if (b < 1073741824)
            return qsTr("%1 MiB").arg(Number(b / 1048576.0).toLocaleString(Qt.locale(), "f", 1))
        return qsTr("%1 GiB").arg(Number(b / 1073741824.0).toLocaleString(Qt.locale(), "f", 2))
    }

    function scheduleLabel(freq, _lang) {
        if (freq === "daily") return qsTr("Daily")
        if (freq === "weekly") return qsTr("Weekly")
        return qsTr("Off")
    }

    function focusSearchField() {
        if (backend.activeTab === "snapshots")
            snapshotSearchField.forceActiveFocus()
        else if (backend.activeTab === "desktop")
            backupSearchField.forceActiveFocus()
        else if (backend.activeTab === "sync")
            syncNameField.forceActiveFocus()
    }

    component OutlineButton: Button {
        id: ob
        Material.roundedScale: theme.radius
        leftPadding: 14
        rightPadding: 14
        topPadding: 8
        bottomPadding: 8
        contentItem: Label {
            text: ob.text
            textFormat: Text.PlainText
            font: ob.font
            color: ob.enabled ? theme.foreground : win.mutedColor
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            implicitHeight: 36
            radius: Math.min(8, theme.radius)
            color: ob.down
                ? Qt.alpha(theme.foreground, 0.14)
                : (ob.hovered && ob.enabled ? Qt.alpha(theme.foreground, 0.08) : Qt.alpha(theme.foreground, 0.03))
            border.width: 1
            border.color: ob.activeFocus ? theme.accent : win.borderColor
        }
    }

    component AccentButton: Button {
        id: ab
        Material.roundedScale: theme.radius
        leftPadding: 16
        rightPadding: 16
        topPadding: 8
        bottomPadding: 8
        contentItem: Label {
            text: ab.text
            textFormat: Text.PlainText
            font.pixelSize: 13
            font.weight: Font.DemiBold
            color: theme.accentForeground
            opacity: ab.enabled ? 1.0 : 0.72
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            implicitHeight: 36
            radius: Math.min(8, theme.radius)
            color: !ab.enabled
                ? Qt.alpha(theme.accent, 0.36)
                : (ab.down ? Qt.darker(theme.accent, 1.15) : (ab.hovered ? Qt.lighter(theme.accent, 1.08) : theme.accent))
        }
    }

    component PillBadge: Rectangle {
        id: pb
        property string labelText: ""
        property color badgeColor: Qt.alpha(theme.foreground, 0.10)
        property color textColor: theme.foreground
        implicitHeight: 24
        implicitWidth: pillLbl.implicitWidth + 16
        radius: Math.min(12, theme.radius > 0 ? theme.radius : 12)
        color: pb.badgeColor
        Label {
            id: pillLbl
            anchors.centerIn: parent
            text: pb.labelText
            textFormat: Text.PlainText
            color: pb.textColor
            font.pixelSize: 11
            font.weight: Font.Medium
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

            // Left Sidebar
            Rectangle {
                id: sidebar
                Layout.preferredWidth: 256
                Layout.fillHeight: true
                color: win.panelColor

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Image {
                            source: "qrc:/opro-backup.svg"
                            sourceSize.width: 28
                            sourceSize.height: 28
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Opro Backup")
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
                                text: backend.snapperAvailable
                                    ? qsTr("Boot: %1").arg(backend.bootBackend)
                                    : qsTr("Desktop Archive Ready")
                                textFormat: Text.PlainText
                                font.pixelSize: 11
                                color: win.mutedColor
                                horizontalAlignment: Text.AlignLeft
                                elide: Text.ElideRight
                            }
                        }
                        OutlineButton {
                            text: "?"
                            implicitWidth: 34
                            implicitHeight: 34
                            leftPadding: 6
                            rightPadding: 6
                            topPadding: 4
                            bottomPadding: 4
                            onClicked: helpDialog.open()
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: win.borderColor
                    }

                    Repeater {
                        model: [
                            { key: "overview", title: qsTr("Overview"), count: -1 },
                            { key: "snapshots", title: qsTr("System Snapshots"), count: backend.totalSnapshotCount },
                            { key: "desktop", title: qsTr("Desktop Backups"), count: backend.totalBackupCount },
                            { key: "sync", title: qsTr("Folder Sync"), count: backend.totalSyncJobCount }
                        ]
                        delegate: Rectangle {
                            id: navItem
                            required property var modelData
                            readonly property bool selected: backend.activeTab === modelData.key
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: Math.min(8, theme.radius)
                            color: selected
                                ? Qt.alpha(theme.accent, theme.light ? 0.16 : 0.20)
                                : (navMouse.containsMouse ? Qt.alpha(theme.foreground, 0.06) : "transparent")
                            border.width: selected ? 1 : 0
                            border.color: selected ? Qt.alpha(theme.accent, 0.55) : "transparent"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 8
                                Label {
                                    Layout.fillWidth: true
                                    text: navItem.modelData.title
                                    textFormat: Text.PlainText
                                    font.pixelSize: 13
                                    font.weight: navItem.selected ? Font.DemiBold : Font.Normal
                                    color: navItem.selected ? theme.accent : theme.foreground
                                    horizontalAlignment: Text.AlignLeft
                                    elide: Text.ElideRight
                                }
                                PillBadge {
                                    visible: navItem.modelData.count >= 0
                                    labelText: win.fmtInt(Math.max(0, navItem.modelData.count), translator.language)
                                    badgeColor: navItem.selected ? theme.accent : Qt.alpha(theme.foreground, 0.10)
                                    textColor: navItem.selected ? theme.accentForeground : win.mutedColor
                                }
                            }
                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: backend.activeTab = navItem.modelData.key
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // Protection Status Summary Card
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: statusCol.implicitHeight + 20
                        radius: Math.min(8, theme.radius)
                        color: win.cardColor
                        border.width: 1
                        border.color: win.borderColor

                        ColumnLayout {
                            id: statusCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 6
                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Auto-Backup")
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                    horizontalAlignment: Text.AlignLeft
                                }
                                PillBadge {
                                    labelText: win.scheduleLabel(backend.scheduleFrequency, translator.language)
                                    badgeColor: backend.scheduleFrequency === "off"
                                        ? Qt.alpha(theme.foreground, 0.10)
                                        : Qt.alpha(win.okColor, 0.20)
                                    textColor: backend.scheduleFrequency === "off" ? win.mutedColor : win.okColor
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Archive Store")
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                    horizontalAlignment: Text.AlignLeft
                                }
                                Label {
                                    text: win.fmtBytes(backend.totalBackupBytes, translator.language)
                                    textFormat: Text.PlainText
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        OutlineButton {
                            Layout.fillWidth: true
                            text: qsTr("Refresh")
                            enabled: !backend.busy
                            onClicked: backend.refreshAll()
                        }
                        OutlineButton {
                            Layout.fillWidth: true
                            text: backend.logDrawerOpen ? qsTr("Hide Log") : qsTr("Live Log")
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

            // Main Right Workspace + Collapsible Log Drawer
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                Rectangle {
                    visible: backend.statusBanner.length > 0
                    Layout.fillWidth: true
                    implicitHeight: bannerRow.implicitHeight + 16
                    color: backend.statusBannerError
                        ? Qt.alpha(win.dangerColor, 0.16)
                        : Qt.alpha(theme.accent, 0.14)

                    RowLayout {
                        id: bannerRow
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 12
                        spacing: 10
                        Label {
                            Layout.fillWidth: true
                            text: backend.statusBanner
                            textFormat: Text.PlainText
                            color: backend.statusBannerError ? win.dangerColor : theme.foreground
                            font.pixelSize: 13
                            wrapMode: Text.Wrap
                            horizontalAlignment: Text.AlignLeft
                        }
                        OutlineButton {
                            text: "✕"
                            implicitWidth: 32
                            implicitHeight: 28
                            leftPadding: 6
                            rightPadding: 6
                            topPadding: 2
                            bottomPadding: 2
                            onClicked: backend.clearBanner()
                        }
                    }
                }

                StackLayout {
                    id: mainStack
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: win.tabIndex

                    // =========================================================
                    // PAGE 0: OVERVIEW
                    // =========================================================
                    Item {
                        Flickable {
                            anchors.fill: parent
                            contentWidth: width
                            contentHeight: ovCol.implicitHeight + 36
                            clip: true
                            ScrollBar.vertical: ScrollBar {}

                            ColumnLayout {
                                id: ovCol
                                width: parent.width - 36
                                x: 18
                                y: 18
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("Backup & Recovery Overview")
                                            textFormat: Text.PlainText
                                            font.pixelSize: 20
                                            font.weight: Font.DemiBold
                                            horizontalAlignment: Text.AlignLeft
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("Protect your Btrfs system root, Opro desktop configs, and project folders")
                                            textFormat: Text.PlainText
                                            font.pixelSize: 12
                                            color: win.mutedColor
                                            horizontalAlignment: Text.AlignLeft
                                            elide: Text.ElideRight
                                        }
                                    }
                                    PillBadge {
                                        visible: backend.busy
                                        labelText: qsTr("Working…")
                                        badgeColor: Qt.alpha(theme.accent, 0.20)
                                        textColor: theme.accent
                                    }
                                }

                                // 4 KPI Cards
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 4
                                    columnSpacing: 10
                                    rowSpacing: 10

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        implicitHeight: Math.max(104, kpiCol1.implicitHeight + 24)
                                        radius: Math.min(8, theme.radius)
                                        color: win.cardColor
                                        border.width: 1
                                        border.color: win.borderColor
                                        ColumnLayout {
                                            id: kpiCol1
                                            anchors {
                                                left: parent.left
                                                right: parent.right
                                                top: parent.top
                                                margins: 12
                                            }
                                            spacing: 4
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("System Snapshots")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: backend.snapshotsLocked
                                                    ? qsTr("Locked")
                                                    : win.fmtInt(backend.totalSnapshotCount, translator.language)
                                                textFormat: Text.PlainText
                                                font.pixelSize: 22
                                                font.weight: Font.Bold
                                                color: theme.accent
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("%1 · %2").arg(backend.activeSnapperConfig).arg(backend.bootBackend)
                                                textFormat: Text.PlainText
                                                font.pixelSize: 11
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        implicitHeight: Math.max(104, kpiCol2.implicitHeight + 24)
                                        radius: Math.min(8, theme.radius)
                                        color: win.cardColor
                                        border.width: 1
                                        border.color: win.borderColor
                                        ColumnLayout {
                                            id: kpiCol2
                                            anchors {
                                                left: parent.left
                                                right: parent.right
                                                top: parent.top
                                                margins: 12
                                            }
                                            spacing: 4
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Desktop Backups")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: win.fmtInt(backend.totalBackupCount, translator.language)
                                                textFormat: Text.PlainText
                                                font.pixelSize: 22
                                                font.weight: Font.Bold
                                                color: win.accentAltColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: win.fmtBytes(backend.totalBackupBytes, translator.language)
                                                textFormat: Text.PlainText
                                                font.pixelSize: 11
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        implicitHeight: Math.max(104, kpiCol3.implicitHeight + 24)
                                        radius: Math.min(8, theme.radius)
                                        color: win.cardColor
                                        border.width: 1
                                        border.color: win.borderColor
                                        ColumnLayout {
                                            id: kpiCol3
                                            anchors {
                                                left: parent.left
                                                right: parent.right
                                                top: parent.top
                                                margins: 12
                                            }
                                            spacing: 4
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Auto-Backup Schedule")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: win.scheduleLabel(backend.scheduleFrequency, translator.language)
                                                textFormat: Text.PlainText
                                                font.pixelSize: 22
                                                font.weight: Font.Bold
                                                color: backend.scheduleFrequency === "off" ? win.mutedColor : win.okColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Keep %1 archives").arg(win.fmtInt(backend.scheduleKeepCount, translator.language))
                                                textFormat: Text.PlainText
                                                font.pixelSize: 11
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        implicitHeight: Math.max(104, kpiCol4.implicitHeight + 24)
                                        radius: Math.min(8, theme.radius)
                                        color: win.cardColor
                                        border.width: 1
                                        border.color: win.borderColor
                                        ColumnLayout {
                                            id: kpiCol4
                                            anchors {
                                                left: parent.left
                                                right: parent.right
                                                top: parent.top
                                                margins: 12
                                            }
                                            spacing: 4
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Folder Sync Jobs")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: win.fmtInt(backend.totalSyncJobCount, translator.language)
                                                textFormat: Text.PlainText
                                                font.pixelSize: 22
                                                font.weight: Font.Bold
                                                color: win.okColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: backend.rsyncAvailable ? qsTr("rsync engine ready") : qsTr("rsync not found")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 11
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }
                                    }
                                }

                                // Quick Actions Card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: qaCol.implicitHeight + 24
                                    radius: Math.min(8, theme.radius)
                                    color: win.cardColor
                                    border.width: 1
                                    border.color: win.borderColor
                                    ColumnLayout {
                                        id: qaCol
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 10
                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("Quick Actions")
                                            textFormat: Text.PlainText
                                            font.pixelSize: 14
                                            font.weight: Font.DemiBold
                                            horizontalAlignment: Text.AlignLeft
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            AccentButton {
                                                enabled: !backend.busy
                                                text: qsTr("Backup Desktop Now")
                                                onClicked: backend.createConfigBackup("Quick Backup", true, true, true, backend.scheduleKeepCount)
                                            }
                                            OutlineButton {
                                                enabled: !backend.busy && backend.snapperAvailable
                                                text: qsTr("New Btrfs Snapshot")
                                                onClicked: createSnapshotDialog.open()
                                            }
                                            OutlineButton {
                                                text: qsTr("Manage Auto-Backup")
                                                onClicked: backend.activeTab = "desktop"
                                            }
                                            OutlineButton {
                                                text: qsTr("Configure Folder Sync")
                                                onClicked: backend.activeTab = "sync"
                                            }
                                        }
                                    }
                                }

                                // Recent Desktop Backups Preview Card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: recCol.implicitHeight + 24
                                    radius: Math.min(8, theme.radius)
                                    color: win.cardColor
                                    border.width: 1
                                    border.color: win.borderColor

                                    ColumnLayout {
                                        id: recCol
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 8
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Recent Desktop Backups")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 14
                                                font.weight: Font.DemiBold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            OutlineButton {
                                                text: qsTr("View All")
                                                onClicked: backend.activeTab = "desktop"
                                            }
                                        }
                                        Repeater {
                                            model: backend.configBackups.slice(0, 3)
                                            delegate: Rectangle {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                implicitHeight: 46
                                                radius: Math.min(6, theme.radius)
                                                color: Qt.alpha(theme.foreground, 0.04)
                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 12
                                                    anchors.rightMargin: 10
                                                    spacing: 10
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: modelData.label + " — " + modelData.fileName
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        font.weight: Font.Medium
                                                        horizontalAlignment: Text.AlignLeft
                                                        elide: Text.ElideRight
                                                    }
                                                    PillBadge {
                                                        labelText: win.fmtBytes(modelData.sizeBytes, translator.language)
                                                    }
                                                    OutlineButton {
                                                        text: qsTr("Restore")
                                                        enabled: !backend.busy
                                                        onClicked: {
                                                            confirmRestoreDialog.archivePath = modelData.filePath
                                                            confirmRestoreDialog.archiveName = modelData.fileName
                                                            confirmRestoreDialog.open()
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        Label {
                                            visible: backend.configBackups.length === 0
                                            text: qsTr("No desktop backup archives yet. Click Backup Desktop Now to capture your Opro, Hyprland, and terminal configs.")
                                            textFormat: Text.PlainText
                                            font.pixelSize: 12
                                            color: win.mutedColor
                                            wrapMode: Text.Wrap
                                            horizontalAlignment: Text.AlignLeft
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // =========================================================
                    // PAGE 1: SYSTEM SNAPSHOTS (BTRFS / SNAPPER)
                    // =========================================================
                    Item {
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("System Snapshots (Snapper & Btrfs)")
                                        textFormat: Text.PlainText
                                        font.pixelSize: 20
                                        font.weight: Font.DemiBold
                                        horizontalAlignment: Text.AlignLeft
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Inspect root snapshots, compare filesystem diffs, and stage rollback restores")
                                        textFormat: Text.PlainText
                                        font.pixelSize: 12
                                        color: win.mutedColor
                                        horizontalAlignment: Text.AlignLeft
                                        elide: Text.ElideRight
                                    }
                                }
                                PillBadge {
                                    visible: backend.bootedSnapshot > 0
                                    labelText: qsTr("Booted #%1").arg(win.fmtInt(backend.bootedSnapshot, translator.language))
                                    badgeColor: Qt.alpha(win.warnColor, 0.20)
                                    textColor: win.warnColor
                                }
                                PillBadge {
                                    labelText: qsTr("%Ln snapshots", "", backend.snapshots.length)
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                TextField {
                                    id: snapshotSearchField
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("Filter by snapshot #, description, or date…")
                                    text: backend.snapshotFilter
                                    onTextChanged: backend.snapshotFilter = text
                                    Material.roundedScale: theme.radius
                                }
                                ComboBox {
                                    id: snapConfigCombo
                                    implicitWidth: 140
                                    Material.roundedScale: theme.radius
                                    model: backend.snapperConfigs
                                    textRole: "name"
                                    contentItem: Label {
                                        leftPadding: 10
                                        rightPadding: 10
                                        text: snapConfigCombo.displayText
                                        textFormat: Text.PlainText
                                        font: snapConfigCombo.font
                                        color: theme.foreground
                                        horizontalAlignment: Text.AlignLeft
                                        verticalAlignment: Text.AlignVCenter
                                        elide: Text.ElideRight
                                    }
                                    onActivated: function(idx) {
                                        if (model[idx] && model[idx].name)
                                            backend.activeSnapperConfig = model[idx].name
                                    }
                                }
                                OutlineButton {
                                    visible: backend.snapshotsLocked
                                    text: qsTr("Unlock Snapshots")
                                    enabled: !backend.busy
                                    onClicked: backend.refreshSnapshots(true)
                                }
                                AccentButton {
                                    text: qsTr("New Snapshot")
                                    enabled: !backend.busy && backend.snapperAvailable
                                    onClicked: createSnapshotDialog.open()
                                }
                            }

                            Rectangle {
                                visible: backend.snapshotNotice.length > 0
                                Layout.fillWidth: true
                                implicitHeight: snapNoteLbl.implicitHeight + 16
                                radius: Math.min(6, theme.radius)
                                color: Qt.alpha(win.warnColor, 0.14)
                                Label {
                                    id: snapNoteLbl
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    text: backend.snapshotNotice
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    font.pixelSize: 12
                                    color: win.warnColor
                                    horizontalAlignment: Text.AlignLeft
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: Math.min(8, theme.radius)
                                color: win.cardColor
                                border.width: 1
                                border.color: win.borderColor
                                clip: true

                                ListView {
                                    id: snapList
                                    anchors.fill: parent
                                    clip: true
                                    model: backend.snapshots
                                    ScrollBar.vertical: ScrollBar {}

                                    delegate: Item {
                                        id: snapRow
                                        required property var modelData
                                        required property int index
                                        width: snapList.width
                                        height: 58
                                        clip: true

                                        Rectangle {
                                            anchors.fill: parent
                                            color: snapMouse.containsMouse
                                                ? Qt.alpha(theme.foreground, 0.05)
                                                : (snapRow.index % 2 === 1 ? Qt.alpha(theme.foreground, 0.02) : "transparent")
                                        }
                                        MouseArea {
                                            id: snapMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 10
                                            PillBadge {
                                                labelText: "#" + win.fmtInt(snapRow.modelData.number, translator.language)
                                                badgeColor: snapRow.modelData.isBooted
                                                    ? Qt.alpha(win.warnColor, 0.24)
                                                    : Qt.alpha(theme.accent, 0.18)
                                                textColor: snapRow.modelData.isBooted ? win.warnColor : theme.accent
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: snapRow.modelData.description.length > 0
                                                        ? snapRow.modelData.description
                                                        : qsTr("Snapshot #%1").arg(win.fmtInt(snapRow.modelData.number, translator.language))
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 13
                                                    font.weight: Font.Medium
                                                    maximumLineCount: 1
                                                    horizontalAlignment: Text.AlignLeft
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: snapRow.modelData.date + "  ·  " + snapRow.modelData.type + (snapRow.modelData.isBooted ? "  ·  " + qsTr("Currently Booted") : "")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 11
                                                    color: win.mutedColor
                                                    maximumLineCount: 1
                                                    horizontalAlignment: Text.AlignLeft
                                                    elide: Text.ElideRight
                                                }
                                            }
                                            OutlineButton {
                                                text: qsTr("Diff")
                                                enabled: !backend.busy
                                                onClicked: {
                                                    backend.inspectSnapshotDiff(snapRow.modelData.number)
                                                    snapshotDiffDialog.open()
                                                }
                                            }
                                            OutlineButton {
                                                text: qsTr("Restore")
                                                enabled: !backend.busy
                                                onClicked: backend.stageSystemRestore(snapRow.modelData.number)
                                            }
                                            OutlineButton {
                                                text: qsTr("Delete")
                                                enabled: !backend.busy && !snapRow.modelData.isBooted
                                                onClicked: {
                                                    confirmDeleteDialog.isSnapshot = true
                                                    confirmDeleteDialog.snapshotNum = snapRow.modelData.number
                                                    confirmDeleteDialog.targetLabel = "#" + String(snapRow.modelData.number)
                                                    confirmDeleteDialog.open()
                                                }
                                            }
                                        }
                                    }

                                    Label {
                                        anchors.centerIn: parent
                                        visible: !backend.busy && backend.snapshots.length === 0
                                        text: backend.snapshotsLocked
                                            ? qsTr("Click Unlock Snapshots above to authorize listing Btrfs snapshots.")
                                            : qsTr("No matching Btrfs snapshots found.")
                                        textFormat: Text.PlainText
                                        color: win.mutedColor
                                    }
                                }
                            }
                        }
                    }

                    // =========================================================
                    // PAGE 2: DESKTOP & CONFIG BACKUPS + SCHEDULE
                    // =========================================================
                    Item {
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Desktop & Config Backups")
                                        textFormat: Text.PlainText
                                        font.pixelSize: 20
                                        font.weight: Font.DemiBold
                                        horizontalAlignment: Text.AlignLeft
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Compressed archives of Opro, Hyprland, and terminal configs with automatic pre-restore safety snapshots")
                                        textFormat: Text.PlainText
                                        font.pixelSize: 12
                                        color: win.mutedColor
                                        horizontalAlignment: Text.AlignLeft
                                        elide: Text.ElideRight
                                    }
                                }
                                PillBadge {
                                    labelText: qsTr("%Ln archives", "", backend.configBackups.length)
                                }
                            }

                            // New Backup + Auto Schedule Row
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: createCol.implicitHeight + 20
                                    radius: Math.min(8, theme.radius)
                                    color: win.cardColor
                                    border.width: 1
                                    border.color: win.borderColor
                                    ColumnLayout {
                                        id: createCol
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 8
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            TextField {
                                                id: backupLabelField
                                                Layout.fillWidth: true
                                                placeholderText: qsTr("Backup label (e.g. before-tweak)…")
                                                Material.roundedScale: theme.radius
                                            }
                                            AccentButton {
                                                text: qsTr("Create Backup")
                                                enabled: !backend.busy && (chkOpro.checked || chkHypr.checked || chkTerms.checked)
                                                onClicked: {
                                                    backend.createConfigBackup(
                                                        backupLabelField.text,
                                                        chkOpro.checked,
                                                        chkHypr.checked,
                                                        chkTerms.checked,
                                                        backend.scheduleKeepCount)
                                                    backupLabelField.text = ""
                                                }
                                            }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12
                                            CheckBox { id: chkOpro; checked: true; text: qsTr("Opro & Omarchy") }
                                            CheckBox { id: chkHypr; checked: true; text: qsTr("Hyprland") }
                                            CheckBox { id: chkTerms; checked: true; text: qsTr("Terminals & Shell") }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.preferredWidth: 330
                                    implicitHeight: createCol.implicitHeight + 20
                                    radius: Math.min(8, theme.radius)
                                    color: win.cardColor
                                    border.width: 1
                                    border.color: win.borderColor
                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 8
                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("Auto-Backup Timer (systemd --user)")
                                            textFormat: Text.PlainText
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            horizontalAlignment: Text.AlignLeft
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OutlineButton {
                                                text: qsTr("Off")
                                                Layout.fillWidth: true
                                                font.bold: backend.scheduleFrequency === "off"
                                                onClicked: backend.setAutoBackupSchedule("off", backend.scheduleKeepCount)
                                            }
                                            OutlineButton {
                                                text: qsTr("Daily")
                                                Layout.fillWidth: true
                                                font.bold: backend.scheduleFrequency === "daily"
                                                onClicked: backend.setAutoBackupSchedule("daily", backend.scheduleKeepCount)
                                            }
                                            OutlineButton {
                                                text: qsTr("Weekly")
                                                Layout.fillWidth: true
                                                font.bold: backend.scheduleFrequency === "weekly"
                                                onClicked: backend.setAutoBackupSchedule("weekly", backend.scheduleKeepCount)
                                            }
                                        }
                                    }
                                }
                            }

                            TextField {
                                id: backupSearchField
                                Layout.fillWidth: true
                                placeholderText: qsTr("Filter desktop backup archives by label or filename…")
                                text: backend.backupFilter
                                onTextChanged: backend.backupFilter = text
                                Material.roundedScale: theme.radius
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: Math.min(8, theme.radius)
                                color: win.cardColor
                                border.width: 1
                                border.color: win.borderColor
                                clip: true

                                ListView {
                                    id: backupList
                                    anchors.fill: parent
                                    clip: true
                                    model: backend.configBackups
                                    ScrollBar.vertical: ScrollBar {}

                                    delegate: Item {
                                        id: bkRow
                                        required property var modelData
                                        required property int index
                                        width: backupList.width
                                        height: 58
                                        clip: true

                                        Rectangle {
                                            anchors.fill: parent
                                            color: bkMouse.containsMouse
                                                ? Qt.alpha(theme.foreground, 0.05)
                                                : (bkRow.index % 2 === 1 ? Qt.alpha(theme.foreground, 0.02) : "transparent")
                                        }
                                        MouseArea {
                                            id: bkMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 10
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: bkRow.modelData.label + "  (" + bkRow.modelData.fileName + ")"
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 13
                                                    font.weight: Font.Medium
                                                    maximumLineCount: 1
                                                    horizontalAlignment: Text.AlignLeft
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: bkRow.modelData.createdAt + "  ·  " + qsTr("%Ln files", "", bkRow.modelData.fileCount)
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 11
                                                    color: win.mutedColor
                                                    maximumLineCount: 1
                                                    horizontalAlignment: Text.AlignLeft
                                                    elide: Text.ElideRight
                                                }
                                            }
                                            PillBadge {
                                                labelText: win.fmtBytes(bkRow.modelData.sizeBytes, translator.language)
                                            }
                                            OutlineButton {
                                                text: qsTr("Inspect")
                                                onClicked: {
                                                    backend.inspectConfigBackup(bkRow.modelData.filePath)
                                                    inspectBackupDialog.open()
                                                }
                                            }
                                            OutlineButton {
                                                text: qsTr("Restore")
                                                enabled: !backend.busy
                                                onClicked: {
                                                    confirmRestoreDialog.archivePath = bkRow.modelData.filePath
                                                    confirmRestoreDialog.archiveName = bkRow.modelData.fileName
                                                    confirmRestoreDialog.open()
                                                }
                                            }
                                            OutlineButton {
                                                text: qsTr("Delete")
                                                enabled: !backend.busy
                                                onClicked: {
                                                    confirmDeleteDialog.isSnapshot = false
                                                    confirmDeleteDialog.archivePath = bkRow.modelData.filePath
                                                    confirmDeleteDialog.targetLabel = bkRow.modelData.fileName
                                                    confirmDeleteDialog.open()
                                                }
                                            }
                                        }
                                    }

                                    Label {
                                        anchors.centerIn: parent
                                        visible: !backend.busy && backend.configBackups.length === 0
                                        text: qsTr("No desktop backup archives found.")
                                        textFormat: Text.PlainText
                                        color: win.mutedColor
                                    }
                                }
                            }
                        }
                    }

                    // =========================================================
                    // PAGE 3: FOLDER SYNC (RSYNC)
                    // =========================================================
                    Item {
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Folder Sync (rsync)")
                                        textFormat: Text.PlainText
                                        font.pixelSize: 20
                                        font.weight: Font.DemiBold
                                        horizontalAlignment: Text.AlignLeft
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Mirror user directories to external drives or network mounts with dry-run previews")
                                        textFormat: Text.PlainText
                                        font.pixelSize: 12
                                        color: win.mutedColor
                                        horizontalAlignment: Text.AlignLeft
                                        elide: Text.ElideRight
                                    }
                                }
                                PillBadge {
                                    labelText: qsTr("%Ln sync jobs", "", backend.syncJobs.length)
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: syncAddCol.implicitHeight + 20
                                radius: Math.min(8, theme.radius)
                                color: win.cardColor
                                border.width: 1
                                border.color: win.borderColor
                                ColumnLayout {
                                    id: syncAddCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        TextField {
                                            id: syncNameField
                                            Layout.preferredWidth: 190
                                            placeholderText: qsTr("Job name…")
                                            Material.roundedScale: theme.radius
                                        }
                                        TextField {
                                            id: syncSrcField
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Source folder (e.g. ~/Work)…")
                                            Material.roundedScale: theme.radius
                                        }
                                        TextField {
                                            id: syncDstField
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Destination path…")
                                            Material.roundedScale: theme.radius
                                        }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12
                                        CheckBox { id: syncExclChk; checked: true; text: qsTr("Exclude caches & build dirs") }
                                        CheckBox { id: syncDelChk; checked: false; text: qsTr("Delete removed files (--delete)") }
                                        Item { Layout.fillWidth: true }
                                        AccentButton {
                                            text: qsTr("Add Sync Job")
                                            enabled: syncSrcField.text.trim().length > 0 && syncDstField.text.trim().length > 0
                                            onClicked: {
                                                backend.addSyncJob(
                                                    syncNameField.text,
                                                    syncSrcField.text,
                                                    syncDstField.text,
                                                    syncExclChk.checked,
                                                    syncDelChk.checked)
                                                syncNameField.text = ""
                                                syncSrcField.text = ""
                                                syncDstField.text = ""
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: Math.min(8, theme.radius)
                                color: win.cardColor
                                border.width: 1
                                border.color: win.borderColor
                                clip: true

                                ListView {
                                    id: syncList
                                    anchors.fill: parent
                                    clip: true
                                    model: backend.syncJobs
                                    ScrollBar.vertical: ScrollBar {}

                                    delegate: Item {
                                        id: syncRow
                                        required property var modelData
                                        required property int index
                                        width: syncList.width
                                        height: 62
                                        clip: true

                                        Rectangle {
                                            anchors.fill: parent
                                            color: syncMouse.containsMouse
                                                ? Qt.alpha(theme.foreground, 0.05)
                                                : (syncRow.index % 2 === 1 ? Qt.alpha(theme.foreground, 0.02) : "transparent")
                                        }
                                        MouseArea {
                                            id: syncMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 10
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: syncRow.modelData.name
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 13
                                                    font.weight: Font.Medium
                                                    maximumLineCount: 1
                                                    horizontalAlignment: Text.AlignLeft
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: syncRow.modelData.source + "  →  " + syncRow.modelData.destination
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 11
                                                    color: win.mutedColor
                                                    maximumLineCount: 1
                                                    horizontalAlignment: Text.AlignLeft
                                                    elide: Text.ElideRight
                                                }
                                            }
                                            PillBadge {
                                                labelText: syncRow.modelData.lastStatus
                                                badgeColor: syncRow.modelData.lastStatus === "Failed"
                                                    ? Qt.alpha(win.dangerColor, 0.20)
                                                    : (syncRow.modelData.lastStatus === "Synced OK"
                                                        ? Qt.alpha(win.okColor, 0.20)
                                                        : Qt.alpha(theme.foreground, 0.08))
                                                textColor: syncRow.modelData.lastStatus === "Failed"
                                                    ? win.dangerColor
                                                    : (syncRow.modelData.lastStatus === "Synced OK" ? win.okColor : win.mutedColor)
                                            }
                                            OutlineButton {
                                                text: qsTr("Dry Run")
                                                enabled: !backend.busy && backend.rsyncAvailable
                                                onClicked: backend.runSyncJob(syncRow.modelData.id, true)
                                            }
                                            OutlineButton {
                                                text: qsTr("Sync Now")
                                                enabled: !backend.busy && backend.rsyncAvailable
                                                onClicked: backend.runSyncJob(syncRow.modelData.id, false)
                                            }
                                            OutlineButton {
                                                text: qsTr("Delete")
                                                enabled: !backend.busy
                                                onClicked: backend.deleteSyncJob(syncRow.modelData.id)
                                            }
                                        }
                                    }

                                    Label {
                                        anchors.centerIn: parent
                                        visible: backend.syncJobs.length === 0
                                        text: qsTr("No folder sync jobs configured yet. Add one above to mirror projects or documents.")
                                        textFormat: Text.PlainText
                                        color: win.mutedColor
                                    }
                                }
                            }
                        }
                    }
                }

                // Bottom Collapsible Live Log Drawer
                Rectangle {
                    visible: backend.logDrawerOpen
                    Layout.fillWidth: true
                    Layout.preferredHeight: 190
                    color: win.panelColor

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 0
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: win.borderColor
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 12
                            Layout.rightMargin: 12
                            Layout.topMargin: 6
                            Layout.bottomMargin: 4
                            spacing: 8
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Live Backup & Sync Log")
                                textFormat: Text.PlainText
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                horizontalAlignment: Text.AlignLeft
                            }
                            OutlineButton {
                                text: qsTr("Clear")
                                implicitHeight: 28
                                onClicked: backend.clearLiveLog()
                            }
                            OutlineButton {
                                text: "✕"
                                implicitWidth: 32
                                implicitHeight: 28
                                leftPadding: 6
                                rightPadding: 6
                                topPadding: 2
                                bottomPadding: 2
                                onClicked: backend.logDrawerOpen = false
                            }
                        }
                        ScrollView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.leftMargin: 12
                            Layout.rightMargin: 12
                            Layout.bottomMargin: 8
                            clip: true
                            TextArea {
                                readOnly: true
                                textFormat: TextEdit.PlainText
                                font.family: "monospace"
                                font.pixelSize: 11
                                color: theme.foreground
                                text: backend.liveLogText.length > 0 ? backend.liveLogText : qsTr("Command output will appear here.")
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
        id: createSnapshotDialog
        objectName: "createSnapshotDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 460
        padding: 20
        title: qsTr("Create Btrfs Snapshot")
        Material.roundedScale: theme.radius
        Material.elevation: 0

        header: Item {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            implicitHeight: 52
            Label {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.topMargin: 16
                text: createSnapshotDialog.title
                textFormat: Text.PlainText
                font.pixelSize: 17
                font.weight: Font.DemiBold
                color: theme.foreground
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
            }
        }
        background: Rectangle {
            color: theme.background
            radius: Math.min(10, theme.radius)
            border.width: 1
            border.color: win.borderColor
        }
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            spacing: 10
            Label {
                Layout.fillWidth: true
                text: qsTr("Snapper config: %1 (%2)").arg(backend.activeSnapperConfig).arg(backend.bootBackend)
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: win.mutedColor
                horizontalAlignment: Text.AlignLeft
            }
            TextField {
                id: snapDescField
                Layout.fillWidth: true
                placeholderText: qsTr("Description (e.g. Before driver update)…")
                Material.roundedScale: theme.radius
            }
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            OutlineButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Cancel")
                onClicked: createSnapshotDialog.close()
            }
            AccentButton {
                text: qsTr("Create Snapshot")
                onClicked: {
                    const desc = snapDescField.text
                    snapDescField.text = ""
                    createSnapshotDialog.close()
                    backend.createSystemSnapshot(desc)
                }
            }
        }
    }

    Dialog {
        id: snapshotDiffDialog
        objectName: "snapshotDiffDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 680
        implicitHeight: 460
        padding: 20
        title: qsTr("Snapshot #%1 Diff vs Live Root").arg(win.fmtInt(backend.diffSnapshotNumber, translator.language))
        Material.roundedScale: theme.radius
        Material.elevation: 0

        header: Item {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            implicitHeight: 52
            Label {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.topMargin: 16
                text: snapshotDiffDialog.title
                textFormat: Text.PlainText
                font.pixelSize: 17
                font.weight: Font.DemiBold
                color: theme.foreground
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
            }
        }
        background: Rectangle {
            color: theme.background
            radius: Math.min(10, theme.radius)
            border.width: 1
            border.color: win.borderColor
        }
        contentItem: ScrollView {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            clip: true
            TextArea {
                readOnly: true
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.NoWrap
                font.family: "monospace"
                font.pixelSize: 11
                color: theme.foreground
                text: backend.diffBusy ? qsTr("Computing filesystem changes…") : backend.snapshotDiffText
            }
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            AccentButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Close")
                onClicked: snapshotDiffDialog.close()
            }
        }
    }

    Dialog {
        id: inspectBackupDialog
        objectName: "inspectBackupDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 620
        implicitHeight: 460
        padding: 20
        title: Boolean(backend.selectedBackupManifest && backend.selectedBackupManifest.fileName)
            ? qsTr("Archive Contents — %1").arg(backend.selectedBackupManifest.fileName)
            : qsTr("Archive Contents")
        Material.roundedScale: theme.radius
        Material.elevation: 0

        header: Item {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            implicitHeight: 52
            Label {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.topMargin: 16
                text: inspectBackupDialog.title
                textFormat: Text.PlainText
                font.pixelSize: 16
                font.weight: Font.DemiBold
                color: theme.foreground
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }
        }
        background: Rectangle {
            color: theme.background
            radius: Math.min(10, theme.radius)
            border.width: 1
            border.color: win.borderColor
        }
        contentItem: ScrollView {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            clip: true
            TextArea {
                readOnly: true
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.NoWrap
                font.family: "monospace"
                font.pixelSize: 11
                color: theme.foreground
                text: backend.selectedBackupFiles.join("\n")
            }
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            AccentButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Close")
                onClicked: inspectBackupDialog.close()
            }
        }
    }

    Dialog {
        id: confirmRestoreDialog
        property string archivePath: ""
        property string archiveName: ""
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 460
        padding: 20
        title: qsTr("Restore Desktop Backup?")
        Material.roundedScale: theme.radius
        Material.elevation: 0

        header: Item {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            implicitHeight: 52
            Label {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.topMargin: 16
                text: confirmRestoreDialog.title
                textFormat: Text.PlainText
                font.pixelSize: 17
                font.weight: Font.DemiBold
                color: theme.foreground
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
            }
        }
        background: Rectangle {
            color: theme.background
            radius: Math.min(10, theme.radius)
            border.width: 1
            border.color: win.borderColor
        }
        contentItem: Label {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            text: qsTr("Restore configs from %1? Opro Backup will automatically create a pre-restore safety archive first.").arg(confirmRestoreDialog.archiveName)
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.pixelSize: 13
            horizontalAlignment: Text.AlignLeft
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            OutlineButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Cancel")
                onClicked: confirmRestoreDialog.close()
            }
            AccentButton {
                text: qsTr("Restore Now")
                onClicked: {
                    const p = confirmRestoreDialog.archivePath
                    confirmRestoreDialog.close()
                    backend.restoreConfigBackup(p)
                }
            }
        }
    }

    Dialog {
        id: confirmDeleteDialog
        property bool isSnapshot: false
        property int snapshotNum: 0
        property string archivePath: ""
        property string targetLabel: ""
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 440
        padding: 20
        title: isSnapshot ? qsTr("Delete System Snapshot?") : qsTr("Delete Backup Archive?")
        Material.roundedScale: theme.radius
        Material.elevation: 0

        header: Item {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            implicitHeight: 52
            Label {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.topMargin: 16
                text: confirmDeleteDialog.title
                textFormat: Text.PlainText
                font.pixelSize: 17
                font.weight: Font.DemiBold
                color: theme.foreground
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
            }
        }
        background: Rectangle {
            color: theme.background
            radius: Math.min(10, theme.radius)
            border.width: 1
            border.color: win.borderColor
        }
        contentItem: Label {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            text: confirmDeleteDialog.isSnapshot
                ? qsTr("Permanently remove Btrfs snapshot %1? This cannot be undone.").arg(confirmDeleteDialog.targetLabel)
                : qsTr("Permanently delete backup archive %1 and its manifest?").arg(confirmDeleteDialog.targetLabel)
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.pixelSize: 13
            horizontalAlignment: Text.AlignLeft
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            OutlineButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Cancel")
                onClicked: confirmDeleteDialog.close()
            }
            AccentButton {
                text: qsTr("Delete")
                onClicked: {
                    const isSnap = confirmDeleteDialog.isSnapshot
                    const num = confirmDeleteDialog.snapshotNum
                    const p = confirmDeleteDialog.archivePath
                    confirmDeleteDialog.close()
                    if (isSnap)
                        backend.deleteSystemSnapshot(num)
                    else
                        backend.deleteConfigBackup(p)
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
        Material.roundedScale: theme.radius
        Material.elevation: 0

        header: Item {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            implicitHeight: 52
            Label {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.topMargin: 16
                text: helpDialog.title
                textFormat: Text.PlainText
                font.pixelSize: 18
                font.weight: Font.DemiBold
                color: theme.foreground
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
            }
        }
        background: Rectangle {
            color: theme.background
            radius: Math.min(10, theme.radius)
            border.width: 1
            border.color: win.borderColor
        }
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            spacing: 8
            Repeater {
                model: [
                    { key: "1 – 4", desc: qsTr("Switch between Overview, Snapshots, Desktop Backups, Folder Sync") },
                    { key: "/ or Ctrl+F", desc: qsTr("Focus search or filter input") },
                    { key: "N", desc: qsTr("Create desktop config backup") },
                    { key: "S", desc: qsTr("Create new Btrfs system snapshot") },
                    { key: "L", desc: qsTr("Toggle live output log drawer") },
                    { key: "R", desc: qsTr("Refresh snapshots, backups, and sync status") },
                    { key: "Esc", desc: qsTr("Close open dialog, log drawer, or unfocus search") },
                    { key: "?", desc: qsTr("Show keyboard shortcuts") },
                    { key: "Q / Ctrl+Q", desc: qsTr("Quit Opro Backup") }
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
    Shortcut { sequence: "2"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "snapshots" }
    Shortcut { sequence: "3"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "desktop" }
    Shortcut { sequence: "4"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "sync" }
    Shortcut { sequence: "/"; enabled: !win.typing && !win.anyModalOpen; onActivated: win.focusSearchField() }
    Shortcut { sequence: "Ctrl+F"; onActivated: win.focusSearchField() }
    Shortcut {
        sequence: "N"
        enabled: !win.typing && !win.anyModalOpen && !backend.busy
        onActivated: backend.createConfigBackup("Quick Backup", true, true, true, backend.scheduleKeepCount)
    }
    Shortcut {
        sequence: "S"
        enabled: !win.typing && !win.anyModalOpen && !backend.busy && backend.snapperAvailable
        onActivated: createSnapshotDialog.open()
    }
    Shortcut { sequence: "L"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.logDrawerOpen = !backend.logDrawerOpen }
    Shortcut { sequence: "R"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.refreshAll() }
    Shortcut { sequence: "?"; enabled: !win.typing && !win.anyModalOpen; onActivated: helpDialog.open() }
    Shortcut { sequence: "Q"; enabled: !win.typing && !win.anyModalOpen; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (confirmDeleteDialog.opened) { confirmDeleteDialog.close(); return }
            if (confirmRestoreDialog.opened) { confirmRestoreDialog.close(); return }
            if (createSnapshotDialog.opened) { createSnapshotDialog.close(); return }
            if (snapshotDiffDialog.opened) { snapshotDiffDialog.close(); return }
            if (inspectBackupDialog.opened) { inspectBackupDialog.close(); return }
            if (helpDialog.opened) { helpDialog.close(); return }
            if (backend.logDrawerOpen) { backend.logDrawerOpen = false; return }
            if (win.typing)
                sidebar.forceActiveFocus()
        }
    }
}
