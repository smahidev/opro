import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 1080
    height: 740
    minimumWidth: 800
    minimumHeight: 540
    visible: true
    title: qsTr("Opro Settings")
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property color surfaceColor: theme.colors.lighter_background || theme.background
    readonly property color sidebarColor: theme.colors.dark_background || theme.background
    readonly property color mutedText: theme.colors.dark_foreground || theme.foreground
    readonly property color hairlineColor: theme.colors.selection || theme.muted || theme.foreground
    readonly property int cardRadius: Math.max(8, Math.min(14, theme.radius > 0 ? theme.radius : 10))
    readonly property int smallRadius: Math.min(4, theme.radius)

    property int currentSection: 0
    property int welcomeStep: 0
    property string customAccentHex: "#5e9eff"
    property string customThemeMode: theme.light ? "light" : "dark"
    property string customThemeSurface: "glass"
    property bool scheduleEnabled: backend.autoThemeEnabled
    property string scheduleDayTheme: backend.autoDayTheme
    property string scheduleNightTheme: backend.autoNightTheme
    property int scheduleDayHour: backend.autoDayHour
    property int scheduleNightHour: backend.autoNightHour
    readonly property bool typing: helpDialog.opened || resetDialog.opened || welcomeDialog.opened
                                   || shortcutFilter.activeFocus || customAccentField.activeFocus
                                   || dockAppFilter.activeFocus || importPathField.activeFocus

    Connections {
        target: backend
        function onStateChanged() {
            win.scheduleEnabled = backend.autoThemeEnabled
            win.scheduleDayTheme = backend.autoDayTheme
            win.scheduleNightTheme = backend.autoNightTheme
            win.scheduleDayHour = backend.autoDayHour
            win.scheduleNightHour = backend.autoNightHour
        }
    }

    Component.onCompleted: {
        if (typeof startInWelcome !== "undefined" && startInWelcome) {
            welcomeStep = 0
            welcomeDialog.open()
        }
    }

    function appNameForId(desktopId) {
        var list = backend.installedApps
        for (var i = 0; i < list.length; i++) {
            if (list[i].id === desktopId) return list[i].name
        }
        return desktopId
    }

    function languageIndexForCode(code) {
        var list = backend.availableLanguages
        for (var i = 0; i < list.length; i++) {
            if (list[i].code === code) return i
        }
        return 0
    }

    readonly property var navItems: [
        { title: qsTr("Desktop & Presets"), icon: "\u25eb" },
        { title: qsTr("Appearance & Themes"), icon: "\u25d0" },
        { title: qsTr("Effects & Motion"), icon: "\u2728" },
        { title: qsTr("Bar & Dock"), icon: "\u25ac" },
        { title: qsTr("Displays & Audio"), icon: "\u25a2" },
        { title: qsTr("Network & Power"), icon: "\u26a1" },
        { title: qsTr("Input & Shortcuts"), icon: "\u2328" },
        { title: qsTr("System & Reset"), icon: "\u2699" }
    ]

    Shortcut { sequence: "1"; enabled: !win.typing; onActivated: win.currentSection = 0 }
    Shortcut { sequence: "2"; enabled: !win.typing; onActivated: win.currentSection = 1 }
    Shortcut { sequence: "3"; enabled: !win.typing; onActivated: win.currentSection = 2 }
    Shortcut { sequence: "4"; enabled: !win.typing; onActivated: win.currentSection = 3 }
    Shortcut { sequence: "5"; enabled: !win.typing; onActivated: win.currentSection = 4 }
    Shortcut { sequence: "6"; enabled: !win.typing; onActivated: win.currentSection = 5 }
    Shortcut { sequence: "7"; enabled: !win.typing; onActivated: win.currentSection = 6 }
    Shortcut { sequence: "8"; enabled: !win.typing; onActivated: win.currentSection = 7 }
    Shortcut { sequence: "Up"; enabled: !win.typing; onActivated: win.currentSection = Math.max(0, win.currentSection - 1) }
    Shortcut { sequence: "Down"; enabled: !win.typing; onActivated: win.currentSection = Math.min(7, win.currentSection + 1) }
    Shortcut { sequence: "R"; enabled: !win.typing; onActivated: backend.refresh() }
    Shortcut { sequence: "W"; enabled: !win.typing; onActivated: { win.welcomeStep = 0; welcomeDialog.open() } }
    Shortcut { sequence: "Right"; context: Qt.ApplicationShortcut; enabled: welcomeDialog.opened; onActivated: if (win.welcomeStep < 2) win.welcomeStep++ }
    Shortcut { sequence: "Left"; context: Qt.ApplicationShortcut; enabled: welcomeDialog.opened; onActivated: if (win.welcomeStep > 0) win.welcomeStep-- }
    Shortcut { sequence: "?"; enabled: !win.typing; onActivated: helpDialog.open() }
    Shortcut { sequence: "Q"; enabled: !win.typing; onActivated: Qt.quit() }

    component SectionCard: Rectangle {
        id: cardRoot
        default property alias body: cardCol.data
        Layout.fillWidth: true
        implicitHeight: cardCol.implicitHeight + 32
        radius: win.cardRadius
        color: win.surfaceColor
        border.width: 1
        border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, theme.light ? 0.55 : 0.45)

        ColumnLayout {
            id: cardCol
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12
        }
    }

    component ChoiceButton: Button {
        id: choiceBtn
        property bool activeChoice: false
        flat: !activeChoice
        highlighted: activeChoice
        Material.roundedScale: theme.radius
        contentItem: Label {
            text: choiceBtn.text
            color: choiceBtn.activeChoice ? theme.accentForeground : theme.foreground
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: 12
            font.bold: choiceBtn.activeChoice
            elide: Text.ElideRight
        }
        background: Rectangle {
            implicitHeight: 34
            implicitWidth: 84
            radius: win.smallRadius > 0 ? Math.max(6, win.smallRadius) : 6
            color: choiceBtn.activeChoice
                ? theme.accent
                : (choiceBtn.hovered ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08) : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04))
            border.width: choiceBtn.activeChoice ? 0 : 1
            border.color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.14)
        }
    }

    component PrimaryButton: Button {
        id: pBtn
        highlighted: true
        Material.roundedScale: theme.radius
        contentItem: Label {
            text: pBtn.text
            color: theme.accentForeground
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: 13
            font.bold: true
            elide: Text.ElideRight
        }
        background: Rectangle {
            implicitHeight: 36
            implicitWidth: 140
            radius: win.smallRadius > 0 ? Math.max(6, win.smallRadius) : 6
            color: pBtn.down ? Qt.darker(theme.accent, 1.12) : (pBtn.hovered ? Qt.lighter(theme.accent, 1.08) : theme.accent)
        }
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Left Navigation Sidebar
                Rectangle {
                    Layout.preferredWidth: 244
                    Layout.fillHeight: true
                    color: win.sidebarColor

                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 1
                        color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.45)
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Opro Settings")
                                font.pixelSize: 20
                                font.bold: true
                                color: theme.foreground
                            }

                            Rectangle {
                                implicitWidth: presetBadge.implicitWidth + 16
                                implicitHeight: 22
                                radius: 11
                                color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.16)
                                border.width: 1
                                border.color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.40)

                                Label {
                                    id: presetBadge
                                    anchors.centerIn: parent
                                    text: backend.activePreset === "macos"
                                        ? qsTr("macOS Preset")
                                        : (backend.activePreset === "windows" ? qsTr("Windows 11 Preset") : qsTr("Hybrid Preset"))
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: theme.accent
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.10)
                        }

                        ListView {
                            id: sidebarList
                            objectName: "sidebarList"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            model: win.navItems
                            spacing: 4
                            clip: true
                            currentIndex: win.currentSection

                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                objectName: "navItem" + index
                                width: ListView.view.width
                                height: 38
                                radius: win.smallRadius > 0 ? Math.max(6, win.smallRadius) : 6
                                color: win.currentSection === index
                                    ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.18)
                                    : (navMouse.containsMouse ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.06) : "transparent")

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    Label {
                                        text: modelData.icon
                                        font.pixelSize: 14
                                        color: win.currentSection === index ? theme.accent : win.mutedText
                                        Layout.preferredWidth: 18
                                        horizontalAlignment: Text.AlignHCenter
                                    }

                                    Label {
                                        Layout.fillWidth: true
                                        text: modelData.title
                                        font.pixelSize: 13
                                        font.bold: win.currentSection === index
                                        color: win.currentSection === index ? theme.foreground : win.mutedText
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: navMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.currentSection = index
                                }
                            }
                        }

                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Press ? for shortcuts")
                            font.pixelSize: 11
                            color: win.mutedText
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }

                // Right Content Pages
                StackLayout {
                    id: pages
                    objectName: "pages"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: win.currentSection

                    // 0: Desktop & Presets
                    Item {
                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 24
                            contentHeight: col0.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: col0
                                width: parent.width
                                spacing: 18

                                Label { Layout.fillWidth: true; text: qsTr("Desktop & Presets"); font.pixelSize: 24; font.bold: true }
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Switch your entire bar, dock, and shortcut layout in one click — familiar for Windows and macOS users.")
                                    wrapMode: Text.Wrap
                                    color: win.mutedText
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Repeater {
                                        model: [
                                            { id: "hybrid", title: qsTr("Hybrid"), desc: qsTr("Floating Dynamic Island bar, expanding workspace pills, and auto-hide dock.") },
                                            { id: "macos", title: qsTr("macOS"), desc: qsTr("Flush 30px top menu bar with traffic-light dots, Spotlight pill, right clock & dock.") },
                                            { id: "windows", title: qsTr("Windows 11"), desc: qsTr("Centered 44px bottom taskbar with Start menu, Search, open apps & 2-line clock.") }
                                        ]

                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool selected: backend.activePreset === modelData.id
                                            objectName: "presetCard_" + modelData.id
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 164
                                            radius: win.cardRadius
                                            color: selected
                                                ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.14)
                                                : win.surfaceColor
                                            border.width: selected ? 2 : 1
                                            border.color: selected
                                                ? theme.accent
                                                : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.45)

                                            ColumnLayout {
                                                anchors.fill: parent
                                                anchors.margins: 16
                                                spacing: 8

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 50
                                                    radius: 6
                                                    color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)

                                                    // Hybrid: floating top pill bar + center Dynamic Island + auto-hide dock
                                                    Rectangle {
                                                        visible: modelData.id === "hybrid"
                                                        anchors.top: parent.top
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        anchors.margins: 5
                                                        height: 9
                                                        radius: 4.5
                                                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.22)
                                                        Rectangle {
                                                            anchors.centerIn: parent
                                                            width: 34; height: 5; radius: 2.5
                                                            color: theme.accent
                                                        }
                                                    }
                                                    Rectangle {
                                                        visible: modelData.id === "hybrid"
                                                        anchors.bottom: parent.bottom
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        anchors.bottomMargin: 4
                                                        width: 34; height: 5; radius: 2.5
                                                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.42)
                                                    }

                                                    // macOS: flush edge-to-edge top bar with red/yellow/green dots + always-on dock
                                                    Rectangle {
                                                        visible: modelData.id === "macos"
                                                        anchors.top: parent.top
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        height: 8
                                                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.28)
                                                        Row {
                                                            anchors.left: parent.left
                                                            anchors.leftMargin: 5
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            spacing: 2
                                                            Rectangle { width: 4; height: 4; radius: 2; color: "#ff5f57" }
                                                            Rectangle { width: 4; height: 4; radius: 2; color: "#febc2e" }
                                                            Rectangle { width: 4; height: 4; radius: 2; color: "#28c840" }
                                                        }
                                                        Rectangle {
                                                            anchors.right: parent.right
                                                            anchors.rightMargin: 5
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            width: 16; height: 3; radius: 1.5
                                                            color: theme.foreground
                                                            opacity: 0.7
                                                        }
                                                    }
                                                    Rectangle {
                                                        visible: modelData.id === "macos"
                                                        anchors.bottom: parent.bottom
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        anchors.bottomMargin: 4
                                                        width: 62; height: 8; radius: 4
                                                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.55)
                                                    }

                                                    // Windows 11: flush tall bottom taskbar with centered Start + app icons + right clock
                                                    Rectangle {
                                                        visible: modelData.id === "windows"
                                                        anchors.bottom: parent.bottom
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        height: 11
                                                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.28)
                                                        Row {
                                                            anchors.centerIn: parent
                                                            spacing: 3
                                                            Rectangle { width: 6; height: 6; radius: 1.5; color: theme.accent }
                                                            Rectangle { width: 16; height: 5; radius: 2.5; color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.45) }
                                                            Rectangle { width: 5; height: 5; radius: 1.5; color: theme.foreground; opacity: 0.7 }
                                                            Rectangle { width: 5; height: 5; radius: 1.5; color: theme.foreground; opacity: 0.7 }
                                                        }
                                                        Rectangle {
                                                            anchors.right: parent.right
                                                            anchors.rightMargin: 5
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            width: 14; height: 5; radius: 1.5
                                                            color: theme.foreground
                                                            opacity: 0.7
                                                        }
                                                    }
                                                }

                                                Label { Layout.fillWidth: true; text: modelData.title; font.pixelSize: 15; font.bold: true }
                                                Label { Layout.fillWidth: true; text: modelData.desc; font.pixelSize: 11; wrapMode: Text.Wrap; color: win.mutedText }
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: backend.applyPreset(modelData.id)
                                            }
                                        }
                                    }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Default Workspace Behavior"); font.pixelSize: 15; font.bold: true }
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Choose Floating for traditional overlapping windows or Tiling for automatic side-by-side layout.")
                                        wrapMode: Text.Wrap
                                        color: win.mutedText
                                        font.pixelSize: 12
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ChoiceButton { text: qsTr("Floating"); activeChoice: backend.workspaceLayout === "floating"; onClicked: backend.setWorkspaceLayout("floating") }
                                        ChoiceButton { text: qsTr("Tiling"); activeChoice: backend.workspaceLayout === "dwindle"; onClicked: backend.setWorkspaceLayout("dwindle") }
                                        ChoiceButton { text: qsTr("Scrolling"); activeChoice: backend.workspaceLayout === "scrolling"; onClicked: backend.setWorkspaceLayout("scrolling") }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                Item { Layout.fillHeight: true }
                            }
                        }
                    }

                    // 1: Appearance & Themes + Wallpapers
                    Item {
                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 24
                            contentHeight: col1.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: col1
                                width: parent.width
                                spacing: 18

                                Label { Layout.fillWidth: true; text: qsTr("Appearance & Themes"); font.pixelSize: 24; font.bold: true }
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Choose between Frosted Glass and Minimal Opro aesthetics in Dark or Light mode.")
                                    wrapMode: Text.Wrap
                                    color: win.mutedText
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Custom Accent & Theme Studio"); font.pixelSize: 15; font.bold: true }
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Pick any accent color and surface style to generate a live custom theme overlay.")
                                        wrapMode: Text.Wrap
                                        color: win.mutedText
                                        font.pixelSize: 12
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Repeater {
                                            model: ["#5e9eff", "#8b85ff", "#34d399", "#fb7185", "#f59e0b", "#22d3ee", "#f97316", "#94a3b8"]

                                            delegate: Rectangle {
                                                required property string modelData
                                                readonly property bool chosen: win.customAccentHex.toLowerCase() === modelData.toLowerCase()
                                                Layout.preferredWidth: 28
                                                Layout.preferredHeight: 28
                                                radius: 14
                                                color: modelData
                                                border.width: chosen ? 2 : 1
                                                border.color: chosen ? theme.foreground : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.25)

                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        win.customAccentHex = modelData
                                                        customAccentField.text = modelData
                                                    }
                                                }
                                            }
                                        }

                                        Item { Layout.fillWidth: true }

                                        Rectangle {
                                            Layout.preferredWidth: 24
                                            Layout.preferredHeight: 24
                                            radius: 12
                                            color: /^#[0-9a-fA-F]{6}$/.test(win.customAccentHex.trim()) ? win.customAccentHex.trim() : theme.accent
                                            border.width: 1
                                            border.color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.35)
                                        }

                                        TextField {
                                            id: customAccentField
                                            objectName: "customAccentField"
                                            Layout.preferredWidth: 112
                                            text: win.customAccentHex
                                            placeholderText: "#5e9eff"
                                            Material.roundedScale: theme.radius
                                            onTextEdited: win.customAccentHex = text.trim()
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 64; text: qsTr("Mode"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Dark"); activeChoice: win.customThemeMode === "dark"; onClicked: win.customThemeMode = "dark" }
                                        ChoiceButton { text: qsTr("Light"); activeChoice: win.customThemeMode === "light"; onClicked: win.customThemeMode = "light" }
                                        Item { Layout.preferredWidth: 12 }
                                        Label { Layout.preferredWidth: 64; text: qsTr("Surface"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Frosted Glass"); activeChoice: win.customThemeSurface === "glass"; onClicked: win.customThemeSurface = "glass" }
                                        ChoiceButton { text: qsTr("Minimal Matte"); activeChoice: win.customThemeSurface === "minimal"; onClicked: win.customThemeSurface = "minimal" }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        PrimaryButton {
                                            text: qsTr("Create & Apply Custom Theme")
                                            onClicked: backend.createAndApplyCustomTheme(win.customAccentHex, win.customThemeMode, win.customThemeSurface)
                                        }
                                        ChoiceButton {
                                            text: qsTr("Match Wallpaper Accent")
                                            onClicked: {
                                                var hex = backend.extractAccentFromWallpaper("", win.customThemeMode)
                                                if (hex && hex.length > 0) {
                                                    win.customAccentHex = hex
                                                    customAccentField.text = hex
                                                }
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 3
                                    columnSpacing: 12
                                    rowSpacing: 12

                                    Repeater {
                                        model: backend.availableThemes

                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool selected: backend.activeTheme === modelData.slug
                                            objectName: "themeCard_" + modelData.slug
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 82
                                            radius: win.cardRadius
                                            color: modelData.background
                                            border.width: selected ? 2 : 1
                                            border.color: selected ? modelData.accent : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.22)

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 10

                                                Rectangle { Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14; color: modelData.accent }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label { Layout.fillWidth: true; text: modelData.name; color: modelData.foreground; font.pixelSize: 13; font.bold: true; elide: Text.ElideRight }
                                                    Label { Layout.fillWidth: true; text: modelData.mode === "light" ? qsTr("Light") : qsTr("Dark"); color: modelData.foreground; opacity: 0.72; font.pixelSize: 11 }
                                                }
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: backend.setTheme(modelData.slug)
                                            }
                                        }
                                    }
                                }

                                SectionCard {
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Label { Layout.fillWidth: true; text: qsTr("Wallpapers"); font.pixelSize: 15; font.bold: true }
                                        ChoiceButton { text: qsTr("Next Wallpaper"); onClicked: backend.nextWallpaper() }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10
                                        visible: backend.availableWallpapers.length > 0

                                        Repeater {
                                            model: backend.availableWallpapers.slice(0, 4)

                                            delegate: Rectangle {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 92
                                                radius: 8
                                                clip: true
                                                color: win.sidebarColor
                                                border.width: 1
                                                border.color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.22)

                                                Image {
                                                    anchors.fill: parent
                                                    source: "file://" + modelData.path
                                                    fillMode: Image.PreserveAspectCrop
                                                    asynchronous: true
                                                    sourceSize.width: 320
                                                    sourceSize.height: 180
                                                }

                                                Rectangle {
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    height: 24
                                                    color: Qt.rgba(0, 0, 0, 0.55)
                                                    Label {
                                                        anchors.centerIn: parent
                                                        text: modelData.name
                                                        color: "#ffffff"
                                                        font.pixelSize: 11
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: backend.setWallpaper(modelData.path)
                                                }
                                            }
                                        }
                                    }

                                    Label {
                                        Layout.fillWidth: true
                                        visible: backend.availableWallpapers.length === 0
                                        text: qsTr("No wallpapers found in the active theme folder.")
                                        color: win.mutedText
                                        font.pixelSize: 12
                                    }
                                }

                                SectionCard {
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 140; text: qsTr("Text Size (%1 px)").arg(backend.textSize); color: win.mutedText }
                                        Slider {
                                            Layout.fillWidth: true
                                            from: 9
                                            to: 20
                                            stepSize: 1
                                            value: backend.textSize
                                            onMoved: backend.setTextSize(Math.round(value))
                                        }
                                    }
                                }

                                SectionCard {
                                    RowLayout {
                                        Layout.fillWidth: true
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label { text: qsTr("Auto Day / Night Theme"); font.pixelSize: 15; font.bold: true }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Automatically switch between Light and Dark themes on a 15-minute user timer.")
                                                wrapMode: Text.Wrap
                                                color: win.mutedText
                                                font.pixelSize: 12
                                            }
                                        }
                                        Switch {
                                            checked: win.scheduleEnabled
                                            onToggled: win.scheduleEnabled = checked
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 92; text: qsTr("Day Theme"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Opro Glass Light"); activeChoice: win.scheduleDayTheme === "opro-glass-light"; onClicked: win.scheduleDayTheme = "opro-glass-light" }
                                        ChoiceButton { text: qsTr("Opro Minimal Light"); activeChoice: win.scheduleDayTheme === "opro-minimal-light"; onClicked: win.scheduleDayTheme = "opro-minimal-light" }
                                        Item { Layout.preferredWidth: 8 }
                                        Label { text: qsTr("Start"); color: win.mutedText }
                                        Repeater {
                                            model: [6, 7, 8]
                                            delegate: ChoiceButton {
                                                required property int modelData
                                                text: (modelData < 10 ? "0" : "") + modelData + ":00"
                                                activeChoice: win.scheduleDayHour === modelData
                                                onClicked: win.scheduleDayHour = modelData
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 92; text: qsTr("Night Theme"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Opro Glass Dark"); activeChoice: win.scheduleNightTheme === "opro-glass-dark"; onClicked: win.scheduleNightTheme = "opro-glass-dark" }
                                        ChoiceButton { text: qsTr("Opro Minimal Dark"); activeChoice: win.scheduleNightTheme === "opro-minimal-dark"; onClicked: win.scheduleNightTheme = "opro-minimal-dark" }
                                        Item { Layout.preferredWidth: 8 }
                                        Label { text: qsTr("Start"); color: win.mutedText }
                                        Repeater {
                                            model: [18, 19, 20, 21]
                                            delegate: ChoiceButton {
                                                required property int modelData
                                                text: modelData + ":00"
                                                activeChoice: win.scheduleNightHour === modelData
                                                onClicked: win.scheduleNightHour = modelData
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        PrimaryButton {
                                            text: qsTr("Save Schedule")
                                            onClicked: backend.setAutoThemeSchedule(win.scheduleEnabled, win.scheduleDayTheme, win.scheduleNightTheme, win.scheduleDayHour, win.scheduleNightHour)
                                        }
                                        ChoiceButton {
                                            text: qsTr("Apply Now")
                                            onClicked: backend.applyAutoThemeNow()
                                        }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                Item { Layout.fillHeight: true }
                            }
                        }
                    }

                    // 2: Effects & Motion
                    Item {
                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 24
                            contentHeight: col2.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: col2
                                width: parent.width
                                spacing: 18

                                Label { Layout.fillWidth: true; text: qsTr("Effects & Motion"); font.pixelSize: 24; font.bold: true }
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Tune animations, frosted glass blur, corner rounding, spacing, and window translucency live.")
                                    wrapMode: Text.Wrap
                                    color: win.mutedText
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Animation Feel"); font.pixelSize: 15; font.bold: true }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ChoiceButton { text: qsTr("Snappy"); activeChoice: backend.animationPreset === "snappy"; onClicked: backend.setAnimationPreset("snappy") }
                                        ChoiceButton { text: qsTr("Fluid"); activeChoice: backend.animationPreset === "fluid"; onClicked: backend.setAnimationPreset("fluid") }
                                        ChoiceButton { text: qsTr("Relaxed"); activeChoice: backend.animationPreset === "relaxed"; onClicked: backend.setAnimationPreset("relaxed") }
                                        ChoiceButton { text: qsTr("Off"); activeChoice: backend.animationPreset === "off"; onClicked: backend.setAnimationPreset("off") }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Glass & Depth"); font.pixelSize: 15; font.bold: true }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 160; text: qsTr("Frosted Glass Blur"); color: win.mutedText }
                                        Switch {
                                            checked: backend.blurEnabled
                                            text: backend.blurEnabled ? qsTr("Enabled") : qsTr("Disabled")
                                            Material.roundedScale: theme.radius
                                            onToggled: backend.setBlur(checked, backend.blurStrength)
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 160; text: qsTr("Blur Strength (%1)").arg(backend.blurStrength); color: win.mutedText }
                                        Slider {
                                            Layout.fillWidth: true
                                            from: 2
                                            to: 12
                                            stepSize: 1
                                            enabled: backend.blurEnabled
                                            value: backend.blurStrength
                                            onMoved: backend.setBlur(backend.blurEnabled, Math.round(value))
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 160; text: qsTr("Drop Shadows"); color: win.mutedText }
                                        Switch {
                                            checked: backend.shadowEnabled
                                            text: backend.shadowEnabled ? qsTr("Enabled") : qsTr("Disabled")
                                            Material.roundedScale: theme.radius
                                            onToggled: backend.setShadowEnabled(checked)
                                        }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Geometry & Opacity"); font.pixelSize: 15; font.bold: true }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 160; text: qsTr("Corner Radius (%1 px)").arg(backend.cornerRadius); color: win.mutedText }
                                        Slider {
                                            Layout.fillWidth: true
                                            from: 0
                                            to: 20
                                            stepSize: 1
                                            value: backend.cornerRadius
                                            onMoved: backend.setCornerRadius(Math.round(value))
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 160; text: qsTr("Window Gaps (%1 px)").arg(backend.windowGaps); color: win.mutedText }
                                        Slider {
                                            Layout.fillWidth: true
                                            from: 0
                                            to: 20
                                            stepSize: 1
                                            value: backend.windowGaps
                                            onMoved: backend.setWindowGaps(Math.round(value))
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 160; text: qsTr("Active Opacity (%1%)").arg(Math.round(backend.activeOpacity * 100)); color: win.mutedText }
                                        Slider {
                                            Layout.fillWidth: true
                                            from: 0.75
                                            to: 1.0
                                            stepSize: 0.01
                                            value: backend.activeOpacity
                                            onMoved: backend.setOpacities(value, backend.inactiveOpacity)
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 160; text: qsTr("Inactive Opacity (%1%)").arg(Math.round(backend.inactiveOpacity * 100)); color: win.mutedText }
                                        Slider {
                                            Layout.fillWidth: true
                                            from: 0.70
                                            to: 1.0
                                            stepSize: 0.01
                                            value: backend.inactiveOpacity
                                            onMoved: backend.setOpacities(backend.activeOpacity, value)
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Item { Layout.fillWidth: true }
                                        ChoiceButton { text: qsTr("Reset Effects"); onClicked: backend.resetEffects() }
                                    }
                                }

                                Item { Layout.fillHeight: true }
                            }
                        }
                    }

                    // 3: Bar & Dock
                    Item {
                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 24
                            contentHeight: col3.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: col3
                                width: parent.width
                                spacing: 18

                                Label { Layout.fillWidth: true; text: qsTr("Bar & Dock"); font.pixelSize: 24; font.bold: true }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Status Bar"); font.pixelSize: 15; font.bold: true }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Engine"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Opro Bar"); activeChoice: backend.activeBarId === "opro.bar"; onClicked: backend.setActiveBar("opro.bar") }
                                        ChoiceButton { text: qsTr("Stock Omarchy"); activeChoice: backend.activeBarId === "omarchy.bar"; onClicked: backend.setActiveBar("omarchy.bar") }
                                        Item { Layout.fillWidth: true }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Position"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Top"); activeChoice: backend.barPosition === "top"; onClicked: backend.setBarPosition("top") }
                                        ChoiceButton { text: qsTr("Bottom"); activeChoice: backend.barPosition === "bottom"; onClicked: backend.setBarPosition("bottom") }
                                        ChoiceButton { text: qsTr("Left"); activeChoice: backend.barPosition === "left"; onClicked: backend.setBarPosition("left") }
                                        ChoiceButton { text: qsTr("Right"); activeChoice: backend.barPosition === "right"; onClicked: backend.setBarPosition("right") }
                                        Item { Layout.fillWidth: true }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Background"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Glassy"); activeChoice: backend.barBackground === "glassy"; onClicked: backend.setBarBackground("glassy") }
                                        ChoiceButton { text: qsTr("Opaque"); activeChoice: backend.barBackground === "opaque"; onClicked: backend.setBarBackground("opaque") }
                                        ChoiceButton { text: qsTr("None"); activeChoice: backend.barBackground === "none"; onClicked: backend.setBarBackground("none") }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("App Dock"); font.pixelSize: 15; font.bold: true }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Visibility"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Auto"); activeChoice: backend.dockVisibility === "first-app"; onClicked: backend.setDockVisibility("first-app") }
                                        ChoiceButton { text: qsTr("Always"); activeChoice: backend.dockVisibility === "always"; onClicked: backend.setDockVisibility("always") }
                                        ChoiceButton { text: qsTr("Hidden"); activeChoice: backend.dockVisibility === "hidden"; onClicked: backend.setDockVisibility("hidden") }
                                        ChoiceButton { text: qsTr("Off"); activeChoice: backend.dockVisibility === "off"; onClicked: backend.setDockVisibility("off") }
                                        Item { Layout.fillWidth: true }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Position"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Bottom"); activeChoice: backend.dockPosition === "bottom"; onClicked: backend.setDockPosition("bottom") }
                                        ChoiceButton { text: qsTr("Left"); activeChoice: backend.dockPosition === "left"; onClicked: backend.setDockPosition("left") }
                                        ChoiceButton { text: qsTr("Right"); activeChoice: backend.dockPosition === "right"; onClicked: backend.setDockPosition("right") }
                                        ChoiceButton { text: qsTr("Top"); activeChoice: backend.dockPosition === "top"; onClicked: backend.setDockPosition("top") }
                                        Item { Layout.fillWidth: true }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Shelf"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Glassy"); activeChoice: backend.dockBackground === "glassy"; onClicked: backend.setDockBackground("glassy") }
                                        ChoiceButton { text: qsTr("Auto"); activeChoice: backend.dockBackground === "auto"; onClicked: backend.setDockBackground("auto") }
                                        ChoiceButton { text: qsTr("None"); activeChoice: backend.dockBackground === "none"; onClicked: backend.setDockBackground("none") }
                                        Item { Layout.fillWidth: true }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label {
                                            Layout.preferredWidth: 150
                                            text: backend.dockMagnification <= 1.01
                                                ? qsTr("Magnification (Off)")
                                                : qsTr("Magnification (%1x)").arg(backend.dockMagnification.toFixed(2))
                                            color: win.mutedText
                                        }
                                        Slider {
                                            Layout.fillWidth: true
                                            from: 1.0
                                            to: 1.5
                                            stepSize: 0.02
                                            value: backend.dockMagnification
                                            onMoved: backend.setDockMagnification(value)
                                        }
                                    }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Pinned Dock Apps"); font.pixelSize: 15; font.bold: true }
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Reorder, remove, or add installed apps to your dock without editing shell.json.")
                                        wrapMode: Text.Wrap
                                        color: win.mutedText
                                        font.pixelSize: 12
                                    }

                                    Repeater {
                                        model: backend.dockPinned

                                        delegate: Rectangle {
                                            required property string modelData
                                            required property int index
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 40
                                            radius: 8
                                            color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.05)
                                            border.width: 1
                                            border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.30)

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 12
                                                anchors.rightMargin: 8
                                                spacing: 6

                                                Label {
                                                    Layout.fillWidth: true
                                                    text: win.appNameForId(modelData)
                                                    font.bold: true
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    text: modelData
                                                    font.pixelSize: 11
                                                    color: win.mutedText
                                                }
                                                ChoiceButton {
                                                    text: "\u2191"
                                                    enabled: index > 0
                                                    implicitWidth: 32
                                                    onClicked: backend.moveDockPin(modelData, -1)
                                                }
                                                ChoiceButton {
                                                    text: "\u2193"
                                                    enabled: index < backend.dockPinned.length - 1
                                                    implicitWidth: 32
                                                    onClicked: backend.moveDockPin(modelData, 1)
                                                }
                                                ChoiceButton {
                                                    text: qsTr("Remove")
                                                    onClicked: backend.unpinDockApp(modelData)
                                                }
                                            }
                                        }
                                    }

                                    Label {
                                        Layout.fillWidth: true
                                        visible: backend.dockPinned.length === 0
                                        text: qsTr("No apps pinned yet. Search below to pin your favorites.")
                                        color: win.mutedText
                                        font.pixelSize: 12
                                    }

                                    TextField {
                                        id: dockAppFilter
                                        objectName: "dockAppFilter"
                                        Layout.fillWidth: true
                                        placeholderText: qsTr("Search installed apps to pin…")
                                        Material.roundedScale: theme.radius
                                    }

                                    Repeater {
                                        model: backend.installedApps.filter(function(app) {
                                            if (app.pinned) return false
                                            var q = dockAppFilter.text.trim().toLowerCase()
                                            return q === "" || app.name.toLowerCase().indexOf(q) !== -1 || app.id.toLowerCase().indexOf(q) !== -1
                                        }).slice(0, 6)

                                        delegate: Rectangle {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 38
                                            radius: 8
                                            color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.03)

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 12
                                                anchors.rightMargin: 8
                                                spacing: 8

                                                Label { Layout.fillWidth: true; text: modelData.name; elide: Text.ElideRight }
                                                Label { text: modelData.id; font.pixelSize: 11; color: win.mutedText }
                                                ChoiceButton {
                                                    text: qsTr("+ Pin")
                                                    activeChoice: true
                                                    onClicked: backend.pinDockApp(modelData.id)
                                                }
                                            }
                                        }
                                    }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Dynamic Island & Snap HUD"); font.pixelSize: 15; font.bold: true }

                                    Switch {
                                        checked: backend.islandMedia
                                        text: qsTr("Dynamic Island: Media Equalizer")
                                        Material.roundedScale: theme.radius
                                        onToggled: backend.setIslandFlags(checked, backend.islandReminders, backend.islandRecording)
                                    }
                                    Switch {
                                        checked: backend.islandReminders
                                        text: qsTr("Dynamic Island: Reminder Countdown")
                                        Material.roundedScale: theme.radius
                                        onToggled: backend.setIslandFlags(backend.islandMedia, checked, backend.islandRecording)
                                    }
                                    Switch {
                                        checked: backend.islandRecording
                                        text: qsTr("Dynamic Island: Recording Indicator")
                                        Material.roundedScale: theme.radius
                                        onToggled: backend.setIslandFlags(backend.islandMedia, backend.islandReminders, checked)
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 180; text: qsTr("Snap Layouts Outer Gap (%1 px)").arg(backend.snapOuterGap); color: win.mutedText }
                                        Slider {
                                            Layout.fillWidth: true
                                            from: 6
                                            to: 28
                                            stepSize: 1
                                            value: backend.snapOuterGap
                                            onMoved: backend.setSnapOuterGap(Math.round(value))
                                        }
                                    }
                                }

                                Item { Layout.fillHeight: true }
                            }
                        }
                    }

                    // 4: Displays & Audio
                    Item {
                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 24
                            contentHeight: col4.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: col4
                                width: parent.width
                                spacing: 18

                                Label { Layout.fillWidth: true; text: qsTr("Displays & Audio"); font.pixelSize: 24; font.bold: true }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Sound & Brightness"); font.pixelSize: 15; font.bold: true }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 150; text: backend.audioMuted ? qsTr("Volume (Muted)") : qsTr("Volume (%1%)").arg(backend.volumePercent); color: win.mutedText }
                                        Slider {
                                            Layout.fillWidth: true
                                            from: 0; to: 100; stepSize: 1
                                            value: backend.volumePercent
                                            onMoved: backend.setVolume(Math.round(value))
                                        }
                                        ChoiceButton {
                                            text: backend.audioMuted ? qsTr("Unmute") : qsTr("Mute")
                                            activeChoice: backend.audioMuted
                                            onClicked: backend.toggleMute()
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 150; text: qsTr("Brightness (%1%)").arg(backend.brightnessPercent); color: win.mutedText }
                                        Slider {
                                            Layout.fillWidth: true
                                            from: 5; to: 100; stepSize: 1
                                            value: backend.brightnessPercent
                                            onMoved: backend.setBrightness(Math.round(value))
                                        }
                                        ChoiceButton { text: qsTr("Audio Panel"); onClicked: backend.openPanel("omarchy.audio") }
                                    }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Connected Displays"); font.pixelSize: 15; font.bold: true }

                                    Repeater {
                                        model: backend.monitors
                                        delegate: Rectangle {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 54
                                            radius: 8
                                            color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.05)

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                Label { Layout.fillWidth: true; text: modelData.name + "  —  " + modelData.resolution; font.bold: true }
                                                Label { text: qsTr("Scale %1x").arg(modelData.scale); color: win.mutedText }
                                            }
                                        }
                                    }

                                    Label {
                                        Layout.fillWidth: true
                                        visible: backend.monitors.length === 0
                                        text: qsTr("Open the Monitor Panel while Hyprland is running to adjust resolution, refresh rate, and scaling.")
                                        wrapMode: Text.Wrap
                                        color: win.mutedText
                                    }

                                    PrimaryButton { text: qsTr("Open Monitor Panel"); onClicked: backend.openPanel("omarchy.monitor") }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Night Light"); font.pixelSize: 15; font.bold: true }
                                    Switch {
                                        checked: backend.nightLightEnabled
                                        text: backend.nightLightEnabled ? qsTr("Warm screen filter enabled") : qsTr("Warm screen filter disabled")
                                        Material.roundedScale: theme.radius
                                        onToggled: backend.toggleNightLight()
                                    }
                                }

                                Item { Layout.fillHeight: true }
                            }
                        }
                    }

                    // 5: Network & Power
                    Item {
                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 24
                            contentHeight: col5.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: col5
                                width: parent.width
                                spacing: 18

                                Label { Layout.fillWidth: true; text: qsTr("Network & Power"); font.pixelSize: 24; font.bold: true }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Power Mode"); font.pixelSize: 15; font.bold: true }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        ChoiceButton { text: qsTr("Power Saver"); activeChoice: backend.powerProfile === "power-saver"; onClicked: backend.setPowerProfile("power-saver") }
                                        ChoiceButton { text: qsTr("Balanced"); activeChoice: backend.powerProfile === "balanced"; onClicked: backend.setPowerProfile("balanced") }
                                        ChoiceButton { text: qsTr("Performance"); activeChoice: backend.powerProfile === "performance"; onClicked: backend.setPowerProfile("performance") }
                                        Item { Layout.fillWidth: true }
                                    }

                                    Switch {
                                        checked: backend.stayAwakeEnabled
                                        text: backend.stayAwakeEnabled ? qsTr("Keep computer awake (enabled)") : qsTr("Allow automatic sleep")
                                        Material.roundedScale: theme.radius
                                        onToggled: backend.toggleStayAwake()
                                    }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Idle & Lock Timeouts"); font.pixelSize: 15; font.bold: true }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Screensaver"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("2 min"); activeChoice: backend.idleScreensaverSeconds === 120; onClicked: backend.setIdleTimeouts(120, backend.idleLockSeconds) }
                                        ChoiceButton { text: qsTr("5 min"); activeChoice: backend.idleScreensaverSeconds === 300; onClicked: backend.setIdleTimeouts(300, backend.idleLockSeconds) }
                                        ChoiceButton { text: qsTr("10 min"); activeChoice: backend.idleScreensaverSeconds === 600; onClicked: backend.setIdleTimeouts(600, backend.idleLockSeconds) }
                                        ChoiceButton { text: qsTr("Off"); activeChoice: backend.idleScreensaverSeconds === 0; onClicked: backend.setIdleTimeouts(0, backend.idleLockSeconds) }
                                        Item { Layout.fillWidth: true }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Lock after"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("5 min"); activeChoice: backend.idleLockSeconds === 300; onClicked: backend.setIdleTimeouts(backend.idleScreensaverSeconds, 300) }
                                        ChoiceButton { text: qsTr("10 min"); activeChoice: backend.idleLockSeconds === 600; onClicked: backend.setIdleTimeouts(backend.idleScreensaverSeconds, 600) }
                                        ChoiceButton { text: qsTr("15 min"); activeChoice: backend.idleLockSeconds === 900; onClicked: backend.setIdleTimeouts(backend.idleScreensaverSeconds, 900) }
                                        ChoiceButton { text: qsTr("30 min"); activeChoice: backend.idleLockSeconds === 1800; onClicked: backend.setIdleTimeouts(backend.idleScreensaverSeconds, 1800) }
                                        Item { Layout.fillWidth: true }
                                    }
                                    Switch {
                                        checked: backend.lockShowMedia
                                        text: qsTr("Show Media Controls on Lock Screen")
                                        Material.roundedScale: theme.radius
                                        onToggled: backend.setLockShowMedia(checked)
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 150; text: qsTr("Power HUD Confirmation"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Off"); activeChoice: backend.powerConfirmSeconds === 0; onClicked: backend.setPowerConfirmSeconds(0) }
                                        ChoiceButton { text: qsTr("3 s"); activeChoice: backend.powerConfirmSeconds === 3; onClicked: backend.setPowerConfirmSeconds(3) }
                                        ChoiceButton { text: qsTr("5 s"); activeChoice: backend.powerConfirmSeconds === 5; onClicked: backend.setPowerConfirmSeconds(5) }
                                        ChoiceButton { text: qsTr("8 s"); activeChoice: backend.powerConfirmSeconds === 8; onClicked: backend.setPowerConfirmSeconds(8) }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Quick Panels"); font.pixelSize: 15; font.bold: true }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        ChoiceButton { text: qsTr("Wi-Fi & Network"); onClicked: backend.openPanel("omarchy.network") }
                                        ChoiceButton { text: qsTr("Bluetooth"); onClicked: backend.openPanel("omarchy.bluetooth") }
                                        ChoiceButton { text: qsTr("Battery & Power"); onClicked: backend.openPanel("omarchy.power") }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                Item { Layout.fillHeight: true }
                            }
                        }
                    }

                    // 6: Input, Language, Default Apps & Shortcuts
                    Item {
                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 24
                            contentHeight: col6.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: col6
                                width: parent.width
                                spacing: 14

                                Label { Layout.fillWidth: true; text: qsTr("Input & Shortcuts"); font.pixelSize: 24; font.bold: true }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Language & Keyboard Layouts"); font.pixelSize: 15; font.bold: true }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 10
                                        Label { Layout.preferredWidth: 140; text: qsTr("Display Language"); color: win.mutedText }
                                        ComboBox {
                                            id: languageBox
                                            objectName: "languageBox"
                                            Layout.fillWidth: true
                                            model: backend.availableLanguages
                                            textRole: "label"
                                            currentIndex: win.languageIndexForCode(backend.activeLanguage)
                                            onActivated: function(idx) {
                                                if (idx >= 0 && idx < backend.availableLanguages.length) {
                                                    backend.setLanguage(backend.availableLanguages[idx].code)
                                                }
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        Label { Layout.preferredWidth: 140; text: qsTr("Keyboard Layouts"); color: win.mutedText }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Repeater {
                                                model: ["us", "gb", "fr", "de", "es", "it", "pt", "ar", "ru", "jp"]
                                                delegate: ChoiceButton {
                                                    required property string modelData
                                                    text: modelData.toUpperCase()
                                                    activeChoice: backend.keyboardLayouts.indexOf(modelData) !== -1
                                                    onClicked: backend.toggleKeyboardLayout(modelData)
                                                }
                                            }
                                        }
                                    }

                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Active order: %1").arg(backend.keyboardLayouts.join(", "))
                                        font.pixelSize: 11
                                        color: win.mutedText
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        Label { Layout.preferredWidth: 140; text: qsTr("Switch Shortcut"); color: win.mutedText }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            ChoiceButton { text: qsTr("Alt + Shift"); activeChoice: backend.keyboardSwitchOption === "grp:alt_shift_toggle"; onClicked: backend.setKeyboardSwitchOption("grp:alt_shift_toggle") }
                                            ChoiceButton { text: qsTr("Both Alts"); activeChoice: backend.keyboardSwitchOption === "grp:alts_toggle"; onClicked: backend.setKeyboardSwitchOption("grp:alts_toggle") }
                                            ChoiceButton { text: qsTr("Caps Lock"); activeChoice: backend.keyboardSwitchOption === "grp:caps_toggle"; onClicked: backend.setKeyboardSwitchOption("grp:caps_toggle") }
                                            ChoiceButton { text: qsTr("Win + Space"); activeChoice: backend.keyboardSwitchOption === "grp:win_space_toggle"; onClicked: backend.setKeyboardSwitchOption("grp:win_space_toggle") }
                                            ChoiceButton { text: qsTr("None"); activeChoice: backend.keyboardSwitchOption === ""; onClicked: backend.setKeyboardSwitchOption("") }
                                        }
                                    }
                                }

                                SectionCard {
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 12
                                        Label { Layout.preferredWidth: 140; text: qsTr("Touchpad"); color: win.mutedText }
                                        Switch {
                                            checked: backend.naturalScroll
                                            text: qsTr("Natural Scrolling")
                                            Material.roundedScale: theme.radius
                                            onToggled: backend.setTouchpad(checked, backend.scrollFactor)
                                        }
                                        Label { text: qsTr("Speed %1x").arg(backend.scrollFactor.toFixed(1)); color: win.mutedText }
                                        Slider {
                                            Layout.fillWidth: true
                                            from: 0.2; to: 1.5; stepSize: 0.1
                                            value: backend.scrollFactor
                                            onMoved: backend.setTouchpad(backend.naturalScroll, value)
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 140; text: qsTr("Browser"); color: win.mutedText }
                                        ChoiceButton { text: "Chromium"; activeChoice: backend.defaultBrowser === "chromium"; onClicked: backend.setDefaultBrowser("chromium") }
                                        ChoiceButton { text: "Chrome"; activeChoice: backend.defaultBrowser === "chrome"; onClicked: backend.setDefaultBrowser("chrome") }
                                        ChoiceButton { text: "Firefox"; activeChoice: backend.defaultBrowser === "firefox"; onClicked: backend.setDefaultBrowser("firefox") }
                                        ChoiceButton { text: "Brave"; activeChoice: backend.defaultBrowser === "brave"; onClicked: backend.setDefaultBrowser("brave") }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 140; text: qsTr("Terminal"); color: win.mutedText }
                                        ChoiceButton { text: "Foot"; activeChoice: backend.defaultTerminal === "foot"; onClicked: backend.setDefaultTerminal("foot") }
                                        ChoiceButton { text: "Ghostty"; activeChoice: backend.defaultTerminal === "ghostty"; onClicked: backend.setDefaultTerminal("ghostty") }
                                        ChoiceButton { text: "Kitty"; activeChoice: backend.defaultTerminal === "kitty"; onClicked: backend.setDefaultTerminal("kitty") }
                                        ChoiceButton { text: "Alacritty"; activeChoice: backend.defaultTerminal === "alacritty"; onClicked: backend.setDefaultTerminal("alacritty") }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Label { Layout.preferredWidth: 140; text: qsTr("Editor"); color: win.mutedText }
                                        ChoiceButton { text: "Plain"; activeChoice: backend.defaultEditor === "plain"; onClicked: backend.setDefaultEditor("plain") }
                                        ChoiceButton { text: "VS Code"; activeChoice: backend.defaultEditor === "code"; onClicked: backend.setDefaultEditor("code") }
                                        ChoiceButton { text: "Zed"; activeChoice: backend.defaultEditor === "zed"; onClicked: backend.setDefaultEditor("zed") }
                                        ChoiceButton { text: "Neovim"; activeChoice: backend.defaultEditor === "nvim"; onClicked: backend.setDefaultEditor("nvim") }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                TextField {
                                    id: shortcutFilter
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("Filter shortcuts…")
                                    Material.roundedScale: theme.radius
                                }

                                ListView {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 280
                                    clip: true
                                    spacing: 6
                                    model: [
                                        { keys: "Super + Space", action: qsTr("Open Opro Launcher (Apps, Windows, Commands, Math)") },
                                        { keys: "Super + Alt + Space", action: qsTr("Open Omarchy System Menu") },
                                        { keys: "Alt + Tab", action: qsTr("Live Window Switcher Carousel") },
                                        { keys: "Super + Tab", action: qsTr("Mission Control / Workspace Overview") },
                                        { keys: "Super + N", action: qsTr("Open Notifications & Widgets Drawer") },
                                        { keys: "Super + Z", action: qsTr("Open Snap Layouts HUD") },
                                        { keys: "Super + Esc", action: qsTr("Open Power & Session HUD") },
                                        { keys: "Super + Ctrl + V / Super + Shift + V", action: qsTr("Open Visual Clipboard Manager") },
                                        { keys: "Super + I / Super + ,", action: qsTr("Open Opro Settings") },
                                        { keys: "Super + E", action: qsTr("Open File Manager") },
                                        { keys: "Super + L", action: qsTr("Lock Screen") },
                                        { keys: "Super + Shift + S", action: qsTr("Take Region Screenshot") },
                                        { keys: "Super + M", action: qsTr("Minimize Active Window to Dock") },
                                        { keys: "Super + Q / Super + W", action: qsTr("Close Active Window") },
                                        { keys: "Super + T", action: qsTr("Toggle Floating / Tiling on Window") },
                                        { keys: "Super + Alt + L", action: qsTr("Cycle Workspace Layout (Tile / Float / Scroll)") },
                                        { keys: "Ctrl + Shift + Esc", action: qsTr("Open System Monitor") }
                                    ].filter(function(item) {
                                        var q = shortcutFilter.text.trim().toLowerCase()
                                        return q === "" || item.keys.toLowerCase().indexOf(q) !== -1 || item.action.toLowerCase().indexOf(q) !== -1
                                    })

                                    delegate: Rectangle {
                                        required property var modelData
                                        width: ListView.view.width
                                        height: 42
                                        radius: 8
                                        color: win.surfaceColor
                                        border.width: 1
                                        border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.35)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 14
                                            anchors.rightMargin: 14
                                            Label { Layout.fillWidth: true; text: modelData.action; elide: Text.ElideRight }
                                            Rectangle {
                                                implicitWidth: keyLbl.implicitWidth + 16
                                                implicitHeight: 24
                                                radius: 6
                                                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                                                Label { id: keyLbl; anchors.centerIn: parent; text: modelData.keys; font.pixelSize: 11; font.bold: true }
                                            }
                                        }
                                    }
                                }

                                Item { Layout.fillHeight: true }
                            }
                        }
                    }

                    // 7: System & Reset + Doctor
                    Item {
                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 24
                            contentHeight: col7.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: col7
                                width: parent.width
                                spacing: 18

                                Label { Layout.fillWidth: true; text: qsTr("System & Reset"); font.pixelSize: 24; font.bold: true }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("About This System"); font.pixelSize: 15; font.bold: true }
                                    Label { Layout.fillWidth: true; text: qsTr("Omarchy version: %1").arg(backend.omarchyVersion); color: win.mutedText }
                                    Label { Layout.fillWidth: true; text: qsTr("Active preset: %1").arg(backend.activePreset); color: win.mutedText }
                                    Label { Layout.fillWidth: true; text: qsTr("Active theme: %1").arg(backend.activeTheme); color: win.mutedText }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 10
                                        PrimaryButton { text: qsTr("Run System Update"); onClicked: backend.runSystemUpdate() }
                                        ChoiceButton { text: qsTr("Run Health Check"); onClicked: backend.runDoctor() }
                                        ChoiceButton { text: qsTr("Open Welcome Tour"); onClicked: { win.welcomeStep = 0; welcomeDialog.open() } }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                SectionCard {
                                    visible: backend.doctorOutput !== ""
                                    Label { Layout.fillWidth: true; text: qsTr("Health Check Output"); font.pixelSize: 15; font.bold: true }
                                    Label {
                                        Layout.fillWidth: true
                                        text: backend.doctorOutput
                                        wrapMode: Text.Wrap
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        color: theme.foreground
                                    }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Backup & Profile Portability"); font.pixelSize: 15; font.bold: true }
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Export your preset, effects, language, custom theme, and dock pins to a single archive, or restore on another machine.")
                                        wrapMode: Text.Wrap
                                        color: win.mutedText
                                        font.pixelSize: 12
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 10
                                        PrimaryButton { text: qsTr("Export Setup (.tar.gz)"); onClicked: backend.exportProfile() }
                                        Item { Layout.fillWidth: true }
                                    }

                                    Label {
                                        Layout.fillWidth: true
                                        visible: backend.lastExportPath !== ""
                                        text: qsTr("Last export: %1").arg(backend.lastExportPath)
                                        wrapMode: Text.WrapAnywhere
                                        font.family: "monospace"
                                        font.pixelSize: 11
                                        color: theme.accent
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        TextField {
                                            id: importPathField
                                            objectName: "importPathField"
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Path to opro-profile-*.tar.gz…")
                                            Material.roundedScale: theme.radius
                                        }
                                        ChoiceButton {
                                            text: qsTr("Import & Restore")
                                            activeChoice: importPathField.text.trim().length > 0
                                            onClicked: backend.importProfile(importPathField.text)
                                        }
                                    }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Rollback to Stock Omarchy"); font.pixelSize: 15; font.bold: true }
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Restore Omarchy's default status bar and shell configuration cleanly without touching system files.")
                                        wrapMode: Text.Wrap
                                        color: win.mutedText
                                    }
                                    ChoiceButton { text: qsTr("Reset to Defaults"); onClicked: resetDialog.open() }
                                }

                                Item { Layout.fillHeight: true }
                            }
                        }
                    }
                }
            }

            // Bottom feedback bar
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                color: win.sidebarColor
                visible: backend.busy || backend.statusMessage !== "" || backend.errorMessage !== ""

                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.45)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 10

                    BusyIndicator {
                        visible: backend.busy
                        running: backend.busy
                        Layout.preferredWidth: 16
                        Layout.preferredHeight: 16
                    }

                    Label {
                        Layout.fillWidth: true
                        text: backend.errorMessage !== "" ? backend.errorMessage : backend.statusMessage
                        color: backend.errorMessage !== "" ? (theme.colors.red || theme.foreground) : win.mutedText
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }

                    Button {
                        text: qsTr("Dismiss")
                        flat: true
                        visible: !backend.busy && (backend.statusMessage !== "" || backend.errorMessage !== "")
                        onClicked: backend.clearFeedback()
                    }
                }
            }
        }
    }

    Dialog {
        id: helpDialog
        objectName: "helpDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Keyboard Shortcuts")
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.foreground
            radius: win.cardRadius
        }
        standardButtons: Dialog.Close

        Item {
            implicitWidth: 360
            implicitHeight: helpCol.implicitHeight
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            ColumnLayout {
                id: helpCol
                anchors.fill: parent
                spacing: 8
                Label { Layout.fillWidth: true; text: qsTr("1 – 8: Switch settings section") }
                Label { Layout.fillWidth: true; text: qsTr("Up / Down: Navigate sidebar") }
                Label { Layout.fillWidth: true; text: qsTr("R: Refresh desktop state") }
                Label { Layout.fillWidth: true; text: qsTr("W: Open Welcome Wizard") }
                Label { Layout.fillWidth: true; text: qsTr("?: Show this help dialog") }
                Label { Layout.fillWidth: true; text: qsTr("Q: Quit Opro Settings") }
            }
        }
    }

    Dialog {
        id: welcomeDialog
        objectName: "welcomeDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Welcome to Opro")
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.width: 1
            border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.7)
            radius: Math.max(12, win.cardRadius + 2)
        }
        onOpened: win.welcomeStep = 0

        Item {
            implicitWidth: 640
            implicitHeight: welcomeCol.implicitHeight
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            ColumnLayout {
                id: welcomeCol
                anchors.fill: parent
                spacing: 16

                // Top 3-step progress bar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: [
                            { idx: 0, label: qsTr("1. Layout") },
                            { idx: 1, label: qsTr("2. Look") },
                            { idx: 2, label: qsTr("3. Shortcuts") }
                        ]

                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool activeStep: win.welcomeStep === modelData.idx
                            readonly property bool doneStep: win.welcomeStep > modelData.idx
                            Layout.fillWidth: true
                            Layout.preferredHeight: 30
                            radius: 8
                            color: activeStep
                                ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.22)
                                : (doneStep
                                    ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.10)
                                    : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.05))
                            border.width: 1
                            border.color: activeStep ? theme.accent : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.35)

                            Label {
                                anchors.centerIn: parent
                                text: modelData.label
                                font.pixelSize: 12
                                font.bold: activeStep
                                color: activeStep ? theme.accent : (doneStep ? theme.foreground : win.mutedText)
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.welcomeStep = modelData.idx
                            }
                        }
                    }
                }

                // 3-step content stack
                StackLayout {
                    id: welcomeStack
                    objectName: "welcomeStack"
                    Layout.fillWidth: true
                    currentIndex: win.welcomeStep

                    // Step 0: Where are you coming from?
                    ColumnLayout {
                        spacing: 12

                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Where are you coming from?")
                            font.pixelSize: 20
                            font.bold: true
                        }
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Pick the desktop layout that feels most natural. You can switch anytime.")
                            wrapMode: Text.Wrap
                            color: win.mutedText
                            font.pixelSize: 13
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            Repeater {
                                model: [
                                    { id: "hybrid", title: qsTr("Hybrid"), desc: qsTr("Floating top bar + auto-hide dock + best of both.") },
                                    { id: "macos", title: qsTr("macOS"), desc: qsTr("Top menu bar, traffic-light controls, Spotlight & dock.") },
                                    { id: "windows", title: qsTr("Windows 11"), desc: qsTr("Centered bottom taskbar, Start menu & 2-line clock.") }
                                ]

                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool selected: backend.activePreset === modelData.id
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 158
                                    radius: win.cardRadius
                                    color: selected
                                        ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.14)
                                        : win.surfaceColor
                                    border.width: selected ? 2 : 1
                                    border.color: selected
                                        ? theme.accent
                                        : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.45)

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 8

                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 52
                                            radius: 6
                                            color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)

                                            Rectangle {
                                                visible: modelData.id === "hybrid"
                                                anchors.top: parent.top
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.margins: 5
                                                height: 9; radius: 4.5
                                                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.24)
                                                Rectangle { anchors.centerIn: parent; width: 32; height: 5; radius: 2.5; color: theme.accent }
                                            }
                                            Rectangle {
                                                visible: modelData.id === "hybrid"
                                                anchors.bottom: parent.bottom
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                anchors.bottomMargin: 5
                                                width: 34; height: 5; radius: 2.5
                                                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.42)
                                            }

                                            Rectangle {
                                                visible: modelData.id === "macos"
                                                anchors.top: parent.top
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                height: 9
                                                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.28)
                                                Row {
                                                    anchors.left: parent.left; anchors.leftMargin: 5; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                                                    Rectangle { width: 4; height: 4; radius: 2; color: "#ff5f57" }
                                                    Rectangle { width: 4; height: 4; radius: 2; color: "#febc2e" }
                                                    Rectangle { width: 4; height: 4; radius: 2; color: "#28c840" }
                                                }
                                            }
                                            Rectangle {
                                                visible: modelData.id === "macos"
                                                anchors.bottom: parent.bottom
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                anchors.bottomMargin: 5
                                                width: 58; height: 8; radius: 4
                                                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.55)
                                            }

                                            Rectangle {
                                                visible: modelData.id === "windows"
                                                anchors.bottom: parent.bottom
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                height: 11
                                                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.28)
                                                Row {
                                                    anchors.centerIn: parent; spacing: 3
                                                    Rectangle { width: 6; height: 6; radius: 1.5; color: theme.accent }
                                                    Rectangle { width: 16; height: 5; radius: 2.5; color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.45) }
                                                    Rectangle { width: 5; height: 5; radius: 1.5; color: theme.foreground; opacity: 0.7 }
                                                }
                                            }
                                        }

                                        Label { Layout.fillWidth: true; text: modelData.title; font.pixelSize: 15; font.bold: true }
                                        Label { Layout.fillWidth: true; text: modelData.desc; font.pixelSize: 11; wrapMode: Text.Wrap; color: win.mutedText }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: backend.applyPreset(modelData.id)
                                    }
                                }
                            }
                        }
                    }

                    // Step 1: Pick your look
                    ColumnLayout {
                        spacing: 12

                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Pick your look")
                            font.pixelSize: 20
                            font.bold: true
                        }
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Choose Frosted Glass or Minimal Matte in Dark or Light mode.")
                            wrapMode: Text.Wrap
                            color: win.mutedText
                            font.pixelSize: 13
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 12
                            rowSpacing: 12

                            Repeater {
                                model: [
                                    { slug: "opro-glass-dark", name: qsTr("Opro Glass Dark"), sub: qsTr("Frosted glass • Dark"), bg: "#11131a", fg: "#eef2f9", acc: "#5e9eff" },
                                    { slug: "opro-glass-light", name: qsTr("Opro Glass Light"), sub: qsTr("Frosted glass • Light"), bg: "#f5f7fb", fg: "#1a1f2c", acc: "#1d63eb" },
                                    { slug: "opro-minimal-dark", name: qsTr("Opro Minimal Dark"), sub: qsTr("Minimal matte • Dark"), bg: "#121316", fg: "#eceef2", acc: "#8b85ff" },
                                    { slug: "opro-minimal-light", name: qsTr("Opro Minimal Light"), sub: qsTr("Minimal matte • Light"), bg: "#f7f7f8", fg: "#1f2328", acc: "#4f46e5" }
                                ]

                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool selected: backend.activeTheme === modelData.slug
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 82
                                    radius: win.cardRadius
                                    color: modelData.bg
                                    border.width: selected ? 2 : 1
                                    border.color: selected ? modelData.acc : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.24)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 12

                                        Rectangle { Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15; color: modelData.acc }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label { Layout.fillWidth: true; text: modelData.name; color: modelData.fg; font.pixelSize: 14; font.bold: true }
                                            Label { Layout.fillWidth: true; text: modelData.sub; color: modelData.fg; opacity: 0.72; font.pixelSize: 11 }
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: backend.setTheme(modelData.slug)
                                    }
                                }
                            }
                        }
                    }

                    // Step 2: 5 shortcuts to feel at home
                    ColumnLayout {
                        spacing: 10

                        Label {
                            Layout.fillWidth: true
                            text: qsTr("5 shortcuts to feel at home")
                            font.pixelSize: 20
                            font.bold: true
                        }
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("You can always roll back cleanly with: opro uninstall --restore-backup")
                            wrapMode: Text.Wrap
                            color: win.mutedText
                            font.pixelSize: 12
                        }

                        Repeater {
                            model: [
                                { keys: "Super + Space", action: qsTr("Open Opro Launcher (Apps, Windows, Commands, Math)") },
                                { keys: "Super + I / Super + ,", action: qsTr("Open Opro Settings") },
                                { keys: "Super + E", action: qsTr("Open File Manager") },
                                { keys: "Super + Shift + S", action: qsTr("Take Region Screenshot") },
                                { keys: "Super + L", action: qsTr("Lock Screen") }
                            ]

                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 40
                                radius: 8
                                color: win.surfaceColor
                                border.width: 1
                                border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.35)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    Label { Layout.fillWidth: true; text: modelData.action; font.pixelSize: 13 }
                                    Rectangle {
                                        implicitWidth: wkLbl.implicitWidth + 16
                                        implicitHeight: 24
                                        radius: 6
                                        color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.16)
                                        Label { id: wkLbl; anchors.centerIn: parent; text: modelData.keys; font.pixelSize: 11; font.bold: true; color: theme.accent }
                                    }
                                }
                            }
                        }
                    }
                }

                // Footer navigation row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ChoiceButton {
                        text: win.welcomeStep === 0 ? qsTr("Skip") : qsTr("Back")
                        onClicked: {
                            if (win.welcomeStep === 0) welcomeDialog.close()
                            else win.welcomeStep--
                        }
                    }

                    Item { Layout.fillWidth: true }

                    PrimaryButton {
                        objectName: "welcomeNextBtn"
                        text: win.welcomeStep < 2 ? qsTr("Next") : qsTr("Finish Setup")
                        onClicked: {
                            if (win.welcomeStep < 2) win.welcomeStep++
                            else welcomeDialog.close()
                        }
                    }
                }
            }
        }
    }

    Dialog {
        id: resetDialog
        objectName: "resetDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Reset to Omarchy Defaults?")
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.foreground
            radius: win.cardRadius
        }
        standardButtons: Dialog.Ok | Dialog.Cancel
        onAccepted: backend.resetToOmarchyDefaults()

        Item {
            implicitWidth: 360
            implicitHeight: resetLbl.implicitHeight
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                id: resetLbl
                anchors.left: parent.left
                anchors.right: parent.right
                wrapMode: Text.Wrap
                text: qsTr("This will back up your current shell.json and switch back to the stock Omarchy bar.")
            }
        }
    }
}
