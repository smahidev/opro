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
        property var serialInputField: null
    }

    id: win
    width: 1160
    height: 760
    minimumWidth: 640
    minimumHeight: 420
    visible: true
    title: qsTr("Opro Devices")
    color: theme.background

    readonly property bool compact: width < 820

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property color surfaceColor: theme.colors.lighter_background || theme.background
    readonly property color sidebarColor: theme.colors.dark_background || theme.background
    readonly property color mutedText: theme.colors.dark_foreground || theme.foreground
    readonly property color hairlineColor: theme.colors.selection || theme.muted || theme.foreground
    readonly property int cardRadius: theme.radius
    readonly property int smallRadius: Math.min(6, theme.radius)
    readonly property int chipRadius: Math.min(4, theme.radius)

    property int section: typeof initialSection === "number" ? Math.max(0, Math.min(7, initialSection)) : 0
    property string queryText: ""
    property string pciCategory: "all"
    property bool serialMonitorOpen: false
    property string selectedSerialPath: ""
    property bool sendHexMode: false

    readonly property bool modalOpen: detailDialog.opened || helpDialog.opened
    readonly property bool typing: modalOpen || filterField.activeFocus || (oproControls.serialInputField || win.oproDummyControl).activeFocus

    Component.onCompleted: syncDefaultSerialPort()

    Connections {
        target: backend
        function onSerialChanged() { win.syncDefaultSerialPort() }
    }

    function syncDefaultSerialPort() {
        const ports = backend.serialPorts || []
        if (ports.length === 0) {
            if (!serialMonitor.connected)
                win.selectedSerialPath = ""
            return
        }
        for (let i = 0; i < ports.length; i++) {
            if (ports[i].path === win.selectedSerialPath)
                return
        }
        win.selectedSerialPath = ports[0].path
    }

    function matchesQuery(fields) {
        const q = win.queryText.trim().toLowerCase()
        if (q.length === 0)
            return true
        for (let i = 0; i < fields.length; i++) {
            if (String(fields[i] || "").toLowerCase().indexOf(q) >= 0)
                return true
        }
        return false
    }

    function filteredSerialList() {
        const list = backend.serialPorts || []
        const out = []
        for (let i = 0; i < list.length; i++) {
            const p = list[i]
            if (matchesQuery([p.name, p.path, p.chip, p.driver, p.vidPid, p.manufacturer, p.product, p.byId]))
                out.push(p)
        }
        return out
    }

    function filteredUsbList() {
        const list = backend.usbDevices || []
        const out = []
        for (let i = 0; i < list.length; i++) {
            const d = list[i]
            if (matchesQuery([d.busId, d.vidPid, d.product, d.manufacturer, d.driver, d.serial]))
                out.push(d)
        }
        return out
    }

    function filteredStorageList() {
        const list = backend.storageDevices || []
        const out = []
        for (let i = 0; i < list.length; i++) {
            const d = list[i]
            if (matchesQuery([d.name, d.path, d.model, d.vendor, d.serial, d.transport]))
                out.push(d)
        }
        return out
    }

    function filteredPciList() {
        const list = backend.pciDevices || []
        const out = []
        for (let i = 0; i < list.length; i++) {
            const p = list[i]
            if (win.pciCategory !== "all" && p.category !== win.pciCategory)
                continue
            if (matchesQuery([p.slot, p.pciId, p.deviceClass, p.name, p.driver, p.modules, p.subsystem]))
                out.push(p)
        }
        return out
    }

    function openDetail(item) {
        backend.selectDevice(item)
        detailDialog.open()
    }

    function openSerialInMonitor(portPath) {
        win.selectedSerialPath = portPath
        win.serialMonitorOpen = true
        win.section = 1
    }

    function statusBannerText() {
        const code = backend.statusCode
        const arg = backend.statusArg
        if (code === "uucpAdded") return qsTr("Added %1 to uucp group (re-login to apply permanently)").arg(arg)
        if (code === "portUnlocked") return qsTr("Granted read/write access to %1").arg(arg)
        if (code === "usbReset") return qsTr("Reset USB device %1").arg(arg)
        if (code === "mounted") return qsTr("Mounted %1").arg(arg)
        if (code === "unmounted") return qsTr("Unmounted %1").arg(arg)
        if (code === "ejected") return qsTr("Safely powered off %1").arg(arg)
        if (code === "audioDefaultSet") return qsTr("Default audio device updated")
        if (code === "btConnected") return qsTr("Connected Bluetooth device %1").arg(arg)
        if (code === "btDisconnected") return qsTr("Disconnected Bluetooth device %1").arg(arg)
        if (code === "btPowerOn") return qsTr("Bluetooth radio powered on")
        if (code === "btPowerOff") return qsTr("Bluetooth radio powered off")
        if (code === "btScanStarted") return qsTr("Scanning for nearby Bluetooth devices…")
        if (code === "btScanStopped") return qsTr("Bluetooth scan stopped")
        if (code === "btPaired") return qsTr("Paired & connected Bluetooth device %1").arg(arg)
        if (code === "btTrusted") return qsTr("Trusted Bluetooth device %1").arg(arg)
        if (code === "btUntrusted") return qsTr("Untrusted Bluetooth device %1").arg(arg)
        if (code === "btRemoved") return qsTr("Forgot Bluetooth device %1").arg(arg)
        if (code === "rfkillToggled") return qsTr("Updated radio state")
        if (code === "fwRefreshed") return qsTr("Firmware metadata refreshed")
        if (code === "reportSaved") return qsTr("Hardware report saved to %1").arg(arg)
        if (code === "exportFailed") return qsTr("Failed to save report to %1").arg(arg)
        if (code === "invalidDevice") return qsTr("Invalid device identifier: %1").arg(arg)
        if (code === "toolMissing") return qsTr("%1 is required for this action — install it from Opro Store").arg(arg)
        if (code === "actionFailed") return qsTr("Couldn't complete action: %1").arg(arg)
        return ""
    }

    function serialErrorText() {
        const code = serialMonitor.errorCode
        const det = serialMonitor.errorDetail
        if (code === "permDenied") return qsTr("Permission denied on port (click Unlock Port or add user to uucp)")
        if (code === "portBusy") return qsTr("Serial port is busy or locked by another application")
        if (code === "notFound") return qsTr("Serial port does not exist")
        if (code === "invalidPath") return qsTr("Invalid serial device path: %1").arg(det)
        if (code === "invalidHex") return qsTr("Invalid hexadecimal byte string")
        if (code === "notConnected") return qsTr("Connect to a serial port before sending data")
        if (code === "disconnected") return qsTr("Serial device disconnected")
        if (code === "openFailed" || code === "writeFailed") return qsTr("Serial I/O error: %1").arg(det)
        return ""
    }

    function sendSerialPayload() {
        if (!serialMonitor.connected)
            return
        if (win.sendHexMode)
            serialMonitor.sendHex((oproControls.serialInputField || win.oproDummyControl).text)
        else
            serialMonitor.sendText((oproControls.serialInputField || win.oproDummyControl).text, serialMonitor.lineEnding)
        (oproControls.serialInputField || win.oproDummyControl).text = "";
    }

    Shortcut { sequence: "1"; enabled: !win.typing; onActivated: win.section = 0 }
    Shortcut { sequence: "2"; enabled: !win.typing; onActivated: win.section = 1 }
    Shortcut { sequence: "3"; enabled: !win.typing; onActivated: win.section = 2 }
    Shortcut { sequence: "4"; enabled: !win.typing; onActivated: win.section = 3 }
    Shortcut { sequence: "5"; enabled: !win.typing; onActivated: win.section = 4 }
    Shortcut { sequence: "6"; enabled: !win.typing; onActivated: win.section = 5 }
    Shortcut { sequence: "7"; enabled: !win.typing; onActivated: win.section = 6 }
    Shortcut { sequence: "8"; enabled: !win.typing; onActivated: win.section = 7 }
    Shortcut { sequence: "/"; enabled: !win.typing; onActivated: filterField.forceActiveFocus() }
    Shortcut { sequence: "Ctrl+F"; enabled: !win.modalOpen; onActivated: filterField.forceActiveFocus() }
    Shortcut { sequence: "R"; enabled: !win.typing; onActivated: backend.refreshAll() }
    Shortcut { sequence: "M"; enabled: !win.typing; onActivated: { win.section = 1; win.serialMonitorOpen = !win.serialMonitorOpen } }
    Shortcut { sequence: "?"; enabled: !win.typing; onActivated: helpDialog.open() }
    Shortcut { sequence: "Q"; enabled: !win.typing; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }
    Shortcut {
        sequence: "Escape"
        enabled: !win.modalOpen && (filterField.activeFocus || (oproControls.serialInputField || win.oproDummyControl).activeFocus)
        onActivated: win.contentItem.forceActiveFocus()
    }

    component DeviceCard: Rectangle {
        id: cardRoot
        default property alias body: cardCol.data
        Layout.fillWidth: true
        implicitHeight: cardCol.implicitHeight + 28
        radius: win.cardRadius
        color: win.surfaceColor
        border.width: 1
        border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, theme.light ? 0.55 : 0.42)

        ColumnLayout {
            id: cardCol
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10
        }
    }

    component TagPill: Rectangle {
        id: pillRoot
        required property string text
        property color tone: theme.accent
        implicitWidth: pillLbl.implicitWidth + 14
        implicitHeight: 22
        radius: win.chipRadius
        color: Qt.rgba(tone.r, tone.g, tone.b, theme.light ? 0.16 : 0.22)
        border.width: 1
        border.color: Qt.rgba(tone.r, tone.g, tone.b, 0.48)

        Label {
            id: pillLbl
            anchors.centerIn: parent
            text: pillRoot.text
            textFormat: Text.PlainText
            font.pixelSize: 10
            font.bold: true
            color: pillRoot.tone
        }
    }

    component FilterChip: Button {
        id: chipBtn
        property bool selected: false
        flat: !selected
        highlighted: selected
        leftPadding: 11
        rightPadding: 11
        topPadding: 0
        bottomPadding: 0
        Accessible.role: Accessible.RadioButton
        Accessible.name: chipBtn.text
        Accessible.checkable: true
        Accessible.checked: chipBtn.selected
        Accessible.focusable: true
        contentItem: Label {
            id: chipLbl
            text: chipBtn.text
            color: chipBtn.selected ? theme.accentForeground : theme.foreground
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: 12
            font.bold: chipBtn.selected
            elide: Text.ElideRight
        }
        background: Rectangle {
            implicitHeight: 30
            implicitWidth: Math.max(54, chipLbl.implicitWidth + 22)
            radius: win.smallRadius
            color: chipBtn.selected
                ? theme.accent
                : (chipBtn.hovered ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                                   : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04))
            border.width: chipBtn.activeFocus ? 2 : (chipBtn.selected ? 0 : 1)
            border.color: chipBtn.activeFocus
                ? (chipBtn.selected ? theme.foreground : theme.accent)
                : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.14)
        }
    }

    component AccentButton: OproAccentButton { buttonHeight: 32; minButtonWidth: 82 }

    component OutlineButton: OproOutlineButton { buttonHeight: 32; minButtonWidth: 36 }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // Left Hardware Categories Sidebar
            Rectangle {
                Layout.preferredWidth: win.compact ? 54 : Math.min(244, Math.max(176, win.width * 0.24))
                Layout.fillHeight: true
                color: win.sidebarColor

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: win.compact ? 6 : 14
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: win.compact ? 0 : 10

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: win.compact ? 34 : 36
                            Layout.preferredHeight: win.compact ? 34 : 36
                            Layout.fillWidth: win.compact
                            radius: win.smallRadius
                            color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.18)
                            border.width: 1
                            border.color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.45)

                            Label {
                                anchors.centerIn: parent
                                text: "\u2328"
                                font.pixelSize: 17
                                color: theme.accent
                            }
                        }

                        ColumnLayout {
                            visible: !win.compact
                            Layout.fillWidth: true
                            spacing: 1
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Opro Devices")
                                font.pixelSize: 16
                                font.bold: true
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignLeft
                            }
                            Label {
                                Layout.fillWidth: true
                                text: "\u2066v" + (Qt.application.version ? Qt.application.version : "1.16.0") + "\u2069"
                                font.pixelSize: 11
                                color: win.mutedText
                                horizontalAlignment: Text.AlignLeft
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.35)
                    }

                    ListView {
                        id: navList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 4
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                        model: {
                            const _l = translator.language
                            return [
                                { idx: 0, title: qsTr("Overview"), icon: "\u25eb", key: "1", count: 0, accent: false },
                                { idx: 1, title: qsTr("COM & Serial"), icon: "\u238b", key: "2", count: backend.serialCount, accent: backend.serialCount > 0 },
                                { idx: 2, title: qsTr("USB Devices"), icon: "\u2318", key: "3", count: backend.usbCount, accent: false },
                                { idx: 3, title: qsTr("Storage & Drives"), icon: "\u25a3", key: "4", count: backend.storageCount, accent: false },
                                { idx: 4, title: qsTr("PCI & Graphics"), icon: "\u25a6", key: "5", count: backend.pciCount, accent: false },
                                { idx: 5, title: qsTr("Audio & Input"), icon: "\u266b", key: "6", count: backend.audioCount + backend.cameraCount + backend.inputCount, accent: false },
                                { idx: 6, title: qsTr("Network & BT"), icon: "\u21cc", key: "7", count: backend.networkCount + backend.bluetoothCount, accent: false },
                                { idx: 7, title: qsTr("Firmware & Sensors"), icon: "\u2699", key: "8", count: backend.sensorCount, accent: false }
                            ]
                        }

                        delegate: Rectangle {
                            id: navItem
                            required property var modelData
                            required property int index
                            readonly property bool active: win.section === modelData.idx
                            objectName: "nav_" + modelData.idx
                            activeFocusOnTab: true
                            width: ListView.view.width
                            height: 38
                            radius: win.smallRadius
                            color: active
                                ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, theme.light ? 0.16 : 0.22)
                                : (navMouse.containsMouse ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.06) : "transparent")
                            border.width: (active || navItem.activeFocus) ? (navItem.activeFocus ? 2 : 1) : 0
                            border.color: navItem.activeFocus ? theme.accent : Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.45)
                            Accessible.role: Accessible.PageTab
                            Accessible.name: modelData.title
                            Accessible.selectable: true
                            Accessible.selected: navItem.active
                            Accessible.focusable: true
                            Keys.onReturnPressed: win.section = modelData.idx
                            Keys.onEnterPressed: win.section = modelData.idx
                            Keys.onSpacePressed: win.section = modelData.idx
                            Keys.onUpPressed: {
                                if (navItem.index > 0) {
                                    const nextIdx = navItem.index - 1
                                    navList.currentIndex = nextIdx
                                    win.section = navList.model[nextIdx].idx
                                    const nextItem = navList.itemAtIndex(nextIdx)
                                    if (nextItem) nextItem.forceActiveFocus()
                                }
                            }
                            Keys.onDownPressed: {
                                if (navItem.index + 1 < navList.count) {
                                    const nextIdx = navItem.index + 1
                                    navList.currentIndex = nextIdx
                                    win.section = navList.model[nextIdx].idx
                                    const nextItem = navList.itemAtIndex(nextIdx)
                                    if (nextItem) nextItem.forceActiveFocus()
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: win.compact ? 0 : 10
                                anchors.rightMargin: win.compact ? 0 : 10
                                spacing: win.compact ? 0 : 8

                                Label {
                                    Layout.preferredWidth: win.compact ? -1 : 18
                                    Layout.fillWidth: win.compact
                                    text: modelData.icon
                                    font.pixelSize: win.compact ? 17 : 14
                                    color: active ? theme.accent : win.mutedText
                                    horizontalAlignment: Text.AlignHCenter
                                }
                                Label {
                                    visible: !win.compact
                                    Layout.fillWidth: true
                                    text: modelData.title
                                    font.pixelSize: 13
                                    font.bold: active
                                    fontSizeMode: Text.HorizontalFit
                                    minimumPixelSize: 9
                                    elide: Text.ElideRight
                                    horizontalAlignment: Text.AlignLeft
                                }
                                Rectangle {
                                    visible: modelData.count > 0 && !win.compact
                                    implicitWidth: Math.max(20, navCntLbl.implicitWidth + 10)
                                    implicitHeight: 18
                                    radius: 9
                                    color: modelData.accent
                                        ? theme.accent
                                        : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.12)
                                    Label {
                                        id: navCntLbl
                                        anchors.centerIn: parent
                                        text: Number(modelData.count).toLocaleString(Qt.locale(), 'f', 0)
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: modelData.accent ? theme.accentForeground : theme.foreground
                                    }
                                }
                                Label {
                                    visible: !win.compact
                                    text: modelData.key
                                    font.pixelSize: 10
                                    color: win.mutedText
                                    opacity: 0.7
                                }
                            }
                            Rectangle {
                                visible: win.compact && navItem.modelData.count > 0
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: 5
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
                                onClicked: win.section = modelData.idx
                            }
                            ToolTip.visible: navMouse.containsMouse && win.compact
                            ToolTip.text: navItem.modelData.title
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
                            text: win.compact ? "\u2193" : qsTr("Export Report")
                            ToolTip.visible: hovered && win.compact
                            ToolTip.text: qsTr("Export Report")
                            onClicked: filePicker.pickSaveFile("exportReport", qsTr("Save Hardware Report"), "", "opro-hardware-report.md")
                        }
                        OutlineButton {
                            Layout.fillWidth: win.compact
                            Layout.preferredWidth: win.compact ? -1 : 40
                            leftPadding: 6
                            rightPadding: 6
                            text: "?"
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Shortcuts")
                            onClicked: helpDialog.open()
                        }
                    }

                    OutlineButton {
                        Layout.fillWidth: true
                        leftPadding: win.compact ? 4 : 12
                        rightPadding: win.compact ? 4 : 12
                        text: win.compact ? "\u21bb" : (qsTr("Refresh") + " (R)")
                        ToolTip.visible: hovered && win.compact
                        ToolTip.text: qsTr("Refresh") + " (R)"
                        onClicked: backend.refreshAll()
                    }
                }
            }

            Rectangle {
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.4)
            }

            // Right Hardware Workspace
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Filter & Status Bar
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: topBarCol.implicitHeight + 28
                    color: win.surfaceColor

                    ColumnLayout {
                        id: topBarCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            TextField {
                                id: filterField
                                objectName: "filterField"
                                Layout.fillWidth: true
                                placeholderText: qsTr("Filter devices by name, port, driver, VID:PID, or bus…")
                                horizontalAlignment: Text.AlignLeft
                                onTextChanged: win.queryText = text
                            }

                            OutlineButton {
                                visible: filterField.text.length > 0
                                text: qsTr("Clear")
                                onClicked: filterField.text = ""
                            }

                            BusyIndicator {
                                running: backend.busy
                                visible: running
                                Layout.preferredWidth: 24
                                Layout.preferredHeight: 24
                            }
                        }

                        OproStatusBanner {
                            framed: true
                            visible: backend.statusCode.length > 0
                            messageText: {
                                const _l = translator.language
                                return backend.statusCode.length > 0 ? win.statusBannerText() : ""
                            }
                            tone: backend.statusKind
                            dismissLabel: "\u2715"
                            onDismissed: backend.dismissStatus()
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.35)
                }

                StackLayout {
                    id: pages
                    objectName: "pages"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: win.section

                    // 0. Overview
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.section === 0 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    id: overviewFlick
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    clip: true
                                    contentWidth: width
                                    contentHeight: overviewCol.implicitHeight + 16
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                    ColumnLayout {
                                        id: overviewCol
                                        width: overviewFlick.width
                                        spacing: 14

                                        DeviceCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 14
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 4
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: "\u2066" + (backend.systemSummary.hostname || qsTr("System Overview")) + "\u2069"
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 22
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: "\u2066" + (backend.systemSummary.cpuModel || "") + " \u2022 "
                                                              + Number(backend.systemSummary.cpuCores || 0).toLocaleString(Qt.locale(), 'f', 0) + " "
                                                              + qsTr("threads") + " \u2022 " + (backend.systemSummary.memoryTotal || "") + "\u2069"
                                                        textFormat: Text.PlainText
                                                        wrapMode: Text.Wrap
                                                        color: win.mutedText
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 8
                                                        TagPill {
                                                            text: "\u2066Linux " + (backend.systemSummary.kernel || "") + "\u2069"
                                                            tone: theme.accent
                                                        }
                                                        TagPill {
                                                            visible: (backend.systemSummary.gpuName || "").length > 0
                                                            text: "\u2066" + (backend.systemSummary.gpuName || "") + "\u2069"
                                                            tone: theme.colors.cyan || theme.accent
                                                        }
                                                        TagPill {
                                                            visible: (backend.systemSummary.batteryPercent || -1) >= 0
                                                            text: "\u2066" + Number(backend.systemSummary.batteryPercent || 0).toLocaleString(Qt.locale(), 'f', 0)
                                                                  + "% " + (backend.systemSummary.batteryStatus || "") + "\u2069"
                                                            tone: theme.colors.green || theme.accent
                                                        }
                                                        Item { Layout.fillWidth: true }
                                                    }
                                                }
                                                AccentButton {
                                                    text: qsTr("Open Serial Console")
                                                    onClicked: { win.section = 1; win.serialMonitorOpen = true }
                                                }
                                            }
                                        }

                                        GridLayout {
                                            Layout.fillWidth: true
                                            columns: Math.max(2, Math.min(3, Math.floor((overviewFlick.width + 12) / 280)))
                                            columnSpacing: 12
                                            rowSpacing: 12

                                            Repeater {
                                                model: {
                                                    const _l = translator.language
                                                    return [
                                                        { tab: 1, title: qsTr("COM & Serial"), sub: qsTr("%Ln serial ports", "", backend.serialCount), tone: theme.accent },
                                                        { tab: 2, title: qsTr("USB Devices"), sub: qsTr("%Ln USB devices", "", backend.usbCount), tone: theme.colors.cyan || theme.accent },
                                                        { tab: 3, title: qsTr("Storage & Drives"), sub: qsTr("%Ln physical drives", "", backend.storageCount), tone: theme.colors.blue || theme.accent },
                                                        { tab: 4, title: qsTr("PCI & Graphics"), sub: qsTr("%Ln PCI devices", "", backend.pciCount), tone: theme.colors.magenta || theme.accent },
                                                        { tab: 5, title: qsTr("Audio & Input"), sub: qsTr("%1 audio · %2 input").arg(backend.audioCount).arg(backend.cameraCount + backend.inputCount), tone: theme.colors.green || theme.accent },
                                                        { tab: 6, title: qsTr("Network & BT"), sub: qsTr("%Ln network adapters", "", backend.networkCount), tone: theme.colors.orange || theme.accent }
                                                    ]
                                                }

                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 92
                                                    radius: win.cardRadius
                                                    color: win.surfaceColor
                                                    border.width: 1
                                                    border.color: tileMouse.containsMouse
                                                        ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.58)
                                                        : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.42)

                                                    ColumnLayout {
                                                        anchors.fill: parent
                                                        anchors.margins: 14
                                                        spacing: 4
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.title
                                                            font.pixelSize: 14
                                                            font.bold: true
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.sub
                                                            font.pixelSize: 13
                                                            font.bold: true
                                                            color: modelData.tone
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Item { Layout.fillHeight: true }
                                                    }

                                                    MouseArea {
                                                        id: tileMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.section = modelData.tab
                                                    }
                                                }
                                            }
                                        }

                                        DeviceCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Live Hotplug Feed")
                                                    font.pixelSize: 15
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                OutlineButton {
                                                    visible: backend.hotplugEvents.length > 0
                                                    text: qsTr("Clear")
                                                    onClicked: backend.clearHotplugEvents()
                                                }
                                            }

                                            Label {
                                                Layout.fillWidth: true
                                                visible: backend.hotplugEvents.length === 0
                                                text: qsTr("Listening for live USB, serial, storage, and network events…")
                                                color: win.mutedText
                                                font.pixelSize: 12
                                                horizontalAlignment: Text.AlignLeft
                                            }

                                            Repeater {
                                                model: backend.hotplugEvents
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    TagPill {
                                                        text: "\u2066" + String(modelData.action || "").toUpperCase() + "\u2069"
                                                        tone: modelData.action === "add"
                                                              ? (theme.colors.green || "#9ece6a")
                                                              : (modelData.action === "remove" ? (theme.colors.red || "#f7768e") : theme.accent)
                                                    }
                                                    Label {
                                                        text: "\u2066" + (modelData.subsystem || "") + "\u2069"
                                                        font.bold: true
                                                        font.pixelSize: 12
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: "\u2066" + (modelData.devName || modelData.model || "") + "\u2069"
                                                        textFormat: Text.PlainText
                                                        color: win.mutedText
                                                        elide: Text.ElideRight
                                                        font.pixelSize: 12
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // 1. COM & Serial Ports + Built-in POSIX Serial Monitor
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.section === 1 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                ColumnLayout {
                                    id: serialCol
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    spacing: 12

                                    readonly property var activePorts: {
                                        const _s = backend.serialPorts
                                        const _q = win.queryText
                                        return win.filteredSerialList()
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("COM & Serial Ports")
                                                font.pixelSize: 18
                                                font.bold: true
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("%Ln serial ports", "", serialCol.activePorts.length)
                                                font.pixelSize: 12
                                                color: win.mutedText
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }

                                        AccentButton {
                                            text: win.serialMonitorOpen ? qsTr("Hide Monitor") : qsTr("Serial Monitor")
                                            onClicked: win.serialMonitorOpen = !win.serialMonitorOpen
                                        }
                                    }

                                    // Arch Linux uucp permission card
                                    Rectangle {
                                        visible: !backend.userInUucpGroup && backend.serialCount > 0
                                        Layout.fillWidth: true
                                        implicitHeight: uucpRow.implicitHeight + 16
                                        radius: win.smallRadius
                                        color: Qt.rgba((theme.colors.yellow || theme.accent).r, (theme.colors.yellow || theme.accent).g, (theme.colors.yellow || theme.accent).b, 0.14)
                                        border.width: 1
                                        border.color: Qt.rgba((theme.colors.yellow || theme.accent).r, (theme.colors.yellow || theme.accent).g, (theme.colors.yellow || theme.accent).b, 0.48)

                                        ColumnLayout {
                                            id: uucpRow
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            spacing: 8
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Serial devices require membership in the uucp group or per-port ACL permission.")
                                                wrapMode: Text.Wrap
                                                font.pixelSize: 12
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            AccentButton {
                                                Layout.fillWidth: win.compact
                                                text: qsTr("Grant Serial Access (uucp)")
                                                onClicked: backend.grantUucpGroup()
                                            }
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        ListView {
                                            anchors.fill: parent
                                            clip: true
                                            spacing: 8
                                            visible: serialCol.activePorts.length > 0
                                            model: serialCol.activePorts
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                            delegate: Rectangle {
                                                required property var modelData
                                                readonly property string holderInfo: backend.portHolders[modelData.path] || ""
                                                width: ListView.view.width
                                                implicitHeight: spRow.implicitHeight + 20
                                                radius: win.cardRadius
                                                color: win.surfaceColor
                                                border.width: 1
                                                border.color: (win.selectedSerialPath === modelData.path && serialMonitor.connected)
                                                    ? theme.accent
                                                    : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.42)

                                                RowLayout {
                                                    id: spRow
                                                    anchors.fill: parent
                                                    anchors.margins: 10
                                                    spacing: 10

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 3
                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            Label {
                                                                text: "\u2066" + modelData.path + "\u2069"
                                                                textFormat: Text.PlainText
                                                                font.family: "monospace"
                                                                font.pixelSize: 14
                                                                font.bold: true
                                                                horizontalAlignment: Text.AlignLeft
                                                            }
                                                            TagPill { text: modelData.chip || "UART"; tone: theme.accent }
                                                            TagPill {
                                                                visible: (modelData.driver || "").length > 0
                                                                text: modelData.driver || ""
                                                                tone: theme.colors.cyan || theme.accent
                                                            }
                                                            TagPill {
                                                                text: modelData.accessible ? qsTr("Ready") : qsTr("Permission Denied")
                                                                tone: modelData.accessible ? (theme.colors.green || "#9ece6a") : (theme.colors.red || "#f7768e")
                                                            }
                                                            Item { Layout.fillWidth: true }
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: "\u2066" + [modelData.manufacturer, modelData.product, modelData.vidPid, modelData.byId].filter(function(x) { return x && x.length > 0 }).join(" \u2022 ") + "\u2069"
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedText
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            visible: holderInfo.length > 0
                                                            Layout.fillWidth: true
                                                            text: holderInfo === "free" ? qsTr("Port is free") : qsTr("In use by PID: %1").arg(holderInfo)
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 11
                                                            color: holderInfo === "free" ? (theme.colors.green || theme.accent) : (theme.colors.yellow || theme.accent)
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }

                                                    OutlineButton {
                                                        visible: !modelData.accessible
                                                        text: qsTr("Unlock Port")
                                                        onClicked: backend.unlockSerialPort(modelData.name)
                                                    }
                                                    OutlineButton {
                                                        text: qsTr("Check Busy")
                                                        onClicked: backend.checkPortHolders(modelData.path)
                                                    }
                                                    OutlineButton {
                                                        text: qsTr("Details")
                                                        onClicked: win.openDetail(modelData)
                                                    }
                                                    AccentButton {
                                                        text: qsTr("Monitor")
                                                        onClicked: win.openSerialInMonitor(modelData.path)
                                                    }
                                                }
                                            }
                                        }

                                        Label {
                                            anchors.centerIn: parent
                                            width: Math.min(parent.width - 48, 460)
                                            visible: serialCol.activePorts.length === 0
                                            horizontalAlignment: Text.AlignHCenter
                                            wrapMode: Text.Wrap
                                            color: win.mutedText
                                            font.pixelSize: 14
                                            text: qsTr("No active COM or USB-to-Serial adapters detected")
                                        }
                                    }

                                    // Built-in POSIX Serial Monitor Drawer
                                    Rectangle {
                                        id: serialMonitorPanel
                                        objectName: "serialMonitorPanel"
                                        visible: win.serialMonitorOpen
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 300
                                        radius: win.cardRadius
                                        color: win.sidebarColor
                                        border.width: 1
                                        border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.5)

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 8

                                            // Port + Baud + Frame + Ending + Connect Row
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                Label {
                                                    text: qsTr("Serial Monitor")
                                                    font.pixelSize: 14
                                                    font.bold: true
                                                }

                                                Rectangle {
                                                    width: win.compact ? 150 : 168
                                                    height: 30
                                                    radius: win.smallRadius
                                                    color: win.surfaceColor
                                                    border.width: 1
                                                    border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.5)
                                                    Label {
                                                        anchors.centerIn: parent
                                                        width: parent.width - 14
                                                        text: "\u2066" + (win.selectedSerialPath || qsTr("No port")) + "\u2069"
                                                        textFormat: Text.PlainText
                                                        font.family: "monospace"
                                                        font.pixelSize: 11
                                                        elide: Text.ElideMiddle
                                                        horizontalAlignment: Text.AlignHCenter
                                                    }
                                                }

                                                ComboBox {
                                                    id: baudCombo
                                                    width: 124
                                                    model: [9600, 19200, 38400, 57600, 115200, 230400, 460800, 921600]
                                                    currentIndex: 4
                                                    onActivated: serialMonitor.baudRate = model[currentIndex]
                                                }

                                                ComboBox {
                                                    id: frameCombo
                                                    width: 96
                                                    model: ["8N1", "8E1", "8O1", "7E1", "8N2"]
                                                    currentIndex: 0
                                                    onActivated: serialMonitor.frameFormat = model[currentIndex]
                                                }

                                                ComboBox {
                                                    id: endingCombo
                                                    width: 102
                                                    model: ["LF", "CRLF", "CR", "None"]
                                                    currentIndex: 0
                                                    onActivated: {
                                                        const vals = ["lf", "crlf", "cr", "none"]
                                                        serialMonitor.lineEnding = vals[currentIndex]
                                                    }
                                                }

                                                AccentButton {
                                                    visible: !serialMonitor.connected
                                                    enabled: win.selectedSerialPath.length > 0
                                                    text: qsTr("Connect")
                                                    onClicked: serialMonitor.connectPort(win.selectedSerialPath, baudCombo.currentValue, frameCombo.currentText)
                                                }
                                                OutlineButton {
                                                    visible: serialMonitor.connected
                                                    destructive: true
                                                    text: qsTr("Disconnect")
                                                    onClicked: serialMonitor.disconnectPort()
                                                }
                                            }

                                            // Display + Modem Control Row
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 6

                                                FilterChip {
                                                    text: qsTr("Hex View")
                                                    selected: serialMonitor.hexView
                                                    onClicked: serialMonitor.hexView = !serialMonitor.hexView
                                                }
                                                FilterChip {
                                                    text: qsTr("Timestamps")
                                                    selected: serialMonitor.showTimestamps
                                                    onClicked: serialMonitor.showTimestamps = !serialMonitor.showTimestamps
                                                }
                                                FilterChip {
                                                    text: "DTR"
                                                    selected: serialMonitor.dtr
                                                    enabled: serialMonitor.connected
                                                    onClicked: serialMonitor.setDtr(!serialMonitor.dtr)
                                                }
                                                FilterChip {
                                                    text: "RTS"
                                                    selected: serialMonitor.rts
                                                    enabled: serialMonitor.connected
                                                    onClicked: serialMonitor.setRts(!serialMonitor.rts)
                                                }
                                                OutlineButton {
                                                    text: qsTr("Reset Pulse")
                                                    enabled: serialMonitor.connected
                                                    onClicked: serialMonitor.pulseReset()
                                                }

                                                Label {
                                                    text: "\u2066RX " + Number(serialMonitor.rxBytes).toLocaleString(Qt.locale(), 'f', 0)
                                                          + " B | TX " + Number(serialMonitor.txBytes).toLocaleString(Qt.locale(), 'f', 0) + " B\u2069"
                                                    font.family: "monospace"
                                                    font.pixelSize: 11
                                                    color: win.mutedText
                                                }
                                                OutlineButton {
                                                    text: qsTr("Clear")
                                                    onClicked: serialMonitor.clearLog()
                                                }
                                            }

                                            Label {
                                                visible: serialMonitor.errorCode.length > 0
                                                Layout.fillWidth: true
                                                text: {
                                                    const _l = translator.language
                                                    return win.serialErrorText()
                                                }
                                                textFormat: Text.PlainText
                                                color: theme.colors.red || "#f7768e"
                                                font.pixelSize: 12
                                                horizontalAlignment: Text.AlignLeft
                                            }

                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                radius: win.smallRadius
                                                color: theme.background
                                                border.width: 1
                                                border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.35)

                                                ScrollView {
                                                    anchors.fill: parent
                                                    anchors.margins: 6
                                                    clip: true
                                                    LayoutMirroring.enabled: false

                                                    TextArea {
                                                        id: serialLogArea
                                                        readOnly: true
                                                        text: serialMonitor.logText
                                                        textFormat: TextEdit.PlainText
                                                        font.family: "monospace"
                                                        font.pixelSize: 11
                                                        wrapMode: TextEdit.Wrap
                                                        onTextChanged: cursorPosition = length
                                                    }
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                TextField {
                                                    id: serialInputField
                                                    objectName: "serialInputField"
                                                    Component.onCompleted: oproControls.serialInputField = serialInputField
                                                    Layout.fillWidth: true
                                                    placeholderText: win.sendHexMode
                                                        ? qsTr("Hex bytes (e.g. 41 54 0D 0A)…")
                                                        : qsTr("Type command to send to serial port…")
                                                    horizontalAlignment: Text.AlignLeft
                                                    onAccepted: win.sendSerialPayload()
                                                }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    FilterChip {
                                                        text: "Hex TX"
                                                        selected: win.sendHexMode
                                                        onClicked: win.sendHexMode = !win.sendHexMode
                                                    }
                                                    AccentButton {
                                                        enabled: serialMonitor.connected
                                                        text: qsTr("Send")
                                                        onClicked: win.sendSerialPayload()
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // 2. USB Devices
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.section === 2 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                ColumnLayout {
                                    id: usbCol
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    spacing: 12

                                    readonly property var activeUsb: {
                                        const _u = backend.usbDevices
                                        const _q = win.queryText
                                        return win.filteredUsbList()
                                    }

                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("%Ln USB devices", "", usbCol.activeUsb.length)
                                        font.pixelSize: 15
                                        font.bold: true
                                        horizontalAlignment: Text.AlignLeft
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        ListView {
                                            anchors.fill: parent
                                            clip: true
                                            spacing: 8
                                            visible: usbCol.activeUsb.length > 0
                                            model: usbCol.activeUsb
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                            delegate: Rectangle {
                                                required property var modelData
                                                width: ListView.view.width
                                                implicitHeight: uRow.implicitHeight + 20
                                                radius: win.cardRadius
                                                color: win.surfaceColor
                                                border.width: 1
                                                border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.42)

                                                RowLayout {
                                                    id: uRow
                                                    anchors.fill: parent
                                                    anchors.margins: 10
                                                    spacing: 10

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 3
                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            Label {
                                                                text: modelData.product || modelData.busId
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 14
                                                                font.bold: true
                                                                horizontalAlignment: Text.AlignLeft
                                                            }
                                                            TagPill { text: "\u2066" + (modelData.vidPid || "") + "\u2069"; tone: theme.accent }
                                                            TagPill {
                                                                visible: (modelData.speed || "").length > 0
                                                                text: "\u2066" + (modelData.speed || "") + "\u2069"
                                                                tone: theme.colors.cyan || theme.accent
                                                            }
                                                            TagPill {
                                                                visible: (modelData.driver || "").length > 0
                                                                text: modelData.driver || ""
                                                                tone: theme.colors.green || "#9ece6a"
                                                            }
                                                            Item { Layout.fillWidth: true }
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: "\u2066" + ["Bus " + modelData.busId, modelData.manufacturer, modelData.maxPower].filter(function(x) { return x && x.length > 0 }).join(" \u2022 ") + "\u2069"
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedText
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }

                                                    OutlineButton {
                                                        text: qsTr("Details")
                                                        onClicked: win.openDetail(modelData)
                                                    }
                                                    OutlineButton {
                                                        visible: !modelData.isRootHub
                                                        text: qsTr("Reset Port")
                                                        onClicked: backend.reauthorizeUsbDevice(modelData.busId)
                                                    }
                                                }
                                            }
                                        }

                                        OproEmptyState {
                                            anchors.centerIn: parent
                                            width: Math.min(parent.width - 32, 420)
                                            visible: usbCol.activeUsb.length === 0
                                            titleText: qsTr("No matching USB devices found")
                                            surfaceColor: win.surfaceColor
                                            borderColor: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.4)
                                            mutedColor: win.mutedText
                                        }
                                    }
                                }
                            }
                    }
                }

                    // 3. Storage & Drives
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.section === 3 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    id: storageFlick
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    clip: true
                                    contentWidth: width
                                    contentHeight: storageCol.implicitHeight + 16
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                    ColumnLayout {
                                        id: storageCol
                                        width: storageFlick.width
                                        spacing: 12

                                        readonly property var activeDrives: {
                                            const _s = backend.storageDevices
                                            const _q = win.queryText
                                            return win.filteredStorageList()
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("%Ln physical drives", "", storageCol.activeDrives.length)
                                                font.pixelSize: 15
                                                font.bold: true
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            OutlineButton {
                                                text: qsTr("Open Opro Disks")
                                                onClicked: backend.launchSuiteApp("opro-disks")
                                            }
                                        }

                                        Repeater {
                                            model: storageCol.activeDrives
                                            delegate: DeviceCard {
                                                required property var modelData

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            Label {
                                                                text: modelData.model || modelData.name
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 15
                                                                font.bold: true
                                                                horizontalAlignment: Text.AlignLeft
                                                            }
                                                            TagPill {
                                                                visible: (modelData.transport || "").length > 0
                                                                text: String(modelData.transport || "").toUpperCase()
                                                                tone: theme.accent
                                                            }
                                                            TagPill {
                                                                visible: !!modelData.removable
                                                                text: Number(modelData.sizeBytes || 0) === 0 ? qsTr("Empty Slot") : qsTr("Removable")
                                                                tone: Number(modelData.sizeBytes || 0) === 0 ? win.mutedText : (theme.colors.yellow || theme.accent)
                                                            }
                                                            Item { Layout.fillWidth: true }
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: "\u2066" + [modelData.path, modelData.sizeText, modelData.serial].filter(function(x) { return x && x.length > 0 }).join(" \u2022 ") + "\u2069"
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedText
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }
                                                    OutlineButton {
                                                        visible: !!modelData.removable && modelData.sizeBytes > 0
                                                        text: qsTr("Safe Eject")
                                                        onClicked: backend.ejectDrive(modelData.path)
                                                    }
                                                }

                                                Repeater {
                                                    model: modelData.children || []
                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        Layout.fillWidth: true
                                                        implicitHeight: pRow.implicitHeight + 16
                                                        radius: win.smallRadius
                                                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.03)
                                                        border.width: 1
                                                        border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.25)

                                                        RowLayout {
                                                            id: pRow
                                                            anchors.fill: parent
                                                            anchors.margins: 8
                                                            spacing: 10
                                                            ColumnLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 2
                                                                RowLayout {
                                                                    Layout.fillWidth: true
                                                                    spacing: 6
                                                                    Label {
                                                                        text: "\u2066" + modelData.path + "\u2069"
                                                                        textFormat: Text.PlainText
                                                                        font.family: "monospace"
                                                                        font.bold: true
                                                                        font.pixelSize: 12
                                                                    }
                                                                    TagPill {
                                                                        visible: (modelData.fstype || "").length > 0
                                                                        text: modelData.fstype || ""
                                                                        tone: theme.colors.cyan || theme.accent
                                                                    }
                                                                    Label {
                                                                        text: "\u2066" + (modelData.sizeText || "") + "\u2069"
                                                                        textFormat: Text.PlainText
                                                                        font.pixelSize: 11
                                                                        color: win.mutedText
                                                                    }
                                                                    Item { Layout.fillWidth: true }
                                                                }
                                                                Label {
                                                                    Layout.fillWidth: true
                                                                    text: modelData.mounted
                                                                        ? ("\u2066" + modelData.mountpoint + (modelData.label ? " (" + modelData.label + ")" : "") + "\u2069")
                                                                        : (modelData.label ? ("\u2066" + modelData.label + "\u2069") : qsTr("Unmounted"))
                                                                    textFormat: Text.PlainText
                                                                    font.pixelSize: 11
                                                                    color: modelData.mounted ? (theme.colors.green || theme.accent) : win.mutedText
                                                                    horizontalAlignment: Text.AlignLeft
                                                                }
                                                            }
                                                            OutlineButton {
                                                                visible: !!modelData.mounted
                                                                text: qsTr("Open")
                                                                onClicked: backend.openMountPoint(modelData.mountpoint)
                                                            }
                                                            OutlineButton {
                                                                visible: !!modelData.mounted && modelData.mountpoint !== "/" && modelData.mountpoint !== "/boot"
                                                                text: qsTr("Unmount")
                                                                onClicked: backend.unmountPartition(modelData.path)
                                                            }
                                                            OutlineButton {
                                                                visible: !modelData.mounted && modelData.fstype === "crypto_LUKS"
                                                                text: qsTr("Manage in Opro Disks")
                                                                onClicked: backend.launchSuiteApp("opro-disks", ["--drives"])
                                                            }
                                                            AccentButton {
                                                                visible: !modelData.mounted && (modelData.fstype || "").length > 0 && modelData.fstype !== "swap" && modelData.fstype !== "crypto_LUKS"
                                                                text: qsTr("Mount")
                                                                onClicked: backend.mountPartition(modelData.path)
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Label {
                                            Layout.fillWidth: true
                                            visible: storageCol.activeDrives.length === 0
                                            horizontalAlignment: Text.AlignHCenter
                                            color: win.mutedText
                                            text: qsTr("No storage drives detected")
                                        }
                                    }
                                }
                            }
                    }
                }

                    // 4. PCI & Kernel Drivers
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.section === 4 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                ColumnLayout {
                                    id: pciCol
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    spacing: 12

                                    readonly property var activePci: {
                                        const _p = backend.pciDevices
                                        const _c = win.pciCategory
                                        const _q = win.queryText
                                        return win.filteredPciList()
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Repeater {
                                            model: {
                                                const _l = translator.language
                                                return [
                                                    { id: "all", label: qsTr("All") },
                                                    { id: "gpu", label: qsTr("GPU") },
                                                    { id: "network", label: qsTr("Network") },
                                                    { id: "audio", label: qsTr("Audio") },
                                                    { id: "usb_serial", label: qsTr("USB & Serial") },
                                                    { id: "storage", label: qsTr("Storage") },
                                                    { id: "other", label: qsTr("Other") }
                                                ]
                                            }
                                            delegate: FilterChip {
                                                required property var modelData
                                                text: modelData.label
                                                selected: win.pciCategory === modelData.id
                                                onClicked: win.pciCategory = modelData.id
                                            }
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        ListView {
                                            anchors.fill: parent
                                            clip: true
                                            spacing: 8
                                            visible: pciCol.activePci.length > 0
                                            model: pciCol.activePci
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                            delegate: Rectangle {
                                                required property var modelData
                                                width: ListView.view.width
                                                implicitHeight: pciRow.implicitHeight + 20
                                                radius: win.cardRadius
                                                color: win.surfaceColor
                                                border.width: 1
                                                border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.42)

                                                RowLayout {
                                                    id: pciRow
                                                    anchors.fill: parent
                                                    anchors.margins: 10
                                                    spacing: 10

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 3
                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            Label {
                                                                text: "\u2066" + modelData.slot + "\u2069"
                                                                font.family: "monospace"
                                                                font.pixelSize: 12
                                                                font.bold: true
                                                                color: theme.accent
                                                            }
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: modelData.name || modelData.deviceClass
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 13
                                                                font.bold: true
                                                                elide: Text.ElideRight
                                                                horizontalAlignment: Text.AlignLeft
                                                            }
                                                            TagPill {
                                                                visible: (modelData.driver || "").length > 0
                                                                text: modelData.driver || ""
                                                                tone: theme.colors.green || "#9ece6a"
                                                            }
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: "\u2066" + [modelData.deviceClass, modelData.pciId, modelData.subsystem].filter(function(x) { return x && x.length > 0 }).join(" \u2022 ") + "\u2069"
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedText
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }

                                                    OutlineButton {
                                                        text: qsTr("Details")
                                                        onClicked: win.openDetail(modelData)
                                                    }
                                                }
                                            }
                                        }

                                        Label {
                                            anchors.centerIn: parent
                                            visible: pciCol.activePci.length === 0
                                            color: win.mutedText
                                            font.pixelSize: 14
                                            text: qsTr("No matching PCI controllers found")
                                        }
                                    }
                                }
                            }
                    }
                }

                    // 5. Audio, Cameras & Input
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.section === 5 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    id: mediaFlick
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    clip: true
                                    contentWidth: width
                                    contentHeight: mediaCol.implicitHeight + 16
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                    ColumnLayout {
                                        id: mediaCol
                                        width: mediaFlick.width
                                        spacing: 14

                                        DeviceCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Audio Sinks & Sources")
                                                    font.pixelSize: 16
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                OutlineButton {
                                                    text: qsTr("Open Opro Audio")
                                                    onClicked: backend.launchSuiteApp("opro-audio")
                                                }
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                visible: backend.audioDevices.length === 0
                                                text: qsTr("No PipeWire audio nodes reported")
                                                color: win.mutedText
                                                font.pixelSize: 12
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Repeater {
                                                model: backend.audioDevices
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    TagPill {
                                                        text: modelData.kind === "sink" ? qsTr("Output") : qsTr("Input")
                                                        tone: modelData.kind === "sink" ? theme.accent : (theme.colors.cyan || theme.accent)
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: modelData.name || ""
                                                        textFormat: Text.PlainText
                                                        elide: Text.ElideRight
                                                        font.pixelSize: 13
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    TagPill {
                                                        visible: !!modelData.isDefault
                                                        text: qsTr("Default")
                                                        tone: theme.colors.green || "#9ece6a"
                                                    }
                                                    OutlineButton {
                                                        visible: !modelData.isDefault
                                                        text: qsTr("Set Default")
                                                        onClicked: backend.setDefaultAudioNode(modelData.id)
                                                    }
                                                }
                                            }
                                        }

                                        DeviceCard {
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Cameras & Video4Linux")
                                                font.pixelSize: 16
                                                font.bold: true
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                visible: backend.cameras.length === 0
                                                text: qsTr("No cameras detected")
                                                color: win.mutedText
                                                font.pixelSize: 12
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Repeater {
                                                model: backend.cameras
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    Label {
                                                        text: "\u2066" + modelData.path + "\u2069"
                                                        font.family: "monospace"
                                                        font.bold: true
                                                        font.pixelSize: 12
                                                        color: theme.accent
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: modelData.name || ""
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 13
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    TagPill {
                                                        visible: (modelData.driver || "").length > 0
                                                        text: modelData.driver || ""
                                                        tone: theme.colors.green || "#9ece6a"
                                                    }
                                                }
                                            }
                                        }

                                        DeviceCard {
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Input Devices (HID)")
                                                font.pixelSize: 16
                                                font.bold: true
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Repeater {
                                                model: backend.inputDevices
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    Label {
                                                        text: "\u2066" + modelData.node + "\u2069"
                                                        font.family: "monospace"
                                                        font.pixelSize: 11
                                                        color: win.mutedText
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: modelData.name || ""
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        elide: Text.ElideRight
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        text: "\u2066" + (modelData.phys || "") + "\u2069"
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        color: win.mutedText
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // 6. Network & Bluetooth
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.section === 6 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    id: netFlick
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    clip: true
                                    contentWidth: width
                                    contentHeight: netCol.implicitHeight + 16
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                    ColumnLayout {
                                        id: netCol
                                        width: netFlick.width
                                        spacing: 14

                                        DeviceCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Network Interfaces")
                                                    font.pixelSize: 16
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                OutlineButton {
                                                    text: qsTr("Open Opro Network")
                                                    onClicked: backend.launchSuiteApp("opro-network")
                                                }
                                            }
                                            Repeater {
                                                model: backend.networkDevices
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            Label {
                                                                text: "\u2066" + modelData.name + "\u2069"
                                                                font.family: "monospace"
                                                                font.bold: true
                                                                font.pixelSize: 13
                                                            }
                                                            TagPill { text: String(modelData.type || "").toUpperCase(); tone: theme.accent }
                                                            TagPill {
                                                                text: modelData.state || "unknown"
                                                                tone: modelData.state === "up" ? (theme.colors.green || "#9ece6a") : win.mutedText
                                                            }
                                                            TagPill {
                                                                visible: (modelData.driver || "").length > 0
                                                                text: modelData.driver || ""
                                                                tone: theme.colors.cyan || theme.accent
                                                            }
                                                            Item { Layout.fillWidth: true }
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: "\u2066" + [modelData.mac, modelData.speed, modelData.connection].filter(function(x) { return x && x.length > 0 }).join(" \u2022 ") + "\u2069"
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedText
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        DeviceCard {
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Wireless Radios (rfkill)")
                                                font.pixelSize: 16
                                                font.bold: true
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                visible: backend.rfkillDevices.length === 0
                                                text: qsTr("No hardware rfkill switches reported")
                                                color: win.mutedText
                                                font.pixelSize: 12
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Repeater {
                                                model: backend.rfkillDevices
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: "\u2066" + modelData.type + " (" + modelData.device + ")\u2069"
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 13
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    TagPill {
                                                        text: modelData.blocked ? qsTr("Blocked") : qsTr("Unblocked")
                                                        tone: modelData.blocked ? (theme.colors.red || "#f7768e") : (theme.colors.green || "#9ece6a")
                                                    }
                                                    OutlineButton {
                                                        enabled: !modelData.hardBlocked
                                                        text: modelData.blocked ? qsTr("Unblock") : qsTr("Block")
                                                        onClicked: backend.toggleRfkill(modelData.id, modelData.softBlocked)
                                                    }
                                                }
                                            }
                                        }

                                        DeviceCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 10

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Bluetooth Devices")
                                                        font.pixelSize: 16
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        visible: backend.bluetoothAdapterName !== ""
                                                        text: backend.bluetoothAdapterName
                                                        textFormat: Text.PlainText
                                                        color: win.mutedText
                                                        font.pixelSize: 11
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }

                                                TagPill {
                                                    text: !backend.bluetoothPowered
                                                        ? qsTr("Powered Off")
                                                        : (backend.bluetoothScanning
                                                            ? qsTr("Scanning (%1 s)").arg(Number(backend.bluetoothScanSecondsLeft).toLocaleString(Qt.locale(), "f", 0))
                                                            : qsTr("Ready"))
                                                    tone: backend.bluetoothScanning
                                                        ? theme.accent
                                                        : (backend.bluetoothPowered ? (theme.colors.green || "#9ece6a") : win.mutedText)
                                                }

                                                Switch {
                                                    enabled: backend.bluetoothAvailable
                                                    checked: backend.bluetoothPowered
                                                    text: qsTr("Bluetooth")
                                                    onToggled: backend.toggleBluetoothPower(checked)
                                                }

                                                OutlineButton {
                                                    visible: backend.bluetoothScanning
                                                    enabled: backend.bluetoothAvailable
                                                    text: qsTr("Stop Scan")
                                                    onClicked: backend.stopBluetoothScan()
                                                }

                                                OutlineButton {
                                                    visible: !backend.bluetoothScanning && (!backend.bluetoothAvailable || !backend.bluetoothPowered)
                                                    enabled: false
                                                    text: qsTr("Scan for Devices")
                                                }

                                                AccentButton {
                                                    visible: !backend.bluetoothScanning && backend.bluetoothAvailable && backend.bluetoothPowered
                                                    enabled: true
                                                    text: qsTr("Scan for Devices")
                                                    onClicked: backend.startBluetoothScan()
                                                }
                                            }

                                            Label {
                                                Layout.fillWidth: true
                                                visible: backend.bluetoothDevices.length === 0 && !backend.bluetoothScanning
                                                text: qsTr("No paired Bluetooth devices found")
                                                color: win.mutedText
                                                font.pixelSize: 12
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                visible: backend.bluetoothDevices.length === 0 && backend.bluetoothScanning
                                                text: qsTr("Searching for nearby Bluetooth devices… Put your device in pairing mode.")
                                                color: win.mutedText
                                                font.pixelSize: 12
                                                wrapMode: Text.Wrap
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Repeater {
                                                model: backend.bluetoothDevices
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    readonly property bool rowBusy: backend.bluetoothBusyMac === modelData.mac
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.name || ""
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.bold: true
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: "\u2066" + (modelData.mac || "") + "\u2069"
                                                            textFormat: Text.PlainText
                                                            font.family: "monospace"
                                                            font.pixelSize: 11
                                                            color: win.mutedText
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }
                                                    TagPill {
                                                        text: modelData.connected
                                                            ? qsTr("Connected")
                                                            : (modelData.paired ? qsTr("Paired") : qsTr("Nearby"))
                                                        tone: modelData.connected
                                                            ? (theme.colors.green || "#9ece6a")
                                                            : (modelData.paired ? theme.accent : win.mutedText)
                                                    }
                                                    TagPill {
                                                        visible: !!modelData.trusted
                                                        text: qsTr("Trusted")
                                                        tone: theme.colors.cyan || theme.accent
                                                    }
                                                    AccentButton {
                                                        visible: !modelData.paired && !modelData.connected
                                                        enabled: !rowBusy
                                                        text: qsTr("Pair & Connect")
                                                        onClicked: backend.pairBluetooth(modelData.mac)
                                                    }
                                                    OutlineButton {
                                                        visible: !!modelData.connected
                                                        enabled: !rowBusy
                                                        text: qsTr("Disconnect")
                                                        onClicked: backend.disconnectBluetooth(modelData.mac)
                                                    }
                                                    AccentButton {
                                                        visible: !!modelData.paired && !modelData.connected
                                                        enabled: !rowBusy
                                                        text: qsTr("Connect")
                                                        onClicked: backend.connectBluetooth(modelData.mac)
                                                    }
                                                    OutlineButton {
                                                        visible: !!modelData.paired || !!modelData.connected
                                                        enabled: !rowBusy
                                                        text: modelData.trusted ? qsTr("Untrust") : qsTr("Trust")
                                                        onClicked: backend.trustBluetooth(modelData.mac, !modelData.trusted)
                                                    }
                                                    OutlineButton {
                                                        visible: !!modelData.paired || !!modelData.connected
                                                        enabled: !rowBusy
                                                        text: qsTr("Forget")
                                                        onClicked: backend.removeBluetooth(modelData.mac)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // 7. Firmware & Thermal Sensors
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.section === 7 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    id: fwFlick
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    clip: true
                                    contentWidth: width
                                    contentHeight: fwCol.implicitHeight + 16
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                    ColumnLayout {
                                        id: fwCol
                                        width: fwFlick.width
                                        spacing: 14

                                        DeviceCard {
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Thermal & Fan Sensors")
                                                font.pixelSize: 16
                                                font.bold: true
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Repeater {
                                                model: backend.sensors
                                                delegate: ColumnLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 4
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: "\u2066" + modelData.chip + "\u2069"
                                                        font.bold: true
                                                        font.pixelSize: 12
                                                        color: theme.accent
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 8
                                                        Repeater {
                                                            model: modelData.metrics || []
                                                            delegate: Rectangle {
                                                                required property var modelData
                                                                implicitWidth: senLbl.implicitWidth + 16
                                                                implicitHeight: 26
                                                                radius: win.smallRadius
                                                                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.05)
                                                                Label {
                                                                    id: senLbl
                                                                    anchors.centerIn: parent
                                                                    text: "\u2066" + modelData.label + ": " + modelData.valueText + "\u2069"
                                                                    textFormat: Text.PlainText
                                                                    font.pixelSize: 11
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        DeviceCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Firmware Devices (fwupd)")
                                                    font.pixelSize: 16
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                OutlineButton {
                                                    enabled: backend.fwupdAvailable
                                                    text: qsTr("Refresh Metadata")
                                                    onClicked: backend.refreshFirmwareMetadata()
                                                }
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                visible: backend.firmwareDevices.length === 0
                                                text: qsTr("No updatable firmware devices reported by fwupd in this session")
                                                color: win.mutedText
                                                wrapMode: Text.Wrap
                                                font.pixelSize: 12
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Repeater {
                                                model: backend.firmwareDevices
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.name || ""
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.bold: true
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: "\u2066" + [modelData.vendor, modelData.version, modelData.plugin].filter(function(x) { return x && x.length > 0 }).join(" \u2022 ") + "\u2069"
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedText
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }
                                                    TagPill {
                                                        visible: !!modelData.updateAvailable
                                                        text: "\u2066-> " + (modelData.nextVersion || "") + "\u2069"
                                                        tone: theme.colors.yellow || theme.accent
                                                    }
                                                }
                                            }
                                        }

                                        DeviceCard {
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Printers (CUPS)")
                                                font.pixelSize: 16
                                                font.bold: true
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                visible: backend.printers.length === 0
                                                text: qsTr("No printers configured")
                                                color: win.mutedText
                                                font.pixelSize: 12
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Repeater {
                                                model: backend.printers
                                                delegate: Label {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    text: "\u2066" + (modelData.summary || modelData.name) + "\u2069"
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    horizontalAlignment: Text.AlignLeft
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

    // Device Properties Dialog
    Dialog {
        id: detailDialog
        objectName: "detailDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle {
            color: theme.background
            border.color: win.hairlineColor
            border.width: 1
            radius: win.cardRadius
        }

        contentItem: ColumnLayout {
            Accessible.role: Accessible.Dialog
            Accessible.name: detailContent.dev.title || detailContent.dev.product || detailContent.dev.name || qsTr("Device Properties")
            id: detailContent
            implicitWidth: Math.min(520, win.width - 32)
            spacing: 12
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            readonly property var dev: backend.selectedDevice || ({})

            Label {
                Layout.fillWidth: true
                text: detailContent.dev.title || detailContent.dev.product || detailContent.dev.name || qsTr("Device Properties")
                textFormat: Text.PlainText
                font.pixelSize: 18
                font.bold: true
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignLeft
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 16
                rowSpacing: 6

                Label { text: qsTr("Device Path"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label { Layout.fillWidth: true; text: "\u2066" + (detailContent.dev.path || detailContent.dev.busId || detailContent.dev.slot || "-") + "\u2069"; textFormat: Text.PlainText; font.pixelSize: 12; horizontalAlignment: Text.AlignLeft }

                Label { text: qsTr("Driver"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label { Layout.fillWidth: true; text: "\u2066" + (detailContent.dev.driver || "-") + "\u2069"; textFormat: Text.PlainText; font.pixelSize: 12; horizontalAlignment: Text.AlignLeft }

                Label { text: qsTr("Hardware ID"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label { Layout.fillWidth: true; text: "\u2066" + (detailContent.dev.vidPid || detailContent.dev.pciId || "-") + "\u2069"; textFormat: Text.PlainText; font.pixelSize: 12; horizontalAlignment: Text.AlignLeft }

                Label { text: qsTr("Manufacturer"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label { Layout.fillWidth: true; text: "\u2066" + (detailContent.dev.manufacturer || detailContent.dev.vendor || detailContent.dev.subsystem || "-") + "\u2069"; textFormat: Text.PlainText; font.pixelSize: 12; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignLeft }

                Label { text: qsTr("Serial / Modules"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label { Layout.fillWidth: true; text: "\u2066" + (detailContent.dev.serial || detailContent.dev.modules || "-") + "\u2069"; textFormat: Text.PlainText; font.pixelSize: 12; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignLeft }

                Label { text: qsTr("Stable Link"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label { Layout.fillWidth: true; text: "\u2066" + (detailContent.dev.byId || detailContent.dev.speed || "-") + "\u2069"; textFormat: Text.PlainText; font.pixelSize: 12; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignLeft }
            }
        }

        footer: Item {
            implicitHeight: 50
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.bottomMargin: 12
                spacing: 8
                Item { Layout.fillWidth: true }
                OutlineButton {
                    text: qsTr("Close")
                    onClicked: detailDialog.close()
                }
            }
        }
    }

    // Keyboard Shortcuts Reference Dialog
    Dialog {
        id: helpDialog
        objectName: "helpDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle {
            color: theme.background
            border.color: win.hairlineColor
            border.width: 1
            radius: win.cardRadius
        }

        contentItem: ColumnLayout {
            Accessible.role: Accessible.Dialog
            Accessible.name: qsTr("Keyboard Shortcuts")
            implicitWidth: 420
            spacing: 10
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                text: qsTr("Keyboard Shortcuts")
                font.pixelSize: 18
                font.bold: true
                horizontalAlignment: Text.AlignLeft
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                Repeater {
                    model: {
                        const _l = translator.language
                        return [
                            { k: "1", d: qsTr("Overview tab") },
                            { k: "2", d: qsTr("COM & Serial tab") },
                            { k: "3", d: qsTr("USB Devices tab") },
                            { k: "4", d: qsTr("Storage & Drives tab") },
                            { k: "5", d: qsTr("PCI & Graphics tab") },
                            { k: "6", d: qsTr("Audio & Input tab") },
                            { k: "7", d: qsTr("Network & BT tab") },
                            { k: "8", d: qsTr("Firmware & Sensors tab") },
                            { k: "M", d: qsTr("Toggle built-in Serial Monitor") },
                            { k: "/ , Ctrl+F", d: qsTr("Focus filter bar") },
                            { k: "R", d: qsTr("Refresh all devices") },
                            { k: "?", d: qsTr("Show keyboard shortcuts") },
                            { k: "Q , Ctrl+Q", d: qsTr("Quit Opro Devices") }
                        ]
                    }

                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 92
                            implicitHeight: 24
                            radius: win.chipRadius
                            color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
                            border.width: 1
                            border.color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.16)
                            Label {
                                anchors.centerIn: parent
                                text: "\u2066" + modelData.k + "\u2069"
                                font.family: "monospace"
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }

                        Label {
                            Layout.fillWidth: true
                            text: modelData.d
                            font.pixelSize: 13
                            horizontalAlignment: Text.AlignLeft
                        }
                    }
                }
            }
        }

        footer: Item {
            implicitHeight: 50
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.bottomMargin: 12
                Item { Layout.fillWidth: true }
                OutlineButton {
                    text: qsTr("Close")
                    onClicked: helpDialog.close()
                }
            }
        }
    }

    Connections {
        target: filePicker
        function onPicked(requestId, path) {
            if (requestId === "exportReport")
                backend.exportHardwareReport(path)
        }
        function onFailed(requestId, error) {
            if (requestId === "exportReport")
                backend.showNotice("error", "actionFailed", error)
        }
    }
}
