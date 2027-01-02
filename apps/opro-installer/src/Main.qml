import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import OproUi 1.0

ApplicationWindow {
    id: win
    objectName: "mainWindow"
    width: 980
    height: 670
    minimumWidth: 640
    minimumHeight: 420
    visible: true
    title: backend.aiInstallMode ? qsTr("Opro AI Installer") : (backend.systemUpdateMode ? qsTr("Opro Updater") : qsTr("Opro Setup"))
    color: theme.background
    LayoutMirroring.enabled: translator.language === "ar"
    LayoutMirroring.childrenInherit: true

    readonly property bool compact: width < 820

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property color panelColor: Qt.tint(theme.background, Qt.alpha(theme.foreground, theme.light ? 0.04 : 0.05))
    readonly property color cardColor: Qt.tint(theme.background, Qt.alpha(theme.foreground, theme.light ? 0.05 : 0.075))
    readonly property color borderColor: Qt.alpha(theme.foreground, 0.14)
    readonly property color mutedColor: Qt.alpha(theme.foreground, 0.62)
    readonly property color okColor: theme.colors.green ? theme.colors.green : "#2ee6a6"
    readonly property color warnColor: theme.colors.yellow ? theme.colors.yellow : "#e0af68"
    readonly property color dangerColor: theme.colors.red ? theme.colors.red : "#f7768e"

    property bool logExpanded: false
    property bool autoScrollLog: true
    property bool copiedNotice: false

    function scrollLogToBottom() {
        if (!logFlick)
            return
        logFlick.contentY = Math.max(0, logFlick.contentHeight - logFlick.height)
    }

    function fmtGiB(bytes) {
        const gib = Number(bytes) / (1024 * 1024 * 1024)
        if (!isFinite(gib) || gib <= 0)
            return qsTr("Unknown")
        return qsTr("%1 GiB").arg(gib.toFixed(1))
    }

    function fmtElapsed(sec) {
        const s = Math.max(0, Math.floor(Number(sec) || 0))
        const m = Math.floor(s / 60)
        const r = s % 60
        return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
    }

    function presetTitle(id) {
        if (id === "macos") return qsTr("macOS")
        if (id === "windows") return qsTr("Windows 11")
        return qsTr("Hybrid")
    }

    function themeName(id) {
        for (let i = 0; i < backend.availableThemes.length; ++i) {
            if (backend.availableThemes[i].id === id)
                return backend.availableThemes[i].name
        }
        return id
    }

    Connections {
        target: backend
        function onOperationChanged() {
            if (backend.operationFinished && !backend.operationSuccess && backend.liveLogText.length > 0)
                win.logExpanded = true
        }
    }

    Timer {
        id: copiedResetTimer
        interval: 2200
        onTriggered: win.copiedNotice = false
    }

    readonly property bool canStepBack: !backend.busy && backend.step > 0 && backend.step < 3
        && !(backend.step === 2 && (backend.isUpdateFlow || backend.aiInstallMode))
    readonly property bool canStepForward: !backend.busy
        && ((backend.step === 0 && !backend.installed) || backend.step === 1)

    Shortcut { sequence: "Ctrl+1"; enabled: !backend.busy; onActivated: backend.step = 0 }
    Shortcut { sequence: "Ctrl+2"; enabled: !backend.busy; onActivated: backend.step = 1 }
    Shortcut { sequence: "Ctrl+3"; enabled: !backend.busy; onActivated: backend.step = 2 }
    Shortcut { sequence: "Ctrl+4"; enabled: !backend.busy; onActivated: backend.step = 3 }
    Shortcut {
        sequence: "Alt+Left"
        enabled: win.LayoutMirroring.enabled ? win.canStepForward : win.canStepBack
        onActivated: {
            if (win.LayoutMirroring.enabled)
                backend.nextStep()
            else
                backend.prevStep()
        }
    }
    Shortcut {
        sequence: "Alt+Right"
        enabled: win.LayoutMirroring.enabled ? win.canStepBack : win.canStepForward
        onActivated: {
            if (win.LayoutMirroring.enabled)
                backend.prevStep()
            else
                backend.nextStep()
        }
    }
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Left frosted stepper rail
        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: win.compact ? 148 : Math.min(236, Math.max(168, win.width * 0.24))
            color: win.panelColor

            Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 1
                color: win.borderColor
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: win.compact ? 8 : 20
                spacing: 14

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        Layout.preferredWidth: 40
                        Layout.preferredHeight: 40
                        radius: 11
                        color: Qt.alpha(theme.accent, 0.16)
                        border.width: 1
                        border.color: Qt.alpha(theme.accent, 0.45)

                        Image {
                            anchors.centerIn: parent
                            width: 28
                            height: 28
                            source: "qrc:/opro-installer.svg"
                            sourceSize: Qt.size(56, 56)
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            text: backend.aiInstallMode ? qsTr("Opro AI Installer") : (backend.systemUpdateMode ? qsTr("Opro Updater") : qsTr("Opro Setup"))
                            color: theme.foreground
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Version %1").arg(backend.suiteVersion)
                            color: win.mutedColor
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: win.borderColor
                }

                ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: availableWidth
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                    ColumnLayout {
                        width: parent.width
                        spacing: 8

                        Repeater {
                            model: backend.aiInstallMode
                                ? [
                                    { idx: 2, num: 1, title: qsTr("Install") },
                                    { idx: 3, num: 2, title: qsTr("Complete") }
                                  ]
                                : (backend.maintenanceMode
                                ? [
                                    { idx: 2, num: 1, title: qsTr("Uninstall") },
                                    { idx: 3, num: 2, title: qsTr("Complete") }
                                  ]
                                : (backend.isUpdateFlow
                                    ? [
                                        { idx: 0, num: 1, title: qsTr("Update Check") },
                                        { idx: 2, num: 2, title: qsTr("Update") },
                                        { idx: 3, num: 3, title: qsTr("Complete") }
                                      ]
                                    : [
                                        { idx: 0, num: 1, title: qsTr("Welcome & Check") },
                                        { idx: 1, num: 2, title: qsTr("Layout & Theme") },
                                        { idx: 2, num: 3, title: qsTr("Install") },
                                        { idx: 3, num: 4, title: qsTr("Complete") }
                                      ]))

                            delegate: Rectangle {
                                required property var modelData
                                objectName: "installerStepItem_" + modelData.idx
                                readonly property bool active: backend.step === modelData.idx
                                readonly property bool done: backend.step > modelData.idx
                                Layout.fillWidth: true
                                Layout.preferredHeight: 42
                                radius: 10
                                activeFocusOnTab: !backend.busy
                                color: active ? Qt.alpha(theme.accent, 0.16) : (stepMouse.containsMouse && !backend.busy ? Qt.alpha(theme.foreground, 0.05) : "transparent")
                                border.width: (active || activeFocus) ? 1.5 : 0
                                border.color: Qt.alpha(theme.accent, activeFocus ? 0.9 : 0.42)

                                Accessible.role: Accessible.PageTab
                                Accessible.name: modelData.title
                                Accessible.selectable: true
                                Accessible.selected: active
                                Accessible.focusable: !backend.busy

                                function activateStep() {
                                    if (backend.busy)
                                        return
                                    if (modelData.idx < 2)
                                        backend.maintenanceMode = false
                                    backend.step = modelData.idx
                                }

                                Keys.onReturnPressed: function(event) { event.accepted = true; activateStep() }
                                Keys.onEnterPressed: function(event) { event.accepted = true; activateStep() }
                                Keys.onSpacePressed: function(event) { event.accepted = true; activateStep() }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 22
                                        Layout.preferredHeight: 22
                                        radius: 11
                                        color: active ? theme.accent : (done ? Qt.alpha(win.okColor, 0.22) : Qt.alpha(theme.foreground, 0.09))

                                        Text {
                                            anchors.centerIn: parent
                                            text: done ? "✓" : String(modelData.num)
                                            color: active ? theme.accentForeground : (done ? win.okColor : win.mutedColor)
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.title
                                        color: active ? theme.foreground : (done ? theme.foreground : win.mutedColor)
                                        font.pixelSize: 13
                                        font.weight: active ? Font.DemiBold : Font.Normal
                                        fontSizeMode: Text.HorizontalFit
                                        minimumPixelSize: 9
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: stepMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: backend.busy ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    enabled: !backend.busy
                                    onClicked: parent.activateStep()
                                }
                            }
                        }
                    }
                }

                OproCard {
                    visible: win.height >= 480
                    cardPadding: 10
                    cardSpacing: 4
                    surfaceColor: Qt.alpha(theme.foreground, 0.03)
                    borderColor: win.borderColor

                    Text {
                        text: backend.distroPretty
                        color: theme.foreground
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                    Text {
                        text: qsTr("Session: %1").arg(backend.session.toUpperCase())
                        color: win.mutedColor
                        font.pixelSize: 11
                    }
                    Text {
                        text: backend.installed
                            ? qsTr("Installed: v%1").arg(backend.installedVersion || backend.suiteVersion)
                            : qsTr("Not yet installed")
                        color: backend.installed ? win.okColor : win.mutedColor
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
            }
        }

        // Main content area
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: availableWidth
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                Item {
                    width: parent.width
                    implicitHeight: pageStack.implicitHeight + 44

                    ColumnLayout {
                        id: pageStack
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: win.compact ? 12 : 24
                        spacing: 14

                        // STEP 0 — Fresh Install Welcome OR Installed Update Check
                        ColumnLayout {
                            visible: backend.step === 0
                            Layout.fillWidth: true
                            spacing: 14

                            // Fresh-install header
                            ColumnLayout {
                                visible: !backend.installed
                                Layout.fillWidth: true
                                spacing: 6
                                Text {
                                    text: qsTr("Welcome to Opro")
                                    color: theme.foreground
                                    font.pixelSize: 26
                                    font.weight: Font.Bold
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    text: qsTr("Opro automatically detects your system and configures everything cleanly without touching OS files. Existing configs are backed up automatically.")
                                    color: win.mutedColor
                                    font.pixelSize: 13
                                    lineHeight: 1.35
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                }
                            }

                            // Installed-update hero header & version card
                            ColumnLayout {
                                visible: backend.installed
                                Layout.fillWidth: true
                                spacing: 12

                                Text {
                                    text: backend.hasUpdateAvailable ? qsTr("Update Opro") : qsTr("Opro is up to date")
                                    color: theme.foreground
                                    font.pixelSize: 26
                                    font.weight: Font.Bold
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    text: qsTr("Your layout preset, active theme, dock pins, and settings are preserved automatically.")
                                    color: win.mutedColor
                                    font.pixelSize: 13
                                    lineHeight: 1.35
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                }

                                OproCard {
                                    cardPadding: 16
                                    cardSpacing: 8
                                    surfaceColor: Qt.alpha(backend.hasUpdateAvailable ? theme.accent : win.okColor, 0.09)
                                    borderColor: Qt.alpha(backend.hasUpdateAvailable ? theme.accent : win.okColor, 0.36)

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 10
                                        Text {
                                            text: backend.hasUpdateAvailable
                                                ? qsTr("v%1 → v%2").arg(backend.installedVersion || backend.suiteVersion).arg(backend.updateTargetVersion)
                                                : qsTr("v%1").arg(backend.installedVersion || backend.suiteVersion)
                                            color: theme.foreground
                                            font.pixelSize: 20
                                            font.weight: Font.Bold
                                        }
                                        OproPillBadge {
                                            labelText: backend.checkingOnlineUpdate
                                                ? qsTr("Checking…")
                                                : (backend.hasUpdateAvailable ? qsTr("Update ready") : qsTr("Up to date"))
                                            badgeColor: Qt.alpha(backend.hasUpdateAvailable ? theme.accent : win.okColor, 0.22)
                                            textColor: backend.hasUpdateAvailable ? theme.accent : win.okColor
                                        }
                                    }

                                    Text {
                                        text: backend.hasUpdateAvailable
                                            ? qsTr("Click below to download and apply the latest Opro components in one step.")
                                            : qsTr("You already have the latest installed release. You can still check again or refresh your installation.")
                                        color: win.mutedColor
                                        font.pixelSize: 12
                                        lineHeight: 1.35
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }
                            }

                            OproCard {
                                cardPadding: 16
                                cardSpacing: 12
                                surfaceColor: win.cardColor
                                borderColor: win.borderColor

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: win.compact ? 1 : 2
                                    columnSpacing: 20
                                    rowSpacing: 12

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Operating System"); color: win.mutedColor; font.pixelSize: 11 }
                                        Text { text: backend.distroPretty; color: theme.foreground; font.pixelSize: 14; font.weight: Font.DemiBold; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Package Manager"); color: win.mutedColor; font.pixelSize: 11 }
                                        Text { text: backend.packageManager ? backend.packageManager : qsTr("Manual"); color: theme.foreground; font.pixelSize: 14; font.weight: Font.DemiBold }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Desktop / Session"); color: win.mutedColor; font.pixelSize: 11 }
                                        Text { text: backend.session.toUpperCase(); color: theme.foreground; font.pixelSize: 14; font.weight: Font.DemiBold }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Available Disk Space"); color: win.mutedColor; font.pixelSize: 11 }
                                        Text { text: win.fmtGiB(backend.freeSpaceBytes); color: theme.foreground; font.pixelSize: 14; font.weight: Font.DemiBold }
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    OproPillBadge {
                                        labelText: qsTr("Auto-detected")
                                        badgeColor: Qt.alpha(theme.accent, 0.2)
                                        textColor: theme.accent
                                    }
                                    OproPillBadge {
                                        labelText: backend.hasHyprland ? qsTr("Hyprland ready") : qsTr("No Hyprland")
                                        badgeColor: Qt.alpha(backend.hasHyprland ? win.okColor : win.warnColor, 0.2)
                                        textColor: backend.hasHyprland ? win.okColor : win.warnColor
                                    }
                                    OproPillBadge {
                                        labelText: backend.hasQuickshell ? qsTr("Quickshell ready") : qsTr("Quickshell missing")
                                        badgeColor: Qt.alpha(backend.hasQuickshell ? win.okColor : win.warnColor, 0.2)
                                        textColor: backend.hasQuickshell ? win.okColor : win.warnColor
                                    }
                                }
                            }

                            // Auto-detected setup summary card (fresh installs only)
                            OproCard {
                                visible: !backend.installed
                                cardPadding: 14
                                cardSpacing: 6
                                surfaceColor: Qt.alpha(theme.accent, 0.08)
                                borderColor: Qt.alpha(theme.accent, 0.34)

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        text: backend.setupTitle
                                        color: theme.foreground
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                    }
                                    OproPillBadge {
                                        labelText: qsTr("Automatic")
                                        badgeColor: Qt.alpha(theme.accent, 0.22)
                                        textColor: theme.accent
                                    }
                                }
                                Text {
                                    text: backend.setupSummary
                                    color: win.mutedColor
                                    font.pixelSize: 12
                                    lineHeight: 1.35
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }

                            OproCard {
                                visible: !backend.busy && backend.step === 0
                                cardPadding: 12
                                cardSpacing: 8
                                surfaceColor: win.cardColor
                                borderColor: win.borderColor

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Text {
                                        text: qsTr("Language")
                                        color: win.mutedColor
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Repeater {
                                            model: backend.availableLanguages
                                            delegate: Rectangle {
                                                required property var modelData
                                                objectName: "installerLangChip_" + modelData.id
                                                readonly property bool active: backend.selectedLanguage === modelData.id
                                                height: 26
                                                width: langLbl.implicitWidth + 18
                                                radius: 13
                                                activeFocusOnTab: true
                                                color: active ? Qt.alpha(theme.accent, 0.22) : Qt.alpha(theme.foreground, 0.06)
                                                border.width: (active || activeFocus) ? 1.5 : 1
                                                border.color: (active || activeFocus) ? theme.accent : win.borderColor

                                                Accessible.role: Accessible.RadioButton
                                                Accessible.name: modelData.label
                                                Accessible.checkable: true
                                                Accessible.checked: active
                                                Accessible.focusable: true

                                                Keys.onReturnPressed: function(event) { event.accepted = true; backend.setSelectedLanguage(modelData.id) }
                                                Keys.onEnterPressed: function(event) { event.accepted = true; backend.setSelectedLanguage(modelData.id) }
                                                Keys.onSpacePressed: function(event) { event.accepted = true; backend.setSelectedLanguage(modelData.id) }

                                                Text {
                                                    id: langLbl
                                                    anchors.centerIn: parent
                                                    text: modelData.label
                                                    color: active ? theme.accent : theme.foreground
                                                    font.pixelSize: 11
                                                    font.weight: active ? Font.DemiBold : Font.Normal
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: backend.setSelectedLanguage(modelData.id)
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            OproCard {
                                visible: backend.missingPackages.length > 0
                                cardPadding: 12
                                cardSpacing: 4
                                surfaceColor: Qt.alpha(win.warnColor, 0.09)
                                borderColor: Qt.alpha(win.warnColor, 0.38)

                                Text {
                                    text: qsTr("%1 missing package(s) will be installed automatically").arg(backend.missingPackages.length)
                                    color: theme.foreground
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    text: backend.missingPackages.join(", ")
                                    color: win.mutedColor
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        // STEP 1 — Layout & Theme
                        ColumnLayout {
                            visible: backend.step === 1
                            Layout.fillWidth: true
                            spacing: 12

                            Text {
                                text: qsTr("Layout & Theme")
                                color: theme.foreground
                                font.pixelSize: 24
                                font.weight: Font.Bold
                            }

                            Text {
                                text: backend.selectedMode === "apps-only"
                                    ? qsTr("Choose your starting theme. Your current bar and window manager stay untouched.")
                                    : qsTr("Choose a familiar desktop layout and starting color palette. You can switch anytime in Opro Settings.")
                                color: win.mutedColor
                                font.pixelSize: 13
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }

                            // Preset cards with mini layout previews
                            GridLayout {
                                visible: backend.selectedMode !== "apps-only"
                                Layout.fillWidth: true
                                columns: win.compact ? 1 : 3
                                columnSpacing: 12
                                rowSpacing: 10

                                Repeater {
                                    model: backend.availablePresets
                                    delegate: Rectangle {
                                        required property var modelData
                                        objectName: "installerPresetCard_" + modelData.id
                                        readonly property bool selected: backend.selectedPreset === modelData.id
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 114
                                        radius: Math.min(10, theme.radius > 0 ? theme.radius : 10)
                                        activeFocusOnTab: true
                                        color: selected ? Qt.alpha(theme.accent, 0.14) : win.cardColor
                                        border.color: (selected || activeFocus) ? theme.accent : win.borderColor
                                        border.width: (selected || activeFocus) ? 2 : 1

                                        Accessible.role: Accessible.RadioButton
                                        Accessible.name: modelData.title
                                        Accessible.description: modelData.subtitle
                                        Accessible.checkable: true
                                        Accessible.checked: selected
                                        Accessible.focusable: true

                                        Keys.onReturnPressed: function(event) { event.accepted = true; backend.selectedPreset = modelData.id }
                                        Keys.onEnterPressed: function(event) { event.accepted = true; backend.selectedPreset = modelData.id }
                                        Keys.onSpacePressed: function(event) { event.accepted = true; backend.selectedPreset = modelData.id }

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 8

                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 48
                                                radius: 6
                                                color: Qt.alpha(theme.background, 0.85)
                                                border.width: 1
                                                border.color: win.borderColor

                                                Rectangle {
                                                    visible: modelData.layout !== "windows"
                                                    anchors.top: parent.top
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.margins: modelData.layout === "hybrid" ? 4 : 0
                                                    height: 8
                                                    radius: modelData.layout === "hybrid" ? 4 : 0
                                                    color: Qt.alpha(theme.accent, 0.65)
                                                }
                                                Rectangle {
                                                    anchors.bottom: parent.bottom
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    anchors.bottomMargin: modelData.layout === "windows" ? 0 : 4
                                                    width: modelData.layout === "windows" ? parent.width : parent.width * 0.48
                                                    height: modelData.layout === "windows" ? 11 : 9
                                                    radius: modelData.layout === "windows" ? 0 : 4
                                                    color: modelData.layout === "windows" ? Qt.alpha(theme.accent, 0.65) : Qt.alpha(theme.foreground, 0.35)
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    text: modelData.title
                                                    color: theme.foreground
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                }
                                                Text {
                                                    text: modelData.subtitle
                                                    color: win.mutedColor
                                                    font.pixelSize: 10
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: backend.selectedPreset = modelData.id
                                        }
                                    }
                                }
                            }

                            // 8 Flagship themes 2-column grid
                            GridLayout {
                                Layout.fillWidth: true
                                columns: win.compact ? 1 : 2
                                columnSpacing: 8
                                rowSpacing: 8

                                Repeater {
                                    model: backend.availableThemes
                                    delegate: Rectangle {
                                        required property var modelData
                                        objectName: "installerThemeCard_" + modelData.id
                                        readonly property bool selected: backend.selectedTheme === modelData.id
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 48
                                        radius: Math.min(10, theme.radius > 0 ? theme.radius : 10)
                                        activeFocusOnTab: true
                                        color: selected ? Qt.alpha(theme.accent, 0.14) : win.cardColor
                                        border.color: (selected || activeFocus) ? theme.accent : win.borderColor
                                        border.width: (selected || activeFocus) ? 2 : 1

                                        Accessible.role: Accessible.RadioButton
                                        Accessible.name: modelData.name
                                        Accessible.description: modelData.mode === "light" ? qsTr("Light") : qsTr("Dark")
                                        Accessible.checkable: true
                                        Accessible.checked: selected
                                        Accessible.focusable: true

                                        Keys.onReturnPressed: function(event) { event.accepted = true; backend.selectedTheme = modelData.id }
                                        Keys.onEnterPressed: function(event) { event.accepted = true; backend.selectedTheme = modelData.id }
                                        Keys.onSpacePressed: function(event) { event.accepted = true; backend.selectedTheme = modelData.id }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 10

                                            Rectangle {
                                                Layout.preferredWidth: 34
                                                Layout.preferredHeight: 24
                                                radius: 6
                                                color: modelData.bg
                                                border.width: 1
                                                border.color: Qt.alpha(theme.foreground, 0.25)

                                                Rectangle {
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: 3
                                                    width: 10
                                                    height: 10
                                                    radius: 5
                                                    color: modelData.accent
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 0
                                                Text {
                                                    text: modelData.name
                                                    color: theme.foreground
                                                    font.pixelSize: 12
                                                    font.weight: Font.DemiBold
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                                Text {
                                                    text: modelData.mode === "light" ? qsTr("Light") : qsTr("Dark")
                                                    color: win.mutedColor
                                                    font.pixelSize: 10
                                                }
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: backend.selectedTheme = modelData.id
                                        }
                                    }
                                }
                            }

                            OproCard {
                                visible: backend.selectedMode !== "apps-only"
                                cardPadding: 8
                                cardSpacing: 0
                                surfaceColor: win.cardColor
                                borderColor: win.borderColor

                                CheckBox {
                                    implicitHeight: 34
                                    checked: backend.launchWelcomeAfter
                                    text: qsTr("Launch the guided Welcome Tour after install")
                                    onToggled: backend.launchWelcomeAfter = checked
                                }
                            }
                        }

                        // STEP 2 — Review & Install / Uninstall with polished progress
                        ColumnLayout {
                            visible: backend.step === 2
                            Layout.fillWidth: true
                            spacing: 14

                            Text {
                                text: backend.aiInstallMode
                                    ? qsTr("Installing %1").arg(backend.aiProviderName)
                                    : (backend.maintenanceMode
                                        ? qsTr("Uninstall Opro")
                                        : (backend.lastAction === "system-update" || backend.systemUpdateMode
                                            ? qsTr("Updating System & Opro")
                                            : ((backend.lastAction === "update" || backend.isUpdateFlow) ? qsTr("Updating Opro") : qsTr("Install Opro"))))
                                color: theme.foreground
                                font.pixelSize: 24
                                font.weight: Font.Bold
                            }

                            OproStatusBanner {
                                framed: true
                                showDismiss: false
                                visible: backend.statusBanner.length > 0
                                messageText: backend.statusBanner
                                isError: backend.statusBannerError
                            }

                            // Clean human-readable summary card (no raw CLI command clutter)
                            OproCard {
                                visible: !backend.busy && !backend.operationFinished
                                cardPadding: 16
                                cardSpacing: 10
                                surfaceColor: win.cardColor
                                borderColor: win.borderColor

                                GridLayout {
                                    visible: !backend.maintenanceMode
                                    Layout.fillWidth: true
                                    columns: win.compact ? 1 : 2
                                    columnSpacing: 20
                                    rowSpacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("System"); color: win.mutedColor; font.pixelSize: 11 }
                                        Text { text: backend.distroPretty; color: theme.foreground; font.pixelSize: 13; font.weight: Font.DemiBold; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Setup"); color: win.mutedColor; font.pixelSize: 11 }
                                        Text { text: backend.setupTitle; color: theme.foreground; font.pixelSize: 13; font.weight: Font.DemiBold; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                                    }
                                    ColumnLayout {
                                        visible: backend.selectedMode !== "apps-only"
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Desktop Preset"); color: win.mutedColor; font.pixelSize: 11 }
                                        Text { text: win.presetTitle(backend.selectedPreset); color: theme.foreground; font.pixelSize: 13; font.weight: Font.DemiBold }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Starting Theme"); color: win.mutedColor; font.pixelSize: 11 }
                                        Text { text: win.themeName(backend.selectedTheme); color: theme.foreground; font.pixelSize: 13; font.weight: Font.DemiBold }
                                    }
                                }

                                Text {
                                    visible: !backend.maintenanceMode
                                    text: qsTr("Config directory: %1").arg(backend.configTargetPath)
                                    color: win.mutedColor
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                CheckBox {
                                    visible: backend.maintenanceMode
                                    checked: backend.restoreBackupOnUninstall
                                    text: qsTr("Restore original pre-install config backups")
                                    onToggled: backend.restoreBackupOnUninstall = checked
                                }
                            }

                            // Polished Live Progress Card
                            OproCard {
                                visible: backend.busy || backend.liveLogText.length > 0 || backend.progressPhases.length > 0
                                cardPadding: 16
                                cardSpacing: 12
                                surfaceColor: win.cardColor
                                borderColor: backend.operationFinished && !backend.operationSuccess
                                    ? Qt.alpha(win.dangerColor, 0.45)
                                    : (backend.busy ? Qt.alpha(theme.accent, 0.40) : win.borderColor)

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    Text {
                                        Layout.fillWidth: true
                                        text: backend.currentStepLabel || qsTr("Ready")
                                        color: theme.foreground
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        visible: backend.busy || backend.elapsedSeconds > 0
                                        text: win.fmtElapsed(backend.elapsedSeconds)
                                        color: win.mutedColor
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                    }
                                    Text {
                                        text: Math.round(backend.progress * 100) + "%"
                                        color: backend.operationFinished && !backend.operationSuccess ? win.dangerColor : theme.accent
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                    }
                                }

                                // Smooth animated rounded progress bar
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 10
                                    radius: 5
                                    color: Qt.alpha(theme.foreground, 0.10)
                                    clip: true

                                    Rectangle {
                                        id: barFill
                                        height: parent.height
                                        radius: 5
                                        width: Math.max(parent.width * Math.max(0, Math.min(1, backend.progress)), backend.busy ? 18 : 0)
                                        color: backend.operationFinished && !backend.operationSuccess ? win.dangerColor : theme.accent

                                        Behavior on width {
                                            NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
                                        }

                                        Rectangle {
                                            visible: backend.busy
                                            width: Math.min(90, barFill.width)
                                            height: parent.height
                                            radius: 5
                                            color: Qt.rgba(1, 1, 1, 0.28)
                                            x: shimmerAnim.running ? shimmerVal : -width
                                            property real shimmerVal: -width
                                            SequentialAnimation on shimmerVal {
                                                id: shimmerAnim
                                                running: backend.busy
                                                loops: Animation.Infinite
                                                NumberAnimation { from: -90; to: Math.max(120, barFill.width); duration: 1200; easing.type: Easing.InOutQuad }
                                                PauseAnimation { duration: 250 }
                                            }
                                        }
                                    }
                                }

                                // Phase checklist
                                ColumnLayout {
                                    visible: backend.progressPhases.length > 0
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: backend.progressPhases
                                        delegate: RowLayout {
                                            required property var modelData
                                            readonly property string st: modelData.state || "pending"
                                            Layout.fillWidth: true
                                            spacing: 10

                                            Rectangle {
                                                Layout.preferredWidth: 18
                                                Layout.preferredHeight: 18
                                                radius: 9
                                                color: st === "done" ? Qt.alpha(win.okColor, 0.20)
                                                     : (st === "active" ? Qt.alpha(theme.accent, 0.22)
                                                     : (st === "error" ? Qt.alpha(win.dangerColor, 0.22)
                                                     : Qt.alpha(theme.foreground, 0.08)))
                                                border.width: st === "active" ? 1 : 0
                                                border.color: theme.accent

                                                Text {
                                                    anchors.centerIn: parent
                                                    text: st === "done" ? "✓" : (st === "error" ? "✕" : (st === "active" ? "•" : ""))
                                                    color: st === "done" ? win.okColor : (st === "error" ? win.dangerColor : theme.accent)
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                }
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.label
                                                color: st === "pending" ? win.mutedColor : theme.foreground
                                                font.pixelSize: 12
                                                font.weight: st === "active" ? Font.DemiBold : Font.Normal
                                            }

                                            Text {
                                                visible: st === "active" && backend.currentSubstep.length > 0
                                                text: backend.currentSubstep
                                                color: win.mutedColor
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                                Layout.maximumWidth: win.compact ? 120 : 320
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    OproOutlineButton {
                                        visible: backend.liveLogText.length > 0
                                        text: win.logExpanded ? qsTr("Hide details") : qsTr("Show details")
                                        onClicked: {
                                            win.logExpanded = !win.logExpanded
                                            if (win.logExpanded && win.autoScrollLog)
                                                Qt.callLater(win.scrollLogToBottom)
                                        }
                                    }
                                    OproOutlineButton {
                                        visible: win.logExpanded && !win.autoScrollLog && backend.liveLogText.length > 0
                                        text: qsTr("Follow output")
                                        onClicked: {
                                            win.autoScrollLog = true
                                            win.scrollLogToBottom()
                                        }
                                    }
                                    OproOutlineButton {
                                        visible: win.logExpanded && backend.liveLogText.length > 0
                                        text: win.copiedNotice ? qsTr("Copied") : qsTr("Copy log")
                                        onClicked: {
                                            backend.copyLogToClipboard()
                                            win.copiedNotice = true
                                            copiedResetTimer.restart()
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }

                                Rectangle {
                                    visible: win.logExpanded
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 155
                                    color: Qt.alpha(theme.background, 0.75)
                                    radius: 6
                                    border.width: 1
                                    border.color: win.borderColor
                                    clip: true

                                    Flickable {
                                        id: logFlick
                                        anchors.fill: parent
                                        anchors.margins: 1
                                        clip: true
                                        boundsBehavior: Flickable.StopAtBounds
                                        contentWidth: width
                                        contentHeight: Math.max(height, logArea.implicitHeight)
                                        ScrollBar.vertical: ScrollBar {
                                            id: logScrollBar
                                            policy: ScrollBar.AsNeeded
                                        }

                                        onMovementEnded: {
                                            win.autoScrollLog = (contentHeight <= height)
                                                || (contentY >= contentHeight - height - 24)
                                        }

                                        onContentHeightChanged: {
                                            if (win.autoScrollLog)
                                                Qt.callLater(win.scrollLogToBottom)
                                        }

                                        WheelHandler {
                                            onWheel: function(event) {
                                                const dy = event.angleDelta.y
                                                if (dy > 0) {
                                                    win.autoScrollLog = false
                                                } else if (dy < 0) {
                                                    Qt.callLater(function() {
                                                        win.autoScrollLog = (logFlick.contentHeight <= logFlick.height)
                                                            || (logFlick.contentY >= logFlick.contentHeight - logFlick.height - 24)
                                                    })
                                                }
                                                event.accepted = false
                                            }
                                        }

                                        TextArea {
                                            id: logArea
                                            width: logFlick.width
                                            readOnly: true
                                            selectByMouse: true
                                            wrapMode: TextArea.WrapAnywhere
                                            leftPadding: 10
                                            rightPadding: 14
                                            topPadding: 8
                                            bottomPadding: 8
                                            font.family: "monospace"
                                            font.pixelSize: 11
                                            color: theme.foreground
                                            background: null
                                            Component.onCompleted: {
                                                if (backend.liveLogText.length > 0) {
                                                    logArea.text = backend.liveLogText
                                                    Qt.callLater(win.scrollLogToBottom)
                                                }
                                            }
                                        }
                                    }

                                    Connections {
                                        target: backend
                                        function onLogCleared() {
                                            logArea.clear()
                                            win.autoScrollLog = true
                                            logFlick.contentY = 0
                                        }
                                        function onLogLineAppended(line) {
                                            logArea.append(line)
                                            if (win.autoScrollLog)
                                                Qt.callLater(win.scrollLogToBottom)
                                        }
                                    }
                                }
                            }
                        }

                        // STEP 3 — Complete
                        ColumnLayout {
                            visible: backend.step === 3
                            Layout.fillWidth: true
                            spacing: 16

                            Rectangle {
                                Layout.preferredWidth: 58
                                Layout.preferredHeight: 58
                                radius: 29
                                color: Qt.alpha(win.okColor, 0.16)
                                border.width: 1
                                border.color: Qt.alpha(win.okColor, 0.45)

                                Text {
                                    anchors.centerIn: parent
                                    text: "✓"
                                    color: win.okColor
                                    font.pixelSize: 28
                                    font.weight: Font.Bold
                                }
                            }

                            Text {
                                text: backend.aiInstallMode
                                    ? qsTr("%1 is ready to use").arg(backend.aiProviderName)
                                    : (backend.lastAction === "uninstall"
                                        ? qsTr("Opro has been removed")
                                        : (backend.lastAction === "system-update"
                                            ? qsTr("System & Opro updated!")
                                            : (backend.lastAction === "update" ? qsTr("Opro updated!") : qsTr("Opro is ready!"))))
                                color: theme.foreground
                                font.pixelSize: 26
                                font.weight: Font.Bold
                            }

                            Text {
                                text: backend.elapsedSeconds > 0
                                    ? qsTr("Completed in %1.").arg(win.fmtElapsed(backend.elapsedSeconds))
                                    : (backend.lastAction === "uninstall"
                                        ? qsTr("Your original configuration files have been restored cleanly.")
                                        : qsTr("Enjoy your new frosted-glass desktop. You can customize presets, themes, and apps anytime in Opro Settings."))
                                color: win.mutedColor
                                font.pixelSize: 13
                                lineHeight: 1.35
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }

                            OproCard {
                                visible: backend.lastAction !== "uninstall" && !backend.aiInstallMode
                                cardPadding: 12
                                cardSpacing: 8
                                surfaceColor: win.cardColor
                                borderColor: win.borderColor

                                Text {
                                    text: qsTr("Applied configuration")
                                    color: win.mutedColor
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: win.compact ? 1 : 3
                                    columnSpacing: 12
                                    rowSpacing: 8

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Language"); color: win.mutedColor; font.pixelSize: 11 }
                                        Text {
                                            text: (backend.appliedLanguage || backend.selectedLanguage).toUpperCase()
                                            color: theme.foreground
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    ColumnLayout {
                                        visible: backend.selectedMode !== "apps-only"
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Layout"); color: win.mutedColor; font.pixelSize: 11 }
                                        Text {
                                            text: backend.appliedPreset || backend.selectedPreset
                                            color: theme.foreground
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Theme"); color: win.mutedColor; font.pixelSize: 11 }
                                        Text {
                                            text: backend.appliedTheme || backend.selectedTheme
                                            color: theme.foreground
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                visible: backend.lastAction !== "uninstall" && !backend.aiInstallMode && backend.selectedMode === "standalone" && backend.session !== "hyprland" && !backend.rebootRequired
                                Layout.fillWidth: true
                                implicitHeight: sessionTipText.implicitHeight + 24
                                radius: 10
                                color: Qt.alpha(theme.accent, 0.12)
                                border.width: 1
                                border.color: Qt.alpha(theme.accent, 0.35)

                                Text {
                                    id: sessionTipText
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    text: qsTr("Log out and choose Opro at your login screen, or run 'opro greeter enable --force' to switch to Opro's frosted login screen.")
                                    color: theme.foreground
                                    font.pixelSize: 12
                                    lineHeight: 1.35
                                    wrapMode: Text.WordWrap
                                }
                            }

                            Rectangle {
                                visible: backend.lastAction !== "uninstall" && backend.rebootRequired
                                Layout.fillWidth: true
                                implicitHeight: rebootRow.implicitHeight + 24
                                radius: 10
                                color: Qt.alpha(backend.lastAction === "install" ? theme.accent : win.warnColor, 0.12)
                                border.width: 1
                                border.color: Qt.alpha(backend.lastAction === "install" ? theme.accent : win.warnColor, 0.42)

                                GridLayout {
                                    id: rebootRow
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    columns: win.compact ? 1 : 2
                                    columnSpacing: 12
                                    rowSpacing: 8

                                    Text {
                                        Layout.fillWidth: true
                                        text: (backend.lastAction === "install" && backend.selectedMode === "standalone" && backend.session !== "hyprland")
                                            ? qsTr("Reboot to start Opro's frosted login screen and Hyprland desktop.")
                                            : qsTr("A system reboot is recommended to finish applying kernel or compositor updates.")
                                        color: theme.foreground
                                        font.pixelSize: 12
                                        wrapMode: Text.WordWrap
                                    }

                                    OproAccentButton {
                                        text: (backend.lastAction === "install" && backend.selectedMode === "standalone" && backend.session !== "hyprland")
                                            ? qsTr("Reboot to Opro")
                                            : qsTr("Reboot Now")
                                        onClicked: backend.rebootSystem()
                                    }
                                }
                            }

                            RowLayout {
                                spacing: 10
                                OproAccentButton {
                                    visible: backend.lastAction !== "uninstall" && !backend.aiInstallMode && !(backend.rebootRequired && backend.lastAction === "install")
                                    text: qsTr("Open Opro Settings")
                                    onClicked: backend.launchSettings()
                                }
                                OproOutlineButton {
                                    visible: backend.lastAction !== "uninstall" && !backend.aiInstallMode && backend.rebootRequired && backend.lastAction === "install"
                                    text: qsTr("Open Opro Settings")
                                    onClicked: backend.launchSettings()
                                }
                                OproOutlineButton {
                                    text: qsTr("Close")
                                    onClicked: Qt.quit()
                                }
                            }
                        }
                    }
                }
            }

            // Bottom footer navigation bar
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 62
                color: win.panelColor

                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: win.borderColor
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: win.compact ? 12 : 24
                    anchors.rightMargin: win.compact ? 12 : 24
                    spacing: win.compact ? 6 : 12

                    OproOutlineButton {
                        visible: backend.step > 0 && backend.step < 3 && !(backend.step === 2 && (backend.isUpdateFlow || backend.aiInstallMode))
                        enabled: !backend.busy
                        text: qsTr("Back")
                        onClicked: backend.prevStep()
                    }

                    Item { Layout.fillWidth: true }

                    OproOutlineButton {
                        visible: backend.busy
                        text: qsTr("Cancel")
                        onClicked: backend.cancelOperation()
                    }

                    OproOutlineButton {
                        visible: backend.step === 0 && backend.isUpdateFlow && !backend.busy
                        enabled: !backend.checkingOnlineUpdate
                        text: backend.checkingOnlineUpdate ? qsTr("Checking…") : qsTr("Check for Updates")
                        onClicked: backend.checkOnlineUpdate()
                    }

                    OproAccentButton {
                        visible: backend.step === 0 && backend.isUpdateFlow && !backend.busy
                        text: backend.hasUpdateAvailable
                            ? qsTr("Update to v%1").arg(backend.updateTargetVersion)
                            : qsTr("Update Opro")
                        onClicked: {
                            win.logExpanded = false
                            backend.startSmartUpdate()
                        }
                    }

                    OproAccentButton {
                        visible: (backend.step === 0 && !backend.installed) || backend.step === 1
                        text: qsTr("Continue")
                        onClicked: backend.nextStep()
                    }

                    OproAccentButton {
                        visible: backend.step === 2 && !backend.maintenanceMode && backend.canRetry
                        text: qsTr("Retry")
                        onClicked: {
                            win.logExpanded = false
                            if (backend.lastAction === "ai-install" || backend.aiInstallMode)
                                backend.startAiInstall()
                            else if (backend.lastAction === "system-update")
                                backend.startSystemUpdate()
                            else if (backend.lastAction === "update")
                                backend.startSmartUpdate()
                            else
                                backend.startInstall()
                        }
                    }

                    OproAccentButton {
                        visible: backend.step === 2 && !backend.maintenanceMode && !backend.canRetry && ((!backend.isUpdateFlow && !backend.aiInstallMode) || backend.busy)
                        enabled: !backend.busy
                        text: backend.busy
                            ? ((backend.lastAction === "update" || backend.lastAction === "system-update") ? qsTr("Updating…") : qsTr("Installing…"))
                            : qsTr("Install Opro")
                        onClicked: {
                            win.logExpanded = false
                            backend.startInstall()
                        }
                    }

                    OproOutlineButton {
                        visible: backend.step === 2 && backend.maintenanceMode
                        enabled: !backend.busy
                        destructive: true
                        text: backend.busy ? qsTr("Removing…") : qsTr("Confirm Uninstall")
                        onClicked: {
                            win.logExpanded = false
                            backend.startUninstall()
                        }
                    }
                }
            }
        }
    }

    // Native frosted-glass Administrator Password modal (never logged or stored)
    Rectangle {
        id: authOverlay
        anchors.fill: parent
        visible: backend.authPromptVisible
        color: Qt.rgba(0, 0, 0, 0.52)
        z: 100

        MouseArea { anchors.fill: parent }

        onVisibleChanged: {
            if (visible) {
                pwInput.text = ""
                pwInput.forceActiveFocus()
            } else {
                pwInput.text = ""
            }
        }

        OproCard {
            width: Math.min(430, parent.width - 64)
            anchors.centerIn: parent
            cardPadding: 22
            cardSpacing: 14
            surfaceColor: win.panelColor
            borderColor: backend.authPromptError ? Qt.alpha(win.dangerColor, 0.55) : Qt.alpha(theme.accent, 0.45)

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 38
                    radius: 10
                    color: Qt.alpha(backend.authPromptError ? win.dangerColor : theme.accent, 0.18)
                    border.width: 1
                    border.color: Qt.alpha(backend.authPromptError ? win.dangerColor : theme.accent, 0.45)

                    Text {
                        anchors.centerIn: parent
                        text: "🔒"
                        font.pixelSize: 16
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: qsTr("Administrator Password")
                        color: theme.foreground
                        font.pixelSize: 16
                        font.weight: Font.Bold
                    }
                    Text {
                        text: backend.authPromptMessage || qsTr("Enter your password to continue updating.")
                        color: backend.authPromptError ? win.dangerColor : win.mutedColor
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
            }

            TextField {
                id: pwInput
                Layout.fillWidth: true
                echoMode: TextInput.Password
                placeholderText: qsTr("Password")
                color: theme.foreground
                onAccepted: {
                    var val = pwInput.text
                    pwInput.text = ""
                    backend.submitAuthPassword(val)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Item { Layout.fillWidth: true }
                OproOutlineButton {
                    text: qsTr("Cancel")
                    onClicked: {
                        pwInput.text = ""
                        backend.cancelAuthPrompt()
                    }
                }
                OproAccentButton {
                    text: qsTr("Authenticate")
                    onClicked: {
                        var val = pwInput.text
                        pwInput.text = ""
                        backend.submitAuthPassword(val)
                    }
                }
            }
        }
    }
}
