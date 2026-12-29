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
    minimumWidth: 880
    minimumHeight: 580
    visible: true
    title: qsTr("Opro Setup")
    color: theme.background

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

    function fmtGiB(bytes) {
        const gib = Number(bytes) / (1024 * 1024 * 1024)
        if (!isFinite(gib) || gib <= 0)
            return qsTr("Unknown")
        return qsTr("%1 GiB").arg(gib.toFixed(1))
    }

    function modeTitle(mode) {
        if (mode === "omarchy") return qsTr("Opro Omarchy Overlay")
        if (mode === "apps-only") return qsTr("Opro Apps Suite Only")
        return qsTr("Full Opro Desktop")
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

    Shortcut { sequence: "Ctrl+1"; enabled: !backend.busy; onActivated: backend.step = 0 }
    Shortcut { sequence: "Ctrl+2"; enabled: !backend.busy; onActivated: backend.step = 1 }
    Shortcut { sequence: "Ctrl+3"; enabled: !backend.busy; onActivated: backend.step = 2 }
    Shortcut { sequence: "Ctrl+4"; enabled: !backend.busy; onActivated: backend.step = 3 }
    Shortcut { sequence: "Ctrl+5"; enabled: !backend.busy; onActivated: backend.step = 4 }
    Shortcut { sequence: "Alt+Left"; enabled: !backend.busy && backend.step > 0; onActivated: backend.prevStep() }
    Shortcut { sequence: "Alt+Right"; enabled: !backend.busy && backend.step < 3; onActivated: backend.nextStep() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Left frosted stepper rail
        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: 236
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
                anchors.margins: 20
                spacing: 14

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        width: 40
                        height: 40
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
                            text: qsTr("Opro Setup")
                            color: theme.foreground
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                        }
                        Text {
                            text: qsTr("Version %1").arg(backend.suiteVersion)
                            color: win.mutedColor
                            font.pixelSize: 11
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: win.borderColor
                }

                Repeater {
                    model: [
                        { idx: 0, title: qsTr("Welcome & Check") },
                        { idx: 1, title: qsTr("Install Mode") },
                        { idx: 2, title: qsTr("Layout & Theme") },
                        { idx: 3, title: backend.maintenanceMode ? qsTr("Uninstall") : qsTr("Review & Install") },
                        { idx: 4, title: qsTr("Complete") }
                    ]

                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: backend.step === modelData.idx
                        readonly property bool done: backend.step > modelData.idx
                        Layout.fillWidth: true
                        height: 42
                        radius: 10
                        color: active ? Qt.alpha(theme.accent, 0.16) : (stepMouse.containsMouse && !backend.busy ? Qt.alpha(theme.foreground, 0.05) : "transparent")
                        border.width: active ? 1 : 0
                        border.color: Qt.alpha(theme.accent, 0.42)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            Rectangle {
                                width: 22
                                height: 22
                                radius: 11
                                color: active ? theme.accent : (done ? Qt.alpha(win.okColor, 0.22) : Qt.alpha(theme.foreground, 0.09))

                                Text {
                                    anchors.centerIn: parent
                                    text: done ? "✓" : String(modelData.idx + 1)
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
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: stepMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: backend.busy ? Qt.ArrowCursor : Qt.PointingHandCursor
                            enabled: !backend.busy
                            onClicked: {
                                if (modelData.idx < 3)
                                    backend.maintenanceMode = false
                                backend.step = modelData.idx
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                OproCard {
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
                            ? qsTr("Installed: v%1 (%2)").arg(backend.installedVersion || backend.suiteVersion).arg(backend.installedMode || "auto")
                            : qsTr("Not yet installed")
                        color: backend.installed ? win.okColor : win.mutedColor
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }

                OproOutlineButton {
                    Layout.fillWidth: true
                    visible: backend.installed && !backend.busy
                    destructive: true
                    text: qsTr("Uninstall Opro…")
                    onClicked: backend.enterUninstallFlow()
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
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                Item {
                    width: parent.width
                    implicitHeight: pageStack.implicitHeight + 44

                    ColumnLayout {
                        id: pageStack
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 22
                        spacing: 12

                        // STEP 0 — Welcome & System Check
                        ColumnLayout {
                            visible: backend.step === 0
                            Layout.fillWidth: true
                            spacing: 16

                            Text {
                                text: qsTr("Welcome to Opro")
                                color: theme.foreground
                                font.pixelSize: 26
                                font.weight: Font.Bold
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                            }
                            Text {
                                text: qsTr("Install the frosted-glass desktop shell, 8 flagship themes, and 8 native Qt 6 apps without touching system files. Existing configs are backed up automatically.")
                                color: win.mutedColor
                                font.pixelSize: 13
                                lineHeight: 1.35
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                            }

                            OproCard {
                                cardPadding: 16
                                cardSpacing: 12
                                surfaceColor: win.cardColor
                                borderColor: win.borderColor

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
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

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    OproPillBadge {
                                        labelText: backend.hasOmarchy ? qsTr("Omarchy detected") : qsTr("Standalone Linux")
                                        badgeColor: Qt.alpha(backend.hasOmarchy ? win.okColor : theme.accent, 0.2)
                                        textColor: backend.hasOmarchy ? win.okColor : theme.accent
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
                                    Item { Layout.fillWidth: true }
                                }
                            }

                            OproCard {
                                visible: backend.installed
                                cardPadding: 14
                                cardSpacing: 8
                                surfaceColor: Qt.alpha(win.okColor, 0.08)
                                borderColor: Qt.alpha(win.okColor, 0.35)

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            text: qsTr("Opro v%1 is already installed").arg(backend.installedVersion || backend.suiteVersion)
                                            color: theme.foreground
                                            font.pixelSize: 14
                                            font.weight: Font.DemiBold
                                        }
                                        OproPillBadge {
                                            visible: backend.onlineUpdateAvailable
                                            labelText: qsTr("v%1 available").arg(backend.onlineLatestVersion)
                                            badgeColor: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.22)
                                            textColor: theme.accent
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    Text {
                                        text: qsTr("Update your installation, switch desktop mode, or uninstall cleanly with backup restore.")
                                        color: win.mutedColor
                                        font.pixelSize: 12
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        OproAccentButton {
                                            visible: backend.onlineUpdateAvailable
                                            text: qsTr("Download & Update")
                                            onClicked: backend.startOnlineUpdate()
                                        }
                                        OproOutlineButton {
                                            text: qsTr("Update")
                                            onClicked: backend.enterUpdateFlow()
                                        }
                                        OproOutlineButton {
                                            destructive: true
                                            text: qsTr("Uninstall")
                                            onClicked: backend.enterUninstallFlow()
                                        }
                                        Item { Layout.fillWidth: true }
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
                                    text: qsTr("%1 missing package(s) can be installed automatically").arg(backend.missingPackages.length)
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

                        // STEP 1 — Install Mode
                        ColumnLayout {
                            visible: backend.step === 1
                            Layout.fillWidth: true
                            spacing: 14

                            Text {
                                text: qsTr("Choose Install Mode")
                                color: theme.foreground
                                font.pixelSize: 24
                                font.weight: Font.Bold
                            }
                            Text {
                                text: qsTr("Pick how Opro integrates with your system. You can change modes later without losing your personal configs.")
                                color: win.mutedColor
                                font.pixelSize: 13
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }

                            Repeater {
                                model: [
                                    {
                                        id: "standalone",
                                        title: qsTr("Full Opro Desktop"),
                                        subtitle: qsTr("Standalone Arch + Hyprland + opro-shell host, 23 Quickshell plugins, 8 themes, and 8 native Qt 6 apps. Safely hooks into hyprland.lua."),
                                        target: qsTr("~/.config/opro + ~/.config/hypr/opro.lua")
                                    },
                                    {
                                        id: "omarchy",
                                        title: qsTr("Opro Omarchy Overlay"),
                                        subtitle: qsTr("Installs all 22 plugins, 8 flagship themes, presets, and 8 native apps cleanly on top of an existing Omarchy setup."),
                                        target: qsTr("~/.config/omarchy + ~/.config/hypr/opro.lua")
                                    },
                                    {
                                        id: "apps-only",
                                        title: qsTr("Opro Apps Suite Only"),
                                        subtitle: qsTr("Installs the 8 native Qt 6 apps and Opro themes for KDE, GNOME, XFCE, Sway, or Niri. Leaves your current bar, dock, and window manager untouched."),
                                        target: qsTr("~/.local/bin + ~/.config/opro/themes")
                                    }
                                ]

                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool isArchFamily: backend.distroId === "arch" || backend.distroId === "omarchy"
                                    readonly property bool canUse: isArchFamily || modelData.id === "apps-only"
                                    readonly property bool selected: backend.selectedMode === modelData.id
                                    readonly property bool recommended: backend.recommendedMode === modelData.id
                                    Layout.fillWidth: true
                                    implicitHeight: modeInner.implicitHeight + 28
                                    radius: Math.min(10, theme.radius > 0 ? theme.radius : 10)
                                    opacity: canUse ? 1.0 : 0.48
                                    color: selected ? Qt.alpha(theme.accent, 0.13) : win.cardColor
                                    border.color: selected ? theme.accent : win.borderColor
                                    border.width: selected ? 1.5 : 1

                                    RowLayout {
                                        id: modeInner
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 14

                                        Rectangle {
                                            width: 20
                                            height: 20
                                            radius: 10
                                            color: "transparent"
                                            border.width: 2
                                            border.color: selected ? theme.accent : win.mutedColor
                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: 10
                                                height: 10
                                                radius: 5
                                                visible: selected
                                                color: theme.accent
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 4

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Text {
                                                    text: modelData.title
                                                    color: theme.foreground
                                                    font.pixelSize: 15
                                                    font.weight: Font.DemiBold
                                                }
                                                OproPillBadge {
                                                    visible: recommended
                                                    labelText: qsTr("Recommended")
                                                    badgeColor: Qt.alpha(win.okColor, 0.2)
                                                    textColor: win.okColor
                                                }
                                                Item { Layout.fillWidth: true }
                                            }

                                            Text {
                                                text: modelData.subtitle
                                                color: win.mutedColor
                                                font.pixelSize: 12
                                                lineHeight: 1.3
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                            }

                                            Text {
                                                text: qsTr("Targets: %1").arg(modelData.target)
                                                color: theme.accent
                                                font.pixelSize: 11
                                                font.family: "monospace"
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                            }
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        enabled: parent.canUse
                                        cursorShape: parent.canUse ? Qt.PointingHandCursor : Qt.ForbiddenCursor
                                        onClicked: backend.selectedMode = modelData.id
                                    }
                                }
                            }
                        }

                        // STEP 2 — Layout & Theme
                        ColumnLayout {
                            visible: backend.step === 2
                            Layout.fillWidth: true
                            spacing: 10

                            Text {
                                text: qsTr("Layout & Theme")
                                color: theme.foreground
                                font.pixelSize: 24
                                font.weight: Font.Bold
                            }

                            Text {
                                text: backend.selectedMode === "apps-only"
                                    ? qsTr("Apps-only mode skips desktop layout presets. Choose your starting theme and install options.")
                                    : qsTr("Choose a familiar desktop layout and starting color palette. You can switch anytime in Opro Settings.")
                                color: win.mutedColor
                                font.pixelSize: 13
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }

                            // Preset cards with mini layout previews
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12
                                opacity: backend.selectedMode === "apps-only" ? 0.45 : 1.0
                                enabled: backend.selectedMode !== "apps-only"

                                Repeater {
                                    model: backend.availablePresets
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool selected: backend.selectedPreset === modelData.id
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 110
                                        radius: Math.min(10, theme.radius > 0 ? theme.radius : 10)
                                        color: selected ? Qt.alpha(theme.accent, 0.14) : win.cardColor
                                        border.color: selected ? theme.accent : win.borderColor
                                        border.width: selected ? 1.5 : 1

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 8

                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 46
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
                                columns: 2
                                columnSpacing: 8
                                rowSpacing: 8

                                Repeater {
                                    model: backend.availableThemes
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool selected: backend.selectedTheme === modelData.id
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 46
                                        radius: Math.min(10, theme.radius > 0 ? theme.radius : 10)
                                        color: selected ? Qt.alpha(theme.accent, 0.14) : win.cardColor
                                        border.color: selected ? theme.accent : win.borderColor
                                        border.width: selected ? 1.5 : 1

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 10

                                            Rectangle {
                                                width: 34
                                                height: 24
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
                                cardPadding: 8
                                cardSpacing: 0
                                surfaceColor: win.cardColor
                                borderColor: win.borderColor

                                CheckBox {
                                    visible: backend.packageManager.length > 0
                                    implicitHeight: 34
                                    checked: backend.installDeps
                                    text: backend.missingPackages.length > 0
                                        ? qsTr("Install %1 missing package(s) via %2").arg(backend.missingPackages.length).arg(backend.packageManager)
                                        : qsTr("All required system packages are already installed")
                                    enabled: backend.missingPackages.length > 0
                                    onToggled: backend.installDeps = checked
                                }
                                CheckBox {
                                    implicitHeight: 34
                                    checked: backend.buildApps
                                    text: qsTr("Build & install all 8 native Qt 6 Opro apps")
                                    onToggled: backend.buildApps = checked
                                }
                                CheckBox {
                                    visible: backend.buildApps && backend.selectedMode !== "apps-only"
                                    implicitHeight: 34
                                    checked: backend.launchWelcomeAfter
                                    text: qsTr("Launch the guided Welcome Tour after install")
                                    onToggled: backend.launchWelcomeAfter = checked
                                }
                            }
                        }

                        // STEP 3 — Review & Install / Uninstall
                        ColumnLayout {
                            visible: backend.step === 3
                            Layout.fillWidth: true
                            spacing: 14

                            Text {
                                text: backend.maintenanceMode ? qsTr("Uninstall Opro") : qsTr("Review & Install")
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

                            OproCard {
                                cardPadding: 14
                                cardSpacing: 8
                                surfaceColor: win.cardColor
                                borderColor: win.borderColor

                                Text {
                                    visible: !backend.maintenanceMode
                                    text: qsTr("Mode: %1").arg(win.modeTitle(backend.selectedMode))
                                    color: theme.foreground
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    visible: !backend.maintenanceMode && backend.selectedMode !== "apps-only"
                                    text: qsTr("Desktop Preset: %1").arg(win.presetTitle(backend.selectedPreset))
                                    color: theme.foreground
                                    font.pixelSize: 13
                                }
                                Text {
                                    visible: !backend.maintenanceMode
                                    text: qsTr("Starting Theme: %1").arg(win.themeName(backend.selectedTheme))
                                    color: theme.foreground
                                    font.pixelSize: 13
                                }
                                Text {
                                    visible: !backend.maintenanceMode
                                    text: qsTr("Target Config: %1").arg(backend.configTargetPath)
                                    color: win.mutedColor
                                    font.pixelSize: 12
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                CheckBox {
                                    visible: backend.maintenanceMode
                                    checked: backend.restoreBackupOnUninstall
                                    text: qsTr("Restore original pre-install config backups")
                                    onToggled: backend.restoreBackupOnUninstall = checked
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 1
                                    color: win.borderColor
                                }

                                Text {
                                    text: qsTr("Command preview")
                                    color: win.mutedColor
                                    font.pixelSize: 11
                                }
                                Text {
                                    text: backend.maintenanceMode ? backend.uninstallCommandPreview() : backend.installCommandPreview()
                                    color: theme.accent
                                    font.family: "monospace"
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }

                            OproCard {
                                visible: backend.busy || backend.liveLogText.length > 0
                                cardPadding: 12
                                cardSpacing: 8
                                surfaceColor: win.cardColor
                                borderColor: win.borderColor

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        Layout.fillWidth: true
                                        text: backend.currentStepLabel || qsTr("Ready")
                                        color: theme.foreground
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                    }
                                    Text {
                                        text: Math.round(backend.progress * 100) + "%"
                                        color: win.mutedColor
                                        font.pixelSize: 12
                                    }
                                }

                                ProgressBar {
                                    Layout.fillWidth: true
                                    from: 0
                                    to: 1
                                    value: backend.progress
                                }

                                OproOutlineButton {
                                    text: win.logExpanded ? qsTr("Hide log") : qsTr("Show live log")
                                    onClicked: win.logExpanded = !win.logExpanded
                                }

                                ScrollView {
                                    visible: win.logExpanded
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 150
                                    TextArea {
                                        readOnly: true
                                        wrapMode: TextArea.WrapAnywhere
                                        text: backend.liveLogText
                                        font.family: "monospace"
                                        font.pixelSize: 11
                                        color: theme.foreground
                                        background: Rectangle {
                                            color: Qt.alpha(theme.background, 0.75)
                                            radius: 6
                                            border.width: 1
                                            border.color: win.borderColor
                                        }
                                    }
                                }
                            }
                        }

                        // STEP 4 — Complete
                        ColumnLayout {
                            visible: backend.step === 4
                            Layout.fillWidth: true
                            spacing: 16

                            Rectangle {
                                width: 58
                                height: 58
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
                                text: backend.lastAction === "uninstall"
                                    ? qsTr("Opro has been removed")
                                    : qsTr("Opro is ready!")
                                color: theme.foreground
                                font.pixelSize: 26
                                font.weight: Font.Bold
                            }

                            Text {
                                text: backend.lastAction === "uninstall"
                                    ? qsTr("Your original configuration files have been restored cleanly.")
                                    : qsTr("Enjoy your new frosted-glass desktop. You can customize presets, themes, and apps anytime in Opro Settings.")
                                color: win.mutedColor
                                font.pixelSize: 13
                                lineHeight: 1.35
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }

                            Rectangle {
                                visible: backend.lastAction !== "uninstall" && backend.selectedMode === "standalone" && backend.session !== "hyprland"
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
                                    text: qsTr("Log out and choose Hyprland at your login screen, or run 'opro greeter enable --force' to switch to Opro's frosted login screen.")
                                    color: theme.foreground
                                    font.pixelSize: 12
                                    lineHeight: 1.35
                                    wrapMode: Text.WordWrap
                                }
                            }

                            RowLayout {
                                spacing: 10
                                OproAccentButton {
                                    visible: backend.lastAction !== "uninstall"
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
                    anchors.leftMargin: 24
                    anchors.rightMargin: 24
                    spacing: 12

                    OproOutlineButton {
                        visible: backend.step > 0 && backend.step < 4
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

                    OproAccentButton {
                        visible: backend.step < 3
                        text: qsTr("Continue")
                        onClicked: backend.nextStep()
                    }

                    OproAccentButton {
                        visible: backend.step === 3 && !backend.maintenanceMode
                        enabled: !backend.busy
                        text: backend.busy ? qsTr("Installing…") : qsTr("Install Opro")
                        onClicked: {
                            win.logExpanded = true
                            backend.startInstall()
                        }
                    }

                    OproOutlineButton {
                        visible: backend.step === 3 && backend.maintenanceMode
                        enabled: !backend.busy
                        destructive: true
                        text: backend.busy ? qsTr("Removing…") : qsTr("Confirm Uninstall")
                        onClicked: {
                            win.logExpanded = true
                            backend.startUninstall()
                        }
                    }
                }
            }
        }
    }
}
