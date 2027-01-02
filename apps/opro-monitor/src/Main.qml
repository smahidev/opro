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
        property var portSearchField: null
        property var processSearchField: null
        property var serviceSearchField: null
        property var startupSearchField: null
    }

    id: win
    objectName: "mainWindow"
    width: 1180
    height: 760
    minimumWidth: 640
    minimumHeight: 420
    visible: true
    title: qsTr("Opro Monitor")
    color: theme.background

    readonly property bool compact: width < 820

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    onActiveChanged: backend.windowActive = win.active

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property bool typing: activeFocusItem !== null
        && (activeFocusItem instanceof TextField
            || activeFocusItem instanceof TextArea
            || activeFocusItem instanceof TextInput)
    readonly property bool anyModalOpen: processDialog.opened
        || confirmSignalDialog.opened
        || journalDialog.opened
        || helpDialog.opened

    readonly property color panelColor: Qt.tint(theme.background, Qt.alpha(theme.foreground, theme.light ? 0.04 : 0.05))
    readonly property color cardColor: Qt.tint(theme.background, Qt.alpha(theme.foreground, theme.light ? 0.06 : 0.08))
    readonly property color borderColor: Qt.alpha(theme.foreground, 0.14)
    readonly property color mutedColor: Qt.alpha(theme.foreground, 0.62)
    readonly property color dangerColor: theme.colors.red ? theme.colors.red : "#f7768e"
    readonly property color okColor: theme.colors.green ? theme.colors.green : "#73daca"
    readonly property color warnColor: theme.colors.yellow ? theme.colors.yellow : "#e0af68"
    readonly property color secondarySeriesColor: theme.colors.cyan ? theme.colors.cyan : "#7dcfff"
    readonly property color memSeriesColor: theme.colors.magenta ? theme.colors.magenta : "#bb9af7"
    readonly property color diskSeriesColor: theme.colors.yellow ? theme.colors.yellow : "#e0af68"

    readonly property int tabIndex: {
        switch (backend.activeTab) {
        case "processes": return 1
        case "services": return 2
        case "ports": return 3
        case "startup": return 4
        default: return 0
        }
    }

    function fmtNum(val, decimals, _lang) {
        return Number(val).toLocaleString(Qt.locale(), "f", decimals)
    }

    function fmtInt(val, _lang) {
        return Number(val).toLocaleString(Qt.locale(), "f", 0)
    }

    function fmtBytes(bytes, _lang) {
        var b = Number(bytes)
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

    function fmtRate(bps, _lang) {
        var v = Number(bps)
        if (!isFinite(v) || v <= 0)
            return qsTr("0 B/s")
        if (v < 1024)
            return qsTr("%1 B/s").arg(Number(v).toLocaleString(Qt.locale(), "f", 0))
        if (v < 1048576)
            return qsTr("%1 KiB/s").arg(Number(v / 1024.0).toLocaleString(Qt.locale(), "f", 1))
        return qsTr("%1 MiB/s").arg(Number(v / 1048576.0).toLocaleString(Qt.locale(), "f", 2))
    }

    function fmtUptime(totalSec, _lang) {
        var s = Math.max(0, Math.floor(Number(totalSec)))
        var d = Math.floor(s / 86400)
        var h = Math.floor((s % 86400) / 3600)
        var m = Math.floor((s % 3600) / 60)
        if (d > 0)
            return qsTr("%1d %2h %3m").arg(fmtInt(d, _lang)).arg(fmtInt(h, _lang)).arg(fmtInt(m, _lang))
        if (h > 0)
            return qsTr("%1h %2m").arg(fmtInt(h, _lang)).arg(fmtInt(m, _lang))
        return qsTr("%1m").arg(fmtInt(m, _lang))
    }

    function focusSearchField() {
        if (backend.activeTab === "processes")
            (oproControls.processSearchField || win.oproDummyControl).forceActiveFocus();
        else if (backend.activeTab === "services")
            (oproControls.serviceSearchField || win.oproDummyControl).forceActiveFocus();
        else if (backend.activeTab === "ports")
            (oproControls.portSearchField || win.oproDummyControl).forceActiveFocus();
        else if (backend.activeTab === "startup")
            (oproControls.startupSearchField || win.oproDummyControl).forceActiveFocus();
    }

    function openSignalConfirm(pid, name, forceKill) {
        confirmSignalDialog.targetPid = pid
        confirmSignalDialog.targetName = name
        confirmSignalDialog.forceKill = forceKill
        confirmSignalDialog.open()
    }

    component OutlineButton: OproOutlineButton { buttonHeight: 36 }

    component AccentButton: OproAccentButton { buttonHeight: 36 }

    component PillBadge: OproPillBadge {}

    component PerfGraph: Item {
        id: pg
        LayoutMirroring.enabled: false
        property var values: []
        property var secondaryValues: []
        property color primaryColor: theme.accent
        property color secondaryColor: win.secondarySeriesColor
        property bool autoScale: false
        property real maxValue: 100.0
        property int maxSamples: 60

        onValuesChanged: if (pg.visible) canvas.requestPaint()
        onSecondaryValuesChanged: if (pg.visible) canvas.requestPaint()
        onPrimaryColorChanged: if (pg.visible) canvas.requestPaint()
        onSecondaryColorChanged: if (pg.visible) canvas.requestPaint()
        onVisibleChanged: if (pg.visible) canvas.requestPaint()

        Rectangle {
            anchors.fill: parent
            radius: Math.min(6, theme.radius)
            color: Qt.alpha(theme.background, theme.light ? 0.55 : 0.45)
            border.width: 1
            border.color: win.borderColor

            Canvas {
                id: canvas
                anchors.fill: parent
                anchors.margins: 6
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                function computeCeiling() {
                    if (!pg.autoScale)
                        return Math.max(1.0, pg.maxValue)
                    var peak = 1024.0
                    var i = 0
                    for (i = 0; i < pg.values.length; ++i)
                        peak = Math.max(peak, Number(pg.values[i]))
                    for (i = 0; i < pg.secondaryValues.length; ++i)
                        peak = Math.max(peak, Number(pg.secondaryValues[i]))
                    return peak * 1.15
                }

                function drawSeries(ctx, list, ceiling, lineColor, fillArea) {
                    if (!list || list.length === 0)
                        return
                    var w = canvas.width
                    var h = canvas.height
                    var n = list.length
                    var step = pg.maxSamples > 1 ? w / (pg.maxSamples - 1) : w

                    ctx.save()
                    ctx.beginPath()
                    if (n === 1) {
                        const ySingle = h - Math.max(0, Math.min(1, Number(list[0]) / ceiling)) * (h - 2) - 1
                        ctx.moveTo(0, ySingle)
                        ctx.lineTo(w, ySingle)
                        ctx.strokeStyle = lineColor
                        ctx.lineWidth = 2
                        ctx.stroke()
                        if (fillArea) {
                            ctx.lineTo(w, h)
                            ctx.lineTo(0, h)
                            ctx.closePath()
                            ctx.fillStyle = Qt.rgba(lineColor.r, lineColor.g, lineColor.b, 0.16)
                            ctx.fill()
                        }
                        ctx.restore()
                        return
                    }

                    const startX = w - (n - 1) * step
                    for (let i = 0; i < n; ++i) {
                        const x = startX + i * step
                        const ratio = Math.max(0, Math.min(1, Number(list[i]) / ceiling))
                        const y = h - ratio * (h - 2) - 1
                        if (i === 0)
                            ctx.moveTo(x, y)
                        else
                            ctx.lineTo(x, y)
                    }
                    ctx.strokeStyle = lineColor
                    ctx.lineWidth = 2
                    ctx.lineJoin = "round"
                    ctx.lineCap = "round"
                    ctx.stroke()

                    if (fillArea) {
                        ctx.lineTo(w, h)
                        ctx.lineTo(startX, h)
                        ctx.closePath()
                        const grad = ctx.createLinearGradient(0, 0, 0, h)
                        grad.addColorStop(0, Qt.rgba(lineColor.r, lineColor.g, lineColor.b, 0.28))
                        grad.addColorStop(1, Qt.rgba(lineColor.r, lineColor.g, lineColor.b, 0.02))
                        ctx.fillStyle = grad
                        ctx.fill()
                    }
                    ctx.restore()
                }

                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    if (width <= 4 || height <= 4)
                        return

                    // Subtle horizontal quartile guides
                    ctx.strokeStyle = Qt.alpha(theme.foreground, 0.08)
                    ctx.lineWidth = 1
                    for (let g = 1; g <= 3; ++g) {
                        const gy = Math.round(height * (g / 4.0)) + 0.5
                        ctx.beginPath()
                        ctx.moveTo(0, gy)
                        ctx.lineTo(width, gy)
                        ctx.stroke()
                    }

                    const ceilVal = computeCeiling()
                    drawSeries(ctx, pg.secondaryValues, ceilVal, pg.secondaryColor, false)
                    drawSeries(ctx, pg.values, ceilVal, pg.primaryColor, true)
                }
            }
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

            // Left Navigation & Live Mini Telemetry Sidebar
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
                            source: "qrc:/opro-monitor.svg"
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
                                text: qsTr("Opro Monitor")
                                textFormat: Text.PlainText
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                horizontalAlignment: Text.AlignLeft
                                elide: Text.ElideRight
                            }
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Up %1").arg(win.fmtUptime(backend.uptimeSeconds, translator.language))
                                textFormat: Text.PlainText
                                font.pixelSize: 11
                                color: win.mutedColor
                                horizontalAlignment: Text.AlignLeft
                                elide: Text.ElideRight
                            }
                        }
                        OutlineButton {
                            id: helpButton
                            objectName: "helpButton"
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
                            { key: "performance", title: qsTr("Performance"), icon: "\u25d4", shortcutHint: "1", count: -1, warn: false },
                            { key: "processes", title: qsTr("Processes"), icon: "\u2630", shortcutHint: "2", count: backend.totalProcessCount, warn: false },
                            { key: "services", title: qsTr("Services"), icon: "\u2699", shortcutHint: "3", count: backend.failedServiceCount > 0 ? backend.failedServiceCount : backend.totalServiceCount, warn: backend.failedServiceCount > 0 },
                            { key: "ports", title: qsTr("Ports & Net"), icon: "\u21cc", shortcutHint: "4", count: backend.totalPortCount, warn: false },
                            { key: "startup", title: qsTr("Boot Units"), icon: "\u25b6", shortcutHint: "5", count: backend.totalStartupCount, warn: false }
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
                                    visible: navItem.modelData.count > 0 && !win.compact
                                    labelText: win.fmtInt(Math.max(0, navItem.modelData.count), translator.language)
                                    badgeColor: navItem.modelData.warn
                                        ? Qt.alpha(win.dangerColor, 0.24)
                                        : (navItem.selected ? theme.accent : Qt.alpha(theme.foreground, 0.10))
                                    textColor: navItem.modelData.warn
                                        ? win.dangerColor
                                        : (navItem.selected ? theme.accentForeground : win.mutedColor)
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
                                color: navItem.modelData.warn ? win.dangerColor : theme.accent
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

                    // Live Sidebar Quick Meters
                    Rectangle {
                        visible: !win.compact
                        Layout.fillWidth: true
                        implicitHeight: miniMetersCol.implicitHeight + 20
                        radius: Math.min(8, theme.radius)
                        color: win.cardColor
                        border.width: 1
                        border.color: win.borderColor

                        ColumnLayout {
                            id: miniMetersCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("CPU")
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                    horizontalAlignment: Text.AlignLeft
                                }
                                Label {
                                    text: win.fmtNum(backend.cpuUsage, 1, translator.language) + "%"
                                    textFormat: Text.PlainText
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                            }
                            ProgressBar {
                                Layout.fillWidth: true
                                from: 0
                                to: 100
                                value: backend.cpuUsage
                                Material.accent: theme.accent
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Memory")
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                    horizontalAlignment: Text.AlignLeft
                                }
                                Label {
                                    text: win.fmtNum(backend.memPercent, 1, translator.language) + "%"
                                    textFormat: Text.PlainText
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                            }
                            ProgressBar {
                                Layout.fillWidth: true
                                from: 0
                                to: 100
                                value: backend.memPercent
                                Material.accent: win.memSeriesColor
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                visible: backend.cpuTempC >= 0
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("CPU Temp")
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                    horizontalAlignment: Text.AlignLeft
                                }
                                Label {
                                    text: win.fmtNum(backend.cpuTempC, 0, translator.language) + " °C"
                                    textFormat: Text.PlainText
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    color: backend.cpuTempC >= 82 ? win.dangerColor : theme.foreground
                                }
                            }
                        }
                    }

                    // Sampling Rate + Pause / Export Controls
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        ComboBox {
                            id: intervalCombo
                            visible: !win.compact
                            Layout.fillWidth: true
                            model: [
                                { ms: 1000, label: qsTr("1s rate") },
                                { ms: 1500, label: qsTr("1.5s rate") },
                                { ms: 3000, label: qsTr("3s rate") }
                            ]
                            textRole: "label"
                            currentIndex: backend.intervalMs >= 2500 ? 2 : (backend.intervalMs >= 1400 ? 1 : 0)
                            onActivated: function(idx) {
                                backend.intervalMs = model[idx].ms
                            }
                            contentItem: Label {
                                leftPadding: 10
                                rightPadding: 10
                                text: intervalCombo.displayText
                                textFormat: Text.PlainText
                                font: intervalCombo.font
                                color: theme.foreground
                                horizontalAlignment: Text.AlignLeft
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                            }
                        }
                        OutlineButton {
                            objectName: "pauseButton"
                            Layout.fillWidth: win.compact
                            leftPadding: win.compact ? 4 : 12
                            rightPadding: win.compact ? 4 : 12
                            text: win.compact ? (backend.paused ? "\u25b6" : "||") : (backend.paused ? qsTr("Resume") : qsTr("Pause"))
                            ToolTip.visible: hovered && win.compact
                            ToolTip.text: backend.paused ? qsTr("Resume") : qsTr("Pause")
                            onClicked: backend.togglePaused()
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
                            onClicked: backend.refreshNow()
                        }
                        OutlineButton {
                            Layout.fillWidth: true
                            leftPadding: win.compact ? 4 : 12
                            rightPadding: win.compact ? 4 : 12
                            text: win.compact ? "\u25a8" : qsTr("Snapshot")
                            ToolTip.visible: hovered && win.compact
                            ToolTip.text: qsTr("Snapshot")
                            onClicked: filePicker.pickSaveFile("exportSnapshot", qsTr("Save Monitor Snapshot"), "", "opro-monitor-snapshot.txt")
                        }
                    }
                }
            }

            Rectangle {
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                color: win.borderColor
            }

            // Right Main Workspace
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Transient Action / Status Banner
                OproStatusBanner {
                    messageText: backend.statusBanner
                    isError: backend.statusBannerError
                    tone: backend.statusBannerError ? "error" : "info"
                    dismissLabel: "\u2715"
                    errorColor: win.dangerColor
                    borderColor: win.borderColor
                    onDismissed: backend.clearBanner()
                }

                StackLayout {
                    id: mainStack
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: win.tabIndex

                    // =====================================================
                    // PAGE 0: PERFORMANCE TELEMETRY
                    // =====================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 0 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    anchors.fill: parent
                                    contentWidth: width
                                    contentHeight: perfCol.implicitHeight + 36
                                    clip: true
                                    ScrollBar.vertical: ScrollBar {}

                                    ColumnLayout {
                                        id: perfCol
                                        width: parent.width - (win.compact ? 20 : 36)
                                        x: win.compact ? 10 : 18
                                        y: win.compact ? 10 : 18
                                        spacing: 14

                                        // Top Header Row
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Live System Telemetry")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 20
                                                    font.weight: Font.DemiBold
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: backend.cpuModel.length > 0
                                                        ? qsTr("%1 · %2 cores · Load %3").arg(backend.cpuModel).arg(win.fmtInt(backend.cpuCores, translator.language)).arg(backend.loadAverage)
                                                        : qsTr("%1 cores · Load %2").arg(win.fmtInt(backend.cpuCores, translator.language)).arg(backend.loadAverage)
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    horizontalAlignment: Text.AlignLeft
                                                    elide: Text.ElideRight
                                                }
                                            }
                                            PillBadge {
                                                labelText: backend.paused ? qsTr("Paused") : qsTr("Live · %1 ms").arg(win.fmtInt(backend.intervalMs, translator.language))
                                                badgeColor: backend.paused ? Qt.alpha(win.warnColor, 0.20) : Qt.alpha(win.okColor, 0.18)
                                                textColor: backend.paused ? win.warnColor : win.okColor
                                            }
                                        }

                                        // 4 Summary KPI Cards
                                        GridLayout {
                                            Layout.fillWidth: true
                                            columns: win.width < 1100 ? 2 : 4
                                            columnSpacing: 10
                                            rowSpacing: 10

                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 90
                                                radius: Math.min(8, theme.radius)
                                                color: win.cardColor
                                                border.width: 1
                                                border.color: win.borderColor
                                                ColumnLayout {
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    spacing: 4
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("CPU Utilization")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: win.fmtNum(backend.cpuUsage, 1, translator.language) + "%"
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 22
                                                        font.weight: Font.Bold
                                                        color: theme.accent
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: backend.cpuFreqGhz > 0
                                                            ? qsTr("%1 GHz avg").arg(win.fmtNum(backend.cpuFreqGhz, 2, translator.language))
                                                            : qsTr("%1 logical CPUs").arg(win.fmtInt(backend.cpuCores, translator.language))
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                            }

                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 90
                                                radius: Math.min(8, theme.radius)
                                                color: win.cardColor
                                                border.width: 1
                                                border.color: win.borderColor
                                                ColumnLayout {
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    spacing: 4
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Memory Used")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: win.fmtBytes(backend.memUsedBytes, translator.language)
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 22
                                                        font.weight: Font.Bold
                                                        color: win.memSeriesColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("of %1 (%2%)").arg(win.fmtBytes(backend.memTotalBytes, translator.language)).arg(win.fmtNum(backend.memPercent, 1, translator.language))
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                            }

                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 90
                                                radius: Math.min(8, theme.radius)
                                                color: win.cardColor
                                                border.width: 1
                                                border.color: win.borderColor
                                                ColumnLayout {
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    spacing: 4
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: backend.netInterface.length > 0
                                                            ? qsTr("Network (%1)").arg(backend.netInterface)
                                                            : qsTr("Network")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                        elide: Text.ElideRight
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: "↓ " + win.fmtRate(backend.netRxBps, translator.language)
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 20
                                                        font.weight: Font.Bold
                                                        color: win.secondarySeriesColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: "↑ " + win.fmtRate(backend.netTxBps, translator.language)
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                            }

                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 90
                                                radius: Math.min(8, theme.radius)
                                                color: win.cardColor
                                                border.width: 1
                                                border.color: win.borderColor
                                                ColumnLayout {
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    spacing: 4
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Disk Throughput")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("R %1").arg(win.fmtRate(backend.diskReadBps, translator.language))
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 20
                                                        font.weight: Font.Bold
                                                        color: win.diskSeriesColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("W %1").arg(win.fmtRate(backend.diskWriteBps, translator.language))
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                            }
                                        }

                                        // Dual Graph Grid (CPU & Memory, Network & Disk)
                                        GridLayout {
                                            Layout.fillWidth: true
                                            columns: win.compact ? 1 : 2
                                            columnSpacing: 12
                                            rowSpacing: 12

                                            // CPU Graph + Per-Core Bars
                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: cpuPanelCol.implicitHeight + 24
                                                radius: Math.min(8, theme.radius)
                                                color: win.cardColor
                                                border.width: 1
                                                border.color: win.borderColor

                                                ColumnLayout {
                                                    id: cpuPanelCol
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    spacing: 8
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: qsTr("CPU History (60 samples)")
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            text: win.fmtNum(backend.cpuUsage, 1, translator.language) + "%"
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                            color: theme.accent
                                                        }
                                                    }
                                                    PerfGraph {
                                                        Layout.fillWidth: true
                                                        implicitHeight: 118
                                                        values: backend.cpuHistory
                                                        primaryColor: theme.accent
                                                        autoScale: false
                                                        maxValue: 100
                                                    }
                                                    GridLayout {
                                                        Layout.fillWidth: true
                                                        columns: win.compact ? 2 : 4
                                                        columnSpacing: 6
                                                        rowSpacing: 6
                                                        Repeater {
                                                            model: backend.perCoreUsage
                                                            delegate: Rectangle {
                                                                required property int index
                                                                required property real modelData
                                                                Layout.fillWidth: true
                                                                implicitHeight: 24
                                                                radius: Math.min(4, theme.radius)
                                                                color: Qt.alpha(theme.foreground, 0.05)
                                                                RowLayout {
                                                                    anchors.fill: parent
                                                                    anchors.leftMargin: 6
                                                                    anchors.rightMargin: 6
                                                                    spacing: 4
                                                                    Label {
                                                                        text: "C" + index
                                                                        textFormat: Text.PlainText
                                                                        font.pixelSize: 10
                                                                        color: win.mutedColor
                                                                    }
                                                                    Label {
                                                                        Layout.fillWidth: true
                                                                        text: win.fmtInt(Math.round(modelData), translator.language) + "%"
                                                                        textFormat: Text.PlainText
                                                                        font.pixelSize: 10
                                                                        font.weight: Font.Medium
                                                                        horizontalAlignment: Text.AlignLeft
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Memory & Swap Graph
                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                implicitHeight: memPanelCol.implicitHeight + 24
                                                radius: Math.min(8, theme.radius)
                                                color: win.cardColor
                                                border.width: 1
                                                border.color: win.borderColor

                                                ColumnLayout {
                                                    id: memPanelCol
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    spacing: 8
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: qsTr("Memory & Swap")
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            text: win.fmtNum(backend.memPercent, 1, translator.language) + "%"
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                            color: win.memSeriesColor
                                                        }
                                                    }
                                                    PerfGraph {
                                                        Layout.fillWidth: true
                                                        implicitHeight: 118
                                                        values: backend.memHistory
                                                        primaryColor: win.memSeriesColor
                                                        autoScale: false
                                                        maxValue: 100
                                                    }
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 12
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: qsTr("Available: %1").arg(win.fmtBytes(backend.memAvailableBytes, translator.language))
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedColor
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            text: backend.swapTotalBytes > 0
                                                                ? qsTr("Swap: %1 / %2").arg(win.fmtBytes(backend.swapUsedBytes, translator.language)).arg(win.fmtBytes(backend.swapTotalBytes, translator.language))
                                                                : qsTr("Swap: inactive")
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedColor
                                                        }
                                                    }
                                                    Item { Layout.fillHeight: true }
                                                }
                                            }

                                            // Network RX/TX Graph
                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 186
                                                radius: Math.min(8, theme.radius)
                                                color: win.cardColor
                                                border.width: 1
                                                border.color: win.borderColor

                                                ColumnLayout {
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    spacing: 8
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: qsTr("Network Traffic (RX / TX)")
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            text: "↓ " + win.fmtRate(backend.netRxBps, translator.language)
                                                                + "  ↑ " + win.fmtRate(backend.netTxBps, translator.language)
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.secondarySeriesColor
                                                        }
                                                    }
                                                    PerfGraph {
                                                        Layout.fillWidth: true
                                                        Layout.fillHeight: true
                                                        values: backend.netRxHistory
                                                        secondaryValues: backend.netTxHistory
                                                        primaryColor: win.secondarySeriesColor
                                                        secondaryColor: theme.accent
                                                        autoScale: true
                                                    }
                                                }
                                            }

                                            // Disk Read/Write Graph
                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 186
                                                radius: Math.min(8, theme.radius)
                                                color: win.cardColor
                                                border.width: 1
                                                border.color: win.borderColor

                                                ColumnLayout {
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    spacing: 8
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: qsTr("Disk I/O (Read / Write)")
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            text: qsTr("R %1").arg(win.fmtRate(backend.diskReadBps, translator.language))
                                                                + "  " + qsTr("W %1").arg(win.fmtRate(backend.diskWriteBps, translator.language))
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.diskSeriesColor
                                                        }
                                                    }
                                                    PerfGraph {
                                                        Layout.fillWidth: true
                                                        Layout.fillHeight: true
                                                        values: backend.diskReadHistory
                                                        secondaryValues: backend.diskWriteHistory
                                                        primaryColor: win.diskSeriesColor
                                                        secondaryColor: win.memSeriesColor
                                                        autoScale: true
                                                    }
                                                }
                                            }
                                        }

                                        // GPU & Hardware Sensors Strip
                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: sensorsCol.implicitHeight + 24
                                            radius: Math.min(8, theme.radius)
                                            color: win.cardColor
                                            border.width: 1
                                            border.color: win.borderColor

                                            ColumnLayout {
                                                id: sensorsCol
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 8
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("GPU & Thermal Sensors")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 13
                                                        font.weight: Font.DemiBold
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        visible: backend.gpuAvailable
                                                        text: backend.gpuMaxFreqMhz > 0
                                                            ? qsTr("%1 · %2% · %3 / %4 MHz")
                                                                .arg(backend.gpuName)
                                                                .arg(win.fmtNum(backend.gpuUsagePercent, 0, translator.language))
                                                                .arg(win.fmtInt(backend.gpuFreqMhz, translator.language))
                                                                .arg(win.fmtInt(backend.gpuMaxFreqMhz, translator.language))
                                                            : qsTr("%1 · %2%").arg(backend.gpuName).arg(win.fmtNum(backend.gpuUsagePercent, 0, translator.language))
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: theme.accent
                                                        wrapMode: Text.Wrap
                                                    }
                                                }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    Repeater {
                                                        model: backend.sensors
                                                        delegate: PillBadge {
                                                            required property var modelData
                                                            labelText: modelData.label + ": " + win.fmtNum(modelData.tempC, 1, translator.language) + " °C"
                                                            badgeColor: modelData.tempC >= 80
                                                                ? Qt.alpha(win.dangerColor, 0.22)
                                                                : Qt.alpha(theme.foreground, 0.08)
                                                            textColor: modelData.tempC >= 80 ? win.dangerColor : theme.foreground
                                                        }
                                                    }
                                                    Label {
                                                        visible: backend.sensors.length === 0 && !backend.gpuAvailable
                                                        text: qsTr("No hwmon or DRM GPU sensors reported by the kernel.")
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
                    }
                }

                    // =====================================================
                    // PAGE 1: PROCESSES / TASK MANAGER
                    // =====================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 1 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    spacing: 12

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Processes")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 20
                                                font.weight: Font.DemiBold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Inspect running tasks, reprioritize nice level, or send TERM / KILL signals")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                                elide: Text.ElideRight
                                            }
                                        }
                                        PillBadge {
                                            labelText: qsTr("%Ln processes", "", backend.filteredProcessCount)
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        TextField {
                                            id: processSearchField
                                            objectName: "processSearchField"
                                            Component.onCompleted: oproControls.processSearchField = processSearchField
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Filter by name, command, user, or PID…")
                                            Accessible.name: placeholderText
                                            text: backend.processFilter
                                            onTextChanged: backend.processFilter = text
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            OutlineButton {
                                                text: backend.onlyMyProcesses ? qsTr("My Tasks") : qsTr("All Users")
                                                onClicked: backend.onlyMyProcesses = !backend.onlyMyProcesses
                                            }
                                            ComboBox {
                                                implicitWidth: 165
                                                model: [
                                                    { key: "cpu", label: qsTr("Sort: CPU %") },
                                                    { key: "memory", label: qsTr("Sort: Memory") },
                                                    { key: "pid", label: qsTr("Sort: PID") },
                                                    { key: "name", label: qsTr("Sort: Name") }
                                                ]
                                                textRole: "label"
                                                currentIndex: {
                                                    if (backend.processSortBy === "memory") return 1
                                                    if (backend.processSortBy === "pid") return 2
                                                    if (backend.processSortBy === "name") return 3
                                                    return 0
                                                }
                                                onActivated: function(idx) { backend.processSortBy = model[idx].key }
                                            }
                                            OutlineButton {
                                                text: backend.processSortDesc ? "↓" : "↑"
                                                implicitWidth: 38
                                                leftPadding: 6
                                                rightPadding: 6
                                                onClicked: backend.processSortDesc = !backend.processSortDesc
                                            }
                                        }
                                    }

                                    // Table Container
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: Math.min(8, theme.radius)
                                        color: win.cardColor
                                        border.width: 1
                                        border.color: win.borderColor
                                        clip: true

                                        ColumnLayout {
                                            anchors.fill: parent
                                            spacing: 0

                                            // Column Header
                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 34
                                                color: Qt.alpha(theme.foreground, 0.05)
                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 12
                                                    anchors.rightMargin: 12
                                                    spacing: win.compact ? 6 : 10
                                                    Label {
                                                        Layout.preferredWidth: win.compact ? 46 : 68
                                                        text: qsTr("PID")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Process")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        visible: !win.compact
                                                        Layout.preferredWidth: 96
                                                        text: qsTr("User")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.preferredWidth: win.compact ? 58 : 72
                                                        text: qsTr("CPU %")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.preferredWidth: win.compact ? 78 : 96
                                                        text: qsTr("Memory")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        visible: !win.compact
                                                        Layout.preferredWidth: 48
                                                        text: qsTr("Nice")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                            }

                                            ListView {
                                                id: processList
                                                objectName: "processList"
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                clip: true
                                                model: backend.processes
                                                ScrollBar.vertical: ScrollBar {}

                                                delegate: Item {
                                                    id: procRow
                                                    required property var modelData
                                                    required property int index
                                                    readonly property bool isSel: modelData.pid === backend.selectedPid
                                                    width: processList.width
                                                    height: 46
                                                    clip: true

                                                    Rectangle {
                                                        anchors.fill: parent
                                                        color: procRow.isSel
                                                            ? Qt.alpha(theme.accent, theme.light ? 0.16 : 0.22)
                                                            : (procMouse.containsMouse
                                                                ? Qt.alpha(theme.foreground, 0.05)
                                                                : (procRow.index % 2 === 1 ? Qt.alpha(theme.foreground, 0.02) : "transparent"))
                                                    }

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 12
                                                        anchors.rightMargin: 12
                                                        spacing: win.compact ? 6 : 10
                                                        Label {
                                                            Layout.preferredWidth: win.compact ? 46 : 68
                                                            text: String(procRow.modelData.pid)
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedColor
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 1
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: procRow.modelData.name
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 13
                                                                font.weight: Font.Medium
                                                                maximumLineCount: 1
                                                                horizontalAlignment: Text.AlignLeft
                                                                elide: Text.ElideRight
                                                            }
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: procRow.modelData.command
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 11
                                                                color: win.mutedColor
                                                                maximumLineCount: 1
                                                                horizontalAlignment: Text.AlignLeft
                                                                elide: Text.ElideRight
                                                            }
                                                        }
                                                        Label {
                                                            visible: !win.compact
                                                            Layout.preferredWidth: 96
                                                            text: procRow.modelData.user
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: procRow.modelData.isMine ? theme.foreground : win.mutedColor
                                                            horizontalAlignment: Text.AlignLeft
                                                            elide: Text.ElideRight
                                                        }
                                                        Label {
                                                            Layout.preferredWidth: win.compact ? 58 : 72
                                                            text: win.fmtNum(procRow.modelData.cpuPercent, 1, translator.language) + "%"
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            font.weight: procRow.modelData.cpuPercent >= 20 ? Font.DemiBold : Font.Normal
                                                            color: procRow.modelData.cpuPercent >= 50 ? win.dangerColor : theme.foreground
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            Layout.preferredWidth: win.compact ? 78 : 96
                                                            text: win.fmtBytes(procRow.modelData.memBytes, translator.language)
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            visible: !win.compact
                                                            Layout.preferredWidth: 48
                                                            text: String(procRow.modelData.nice)
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedColor
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }

                                                    MouseArea {
                                                        id: procMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        onClicked: backend.selectedPid = procRow.modelData.pid
                                                        onDoubleClicked: {
                                                            backend.selectedPid = procRow.modelData.pid
                                                            processDialog.open()
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Bottom Process Action Bar
                                    ColumnLayout {
                                        id: procActionBar
                                        Layout.fillWidth: true
                                        spacing: 8
                                        readonly property bool hasSel: backend.selectedProcess && backend.selectedProcess.pid > 0
                                        readonly property bool canSignal: hasSel && backend.selectedProcess.pid > 1

                                        Label {
                                            Layout.fillWidth: true
                                            text: procActionBar.hasSel
                                                ? qsTr("Selected: %1 (PID %2 · %3)")
                                                    .arg(backend.selectedProcess.name)
                                                    .arg(String(backend.selectedProcess.pid))
                                                    .arg(backend.selectedProcess.user)
                                                : qsTr("Select a process row to inspect or manage it.")
                                            textFormat: Text.PlainText
                                            font.pixelSize: 12
                                            color: win.mutedColor
                                            horizontalAlignment: Text.AlignLeft
                                            wrapMode: Text.Wrap
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            OutlineButton {
                                                enabled: procActionBar.hasSel
                                                text: qsTr("Inspect & Nice")
                                                onClicked: processDialog.open()
                                            }
                                            OutlineButton {
                                                enabled: procActionBar.canSignal && !backend.actionBusy
                                                text: qsTr("End (TERM)")
                                                onClicked: win.openSignalConfirm(backend.selectedProcess.pid, backend.selectedProcess.name, false)
                                            }
                                            AccentButton {
                                                enabled: procActionBar.canSignal && !backend.actionBusy
                                                text: qsTr("Kill (KILL)")
                                                onClicked: win.openSignalConfirm(backend.selectedProcess.pid, backend.selectedProcess.name, true)
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // =====================================================
                    // PAGE 2: SYSTEMD SERVICES & JOURNAL
                    // =====================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 2 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    spacing: 12

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Systemd Services")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 20
                                                font.weight: Font.DemiBold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Start, stop, restart units and inspect recent journalctl logs")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                                elide: Text.ElideRight
                                            }
                                        }
                                        PillBadge {
                                            visible: backend.failedServiceCount > 0
                                            labelText: qsTr("%Ln failed", "", backend.failedServiceCount)
                                            badgeColor: Qt.alpha(win.dangerColor, 0.20)
                                            textColor: win.dangerColor
                                        }
                                        PillBadge {
                                            labelText: qsTr("%Ln services", "", backend.filteredServiceCount)
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        TextField {
                                            id: serviceSearchField
                                            objectName: "serviceSearchField"
                                            Component.onCompleted: oproControls.serviceSearchField = serviceSearchField
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Filter service unit or description…")
                                            Accessible.name: placeholderText
                                            text: backend.serviceFilter
                                            onTextChanged: backend.serviceFilter = text
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            ComboBox {
                                                implicitWidth: 155
                                                model: [
                                                    { key: "all", label: qsTr("All Scopes") },
                                                    { key: "user", label: qsTr("User Scope") },
                                                    { key: "system", label: qsTr("System Scope") }
                                                ]
                                                textRole: "label"
                                                currentIndex: backend.serviceScope === "user" ? 1 : (backend.serviceScope === "system" ? 2 : 0)
                                                onActivated: function(idx) { backend.serviceScope = model[idx].key }
                                            }
                                            ComboBox {
                                                implicitWidth: 145
                                                model: [
                                                    { key: "all", label: qsTr("All States") },
                                                    { key: "active", label: qsTr("Active") },
                                                    { key: "failed", label: qsTr("Failed") },
                                                    { key: "inactive", label: qsTr("Inactive") }
                                                ]
                                                textRole: "label"
                                                currentIndex: {
                                                    if (backend.serviceStateFilter === "active") return 1
                                                    if (backend.serviceStateFilter === "failed") return 2
                                                    if (backend.serviceStateFilter === "inactive") return 3
                                                    return 0
                                                }
                                                onActivated: function(idx) { backend.serviceStateFilter = model[idx].key }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: backend.serviceNotice.length > 0
                                        Layout.fillWidth: true
                                        implicitHeight: noticeSvcLbl.implicitHeight + 16
                                        radius: Math.min(6, theme.radius)
                                        color: Qt.alpha(win.warnColor, 0.14)
                                        Label {
                                            id: noticeSvcLbl
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            text: backend.serviceNotice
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
                                            id: serviceList
                                            anchors.fill: parent
                                            clip: true
                                            model: backend.services
                                            ScrollBar.vertical: ScrollBar {}

                                            delegate: Item {
                                                id: svcRow
                                                required property var modelData
                                                required property int index
                                                readonly property bool isSel: backend.selectedServiceUnit === modelData.unit
                                                    && backend.selectedServiceScope === modelData.scope
                                                width: serviceList.width
                                                height: svcRowCol.implicitHeight + 16

                                                Rectangle {
                                                    anchors.fill: parent
                                                    color: svcRow.isSel
                                                        ? Qt.alpha(theme.accent, theme.light ? 0.16 : 0.22)
                                                        : (svcMouse.containsMouse
                                                            ? Qt.alpha(theme.foreground, 0.05)
                                                            : (svcRow.index % 2 === 1 ? Qt.alpha(theme.foreground, 0.02) : "transparent"))
                                                }

                                                MouseArea {
                                                    id: svcMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    onClicked: backend.selectService(svcRow.modelData.unit, svcRow.modelData.scope)
                                                }

                                                ColumnLayout {
                                                    id: svcRowCol
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: 8
                                                    spacing: 6
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 6
                                                        Label {
                                                            text: svcRow.modelData.unit
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.weight: Font.Medium
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        PillBadge {
                                                            labelText: svcRow.modelData.scope
                                                        }
                                                        PillBadge {
                                                            labelText: svcRow.modelData.active + " (" + svcRow.modelData.sub + ")"
                                                            badgeColor: svcRow.modelData.isFailed
                                                                ? Qt.alpha(win.dangerColor, 0.22)
                                                                : (svcRow.modelData.active === "active"
                                                                    ? Qt.alpha(win.okColor, 0.18)
                                                                    : Qt.alpha(theme.foreground, 0.08))
                                                            textColor: svcRow.modelData.isFailed
                                                                ? win.dangerColor
                                                                : (svcRow.modelData.active === "active" ? win.okColor : win.mutedColor)
                                                        }
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: svcRow.modelData.description
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                        elide: Text.ElideRight
                                                    }
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 6
                                                        OutlineButton {
                                                            buttonHeight: 28
                                                            text: qsTr("Logs")
                                                            onClicked: {
                                                                backend.selectService(svcRow.modelData.unit, svcRow.modelData.scope)
                                                                journalDialog.open()
                                                            }
                                                        }
                                                        OutlineButton {
                                                            buttonHeight: 28
                                                            enabled: !backend.actionBusy && svcRow.modelData.active !== "active"
                                                            text: qsTr("Start")
                                                            onClicked: backend.controlService(svcRow.modelData.unit, svcRow.modelData.scope, "start")
                                                        }
                                                        OutlineButton {
                                                            buttonHeight: 28
                                                            enabled: !backend.actionBusy && svcRow.modelData.active === "active"
                                                            text: qsTr("Stop")
                                                            onClicked: backend.controlService(svcRow.modelData.unit, svcRow.modelData.scope, "stop")
                                                        }
                                                        OutlineButton {
                                                            buttonHeight: 28
                                                            enabled: !backend.actionBusy
                                                            text: qsTr("Restart")
                                                            onClicked: backend.controlService(svcRow.modelData.unit, svcRow.modelData.scope, "restart")
                                                        }
                                                    }
                                                }
                                            }

                                            OproEmptyState {
                                                anchors.centerIn: parent
                                                width: Math.min(parent.width - 32, 420)
                                                visible: !backend.servicesBusy && backend.filteredServiceCount === 0
                                                titleText: qsTr("No matching systemd services found.")
                                                surfaceColor: win.cardColor
                                                borderColor: win.borderColor
                                                mutedColor: win.mutedColor
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // =====================================================
                    // PAGE 3: PORTS & NETWORK SOCKETS
                    // =====================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 3 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    spacing: 12

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Listening Ports & Sockets")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 20
                                                font.weight: Font.DemiBold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Active TCP and UDP listeners reported by ss -tulnp")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                                elide: Text.ElideRight
                                            }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            PillBadge {
                                                visible: backend.netInterface.length > 0
                                                labelText: backend.netInterface + " ↓" + win.fmtRate(backend.netRxBps, translator.language)
                                                    + " ↑" + win.fmtRate(backend.netTxBps, translator.language)
                                                badgeColor: Qt.alpha(win.secondarySeriesColor, 0.16)
                                                textColor: win.secondarySeriesColor
                                            }
                                            PillBadge {
                                                labelText: qsTr("%Ln sockets", "", backend.filteredPortCount)
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        TextField {
                                            id: portSearchField
                                            objectName: "portSearchField"
                                            Component.onCompleted: oproControls.portSearchField = portSearchField
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Filter by port, local address, or process…")
                                            Accessible.name: placeholderText
                                            text: backend.portFilter
                                            onTextChanged: backend.portFilter = text
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            ComboBox {
                                                implicitWidth: 168
                                                model: [
                                                    { key: "all", label: qsTr("All Protocols") },
                                                    { key: "tcp", label: qsTr("TCP Only") },
                                                    { key: "udp", label: qsTr("UDP Only") }
                                                ]
                                                textRole: "label"
                                                currentIndex: backend.portProtoFilter === "tcp" ? 1 : (backend.portProtoFilter === "udp" ? 2 : 0)
                                                onActivated: function(idx) { backend.portProtoFilter = model[idx].key }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: backend.portNotice.length > 0
                                        Layout.fillWidth: true
                                        implicitHeight: noticePortLbl.implicitHeight + 16
                                        radius: Math.min(6, theme.radius)
                                        color: Qt.alpha(win.warnColor, 0.14)
                                        Label {
                                            id: noticePortLbl
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            text: backend.portNotice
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

                                        ColumnLayout {
                                            anchors.fill: parent
                                            spacing: 0

                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 34
                                                color: Qt.alpha(theme.foreground, 0.05)
                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 12
                                                    anchors.rightMargin: 12
                                                    spacing: win.compact ? 6 : 10
                                                    Label {
                                                        Layout.preferredWidth: win.compact ? 50 : 70
                                                        text: qsTr("Proto")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        visible: !win.compact
                                                        Layout.preferredWidth: 88
                                                        text: qsTr("State")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.preferredWidth: win.compact ? 60 : 84
                                                        text: qsTr("Port")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Local Address")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.preferredWidth: win.compact ? 174 : 200
                                                        text: qsTr("Process")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                            }

                                            ListView {
                                                id: portList
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                clip: true
                                                model: backend.ports
                                                ScrollBar.vertical: ScrollBar {}

                                                delegate: Item {
                                                    id: portRow
                                                    required property var modelData
                                                    required property int index
                                                    width: portList.width
                                                    height: 44

                                                    Rectangle {
                                                        anchors.fill: parent
                                                        color: portMouse.containsMouse
                                                            ? Qt.alpha(theme.foreground, 0.05)
                                                            : (portRow.index % 2 === 1 ? Qt.alpha(theme.foreground, 0.02) : "transparent")
                                                    }
                                                    MouseArea {
                                                        id: portMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                    }
                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 12
                                                        anchors.rightMargin: 12
                                                        spacing: win.compact ? 6 : 10
                                                        PillBadge {
                                                            Layout.preferredWidth: win.compact ? 50 : 70
                                                            labelText: portRow.modelData.proto.toUpperCase()
                                                            badgeColor: portRow.modelData.proto.indexOf("tcp") === 0
                                                                ? Qt.alpha(theme.accent, 0.16)
                                                                : Qt.alpha(win.secondarySeriesColor, 0.16)
                                                            textColor: portRow.modelData.proto.indexOf("tcp") === 0
                                                                ? theme.accent
                                                                : win.secondarySeriesColor
                                                        }
                                                        Label {
                                                            visible: !win.compact
                                                            Layout.preferredWidth: 88
                                                            text: portRow.modelData.state
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedColor
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            Layout.preferredWidth: win.compact ? 60 : 84
                                                            text: portRow.modelData.portText
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: portRow.modelData.address
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            horizontalAlignment: Text.AlignLeft
                                                            elide: Text.ElideRight
                                                        }
                                                        Label {
                                                            Layout.preferredWidth: win.compact ? 110 : 128
                                                            text: portRow.modelData.process.length > 0
                                                                ? portRow.modelData.process + " (" + portRow.modelData.pid + ")"
                                                                : qsTr("root / hidden")
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: portRow.modelData.pid > 0 ? theme.foreground : win.mutedColor
                                                            horizontalAlignment: Text.AlignLeft
                                                            elide: Text.ElideRight
                                                        }
                                                        OutlineButton {
                                                            visible: portRow.modelData.pid > 0
                                                            buttonHeight: 28
                                                            text: qsTr("Task")
                                                            onClicked: {
                                                                backend.selectedPid = portRow.modelData.pid
                                                                backend.activeTab = "processes"
                                                            }
                                                        }
                                                    }
                                                }

                                                Label {
                                                    anchors.centerIn: parent
                                                    visible: !backend.portsBusy && backend.filteredPortCount === 0
                                                    text: qsTr("No matching listening sockets found.")
                                                    textFormat: Text.PlainText
                                                    color: win.mutedColor
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // =====================================================
                    // PAGE 4: STARTUP UNITS
                    // =====================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 4 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    spacing: 12

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Boot Units (systemd)")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 20
                                                font.weight: Font.DemiBold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Enable or disable systemd service auto-start on boot and user login")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                                elide: Text.ElideRight
                                            }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            OutlineButton {
                                                text: qsTr("Login Apps")
                                                onClicked: backend.openLoginStartupApps()
                                            }
                                            PillBadge {
                                                labelText: qsTr("%Ln unit files", "", backend.filteredStartupCount)
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        TextField {
                                            id: startupSearchField
                                            objectName: "startupSearchField"
                                            Component.onCompleted: oproControls.startupSearchField = startupSearchField
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Filter unit file name or state…")
                                            Accessible.name: placeholderText
                                            text: backend.startupFilter
                                            onTextChanged: backend.startupFilter = text
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            ComboBox {
                                                implicitWidth: 155
                                                model: [
                                                    { key: "all", label: qsTr("All Scopes") },
                                                    { key: "user", label: qsTr("User Scope") },
                                                    { key: "system", label: qsTr("System Scope") }
                                                ]
                                                textRole: "label"
                                                currentIndex: backend.startupScope === "user" ? 1 : (backend.startupScope === "system" ? 2 : 0)
                                                onActivated: function(idx) { backend.startupScope = model[idx].key }
                                            }
                                            ComboBox {
                                                implicitWidth: 145
                                                model: [
                                                    { key: "all", label: qsTr("All States") },
                                                    { key: "enabled", label: qsTr("Enabled") },
                                                    { key: "disabled", label: qsTr("Disabled") }
                                                ]
                                                textRole: "label"
                                                currentIndex: backend.startupStateFilter === "enabled" ? 1 : (backend.startupStateFilter === "disabled" ? 2 : 0)
                                                onActivated: function(idx) { backend.startupStateFilter = model[idx].key }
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
                                            id: startupList
                                            anchors.fill: parent
                                            clip: true
                                            model: backend.startupUnits
                                            ScrollBar.vertical: ScrollBar {}

                                            delegate: Item {
                                                id: stRow
                                                required property var modelData
                                                required property int index
                                                width: startupList.width
                                                height: stRowCol.implicitHeight + 16
                                                clip: true

                                                Rectangle {
                                                    anchors.fill: parent
                                                    color: stMouse.containsMouse
                                                        ? Qt.alpha(theme.foreground, 0.05)
                                                        : (stRow.index % 2 === 1 ? Qt.alpha(theme.foreground, 0.02) : "transparent")
                                                }
                                                MouseArea {
                                                    id: stMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                }

                                                ColumnLayout {
                                                    id: stRowCol
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: 8
                                                    spacing: 6
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: stRow.modelData.unit
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 13
                                                        font.weight: Font.Medium
                                                        horizontalAlignment: Text.AlignLeft
                                                        elide: Text.ElideRight
                                                    }
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 6
                                                        PillBadge {
                                                            labelText: stRow.modelData.scope
                                                        }
                                                        PillBadge {
                                                            labelText: stRow.modelData.state
                                                            badgeColor: stRow.modelData.enabled
                                                                ? Qt.alpha(win.okColor, 0.18)
                                                                : Qt.alpha(theme.foreground, 0.08)
                                                            textColor: stRow.modelData.enabled ? win.okColor : win.mutedColor
                                                        }
                                                        OutlineButton {
                                                            buttonHeight: 28
                                                            readonly property bool isTemplate: stRow.modelData.unit.indexOf("@.") >= 0
                                                            enabled: !backend.actionBusy && stRow.modelData.toggleable && !isTemplate
                                                            text: isTemplate
                                                                ? qsTr("Template")
                                                                : (stRow.modelData.toggleable
                                                                    ? (stRow.modelData.enabled ? qsTr("Disable") : qsTr("Enable"))
                                                                    : stRow.modelData.state)
                                                            onClicked: backend.setStartupEnabled(
                                                                stRow.modelData.unit,
                                                                stRow.modelData.scope,
                                                                !stRow.modelData.enabled)
                                                        }
                                                    }
                                                }
                                            }

                                            Label {
                                                anchors.centerIn: parent
                                                visible: !backend.startupBusy && backend.filteredStartupCount === 0
                                                text: qsTr("No matching systemd unit files found.")
                                                textFormat: Text.PlainText
                                                color: win.mutedColor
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

    // =========================================================================
    // DIALOG: PROCESS INSPECTOR & PRIORITY (NICE)
    // =========================================================================
    Dialog {
        id: processDialog
        objectName: "processDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: Math.min(560, win.width - 32)
        padding: 20
        title: qsTr("Process Inspector")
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
                text: processDialog.title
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
            Accessible.role: Accessible.Dialog
            Accessible.name: title
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            spacing: 12

            Label {
                Layout.fillWidth: true
                text: backend.selectedProcess && backend.selectedProcess.pid
                    ? qsTr("%1 (PID %2 · PPID %3)")
                        .arg(backend.selectedProcess.name)
                        .arg(String(backend.selectedProcess.pid))
                        .arg(String(backend.selectedProcess.ppid))
                    : qsTr("No process selected")
                textFormat: Text.PlainText
                font.pixelSize: 16
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignLeft
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: procCmdLbl.implicitHeight + 16
                radius: Math.min(6, theme.radius)
                color: win.cardColor
                border.width: 1
                border.color: win.borderColor
                Label {
                    id: procCmdLbl
                    anchors.fill: parent
                    anchors.margins: 8
                    text: backend.selectedProcess && backend.selectedProcess.command ? backend.selectedProcess.command : "-"
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    wrapMode: Text.WrapAnywhere
                    horizontalAlignment: Text.AlignLeft
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 16
                rowSpacing: 6
                Label {
                    text: qsTr("Owner: %1").arg(backend.selectedProcess && backend.selectedProcess.user ? backend.selectedProcess.user : "-")
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                }
                Label {
                    text: qsTr("Threads: %1").arg(backend.selectedProcess && backend.selectedProcess.threads ? win.fmtInt(backend.selectedProcess.threads, translator.language) : "0")
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                }
                Label {
                    text: qsTr("CPU: %1%").arg(backend.selectedProcess && backend.selectedProcess.pid ? win.fmtNum(backend.selectedProcess.cpuPercent, 1, translator.language) : "0.0")
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                }
                Label {
                    text: qsTr("Memory: %1").arg(backend.selectedProcess && backend.selectedProcess.pid ? win.fmtBytes(backend.selectedProcess.memBytes, translator.language) : win.fmtBytes(0, translator.language))
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                }
            }

            Label {
                Layout.fillWidth: true
                text: qsTr("Scheduling Priority (nice)")
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: win.mutedColor
                horizontalAlignment: Text.AlignLeft
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: [-5, 0, 5, 10, 19]
                    delegate: OutlineButton {
                        required property int modelData
                        readonly property bool activeNice: backend.selectedProcess && backend.selectedProcess.nice === modelData
                        Layout.fillWidth: true
                        enabled: backend.selectedProcess && backend.selectedProcess.pid > 1 && !backend.actionBusy
                        text: (modelData > 0 ? "+" : "") + String(modelData)
                        font.bold: activeNice
                        onClicked: backend.reniceProcess(backend.selectedProcess.pid, modelData)
                    }
                }
            }
        }

        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            OutlineButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Close")
                onClicked: processDialog.close()
            }
            OutlineButton {
                enabled: backend.selectedProcess && backend.selectedProcess.pid > 1 && !backend.actionBusy
                text: qsTr("End (TERM)")
                onClicked: {
                    processDialog.close()
                    win.openSignalConfirm(backend.selectedProcess.pid, backend.selectedProcess.name, false)
                }
            }
            AccentButton {
                enabled: backend.selectedProcess && backend.selectedProcess.pid > 1 && !backend.actionBusy
                text: qsTr("Kill (KILL)")
                onClicked: {
                    processDialog.close()
                    win.openSignalConfirm(backend.selectedProcess.pid, backend.selectedProcess.name, true)
                }
            }
        }
    }

    // =========================================================================
    // DIALOG: SIGNAL CONFIRMATION
    // =========================================================================
    Dialog {
        id: confirmSignalDialog
        property int targetPid: -1
        property string targetName: ""
        property bool forceKill: false
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 440
        padding: 20
        title: forceKill ? qsTr("Force Kill Process") : qsTr("Terminate Process")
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
                text: confirmSignalDialog.title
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

        contentItem: Label {
            Accessible.role: Accessible.Dialog
            Accessible.name: title
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            text: confirmSignalDialog.forceKill
                ? qsTr("Send SIGKILL (-9) to %1 (PID %2)? Unsaved state will be lost immediately.").arg(confirmSignalDialog.targetName).arg(String(confirmSignalDialog.targetPid))
                : qsTr("Send SIGTERM (-15) to %1 (PID %2) to request a graceful exit?").arg(confirmSignalDialog.targetName).arg(String(confirmSignalDialog.targetPid))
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
                onClicked: confirmSignalDialog.close()
            }
            AccentButton {
                text: confirmSignalDialog.forceKill ? qsTr("Send KILL") : qsTr("Send TERM")
                onClicked: {
                    var pid = confirmSignalDialog.targetPid
                    var force = confirmSignalDialog.forceKill
                    confirmSignalDialog.close()
                    if (force)
                        backend.killProcess(pid)
                    else
                        backend.terminateProcess(pid)
                }
            }
        }
    }

    // =========================================================================
    // DIALOG: SYSTEMD JOURNAL LOGS
    // =========================================================================
    Dialog {
        id: journalDialog
        objectName: "journalDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: Math.min(740, win.width - 32)
        implicitHeight: Math.min(500, win.height - 32)
        padding: 20
        title: backend.selectedServiceUnit.length > 0
            ? qsTr("Journal Logs — %1").arg(backend.selectedServiceUnit)
            : qsTr("Journal Logs")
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
                text: journalDialog.title
                textFormat: Text.PlainText
                font.pixelSize: 18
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
            Accessible.role: Accessible.Dialog
            Accessible.name: title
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
                text: backend.journalBusy ? qsTr("Loading journal entries…") : backend.journalText
            }
        }

        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            OutlineButton {
                enabled: !backend.journalBusy && backend.selectedServiceUnit.length > 0
                text: qsTr("Refresh")
                onClicked: backend.loadServiceJournal(backend.selectedServiceUnit, backend.selectedServiceScope)
            }
            AccentButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Close")
                onClicked: journalDialog.close()
            }
        }
    }

    // =========================================================================
    // DIALOG: KEYBOARD SHORTCUTS HELP
    // =========================================================================
    Dialog {
        id: helpDialog
        objectName: "helpDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 520
        padding: 20
        title: qsTr("Keyboard Shortcuts")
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
            Accessible.role: Accessible.Dialog
            Accessible.name: title
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            spacing: 8
            Repeater {
                model: [
                    { key: "1 – 5", desc: qsTr("Switch between Performance, Processes, Services, Ports, Startup") },
                    { key: "/ or Ctrl+F", desc: qsTr("Focus search box in the current tab") },
                    { key: "Space", desc: qsTr("Pause or resume live telemetry sampling") },
                    { key: "R", desc: qsTr("Refresh telemetry and active view immediately") },
                    { key: "Ctrl+E", desc: qsTr("Export diagnostic snapshot to Documents") },
                    { key: "Esc", desc: qsTr("Close open dialog or clear search") },
                    { key: "?", desc: qsTr("Show keyboard shortcuts") },
                    { key: "Q / Ctrl+Q", desc: qsTr("Quit Opro Monitor") }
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

    Connections {
        target: filePicker
        function onPicked(requestId, path) {
            if (requestId === "exportSnapshot")
                backend.exportSnapshot(path)
        }
        function onFailed(requestId, error) {
            if (requestId === "exportSnapshot")
                backend.showNotice(error, true)
        }
    }

    // =========================================================================
    // WINDOW SHORTCUTS
    // =========================================================================
    Shortcut { sequence: "1"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "performance" }
    Shortcut { sequence: "2"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "processes" }
    Shortcut { sequence: "3"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "services" }
    Shortcut { sequence: "4"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "ports" }
    Shortcut { sequence: "5"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "startup" }
    Shortcut { sequence: "/"; enabled: !win.typing && !win.anyModalOpen; onActivated: win.focusSearchField() }
    Shortcut { sequence: "Ctrl+F"; onActivated: win.focusSearchField() }
    Shortcut { sequence: "Space"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.togglePaused() }
    Shortcut { sequence: "R"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.refreshNow() }
    Shortcut { sequence: "Ctrl+E"; onActivated: filePicker.pickSaveFile("exportSnapshot", qsTr("Save Monitor Snapshot"), "", "opro-monitor-snapshot.txt") }
    Shortcut { sequence: "?"; enabled: !win.typing && !win.anyModalOpen; onActivated: helpDialog.open() }
    Shortcut { sequence: "Q"; enabled: !win.typing && !win.anyModalOpen; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (confirmSignalDialog.opened) { confirmSignalDialog.close(); return }
            if (processDialog.opened) { processDialog.close(); return }
            if (journalDialog.opened) { journalDialog.close(); return }
            if (helpDialog.opened) { helpDialog.close(); return }
            if (win.typing)
                sidebar.forceActiveFocus()
        }
    }
}
