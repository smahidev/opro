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
        property var customDnsField: null
        property var firewallSearchField: null
        property var ipv4CidrField: null
        property var ipv4GwField: null
        property var ipv4ManualChk: null
        property var wifiSearchField: null
    }

    id: win
    objectName: "mainWindow"
    width: 1180
    height: 760
    minimumWidth: 640
    minimumHeight: 420
    visible: true
    title: qsTr("Opro Network")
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
    readonly property bool anyModalOpen: wifiConnectDialog.opened
        || hotspotDialog.opened
        || confirmPresetDialog.opened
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
        case "wifi": return 1
        case "ethernet": return 2
        case "vpn": return 3
        case "firewall": return 4
        default: return 0
        }
    }

    property string newRuleAction: "allow"
    property string newRuleProto: "tcp"

    function fmtInt(val, _lang) {
        return Number(val).toLocaleString(Qt.locale(), "f", 0)
    }

    function connectivityLabel(state, _lang) {
        if (state === "online") return qsTr("Online")
        if (state === "limited") return qsTr("Limited")
        return qsTr("Offline")
    }

    function focusSearchField() {
        if (backend.activeTab === "wifi")
            (oproControls.wifiSearchField || win.oproDummyControl).forceActiveFocus();
        else if (backend.activeTab === "firewall" && !backend.firewallLocked)
            (oproControls.firewallSearchField || win.oproDummyControl).forceActiveFocus();
        else if (backend.activeTab === "ethernet")
            (oproControls.customDnsField || win.oproDummyControl).forceActiveFocus();
    }

    function syncSelectedIpFields() {
        (oproControls.ipv4ManualChk || win.oproDummyControl).checked = (backend.selectedIpv4Method === "manual");
        (oproControls.ipv4CidrField || win.oproDummyControl).text = backend.selectedIpv4Address;
        (oproControls.ipv4GwField || win.oproDummyControl).text = backend.selectedIpv4Gateway;
        (oproControls.customDnsField || win.oproDummyControl).text = backend.selectedDnsServers;
    }

    Component.onCompleted: syncSelectedIpFields()

    component OutlineButton: OproOutlineButton { buttonHeight: 34 }
    component AccentButton: OproAccentButton { buttonHeight: 34 }
    component PillBadge: OproPillBadge {}

    Connections {
        target: backend
        function onSelectedInterfaceChanged() {
            win.syncSelectedIpFields()
        }
    }

    Connections {
        target: filePicker
        function onPicked(requestId, path) {
            if (requestId === "importWireguard")
                backend.importVpnProfile("wireguard", path)
            else if (requestId === "importOpenvpn")
                backend.importVpnProfile("openvpn", path)
        }
        function onFailed(requestId, error) {
            if (requestId === "importWireguard" || requestId === "importOpenvpn")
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
                            source: "qrc:/opro-network.svg"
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
                                text: qsTr("Opro Network")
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
                                text: win.connectivityLabel(backend.connectivityState, translator.language)
                                      + (backend.primaryInterface.length > 0 ? (" · " + backend.primaryInterface) : "")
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
                            { key: "wifi", title: qsTr("Wi-Fi & Hotspot"), icon: "\u25c9", count: backend.totalWifiCount },
                            { key: "ethernet", title: qsTr("Interfaces & DNS"), icon: "\u21cc", count: backend.interfaceCount },
                            { key: "vpn", title: qsTr("VPN Center"), icon: "\u25c6", count: backend.vpnProfileCount },
                            { key: "firewall", title: qsTr("Firewall"), icon: "\u25a3", count: backend.firewallLocked ? -1 : backend.totalFirewallRuleCount }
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

                    // Live Network Status Card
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
                                    text: qsTr("Connectivity")
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                    horizontalAlignment: Text.AlignLeft
                                }
                                PillBadge {
                                    labelText: win.connectivityLabel(backend.connectivityState, translator.language)
                                    badgeColor: backend.connectivityState === "online"
                                        ? Qt.alpha(win.okColor, 0.20)
                                        : (backend.connectivityState === "limited" ? Qt.alpha(win.warnColor, 0.20) : Qt.alpha(theme.foreground, 0.10))
                                    textColor: backend.connectivityState === "online"
                                        ? win.okColor
                                        : (backend.connectivityState === "limited" ? win.warnColor : win.mutedColor)
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Firewall")
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                    horizontalAlignment: Text.AlignLeft
                                }
                                Label {
                                    text: backend.firewallLocked
                                        ? (backend.firewallActive ? qsTr("Active (Locked)") : qsTr("Inactive (Locked)"))
                                        : (backend.firewallActive ? qsTr("Active") : qsTr("Inactive"))
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: backend.firewallLocked
                                        ? (backend.firewallActive ? win.okColor : win.mutedColor)
                                        : (backend.firewallActive ? win.okColor : win.warnColor)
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

            // Main Workspace
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Transient Banner
                OproStatusBanner {
                    messageText: backend.statusBanner
                    isError: backend.statusBannerError
                    dismissLabel: qsTr("Dismiss")
                    okColor: win.okColor
                    errorColor: win.dangerColor
                    borderColor: win.borderColor
                    onDismissed: backend.clearBanner()
                }

                // Page Stack
                StackLayout {
                    id: pages
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: win.tabIndex

                    // =========================================================
                    // PAGE 0: OVERVIEW
                    // =========================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 0 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                ScrollView {
                                    anchors.fill: parent
                                    contentWidth: availableWidth
                                    clip: true

                                    ColumnLayout {
                                        width: parent.width
                                        spacing: 14

                                        OproSectionHeader {
                                            Layout.leftMargin: win.compact ? 10 : 18
                                            Layout.rightMargin: win.compact ? 10 : 18
                                            Layout.topMargin: win.compact ? 10 : 18
                                            titleSize: 20
                                            titleText: qsTr("Network, VPN & Firewall Overview")
                                            subtitleText: qsTr("Manage Wi-Fi connections, hotspot, custom DNS, static IPv4, VPN tunnels, and UFW firewall rules")
                                            badgeVisible: backend.busy
                                            badgeText: qsTr("Working…")
                                            mutedColor: win.mutedColor
                                        }

                                        // 4 KPI Cards
                                        GridLayout {
                                            Layout.fillWidth: true
                                            Layout.leftMargin: win.compact ? 10 : 18
                                            Layout.rightMargin: win.compact ? 10 : 18
                                            columns: win.width < 1100 ? 2 : 4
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
                                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                                                    spacing: 4
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Wi-Fi Status")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: !backend.nmcliAvailable
                                                            ? qsTr("Unavailable")
                                                            : (!backend.wifiEnabled
                                                                ? qsTr("Off")
                                                                : (backend.connectedSsid.length > 0 ? backend.connectedSsid : qsTr("Ready")))
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 18
                                                        font.weight: Font.Bold
                                                        color: theme.accent
                                                        elide: Text.ElideRight
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: !backend.nmcliAvailable
                                                            ? qsTr("Install NetworkManager")
                                                            : (backend.connectedSsid.length > 0
                                                                ? qsTr("Signal %1%").arg(win.fmtInt(backend.connectedSignal, translator.language))
                                                                : qsTr("%Ln networks", "", backend.totalWifiCount))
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
                                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                                                    spacing: 4
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Primary IP")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: backend.primaryIpv4.length > 0 ? backend.primaryIpv4 : qsTr("None")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 18
                                                        font.weight: Font.Bold
                                                        color: win.okColor
                                                        elide: Text.ElideRight
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: backend.primaryInterface.length > 0
                                                            ? backend.primaryInterface
                                                            : qsTr("%Ln interfaces", "", backend.interfaceCount)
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
                                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                                                    spacing: 4
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("VPN Tunnel")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: backend.activeVpnName.length > 0
                                                            ? backend.activeVpnName
                                                            : (backend.tailscaleConnected ? qsTr("Tailscale") : qsTr("Inactive"))
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 18
                                                        font.weight: Font.Bold
                                                        color: win.accentAltColor
                                                        elide: Text.ElideRight
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("%Ln profiles", "", backend.vpnProfileCount)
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
                                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                                                    spacing: 4
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("UFW Firewall")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: backend.firewallLocked
                                                            ? (backend.firewallActive ? qsTr("Active (Locked)") : qsTr("Inactive (Locked)"))
                                                            : (backend.firewallActive ? qsTr("Protected") : qsTr("Disabled"))
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 18
                                                        font.weight: Font.Bold
                                                        color: backend.firewallActive ? win.okColor : (backend.firewallLocked ? theme.accent : win.warnColor)
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: backend.firewallLocked
                                                            ? qsTr("Click Firewall tab")
                                                            : qsTr("%Ln rules", "", backend.totalFirewallRuleCount)
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                            }
                                        }

                                        // Quick Actions Card
                                        OproCard {
                                            Layout.leftMargin: win.compact ? 10 : 18
                                            Layout.rightMargin: win.compact ? 10 : 18
                                            surfaceColor: win.cardColor
                                            borderColor: win.borderColor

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
                                                    enabled: !backend.busy && backend.nmcliAvailable
                                                    text: qsTr("Scan Wi-Fi")
                                                    onClicked: backend.rescanWifi()
                                                }
                                                OutlineButton {
                                                    enabled: !backend.busy && backend.nmcliAvailable
                                                    text: qsTr("Import WireGuard")
                                                    onClicked: {
                                                        backend.activeTab = "vpn"
                                                        filePicker.pickFile("importWireguard", qsTr("Choose WireGuard Config (.conf)"), "")
                                                    }
                                                }
                                                OutlineButton {
                                                    text: qsTr("Manage DNS")
                                                    onClicked: backend.activeTab = "ethernet"
                                                }
                                                OutlineButton {
                                                    text: qsTr("Open Firewall")
                                                    onClicked: backend.activeTab = "firewall"
                                                }
                                            }
                                        }

                                        // Active Interfaces Summary
                                        OproCard {
                                            Layout.leftMargin: win.compact ? 10 : 18
                                            Layout.rightMargin: win.compact ? 10 : 18
                                            Layout.bottomMargin: win.compact ? 10 : 18
                                            surfaceColor: win.cardColor
                                            borderColor: win.borderColor

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Network Interfaces")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 14
                                                    font.weight: Font.DemiBold
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                OutlineButton {
                                                    text: qsTr("Configure")
                                                    onClicked: backend.activeTab = "ethernet"
                                                }
                                            }

                                            Repeater {
                                                model: backend.interfaces
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: 50
                                                    radius: Math.min(6, theme.radius)
                                                    color: Qt.alpha(theme.foreground, 0.04)
                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 12
                                                        anchors.rightMargin: 12
                                                        spacing: 10
                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 1
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: modelData.device + " (" + modelData.type + ")"
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 13
                                                                font.weight: Font.Medium
                                                                horizontalAlignment: Text.AlignLeft
                                                            }
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: modelData.connection.length > 0
                                                                    ? modelData.connection
                                                                    : modelData.state
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 11
                                                                color: win.mutedColor
                                                                horizontalAlignment: Text.AlignLeft
                                                            }
                                                        }
                                                        PillBadge {
                                                            visible: modelData.ipv4.length > 0
                                                            labelText: modelData.ipv4
                                                        }
                                                        PillBadge {
                                                            labelText: modelData.connected ? qsTr("Connected") : qsTr("Disconnected")
                                                            badgeColor: modelData.connected ? Qt.alpha(win.okColor, 0.18) : Qt.alpha(theme.foreground, 0.08)
                                                            textColor: modelData.connected ? win.okColor : win.mutedColor
                                                        }
                                                    }
                                                }
                                            }

                                            Label {
                                                Layout.fillWidth: true
                                                visible: backend.interfaces.length === 0
                                                text: qsTr("No network interfaces reported.")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // =========================================================
                    // PAGE 1: WI-FI & HOTSPOT
                    // =========================================================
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

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Wi-Fi & Mobile Hotspot")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 20
                                                font.weight: Font.DemiBold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: backend.wifiDevice.length > 0
                                                    ? qsTr("Adapter: %1").arg(backend.wifiDevice)
                                                    : qsTr("Scan wireless networks, join hidden SSIDs, or share a hotspot")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            OutlineButton {
                                                text: backend.wifiEnabled ? qsTr("Disable Wi-Fi") : qsTr("Enable Wi-Fi")
                                                activeChoice: !backend.wifiEnabled
                                                enabled: !backend.busy && backend.nmcliAvailable
                                                onClicked: backend.setWifiEnabled(!backend.wifiEnabled)
                                            }
                                            OutlineButton {
                                                text: backend.hotspotActive ? qsTr("Stop Hotspot") : qsTr("Hotspot")
                                                activeChoice: backend.hotspotActive
                                                enabled: !backend.busy && backend.nmcliAvailable
                                                onClicked: {
                                                    if (backend.hotspotActive)
                                                        backend.stopHotspot()
                                                    else
                                                        hotspotDialog.open()
                                                }
                                            }
                                            AccentButton {
                                                text: qsTr("Scan")
                                                enabled: !backend.busy && backend.wifiEnabled && backend.nmcliAvailable
                                                onClicked: backend.rescanWifi()
                                            }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            TextField {
                                                id: wifiSearchField
                                                objectName: "wifiSearchField"
                                                Component.onCompleted: oproControls.wifiSearchField = wifiSearchField
                                                Layout.fillWidth: true
                                                placeholderText: qsTr("Filter Wi-Fi SSID, band, or security…")
                                                Accessible.name: placeholderText
                                                text: backend.wifiFilter
                                                onTextEdited: backend.wifiFilter = text
                                            }
                                            OutlineButton {
                                                text: qsTr("Hidden Network")
                                                enabled: !backend.busy && backend.wifiEnabled && backend.nmcliAvailable
                                                onClicked: {
                                                    wifiConnectDialog.targetSsid = ""
                                                    wifiConnectDialog.hiddenMode = true
                                                    wifiConnectDialog.open()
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
                                            anchors.fill: parent
                                            clip: true
                                            model: backend.wifiNetworks
                                            ScrollBar.vertical: ScrollBar {}
                                            delegate: Rectangle {
                                                id: wifiRow
                                                required property var modelData
                                                required property int index
                                                width: ListView.view.width
                                                implicitHeight: wifiRowCol.implicitHeight + 16
                                                color: index % 2 === 0 ? "transparent" : Qt.alpha(theme.foreground, 0.025)

                                                ColumnLayout {
                                                    id: wifiRowCol
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: 8
                                                    spacing: 6
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 8
                                                        PillBadge {
                                                            labelText: win.fmtInt(wifiRow.modelData.signal, translator.language) + "%"
                                                            badgeColor: wifiRow.modelData.inUse
                                                                ? theme.accent
                                                                : Qt.alpha(theme.foreground, 0.09)
                                                            textColor: wifiRow.modelData.inUse ? theme.accentForeground : theme.foreground
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: wifiRow.modelData.ssid
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.weight: wifiRow.modelData.inUse ? Font.DemiBold : Font.Medium
                                                            horizontalAlignment: Text.AlignLeft
                                                            elide: Text.ElideRight
                                                        }
                                                        PillBadge {
                                                            visible: wifiRow.modelData.inUse
                                                            labelText: qsTr("Connected")
                                                            badgeColor: Qt.alpha(win.okColor, 0.20)
                                                            textColor: win.okColor
                                                        }
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: wifiRow.modelData.security
                                                              + (wifiRow.modelData.band ? (" · " + wifiRow.modelData.band) : "")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 6
                                                        OutlineButton {
                                                            buttonHeight: 28
                                                            visible: wifiRow.modelData.inUse && backend.wifiDevice.length > 0
                                                            text: qsTr("Disconnect")
                                                            enabled: !backend.busy
                                                            onClicked: backend.disconnectDevice(backend.wifiDevice)
                                                        }
                                                        AccentButton {
                                                            buttonHeight: 28
                                                            visible: !wifiRow.modelData.inUse
                                                            text: qsTr("Connect")
                                                            enabled: !backend.busy
                                                            onClicked: {
                                                                if (!wifiRow.modelData.secured) {
                                                                    backend.connectWifi(wifiRow.modelData.ssid, "", false)
                                                                } else {
                                                                    wifiConnectDialog.targetSsid = wifiRow.modelData.ssid
                                                                    wifiConnectDialog.hiddenMode = false
                                                                    wifiConnectDialog.open()
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            OproEmptyState {
                                                anchors.centerIn: parent
                                                width: Math.min(parent.width - 32, 420)
                                                visible: !backend.busy && backend.wifiNetworks.length === 0
                                                titleText: backend.wifiEnabled ? qsTr("No Wi-Fi networks found.") : qsTr("Wi-Fi radio is turned off.")
                                                surfaceColor: win.cardColor
                                                borderColor: win.borderColor
                                                mutedColor: win.mutedColor
                                            }
                                        }
                                    }

                                    // Saved Wi-Fi Profiles bar
                                    OproCard {
                                        visible: backend.savedWifiProfiles.length > 0
                                        surfaceColor: win.cardColor
                                        borderColor: win.borderColor
                                        cardPadding: 10
                                        cardSpacing: 8

                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("Saved Wi-Fi Profiles")
                                            textFormat: Text.PlainText
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            horizontalAlignment: Text.AlignLeft
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Repeater {
                                                model: backend.savedWifiProfiles
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    implicitHeight: 34
                                                    implicitWidth: profRow.implicitWidth + 16
                                                    radius: Math.min(8, theme.radius)
                                                    color: Qt.alpha(theme.foreground, 0.05)
                                                    border.width: 1
                                                    border.color: modelData.active ? theme.accent : win.borderColor
                                                    RowLayout {
                                                        id: profRow
                                                        anchors.centerIn: parent
                                                        spacing: 6
                                                        Label {
                                                            text: modelData.name
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            font.weight: modelData.active ? Font.DemiBold : Font.Normal
                                                        }
                                                        OutlineButton {
                                                            visible: !modelData.active
                                                            buttonHeight: 26
                                                            leftPadding: 8; rightPadding: 8; topPadding: 2; bottomPadding: 2
                                                            text: qsTr("Join")
                                                            onClicked: backend.connectProfile(modelData.uuid)
                                                        }
                                                        OutlineButton {
                                                            buttonHeight: 26
                                                            destructive: true
                                                            leftPadding: 8; rightPadding: 8; topPadding: 2; bottomPadding: 2
                                                            text: qsTr("Forget")
                                                            onClicked: {
                                                                confirmDeleteDialog.deleteKind = "wifi"
                                                                confirmDeleteDialog.targetUuid = modelData.uuid
                                                                confirmDeleteDialog.targetLabel = modelData.name
                                                                confirmDeleteDialog.open()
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
                    // PAGE 2: INTERFACES, DNS & STATIC IPV4
                    // =========================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 2 || oproLoaded
                    onLoaded: {
                        oproLoaded = true
                        Qt.callLater(win.syncSelectedIpFields)
                    }
                    sourceComponent: Component {
                            Item {
                                ScrollView {
                                    anchors.fill: parent
                                    contentWidth: availableWidth
                                    clip: true

                                    ColumnLayout {
                                        width: parent.width
                                        spacing: 14

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.leftMargin: win.compact ? 10 : 18
                                            Layout.rightMargin: win.compact ? 10 : 18
                                            Layout.topMargin: win.compact ? 10 : 18
                                            spacing: 10
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Interfaces, DNS & Static IP")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 20
                                                    font.weight: Font.DemiBold
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Select an active interface to configure DNS resolvers or switch between DHCP and static IPv4")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                            }
                                            PillBadge {
                                                labelText: qsTr("%Ln interfaces", "", backend.interfaceCount)
                                            }
                                        }

                                        OproCard {
                                            Layout.leftMargin: win.compact ? 10 : 18
                                            Layout.rightMargin: win.compact ? 10 : 18
                                            surfaceColor: win.cardColor
                                            borderColor: win.borderColor

                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Select Network Interface")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Repeater {
                                                    model: backend.interfaces
                                                    delegate: OutlineButton {
                                                        required property var modelData
                                                        text: modelData.device + (modelData.ipv4 ? (" (" + modelData.ipv4 + ")") : "")
                                                        activeChoice: backend.selectedInterface === modelData.device
                                                        onClicked: backend.selectInterface(modelData.device)
                                                    }
                                                }
                                            }
                                        }

                                        OproCard {
                                            Layout.leftMargin: win.compact ? 10 : 18
                                            Layout.rightMargin: win.compact ? 10 : 18
                                            surfaceColor: win.cardColor
                                            borderColor: win.borderColor

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("DNS Resolvers")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 14
                                                    font.weight: Font.DemiBold
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                PillBadge {
                                                    visible: backend.selectedInterface.length > 0
                                                    labelText: backend.selectedInterface
                                                }
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                OutlineButton {
                                                    text: qsTr("Auto DHCP")
                                                    enabled: !backend.busy && backend.selectedConnectionUuid.length > 0
                                                    activeChoice: backend.selectedDnsServers.length === 0
                                                    onClicked: backend.applyDnsPreset(backend.selectedConnectionUuid, "auto")
                                                }
                                                OutlineButton {
                                                    text: qsTr("Cloudflare (1.1.1.1)")
                                                    enabled: !backend.busy && backend.selectedConnectionUuid.length > 0
                                                    activeChoice: backend.selectedDnsServers.indexOf("1.1.1.1") >= 0
                                                    onClicked: backend.applyDnsPreset(backend.selectedConnectionUuid, "cloudflare")
                                                }
                                                OutlineButton {
                                                    text: qsTr("Quad9 (9.9.9.9)")
                                                    enabled: !backend.busy && backend.selectedConnectionUuid.length > 0
                                                    activeChoice: backend.selectedDnsServers.indexOf("9.9.9.9") >= 0
                                                    onClicked: backend.applyDnsPreset(backend.selectedConnectionUuid, "quad9")
                                                }
                                                OutlineButton {
                                                    text: qsTr("Google (8.8.8.8)")
                                                    enabled: !backend.busy && backend.selectedConnectionUuid.length > 0
                                                    activeChoice: backend.selectedDnsServers.indexOf("8.8.8.8") >= 0
                                                    onClicked: backend.applyDnsPreset(backend.selectedConnectionUuid, "google")
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                TextField {
                                                    id: customDnsField
                                                    objectName: "customDnsField"
                                                    Component.onCompleted: oproControls.customDnsField = customDnsField
                                                    Layout.fillWidth: true
                                                    placeholderText: qsTr("Custom DNS servers (e.g. 1.1.1.1, 9.9.9.9)…")
                                                }
                                                AccentButton {
                                                    text: qsTr("Apply DNS")
                                                    enabled: !backend.busy && backend.selectedConnectionUuid.length > 0
                                                    onClicked: backend.applyDnsPreset(backend.selectedConnectionUuid, customDnsField.text)
                                                }
                                            }
                                        }

                                        OproCard {
                                            Layout.leftMargin: win.compact ? 10 : 18
                                            Layout.rightMargin: win.compact ? 10 : 18
                                            Layout.bottomMargin: win.compact ? 10 : 18
                                            surfaceColor: win.cardColor
                                            borderColor: win.borderColor

                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("IPv4 Addressing")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 14
                                                font.weight: Font.DemiBold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            CheckBox {
                                                id: ipv4ManualChk
                                                objectName: "ipv4ManualChk"
                                                Component.onCompleted: oproControls.ipv4ManualChk = ipv4ManualChk
                                                text: qsTr("Use Static IPv4 address (Manual)")
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                TextField {
                                                    id: ipv4CidrField
                                                    objectName: "ipv4CidrField"
                                                    Component.onCompleted: oproControls.ipv4CidrField = ipv4CidrField
                                                    Layout.fillWidth: true
                                                    enabled: ipv4ManualChk.checked
                                                    placeholderText: qsTr("IPv4 / CIDR (e.g. 192.168.1.50/24)…")
                                                }
                                                TextField {
                                                    id: ipv4GwField
                                                    objectName: "ipv4GwField"
                                                    Component.onCompleted: oproControls.ipv4GwField = ipv4GwField
                                                    Layout.fillWidth: true
                                                    enabled: ipv4ManualChk.checked
                                                    placeholderText: qsTr("Gateway (e.g. 192.168.1.1)…")
                                                }
                                                AccentButton {
                                                    text: qsTr("Apply IPv4")
                                                    enabled: !backend.busy && backend.selectedConnectionUuid.length > 0
                                                    onClicked: backend.applyIpv4Config(
                                                        backend.selectedConnectionUuid,
                                                        ipv4ManualChk.checked,
                                                        ipv4CidrField.text,
                                                        ipv4GwField.text,
                                                        customDnsField.text)
                                                }
                                            }
                                            Label {
                                                visible: backend.selectedConnectionUuid.length === 0
                                                Layout.fillWidth: true
                                                text: qsTr("Connect this interface to a NetworkManager profile first to edit DNS or static IPv4 settings.")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 11
                                                color: win.mutedColor
                                                wrapMode: Text.Wrap
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // =========================================================
                    // PAGE 3: VPN & TAILSCALE
                    // =========================================================
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.tabIndex === 3 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                ScrollView {
                                    anchors.fill: parent
                                    contentWidth: availableWidth
                                    clip: true

                                    ColumnLayout {
                                        width: parent.width
                                        spacing: 14

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.leftMargin: win.compact ? 10 : 18
                                            Layout.rightMargin: win.compact ? 10 : 18
                                            Layout.topMargin: win.compact ? 10 : 18
                                            spacing: 8
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("VPN & Mesh Tunnels")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 20
                                                    font.weight: Font.DemiBold
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Import WireGuard or OpenVPN configs and manage encrypted tunnels")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                OutlineButton {
                                                    text: qsTr("Import OpenVPN (.ovpn)")
                                                    enabled: !backend.busy && backend.nmcliAvailable
                                                    onClicked: filePicker.pickFile("importOpenvpn", qsTr("Choose OpenVPN Config (.ovpn)"), "")
                                                }
                                                AccentButton {
                                                    text: qsTr("Import WireGuard (.conf)")
                                                    enabled: !backend.busy && backend.nmcliAvailable
                                                    onClicked: filePicker.pickFile("importWireguard", qsTr("Choose WireGuard Config (.conf)"), "")
                                                }
                                            }
                                        }

                                        OproCard {
                                            Layout.leftMargin: win.compact ? 10 : 18
                                            Layout.rightMargin: win.compact ? 10 : 18
                                            surfaceColor: win.cardColor
                                            borderColor: win.borderColor

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("NetworkManager VPN Profiles")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 14
                                                    font.weight: Font.DemiBold
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                PillBadge {
                                                    labelText: qsTr("%Ln profiles", "", backend.vpnProfiles.length)
                                                }
                                            }

                                            Repeater {
                                                model: backend.vpnProfiles
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: vpnRowCol.implicitHeight + 16
                                                    radius: Math.min(6, theme.radius)
                                                    color: Qt.alpha(theme.foreground, 0.04)
                                                    ColumnLayout {
                                                        id: vpnRowCol
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        anchors.top: parent.top
                                                        anchors.margins: 8
                                                        spacing: 6
                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            PillBadge {
                                                                labelText: modelData.type
                                                                badgeColor: Qt.alpha(win.accentAltColor, 0.18)
                                                                textColor: win.accentAltColor
                                                            }
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: modelData.name
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 13
                                                                font.weight: Font.DemiBold
                                                                horizontalAlignment: Text.AlignLeft
                                                                elide: Text.ElideRight
                                                            }
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.active ? qsTr("Tunnel active") : qsTr("Disconnected")
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 11
                                                            color: modelData.active ? win.okColor : win.mutedColor
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Flow {
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            OutlineButton {
                                                                buttonHeight: 28
                                                                visible: !modelData.active
                                                                text: qsTr("Connect")
                                                                enabled: !backend.busy
                                                                onClicked: backend.toggleVpn(modelData.uuid, true)
                                                            }
                                                            OutlineButton {
                                                                buttonHeight: 28
                                                                visible: modelData.active
                                                                text: qsTr("Disconnect")
                                                                activeChoice: true
                                                                enabled: !backend.busy
                                                                onClicked: backend.toggleVpn(modelData.uuid, false)
                                                            }
                                                            OutlineButton {
                                                                buttonHeight: 28
                                                                text: qsTr("Delete")
                                                                destructive: true
                                                                enabled: !backend.busy
                                                                onClicked: {
                                                                    confirmDeleteDialog.deleteKind = "vpn"
                                                                    confirmDeleteDialog.targetUuid = modelData.uuid
                                                                    confirmDeleteDialog.targetLabel = modelData.name
                                                                    confirmDeleteDialog.open()
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            OproEmptyState {
                                                visible: backend.vpnProfiles.length === 0
                                                titleText: qsTr("No WireGuard or OpenVPN profiles imported yet.")
                                                surfaceColor: win.panelColor
                                                borderColor: win.borderColor
                                                mutedColor: win.mutedColor
                                            }
                                        }

                                        // Tailscale Mesh Card
                                        OproCard {
                                            Layout.leftMargin: win.compact ? 10 : 18
                                            Layout.rightMargin: win.compact ? 10 : 18
                                            Layout.bottomMargin: win.compact ? 10 : 18
                                            surfaceColor: win.cardColor
                                            borderColor: win.borderColor

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Tailscale Mesh VPN")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 14
                                                        font.weight: Font.DemiBold
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: backend.tailscaleAvailable
                                                            ? (backend.tailscaleConnected
                                                                ? (backend.tailscaleIp + (backend.tailscaleTailnet ? (" · " + backend.tailscaleTailnet) : ""))
                                                                : qsTr("Tailscale is installed and currently disconnected"))
                                                            : qsTr("Tailscale is not installed. Install it in Opro Store to connect your mesh network.")
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        wrapMode: Text.Wrap
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    OutlineButton {
                                                        visible: !backend.tailscaleAvailable
                                                        text: qsTr("Get Tailscale")
                                                        onClicked: backend.openOproStoreForTailscale()
                                                    }
                                                    AccentButton {
                                                        visible: backend.tailscaleAvailable
                                                        text: backend.tailscaleConnected ? qsTr("Disconnect") : qsTr("Connect")
                                                        enabled: !backend.busy
                                                        onClicked: backend.setTailscaleConnected(!backend.tailscaleConnected)
                                                    }
                                                }
                                            }

                                            Repeater {
                                                model: backend.tailscalePeers
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: tpCol.implicitHeight + 16
                                                    radius: Math.min(6, theme.radius)
                                                    color: Qt.alpha(theme.foreground, 0.04)
                                                    ColumnLayout {
                                                        id: tpCol
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        anchors.top: parent.top
                                                        anchors.margins: 8
                                                        spacing: 4
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.hostName + (modelData.os ? (" (" + modelData.os + ")") : "")
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            horizontalAlignment: Text.AlignLeft
                                                            elide: Text.ElideRight
                                                        }
                                                        Flow {
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            PillBadge {
                                                                visible: !!modelData.exitNode
                                                                labelText: qsTr("Exit Node")
                                                                badgeColor: Qt.alpha(theme.accent, 0.20)
                                                                textColor: theme.accent
                                                            }
                                                            PillBadge {
                                                                labelText: modelData.ip
                                                            }
                                                            PillBadge {
                                                                labelText: modelData.online ? qsTr("Online") : qsTr("Offline")
                                                                badgeColor: modelData.online ? Qt.alpha(win.okColor, 0.18) : Qt.alpha(theme.foreground, 0.08)
                                                                textColor: modelData.online ? win.okColor : win.mutedColor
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
                    // PAGE 4: FIREWALL (UFW)
                    // =========================================================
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
                                                text: qsTr("Firewall (UFW)")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 20
                                                font.weight: Font.DemiBold
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: backend.firewallLocked
                                                    ? qsTr("Authorization required to inspect and edit UFW firewall rules")
                                                    : qsTr("Incoming: %1 · Outgoing: %2").arg(backend.firewallDefaultIn, backend.firewallDefaultOut)
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            PillBadge {
                                                visible: !backend.firewallLocked
                                                labelText: qsTr("%Ln rules", "", backend.totalFirewallRuleCount)
                                            }
                                            OutlineButton {
                                                visible: backend.firewallLocked && backend.ufwAvailable
                                                text: qsTr("Unlock Firewall")
                                                enabled: !backend.busy
                                                onClicked: backend.unlockFirewall()
                                            }
                                            AccentButton {
                                                visible: !backend.firewallLocked && backend.ufwAvailable
                                                text: backend.firewallActive ? qsTr("Disable Firewall") : qsTr("Enable Firewall")
                                                enabled: !backend.busy
                                                onClicked: backend.setFirewallEnabled(!backend.firewallActive)
                                            }
                                        }
                                    }

                                    // Locked notice banner
                                    Rectangle {
                                        visible: backend.firewallNotice.length > 0
                                        Layout.fillWidth: true
                                        implicitHeight: fwNoticeLbl.implicitHeight + 16
                                        radius: Math.min(8, theme.radius)
                                        color: Qt.alpha(win.warnColor, 0.14)
                                        border.width: 1
                                        border.color: Qt.alpha(win.warnColor, 0.45)
                                        Label {
                                            id: fwNoticeLbl
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            text: backend.firewallNotice
                                            textFormat: Text.PlainText
                                            font.pixelSize: 12
                                            color: win.warnColor
                                            wrapMode: Text.Wrap
                                            horizontalAlignment: Text.AlignLeft
                                        }
                                    }

                                    // Quick Presets + Add Rule
                                    OproCard {
                                        visible: !backend.firewallLocked && backend.ufwAvailable
                                        surfaceColor: win.cardColor
                                        borderColor: win.borderColor
                                        cardPadding: 12
                                        cardSpacing: 10

                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Label {
                                                text: qsTr("Quick Profiles:")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                height: 34
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            OutlineButton {
                                                text: qsTr("Home (SSH)")
                                                onClicked: {
                                                    confirmPresetDialog.presetKey = "home"
                                                    confirmPresetDialog.presetTitle = qsTr("Home (SSH allowed)")
                                                    confirmPresetDialog.open()
                                                }
                                            }
                                            OutlineButton {
                                                text: qsTr("Public (Strict)")
                                                onClicked: {
                                                    confirmPresetDialog.presetKey = "public"
                                                    confirmPresetDialog.presetTitle = qsTr("Public (Strict)")
                                                    confirmPresetDialog.open()
                                                }
                                            }
                                            OutlineButton {
                                                text: qsTr("Developer (SSH + 3000/8080)")
                                                onClicked: {
                                                    confirmPresetDialog.presetKey = "dev"
                                                    confirmPresetDialog.presetTitle = qsTr("Developer (SSH, 3000, 8080)")
                                                    confirmPresetDialog.open()
                                                }
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                OutlineButton {
                                                    text: qsTr("Allow")
                                                    activeChoice: win.newRuleAction === "allow"
                                                    onClicked: win.newRuleAction = "allow"
                                                }
                                                OutlineButton {
                                                    text: qsTr("Deny")
                                                    activeChoice: win.newRuleAction === "deny"
                                                    onClicked: win.newRuleAction = "deny"
                                                }
                                                OutlineButton {
                                                    text: qsTr("Limit")
                                                    activeChoice: win.newRuleAction === "limit"
                                                    onClicked: win.newRuleAction = "limit"
                                                }
                                                OutlineButton {
                                                    text: "tcp"
                                                    activeChoice: win.newRuleProto === "tcp"
                                                    onClicked: win.newRuleProto = "tcp"
                                                }
                                                OutlineButton {
                                                    text: "udp"
                                                    activeChoice: win.newRuleProto === "udp"
                                                    onClicked: win.newRuleProto = "udp"
                                                }
                                                OutlineButton {
                                                    text: qsTr("Any")
                                                    activeChoice: win.newRuleProto === "any"
                                                    onClicked: win.newRuleProto = "any"
                                                }
                                            }
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 8
                                                TextField {
                                                    id: fwPortField
                                                    Layout.fillWidth: true
                                                    placeholderText: qsTr("Port (e.g. 22 or 8000:8010)")
                                                }
                                                TextField {
                                                    id: fwSourceField
                                                    Layout.fillWidth: true
                                                    placeholderText: qsTr("From IP/CIDR (optional)…")
                                                }
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                AccentButton {
                                                    text: qsTr("Add Rule")
                                                    enabled: !backend.busy && fwPortField.text.trim().length > 0
                                                    onClicked: {
                                                        backend.addFirewallRule(win.newRuleAction, fwPortField.text, win.newRuleProto, fwSourceField.text)
                                                        fwPortField.text = ""
                                                        fwSourceField.text = ""
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    TextField {
                                        id: firewallSearchField
                                        objectName: "firewallSearchField"
                                        Component.onCompleted: oproControls.firewallSearchField = firewallSearchField
                                        visible: !backend.firewallLocked && backend.ufwAvailable
                                        Layout.fillWidth: true
                                        placeholderText: qsTr("Filter UFW rules by port, action, or source…")
                                        Accessible.name: placeholderText
                                        text: backend.firewallFilter
                                        onTextEdited: backend.firewallFilter = text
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
                                            anchors.fill: parent
                                            clip: true
                                            visible: !backend.firewallLocked
                                            model: backend.firewallRules
                                            ScrollBar.vertical: ScrollBar {}
                                            delegate: Rectangle {
                                                id: fwRow
                                                required property var modelData
                                                required property int index
                                                width: ListView.view.width
                                                implicitHeight: fwRowCol.implicitHeight + 16
                                                color: index % 2 === 0 ? "transparent" : Qt.alpha(theme.foreground, 0.025)

                                                ColumnLayout {
                                                    id: fwRowCol
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: 8
                                                    spacing: 6
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 8
                                                        PillBadge {
                                                            labelText: "#" + win.fmtInt(fwRow.modelData.number, translator.language)
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: fwRow.modelData.to
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                            horizontalAlignment: Text.AlignLeft
                                                            elide: Text.ElideRight
                                                        }
                                                        PillBadge {
                                                            labelText: fwRow.modelData.action
                                                            badgeColor: fwRow.modelData.action.indexOf("ALLOW") === 0
                                                                ? Qt.alpha(win.okColor, 0.20)
                                                                : Qt.alpha(win.dangerColor, 0.20)
                                                            textColor: fwRow.modelData.action.indexOf("ALLOW") === 0 ? win.okColor : win.dangerColor
                                                        }
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: fwRow.modelData.from
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 12
                                                        color: win.mutedColor
                                                        horizontalAlignment: Text.AlignLeft
                                                        elide: Text.ElideRight
                                                    }
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 6
                                                        OutlineButton {
                                                            buttonHeight: 28
                                                            text: qsTr("Delete")
                                                            destructive: true
                                                            enabled: !backend.busy
                                                            onClicked: {
                                                                confirmDeleteDialog.deleteKind = "rule"
                                                                confirmDeleteDialog.targetRuleNumber = fwRow.modelData.number
                                                                confirmDeleteDialog.targetLabel = fwRow.modelData.to + " (" + fwRow.modelData.action + ")"
                                                                confirmDeleteDialog.open()
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            Label {
                                                anchors.centerIn: parent
                                                visible: !backend.firewallLocked && !backend.busy && backend.firewallRules.length === 0
                                                text: qsTr("No UFW rules match the filter.")
                                                textFormat: Text.PlainText
                                                color: win.mutedColor
                                            }
                                        }

                                        Label {
                                            anchors.centerIn: parent
                                            visible: backend.firewallLocked
                                            text: qsTr("Click Unlock Firewall above to inspect and manage UFW rules.")
                                            textFormat: Text.PlainText
                                            color: win.mutedColor
                                        }
                                    }
                                }
                            }
                    }
                }
                }

                // Collapsible Live Output Drawer
                Rectangle {
                    visible: backend.logDrawerOpen
                    Layout.fillWidth: true
                    Layout.preferredHeight: 190
                    color: win.panelColor

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: win.borderColor
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Live Network Command Output")
                                textFormat: Text.PlainText
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                horizontalAlignment: Text.AlignLeft
                            }
                            OutlineButton {
                                text: qsTr("Clear")
                                onClicked: backend.clearLiveLog()
                            }
                            OutlineButton {
                                text: qsTr("Close")
                                onClicked: backend.logDrawerOpen = false
                            }
                        }
                        ScrollView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            TextArea {
                                readOnly: true
                                text: backend.liveLogText.length > 0 ? backend.liveLogText : qsTr("Command output will appear here.")
                                textFormat: TextEdit.PlainText
                                font.family: "monospace"
                                font.pixelSize: 11
                                color: theme.foreground
                                background: Rectangle { color: "transparent" }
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
        id: wifiConnectDialog
        objectName: "wifiConnectDialog"
        property string targetSsid: ""
        property bool hiddenMode: false
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 440
        padding: 20
        title: hiddenMode ? qsTr("Connect to Hidden Wi-Fi") : qsTr("Connect to Wi-Fi")
        Material.elevation: 0

        onOpened: {
            wifiSsidInput.text = targetSsid
            wifiPassInput.text = ""
            if (targetSsid.length === 0)
                wifiSsidInput.forceActiveFocus()
            else
                wifiPassInput.forceActiveFocus()
        }

        header: OproDialogHeader { titleText: wifiConnectDialog.title; rightToLeft: win.rightToLeft }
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
            TextField {
                id: wifiSsidInput
                Layout.fillWidth: true
                enabled: wifiConnectDialog.hiddenMode || wifiConnectDialog.targetSsid.length === 0
                placeholderText: qsTr("Network Name (SSID)")
            }
            TextField {
                id: wifiPassInput
                Layout.fillWidth: true
                echoMode: wifiShowPassChk.checked ? TextInput.Normal : TextInput.Password
                placeholderText: qsTr("Password (leave empty for open network)")
            }
            CheckBox {
                id: wifiShowPassChk
                text: qsTr("Show password")
            }
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            OutlineButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Cancel")
                onClicked: wifiConnectDialog.close()
            }
            AccentButton {
                text: qsTr("Connect")
                enabled: wifiSsidInput.text.trim().length > 0
                onClicked: {
                    const s = wifiSsidInput.text.trim()
                    const p = wifiPassInput.text
                    const h = wifiConnectDialog.hiddenMode
                    wifiConnectDialog.close()
                    backend.connectWifi(s, p, h)
                }
            }
        }
    }

    Dialog {
        id: hotspotDialog
        objectName: "hotspotDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 440
        padding: 20
        title: qsTr("Start Wi-Fi Hotspot")
        Material.elevation: 0

        onOpened: {
            if (hsSsidInput.text.length === 0)
                hsSsidInput.text = "Opro-Hotspot"
            hsPassInput.text = ""
            hsSsidInput.forceActiveFocus()
        }

        header: OproDialogHeader { titleText: hotspotDialog.title; rightToLeft: win.rightToLeft }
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
            TextField {
                id: hsSsidInput
                Layout.fillWidth: true
                placeholderText: qsTr("Hotspot SSID")
            }
            TextField {
                id: hsPassInput
                Layout.fillWidth: true
                echoMode: TextInput.Password
                placeholderText: qsTr("WPA2 Passphrase (at least 8 characters)")
            }
        }
        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            OutlineButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Cancel")
                onClicked: hotspotDialog.close()
            }
            AccentButton {
                text: qsTr("Start")
                enabled: hsSsidInput.text.trim().length > 0 && hsPassInput.text.length >= 8
                onClicked: {
                    const s = hsSsidInput.text.trim()
                    const p = hsPassInput.text
                    hotspotDialog.close()
                    backend.startHotspot(s, p)
                }
            }
        }
    }

    Dialog {
        id: confirmPresetDialog
        objectName: "confirmPresetDialog"
        property string presetKey: ""
        property string presetTitle: ""
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 440
        padding: 20
        title: qsTr("Apply Firewall Profile?")
        Material.elevation: 0

        header: OproDialogHeader { titleText: confirmPresetDialog.title; rightToLeft: win.rightToLeft }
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
            text: qsTr("Apply UFW firewall profile '%1' and enable firewall protection?").arg(confirmPresetDialog.presetTitle)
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
                onClicked: confirmPresetDialog.close()
            }
            AccentButton {
                text: qsTr("Apply")
                onClicked: {
                    const k = confirmPresetDialog.presetKey
                    confirmPresetDialog.close()
                    backend.applyFirewallPreset(k)
                }
            }
        }
    }

    Dialog {
        id: confirmDeleteDialog
        objectName: "confirmDeleteDialog"
        property string deleteKind: ""
        property string targetUuid: ""
        property int targetRuleNumber: 0
        property string targetLabel: ""
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 440
        padding: 20
        title: qsTr("Confirm Deletion")
        Material.elevation: 0

        header: OproDialogHeader { titleText: confirmDeleteDialog.title; rightToLeft: win.rightToLeft }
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
            text: confirmDeleteDialog.deleteKind === "rule"
                ? qsTr("Delete UFW firewall rule '%1'?").arg(confirmDeleteDialog.targetLabel)
                : qsTr("Remove saved profile '%1'?").arg(confirmDeleteDialog.targetLabel)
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
                    const kind = confirmDeleteDialog.deleteKind
                    const uuid = confirmDeleteDialog.targetUuid
                    const num = confirmDeleteDialog.targetRuleNumber
                    confirmDeleteDialog.close()
                    if (kind === "wifi")
                        backend.forgetProfile(uuid)
                    else if (kind === "vpn")
                        backend.deleteVpnProfile(uuid)
                    else if (kind === "rule")
                        backend.deleteFirewallRule(num)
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
                    { key: "1 – 5", desc: qsTr("Switch between Overview, Wi-Fi, Interfaces & DNS, VPN, Firewall") },
                    { key: "/ or Ctrl+F", desc: qsTr("Focus search or DNS filter input") },
                    { key: "R", desc: qsTr("Refresh network interfaces, Wi-Fi, VPN, and status") },
                    { key: "L", desc: qsTr("Toggle live output log drawer") },
                    { key: "Esc", desc: qsTr("Close open dialog, log drawer, or unfocus input") },
                    { key: "?", desc: qsTr("Show keyboard shortcuts") },
                    { key: "Q / Ctrl+Q", desc: qsTr("Quit Opro Network") }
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
    Shortcut { sequence: "2"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "wifi" }
    Shortcut { sequence: "3"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "ethernet" }
    Shortcut { sequence: "4"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "vpn" }
    Shortcut { sequence: "5"; enabled: !win.typing && !win.anyModalOpen; onActivated: backend.activeTab = "firewall" }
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
            if (wifiConnectDialog.opened) { wifiConnectDialog.close(); return }
            if (hotspotDialog.opened) { hotspotDialog.close(); return }
            if (confirmPresetDialog.opened) { confirmPresetDialog.close(); return }
            if (confirmDeleteDialog.opened) { confirmDeleteDialog.close(); return }
            if (helpDialog.opened) { helpDialog.close(); return }
            if (backend.logDrawerOpen) { backend.logDrawerOpen = false; return }
            if (win.typing)
                sidebar.forceActiveFocus()
        }
    }
}
