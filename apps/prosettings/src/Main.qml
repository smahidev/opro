import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 1040
    height: 700
    minimumWidth: 760
    minimumHeight: 520
    visible: true
    title: qsTr("Pro Settings")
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
    readonly property bool typing: helpDialog.opened || resetDialog.opened || shortcutFilter.activeFocus

    readonly property var navItems: [
        { title: qsTr("Desktop & Presets"), icon: "\u25eb" },
        { title: qsTr("Appearance & Themes"), icon: "\u25d0" },
        { title: qsTr("Bar & Dock"), icon: "\u25ac" },
        { title: qsTr("Displays & Light"), icon: "\u25a2" },
        { title: qsTr("Network & Power"), icon: "\u26a1" },
        { title: qsTr("Shortcuts & Apps"), icon: "\u2328" },
        { title: qsTr("System & Reset"), icon: "\u2699" }
    ]

    Shortcut { sequence: "1"; enabled: !win.typing; onActivated: win.currentSection = 0 }
    Shortcut { sequence: "2"; enabled: !win.typing; onActivated: win.currentSection = 1 }
    Shortcut { sequence: "3"; enabled: !win.typing; onActivated: win.currentSection = 2 }
    Shortcut { sequence: "4"; enabled: !win.typing; onActivated: win.currentSection = 3 }
    Shortcut { sequence: "5"; enabled: !win.typing; onActivated: win.currentSection = 4 }
    Shortcut { sequence: "6"; enabled: !win.typing; onActivated: win.currentSection = 5 }
    Shortcut { sequence: "7"; enabled: !win.typing; onActivated: win.currentSection = 6 }
    Shortcut { sequence: "Up"; enabled: !win.typing; onActivated: win.currentSection = Math.max(0, win.currentSection - 1) }
    Shortcut { sequence: "Down"; enabled: !win.typing; onActivated: win.currentSection = Math.min(6, win.currentSection + 1) }
    Shortcut { sequence: "R"; enabled: !win.typing; onActivated: backend.refresh() }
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
            implicitWidth: 88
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
                    Layout.preferredWidth: 240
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

                        // Brand header
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Pro Settings")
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

                // Right Content Area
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

                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Desktop & Presets")
                                    font.pixelSize: 24
                                    font.bold: true
                                }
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
                                            { id: "hybrid", title: qsTr("Hybrid"), desc: qsTr("Top glassy bar, auto-hide dock, and both Win/Mac shortcuts.") },
                                            { id: "macos", title: qsTr("macOS"), desc: qsTr("Top glassy menu bar with an always-visible bottom dock.") },
                                            { id: "windows", title: qsTr("Windows 11"), desc: qsTr("Unified bottom taskbar with Start menu and bottom-right clock.") }
                                        ]

                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool selected: backend.activePreset === modelData.id
                                            objectName: "presetCard_" + modelData.id
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 148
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

                                                // Mini layout preview schematic
                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 42
                                                    radius: 6
                                                    color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)

                                                    Rectangle {
                                                        visible: modelData.id !== "windows"
                                                        anchors.top: parent.top
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        anchors.margins: 4
                                                        height: 6
                                                        radius: 3
                                                        color: theme.accent
                                                    }
                                                    Rectangle {
                                                        visible: modelData.id !== "windows"
                                                        anchors.bottom: parent.bottom
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        anchors.bottomMargin: 4
                                                        width: modelData.id === "macos" ? 56 : 38
                                                        height: 7
                                                        radius: 3.5
                                                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.55)
                                                    }
                                                    Rectangle {
                                                        visible: modelData.id === "windows"
                                                        anchors.bottom: parent.bottom
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        anchors.margins: 4
                                                        height: 8
                                                        radius: 3
                                                        color: theme.accent
                                                    }
                                                }

                                                Label {
                                                    Layout.fillWidth: true
                                                    text: modelData.title
                                                    font.pixelSize: 15
                                                    font.bold: true
                                                    color: theme.foreground
                                                }

                                                Label {
                                                    Layout.fillWidth: true
                                                    text: modelData.desc
                                                    font.pixelSize: 11
                                                    wrapMode: Text.Wrap
                                                    color: win.mutedText
                                                }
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
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Default Workspace Behavior")
                                        font.pixelSize: 15
                                        font.bold: true
                                    }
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

                                        ChoiceButton {
                                            text: qsTr("Floating")
                                            activeChoice: backend.workspaceLayout === "floating"
                                            onClicked: backend.setWorkspaceLayout("floating")
                                        }
                                        ChoiceButton {
                                            text: qsTr("Tiling")
                                            activeChoice: backend.workspaceLayout === "dwindle"
                                            onClicked: backend.setWorkspaceLayout("dwindle")
                                        }
                                        ChoiceButton {
                                            text: qsTr("Scrolling")
                                            activeChoice: backend.workspaceLayout === "scrolling"
                                            onClicked: backend.setWorkspaceLayout("scrolling")
                                        }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                Item { Layout.fillHeight: true }
                            }
                        }
                    }

                    // 1: Appearance & Themes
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

                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Appearance & Themes")
                                    font.pixelSize: 24
                                    font.bold: true
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Choose between Frosted Glass and Minimal Pro aesthetics in Dark or Light mode.")
                                    wrapMode: Text.Wrap
                                    color: win.mutedText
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

                                                Rectangle {
                                                    Layout.preferredWidth: 28
                                                    Layout.preferredHeight: 28
                                                    radius: 14
                                                    color: modelData.accent
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2

                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: modelData.name
                                                        color: modelData.foreground
                                                        font.pixelSize: 13
                                                        font.bold: true
                                                        elide: Text.ElideRight
                                                    }

                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: modelData.mode === "light" ? qsTr("Light") : qsTr("Dark")
                                                        color: modelData.foreground
                                                        opacity: 0.72
                                                        font.pixelSize: 11
                                                    }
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
                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Window Style & Motion")
                                        font.pixelSize: 15
                                        font.bold: true
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label {
                                            Layout.preferredWidth: 130
                                            text: qsTr("Corners")
                                            color: win.mutedText
                                        }
                                        ChoiceButton { text: qsTr("Rounded"); activeChoice: backend.windowCorners === "rounded"; onClicked: backend.setWindowCorners("rounded") }
                                        ChoiceButton { text: qsTr("Sharp"); activeChoice: backend.windowCorners === "sharp"; onClicked: backend.setWindowCorners("sharp") }
                                        ChoiceButton { text: qsTr("Theme"); activeChoice: backend.windowCorners === "theme"; onClicked: backend.setWindowCorners("theme") }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label {
                                            Layout.preferredWidth: 130
                                            text: qsTr("Transparency")
                                            color: win.mutedText
                                        }
                                        ChoiceButton { text: qsTr("Glassy"); activeChoice: backend.windowTransparency === "glassy"; onClicked: backend.setWindowTransparency("glassy") }
                                        ChoiceButton { text: qsTr("Transparent"); activeChoice: backend.windowTransparency === "transparent"; onClicked: backend.setWindowTransparency("transparent") }
                                        ChoiceButton { text: qsTr("Opaque"); activeChoice: backend.windowTransparency === "opaque"; onClicked: backend.setWindowTransparency("opaque") }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label {
                                            Layout.preferredWidth: 130
                                            text: qsTr("Animations")
                                            color: win.mutedText
                                        }
                                        Switch {
                                            checked: backend.animationsEnabled
                                            text: backend.animationsEnabled ? qsTr("Enabled") : qsTr("Disabled")
                                            Material.roundedScale: theme.radius
                                            onToggled: backend.toggleAnimations()
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label {
                                            Layout.preferredWidth: 130
                                            text: qsTr("Text Size (%1 px)").arg(backend.textSize)
                                            color: win.mutedText
                                        }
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

                                Item { Layout.fillHeight: true }
                            }
                        }
                    }

                    // 2: Bar & Dock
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

                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Bar & Dock")
                                    font.pixelSize: 24
                                    font.bold: true
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Status Bar"); font.pixelSize: 15; font.bold: true }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Engine"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Pro Bar"); activeChoice: backend.activeBarId === "pro.bar"; onClicked: backend.setActiveBar("pro.bar") }
                                        ChoiceButton { text: qsTr("Stock Omarchy"); activeChoice: backend.activeBarId === "omarchy.bar"; onClicked: backend.setActiveBar("omarchy.bar") }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Position"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Top"); activeChoice: backend.barPosition === "top"; onClicked: backend.setBarPosition("top") }
                                        ChoiceButton { text: qsTr("Bottom"); activeChoice: backend.barPosition === "bottom"; onClicked: backend.setBarPosition("bottom") }
                                        ChoiceButton { text: qsTr("Left"); activeChoice: backend.barPosition === "left"; onClicked: backend.setBarPosition("left") }
                                        ChoiceButton { text: qsTr("Right"); activeChoice: backend.barPosition === "right"; onClicked: backend.setBarPosition("right") }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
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
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Visibility"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Auto"); activeChoice: backend.dockVisibility === "first-app"; onClicked: backend.setDockVisibility("first-app") }
                                        ChoiceButton { text: qsTr("Always"); activeChoice: backend.dockVisibility === "always"; onClicked: backend.setDockVisibility("always") }
                                        ChoiceButton { text: qsTr("Hidden"); activeChoice: backend.dockVisibility === "hidden"; onClicked: backend.setDockVisibility("hidden") }
                                        ChoiceButton { text: qsTr("Off"); activeChoice: backend.dockVisibility === "off"; onClicked: backend.setDockVisibility("off") }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Position"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Bottom"); activeChoice: backend.dockPosition === "bottom"; onClicked: backend.setDockPosition("bottom") }
                                        ChoiceButton { text: qsTr("Left"); activeChoice: backend.dockPosition === "left"; onClicked: backend.setDockPosition("left") }
                                        ChoiceButton { text: qsTr("Right"); activeChoice: backend.dockPosition === "right"; onClicked: backend.setDockPosition("right") }
                                        ChoiceButton { text: qsTr("Top"); activeChoice: backend.dockPosition === "top"; onClicked: backend.setDockPosition("top") }
                                        Item { Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Shelf"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("Glassy"); activeChoice: backend.dockBackground === "glassy"; onClicked: backend.setDockBackground("glassy") }
                                        ChoiceButton { text: qsTr("Auto"); activeChoice: backend.dockBackground === "auto"; onClicked: backend.setDockBackground("auto") }
                                        ChoiceButton { text: qsTr("None"); activeChoice: backend.dockBackground === "none"; onClicked: backend.setDockBackground("none") }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                Item { Layout.fillHeight: true }
                            }
                        }
                    }

                    // 3: Displays & Night Light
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

                                Label { Layout.fillWidth: true; text: qsTr("Displays & Light"); font.pixelSize: 24; font.bold: true }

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

                                    PrimaryButton {
                                        text: qsTr("Open Monitor Panel")
                                        onClicked: backend.openPanel("omarchy.monitor")
                                    }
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

                    // 4: Network & Power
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

                                Label { Layout.fillWidth: true; text: qsTr("Network & Power"); font.pixelSize: 24; font.bold: true }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Power Mode"); font.pixelSize: 15; font.bold: true }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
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
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label { Layout.preferredWidth: 130; text: qsTr("Lock after"); color: win.mutedText }
                                        ChoiceButton { text: qsTr("5 min"); activeChoice: backend.idleLockSeconds === 300; onClicked: backend.setIdleTimeouts(backend.idleScreensaverSeconds, 300) }
                                        ChoiceButton { text: qsTr("10 min"); activeChoice: backend.idleLockSeconds === 600; onClicked: backend.setIdleTimeouts(backend.idleScreensaverSeconds, 600) }
                                        ChoiceButton { text: qsTr("15 min"); activeChoice: backend.idleLockSeconds === 900; onClicked: backend.setIdleTimeouts(backend.idleScreensaverSeconds, 900) }
                                        ChoiceButton { text: qsTr("30 min"); activeChoice: backend.idleLockSeconds === 1800; onClicked: backend.setIdleTimeouts(backend.idleScreensaverSeconds, 1800) }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("Quick Panels"); font.pixelSize: 15; font.bold: true }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ChoiceButton { text: qsTr("Wi-Fi & Network"); onClicked: backend.openPanel("omarchy.network") }
                                        ChoiceButton { text: qsTr("Bluetooth"); onClicked: backend.openPanel("omarchy.bluetooth") }
                                        ChoiceButton { text: qsTr("Sound & Audio"); onClicked: backend.openPanel("omarchy.audio") }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                Item { Layout.fillHeight: true }
                            }
                        }
                    }

                    // 5: Shortcuts & Default Apps
                    Item {
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 24
                            spacing: 14

                            Label { Layout.fillWidth: true; text: qsTr("Shortcuts & Apps"); font.pixelSize: 24; font.bold: true }

                            TextField {
                                id: shortcutFilter
                                Layout.fillWidth: true
                                placeholderText: qsTr("Filter shortcuts…")
                                Material.roundedScale: theme.radius
                            }

                            ListView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 6
                                model: [
                                    { keys: "Super + Space", action: qsTr("Open Apps & Launcher") },
                                    { keys: "Super + I / Super + ,", action: qsTr("Open Pro Settings") },
                                    { keys: "Super + E", action: qsTr("Open File Manager") },
                                    { keys: "Super + L", action: qsTr("Lock Screen") },
                                    { keys: "Super + Shift + S", action: qsTr("Take Region Screenshot") },
                                    { keys: "Alt + Tab", action: qsTr("Switch Between Open Windows") },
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
                                    height: 44
                                    radius: 8
                                    color: win.surfaceColor
                                    border.width: 1
                                    border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.35)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 14
                                        anchors.rightMargin: 14

                                        Label {
                                            Layout.fillWidth: true
                                            text: modelData.action
                                            elide: Text.ElideRight
                                        }

                                        Rectangle {
                                            implicitWidth: keyLbl.implicitWidth + 16
                                            implicitHeight: 24
                                            radius: 6
                                            color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                                            Label {
                                                id: keyLbl
                                                anchors.centerIn: parent
                                                text: modelData.keys
                                                font.pixelSize: 11
                                                font.bold: true
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 6: System & Reset
                    Item {
                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 24
                            contentHeight: col6.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: col6
                                width: parent.width
                                spacing: 18

                                Label { Layout.fillWidth: true; text: qsTr("System & Reset"); font.pixelSize: 24; font.bold: true }

                                SectionCard {
                                    Label { Layout.fillWidth: true; text: qsTr("About This System"); font.pixelSize: 15; font.bold: true }
                                    Label { Layout.fillWidth: true; text: qsTr("Omarchy version: %1").arg(backend.omarchyVersion); color: win.mutedText }
                                    Label { Layout.fillWidth: true; text: qsTr("Active preset: %1").arg(backend.activePreset); color: win.mutedText }
                                    Label { Layout.fillWidth: true; text: qsTr("Active theme: %1").arg(backend.activeTheme); color: win.mutedText }

                                    PrimaryButton {
                                        text: qsTr("Run System Update")
                                        onClicked: backend.runSystemUpdate()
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
                                    ChoiceButton {
                                        text: qsTr("Reset to Defaults")
                                        onClicked: resetDialog.open()
                                    }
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
                Layout.preferredHeight: 32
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

    // Shortcuts Help Dialog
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

                Label { Layout.fillWidth: true; text: qsTr("1 – 7: Switch settings section") }
                Label { Layout.fillWidth: true; text: qsTr("Up / Down: Navigate sidebar") }
                Label { Layout.fillWidth: true; text: qsTr("R: Refresh desktop state") }
                Label { Layout.fillWidth: true; text: qsTr("?: Show this help dialog") }
                Label { Layout.fillWidth: true; text: qsTr("Q: Quit Pro Settings") }
            }
        }
    }

    // Reset Confirmation Dialog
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
