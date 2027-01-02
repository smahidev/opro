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
        property var customAccentField: null
        property var dockAppFilter: null
        property var importPathField: null
        property var profileNameField: null
        property var shortcutFilter: null
    }

    id: win
    width: 1080
    height: 740
    minimumWidth: 640
    minimumHeight: 420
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
    readonly property bool compact: width < 820
    readonly property int contentMargin: compact ? 12 : 24

    property int currentSection: (typeof initialSection === "number" && initialSection >= 0 && initialSection < 8) ? initialSection : 0
    property bool autoUpdateChecked: false
    onCurrentSectionChanged: {
        if (currentSection === 7 && !autoUpdateChecked && backend.updateState === "idle") {
            autoUpdateChecked = true
            backend.checkForOproUpdates(true)
        }
    }
    property int welcomeStep: 0
    property bool welcomeComboFocused: false
    property var displayDraft: []
    property bool displayLayoutDirty: false
    property string draggedMonitor: ""
    property string customAccentHex: "#5e9eff"
    property string customThemeMode: theme.light ? "light" : "dark"
    property string customThemeSurface: "glass"
    property string dockAppQuery: ""
    property string shortcutQuery: ""
    property bool scheduleEnabled: backend.autoThemeEnabled
    property int scheduleDayHour: backend.autoDayHour
    property int scheduleNightHour: backend.autoNightHour
    property bool nlScheduled: backend.nightLightScheduled
    property int nlStartHour: backend.nightLightStartHour
    property int nlEndHour: backend.nightLightEndHour
    property int nlTemp: backend.nightLightTemperature
    readonly property bool typing: displayRevertDialog.opened || helpDialog.opened || welcomeDialog.opened
                                   || addStartupDialog.opened || updateAuthOverlay.visible
                                   || (activeFocusItem !== null && (activeFocusItem instanceof TextField
                                       || activeFocusItem instanceof TextArea || activeFocusItem instanceof TextInput))

    function splitFamilies(list, proOnly) {
        const arr = list || []
        const out = []
        for (let i = 0; i < arr.length; ++i) {
            const it = arr[i]
            if (!!it.isPro === !!proOnly) out.push(it)
        }
        return out
    }

    function syncDisplayDraft() {
        const mons = backend.monitors || []
        const active = []
        for (let i = 0; i < mons.length; ++i) {
            const m = mons[i]
            if (!m.disabled && !m.isMirrored) {
                active.push({
                    name: m.name,
                    x: m.x,
                    y: m.y,
                    logicalWidth: m.logicalWidth,
                    logicalHeight: m.logicalHeight,
                    width: m.width,
                    height: m.height,
                    refreshRate: m.refreshRate,
                    scale: m.scale,
                    rotationDeg: m.rotationDeg,
                    focused: m.focused,
                    isInternal: m.isInternal
                })
            }
        }
        win.displayDraft = active
        win.displayLayoutDirty = false
    }

    Connections {
        target: backend
        function onStateChanged() {
            win.scheduleEnabled = backend.autoThemeEnabled
            win.scheduleDayHour = backend.autoDayHour
            win.scheduleNightHour = backend.autoNightHour
            win.nlScheduled = backend.nightLightScheduled
            win.nlStartHour = backend.nightLightStartHour
            win.nlEndHour = backend.nightLightEndHour
            win.nlTemp = backend.nightLightTemperature
            if (win.draggedMonitor === "" && !win.displayLayoutDirty)
                win.syncDisplayDraft()
            if (backend.revertSecondsRemaining > 0 && !displayRevertDialog.opened)
                displayRevertDialog.open()
            else if (backend.revertSecondsRemaining <= 0 && displayRevertDialog.opened)
                displayRevertDialog.close()
            if (win.currentSection === 7 && !win.autoUpdateChecked && backend.updateState === "idle") {
                win.autoUpdateChecked = true
                backend.checkForOproUpdates(true)
            }
        }
    }

    Component.onCompleted: {
        win.syncDisplayDraft()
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

    function filteredDockApps() {
        const list = backend.installedApps || []
        const q = win.dockAppQuery.trim().toLowerCase()
        if (q === "") {
            const unpinned = []
            for (let i = 0; i < list.length; ++i) {
                if (!list[i].pinned) {
                    unpinned.push(list[i])
                    if (unpinned.length >= 12) break
                }
            }
            return unpinned
        }
        const tokens = q.split(/\s+/)
        const primaryMatches = []
        const secondaryMatches = []
        for (let i = 0; i < list.length; ++i) {
            const app = list[i]
            const nameL = (app.name || "").toLowerCase()
            const idL = (app.id || "").toLowerCase()
            const hay = nameL + " " + idL + " "
                + (app.genericName || "").toLowerCase() + " "
                + (app.comment || "").toLowerCase() + " "
                + (app.keywords || "").toLowerCase() + " "
                + (app.exec || "").toLowerCase()
            let allMatched = true
            for (let t = 0; t < tokens.length; ++t) {
                if (hay.indexOf(tokens[t]) === -1) {
                    allMatched = false
                    break
                }
            }
            if (!allMatched) continue
            if (nameL.indexOf(q) !== -1 || idL.indexOf(q) !== -1)
                primaryMatches.push(app)
            else
                secondaryMatches.push(app)
        }
        return primaryMatches.concat(secondaryMatches).slice(0, 24)
    }

    function languageIndexForCode(code) {
        var list = backend.availableLanguages
        for (var i = 0; i < list.length; i++) {
            if (list[i].code === code) return i
        }
        return 0
    }

    function assocCategoryLabel(id) {
        if (id === "files") return qsTr("File Manager")
        if (id === "images") return qsTr("Images")
        if (id === "video") return qsTr("Videos")
        if (id === "audio") return qsTr("Audio & Music")
        if (id === "pdf") return qsTr("PDF Documents")
        if (id === "markdown") return qsTr("Markdown")
        if (id === "text") return qsTr("Text & Code")
        if (id === "email") return qsTr("Email Links")
        return id
    }

    function candidateIndex(candidates, desktopId) {
        const list = candidates || []
        for (let i = 0; i < list.length; ++i) {
            if (list[i].desktopId === desktopId)
                return i
        }
        return 0
    }

    function startupSourceLabel(src) {
        if (src === "override") return qsTr("Override")
        if (src === "system") return qsTr("System")
        return qsTr("User")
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
    Shortcut {
        sequence: "Right"
        context: Qt.ApplicationShortcut
        enabled: welcomeDialog.opened && !win.welcomeComboFocused
        onActivated: {
            if (win.rightToLeft) {
                if (win.welcomeStep > 0) win.welcomeStep--
            } else {
                if (win.welcomeStep < 3) win.welcomeStep++
            }
        }
    }
    Shortcut {
        sequence: "Left"
        context: Qt.ApplicationShortcut
        enabled: welcomeDialog.opened && !win.welcomeComboFocused
        onActivated: {
            if (win.rightToLeft) {
                if (win.welcomeStep < 3) win.welcomeStep++
            } else {
                if (win.welcomeStep > 0) win.welcomeStep--
            }
        }
    }
    Shortcut { sequence: "?"; enabled: !win.typing; onActivated: helpDialog.open() }
    Shortcut { sequence: "Q"; enabled: !win.typing; onActivated: Qt.quit() }

    component SectionCard: OproCard {
        default property alias body: innerCol.data
        cardPadding: 16
        cardSpacing: 12
        surfaceColor: win.surfaceColor
        borderColor: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, theme.light ? 0.55 : 0.45)
        ColumnLayout {
            id: innerCol
            Layout.fillWidth: true
            spacing: 12
        }
    }

    component ThemeFamilyCard: Rectangle {
        id: famCard
        required property var modelData
        property bool flagship: false

        readonly property var darkV: famCard.modelData.dark || ({})
        readonly property var lightV: famCard.modelData.light || ({})
        readonly property bool selected: Boolean(famCard.modelData.isActive)
        readonly property bool selectedDark: selected && famCard.modelData.activeMode === "dark"
        readonly property bool selectedLight: selected && famCard.modelData.activeMode === "light"
        readonly property string darkBg: darkV.background || "#11131a"
        readonly property string lightBg: lightV.background || "#f4f7fc"
        readonly property string darkAcc: darkV.accent || "#5e9eff"
        readonly property string lightAcc: lightV.accent || "#1d63eb"
        readonly property string darkPreview: darkV.previewPath || ""
        readonly property string lightPreview: lightV.previewPath || darkPreview

        objectName: "themeFamilyCard_" + famCard.modelData.familyId
        Layout.fillWidth: true
        Layout.preferredHeight: famCard.flagship ? 156 : 138
        radius: win.cardRadius
        clip: true
        color: win.surfaceColor
        border.width: famCard.selected ? 2 : 1
        border.color: famCard.selected
            ? (famCard.selectedLight ? famCard.lightAcc : famCard.darkAcc)
            : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.22)

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: famCard.flagship ? 96 : 80
                clip: true

                Rectangle {
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    width: Math.floor(parent.width / 2)
                    color: famCard.darkBg
                    clip: true

                    Image {
                        anchors.fill: parent
                        visible: famCard.darkPreview.length > 0
                        source: famCard.darkPreview.length > 0 ? ("file://" + famCard.darkPreview) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 280
                        sourceSize.height: 180
                    }

                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 11
                        color: Qt.rgba(Qt.color(famCard.darkBg).r, Qt.color(famCard.darkBg).g, Qt.color(famCard.darkBg).b, 0.80)
                        Rectangle {
                            anchors.left: parent.left
                            anchors.leftMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            width: 16
                            height: 4
                            radius: 2
                            color: famCard.darkAcc
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: backend.setThemeVariant(famCard.modelData.familyId, "dark")
                    }
                }

                Rectangle {
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    width: parent.width - Math.floor(parent.width / 2)
                    color: famCard.lightBg
                    clip: true

                    Image {
                        anchors.fill: parent
                        visible: famCard.lightPreview.length > 0
                        source: famCard.lightPreview.length > 0 ? ("file://" + famCard.lightPreview) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 280
                        sourceSize.height: 180
                    }

                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 11
                        color: Qt.rgba(Qt.color(famCard.lightBg).r, Qt.color(famCard.lightBg).g, Qt.color(famCard.lightBg).b, 0.82)
                        Rectangle {
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            width: 16
                            height: 4
                            radius: 2
                            color: famCard.lightAcc
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: backend.setThemeVariant(famCard.modelData.familyId, "light")
                    }
                }

                Rectangle {
                    x: Math.floor(parent.width / 2)
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 1
                    color: Qt.rgba(1, 1, 1, 0.35)
                }

                Rectangle {
                    visible: famCard.selected
                    anchors.top: parent.top
                    anchors.topMargin: 16
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    implicitWidth: famActiveLbl.implicitWidth + 12
                    implicitHeight: 18
                    radius: 9
                    color: famCard.selectedLight ? famCard.lightAcc : famCard.darkAcc
                    Label {
                        id: famActiveLbl
                        anchors.centerIn: parent
                        text: qsTr("Active")
                        color: famCard.selectedLight ? "#ffffff" : "#0b0e14"
                        font.pixelSize: 10
                        font.bold: true
                    }
                }

                Rectangle {
                    visible: famCard.flagship
                    anchors.top: parent.top
                    anchors.topMargin: 16
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    implicitWidth: famProLbl.implicitWidth + 10
                    implicitHeight: 18
                    radius: 9
                    color: Qt.rgba(0.06, 0.08, 0.14, 0.78)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.24)
                    Label {
                        id: famProLbl
                        anchors.centerIn: parent
                        text: "Opro"
                        color: "#ffffff"
                        font.pixelSize: 10
                        font.bold: true
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                spacing: 8

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Label { Layout.fillWidth: true; text: famCard.modelData.name; color: theme.foreground; font.pixelSize: 13; font.bold: true; elide: Text.ElideRight }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("%Ln wallpapers", "", famCard.modelData.wallpaperCount || 0)
                        color: win.mutedText
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }

                Row {
                    spacing: 4
                    Repeater {
                        model: [
                            { key: "dark", label: qsTr("Dark"), active: famCard.selectedDark, acc: famCard.darkAcc },
                            { key: "light", label: qsTr("Light"), active: famCard.selectedLight, acc: famCard.lightAcc }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            implicitWidth: modeChipLbl.implicitWidth + 14
                            height: 24
                            radius: 7
                            color: modelData.active ? modelData.acc : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
                            border.width: 1
                            border.color: modelData.active ? modelData.acc : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.16)
                            Label {
                                id: modeChipLbl
                                anchors.centerIn: parent
                                text: modelData.label
                                color: modelData.active ? (modelData.key === "light" ? "#ffffff" : "#0b0e14") : theme.foreground
                                font.pixelSize: 11
                                font.bold: modelData.active
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: backend.setThemeVariant(famCard.modelData.familyId, modelData.key)
                            }
                        }
                    }
                }
            }
        }
    }

    component ChoiceButton: OproOutlineButton {
        buttonHeight: 34
        minButtonWidth: 84
    }

    component PrimaryButton: OproAccentButton {
        buttonHeight: 36
        minButtonWidth: 140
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
                    Layout.preferredWidth: win.compact ? 54 : Math.min(244, Math.max(176, win.width * 0.24))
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
                        anchors.margins: win.compact ? 6 : 14
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: visible ? implicitHeight : 0
                            visible: !win.compact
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
                            visible: !win.compact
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
                                    anchors.leftMargin: win.compact ? 0 : 12
                                    anchors.rightMargin: win.compact ? 0 : 12
                                    spacing: win.compact ? 0 : 10

                                    Label {
                                        text: modelData.icon
                                        font.pixelSize: win.compact ? 17 : 14
                                        color: win.currentSection === index ? theme.accent : win.mutedText
                                        Layout.preferredWidth: win.compact ? -1 : 18
                                        Layout.fillWidth: win.compact
                                        horizontalAlignment: Text.AlignHCenter
                                    }

                                    Label {
                                        visible: !win.compact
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

                                ToolTip.visible: navMouse.containsMouse && win.compact
                                ToolTip.text: modelData.title
                                ToolTip.delay: 350
                            }
                        }

                        Label {
                            visible: !win.compact
                            Layout.fillWidth: true
                            text: qsTr("Press ? for shortcuts")
                            font.pixelSize: 11
                            color: win.mutedText
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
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
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.currentSection === 0 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    anchors.fill: parent
                                    anchors.margins: win.contentMargin
                                    contentWidth: width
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

                                        GridLayout {
                                            Layout.fillWidth: true
                                            columns: win.compact ? 1 : 3
                                            columnSpacing: 12
                                            rowSpacing: 12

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
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                ChoiceButton { text: qsTr("Floating"); activeChoice: backend.workspaceLayout === "floating"; onClicked: backend.setWorkspaceLayout("floating") }
                                                ChoiceButton { text: qsTr("Tiling"); activeChoice: backend.workspaceLayout === "dwindle"; onClicked: backend.setWorkspaceLayout("dwindle") }
                                                ChoiceButton { text: qsTr("Scrolling"); activeChoice: backend.workspaceLayout === "scrolling"; onClicked: backend.setWorkspaceLayout("scrolling") }
                                            }
                                        }

                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("Desktop Widgets"); font.pixelSize: 15; font.bold: true }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Show frosted clock, weather, CPU/RAM vitals, and quick notes on the wallpaper layer.")
                                                wrapMode: Text.Wrap
                                                color: win.mutedText
                                                font.pixelSize: 12
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                Switch {
                                                    checked: backend.desktopWidgetsEnabled
                                                    text: qsTr("Enable Desktop Widgets")
                                                    onToggled: backend.setDesktopWidgetsEnabled(checked)
                                                }
                                                Label { text: qsTr("Position"); color: win.mutedText; font.pixelSize: 12 }
                                                ChoiceButton { text: qsTr("Top Right"); activeChoice: backend.desktopWidgetsPosition === "top-right"; onClicked: backend.setDesktopWidgetsPosition("top-right") }
                                                ChoiceButton { text: qsTr("Top Left"); activeChoice: backend.desktopWidgetsPosition === "top-left"; onClicked: backend.setDesktopWidgetsPosition("top-left") }
                                            }
                                        }

                                        Item { Layout.fillHeight: true }
                                    }
                                }
                            }
                    }
                }

                    // 1: Appearance & Themes + Wallpapers
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.currentSection === 1 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    anchors.fill: parent
                                    anchors.margins: win.contentMargin
                                    contentWidth: width
                                    contentHeight: col1.implicitHeight
                                    clip: true

                                    ColumnLayout {
                                        id: col1
                                        width: parent.width
                                        spacing: 18

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 10

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 4
                                                Label { Layout.fillWidth: true; text: qsTr("Appearance & Themes"); font.pixelSize: 24; font.bold: true; wrapMode: Text.Wrap }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Choose between Frosted Glass and Minimal Opro aesthetics in Dark or Light mode.")
                                                    wrapMode: Text.Wrap
                                                    color: win.mutedText
                                                }
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                ChoiceButton {
                                                    text: qsTr("Visual Theme Gallery")
                                                    onClicked: backend.openVisualThemePicker()
                                                }

                                                ChoiceButton {
                                                    text: qsTr("Wallpaper Gallery")
                                                    onClicked: backend.openVisualWallpaperPicker()
                                                }
                                            }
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

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                Repeater {
                                                    model: ["#5e9eff", "#8b85ff", "#34d399", "#fb7185", "#f59e0b", "#22d3ee", "#f97316", "#94a3b8"]

                                                    delegate: Rectangle {
                                                        required property string modelData
                                                        readonly property bool chosen: win.customAccentHex.toLowerCase() === modelData.toLowerCase()
                                                        width: 28
                                                        height: 28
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

                                                Rectangle {
                                                    width: 24
                                                    height: 24
                                                    radius: 12
                                                    color: /^#[0-9a-fA-F]{6}$/.test(win.customAccentHex.trim()) ? win.customAccentHex.trim() : theme.accent
                                                    border.width: 1
                                                    border.color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.35)
                                                }

                                                TextField {
                                                    id: customAccentField
                                                    objectName: "customAccentField"
                                                    Component.onCompleted: oproControls.customAccentField = customAccentField
                                                    width: 112
                                                    height: 34
                                                    topPadding: 6
                                                    bottomPadding: 6
                                                    leftPadding: 10
                                                    rightPadding: 10
                                                    text: win.customAccentHex
                                                    font.family: "monospace"
                                                    font.pixelSize: 13
                                                    horizontalAlignment: Text.AlignHCenter
                                                    background: Rectangle {
                                                        radius: Math.max(6, theme.radius)
                                                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.06)
                                                        border.width: customAccentField.activeFocus ? 1.5 : 1
                                                        border.color: customAccentField.activeFocus
                                                            ? theme.accent
                                                            : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.65)
                                                    }
                                                    onTextEdited: win.customAccentHex = text.trim()
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    Label { Layout.preferredWidth: 64; text: qsTr("Mode"); color: win.mutedText }
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 8
                                                        ChoiceButton { text: qsTr("Dark"); activeChoice: win.customThemeMode === "dark"; onClicked: win.customThemeMode = "dark" }
                                                        ChoiceButton { text: qsTr("Light"); activeChoice: win.customThemeMode === "light"; onClicked: win.customThemeMode = "light" }
                                                    }
                                                }
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    Label { Layout.preferredWidth: 64; text: qsTr("Surface"); color: win.mutedText }
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 8
                                                        ChoiceButton { text: qsTr("Frosted Glass"); activeChoice: win.customThemeSurface === "glass"; onClicked: win.customThemeSurface = "glass" }
                                                        ChoiceButton { text: qsTr("Minimal Matte"); activeChoice: win.customThemeSurface === "minimal"; onClicked: win.customThemeSurface = "minimal" }
                                                    }
                                                }
                                            }

                                            Flow {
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
                                            }
                                        }

                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("Opro Flagship Themes")
                                            font.pixelSize: 13
                                            font.bold: true
                                            color: theme.accent
                                        }

                                        GridLayout {
                                            Layout.fillWidth: true
                                            columns: win.compact ? 1 : 2
                                            columnSpacing: 12
                                            rowSpacing: 12

                                            Repeater {
                                                model: win.splitFamilies(backend.themeFamilies, true)

                                                delegate: ThemeFamilyCard {
                                                    flagship: true
                                                }
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            visible: win.splitFamilies(backend.themeFamilies, false).length > 0

                                            Label {
                                                Layout.fillWidth: true
                                                Layout.topMargin: 6
                                                text: qsTr("Additional Themes")
                                                font.pixelSize: 13
                                                font.bold: true
                                            }

                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("All installed themes automatically use Opro's frosted glass bar, popups, and tooltips.")
                                                wrapMode: Text.Wrap
                                                color: win.mutedText
                                                font.pixelSize: 11
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 3
                                                columnSpacing: 12
                                                rowSpacing: 12

                                                Repeater {
                                                    model: win.splitFamilies(backend.themeFamilies, false)

                                                    delegate: ThemeFamilyCard {
                                                        flagship: false
                                                    }
                                                }
                                            }
                                        }

                                        SectionCard {
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Label { Layout.fillWidth: true; text: qsTr("Wallpapers"); font.pixelSize: 15; font.bold: true }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: qsTr("Fullscreen Gallery"); onClicked: backend.openVisualWallpaperPicker() }
                                                    ChoiceButton { text: qsTr("Add Wallpaper…"); onClicked: filePicker.pickFile("importWallpaper", qsTr("Choose Wallpaper Image"), "") }
                                                    ChoiceButton { text: qsTr("Next Wallpaper"); onClicked: backend.nextWallpaper() }
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 2 : 3
                                                columnSpacing: 10
                                                rowSpacing: 10
                                                visible: backend.availableWallpapers.length > 0

                                                Repeater {
                                                    model: backend.availableWallpapers

                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        readonly property bool isCurrentBg: !!modelData.active
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: 112
                                                        radius: 10
                                                        clip: true
                                                        color: win.sidebarColor
                                                        border.width: isCurrentBg ? 2 : 1
                                                        border.color: isCurrentBg ? theme.accent : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.22)

                                                        Image {
                                                            anchors.fill: parent
                                                            source: "file://" + modelData.path
                                                            fillMode: Image.PreserveAspectCrop
                                                            asynchronous: true
                                                            sourceSize.width: 360
                                                            sourceSize.height: 202
                                                        }

                                                        Rectangle {
                                                            visible: isCurrentBg
                                                            anchors.top: parent.top
                                                            anchors.topMargin: 8
                                                            anchors.left: parent.left
                                                            anchors.leftMargin: 8
                                                            implicitWidth: wpActiveLbl.implicitWidth + 12
                                                            implicitHeight: 18
                                                            radius: 9
                                                            color: theme.accent
                                                            Label {
                                                                id: wpActiveLbl
                                                                anchors.centerIn: parent
                                                                text: qsTr("Active")
                                                                color: theme.accentForeground
                                                                font.pixelSize: 10
                                                                font.bold: true
                                                            }
                                                        }

                                                        Rectangle {
                                                            visible: Boolean(modelData.resolution && modelData.resolution.length > 0)
                                                            anchors.top: parent.top
                                                            anchors.topMargin: 8
                                                            anchors.right: parent.right
                                                            anchors.rightMargin: 8
                                                            implicitWidth: wpResLbl.implicitWidth + 10
                                                            implicitHeight: 18
                                                            radius: 9
                                                            color: Qt.rgba(0.05, 0.07, 0.12, 0.72)
                                                            border.width: 1
                                                            border.color: Qt.rgba(1, 1, 1, 0.20)
                                                            Label {
                                                                id: wpResLbl
                                                                anchors.centerIn: parent
                                                                text: modelData.resolution || ""
                                                                color: "#ffffff"
                                                                font.pixelSize: 10
                                                                font.bold: true
                                                            }
                                                        }

                                                        Rectangle {
                                                            anchors.left: parent.left
                                                            anchors.right: parent.right
                                                            anchors.bottom: parent.bottom
                                                            height: 26
                                                            color: Qt.rgba(0, 0, 0, 0.62)
                                                            Label {
                                                                anchors.fill: parent
                                                                anchors.leftMargin: 8
                                                                anchors.rightMargin: 8
                                                                verticalAlignment: Text.AlignVCenter
                                                                horizontalAlignment: Text.AlignHCenter
                                                                text: modelData.name
                                                                color: "#ffffff"
                                                                font.pixelSize: 11
                                                                font.bold: isCurrentBg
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

                                            OproEmptyState {
                                                visible: backend.availableWallpapers.length === 0
                                                titleText: qsTr("No wallpapers found in the active theme folder.")
                                                surfaceColor: win.surfaceColor
                                                borderColor: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.4)
                                                mutedColor: win.mutedText
                                            }
                                        }

                                        SectionCard {
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 140; text: qsTr("Text Size (%1 px)").arg(backend.textSize); color: win.mutedText }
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
                                                        text: qsTr("Automatically switch the active theme between Light and Dark on a 15-minute user timer.")
                                                        wrapMode: Text.Wrap
                                                        color: win.mutedText
                                                        font.pixelSize: 12
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Current theme family: %1 (%2)").arg(backend.activeThemeFamilyName).arg(backend.activeThemeMode === "light" ? qsTr("Light") : qsTr("Dark"))
                                                        color: theme.accent
                                                        font.pixelSize: 12
                                                        font.bold: true
                                                    }
                                                }
                                                Switch {
                                                    checked: win.scheduleEnabled
                                                    onToggled: win.scheduleEnabled = checked
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 120; text: qsTr("Switch to Light"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    Repeater {
                                                        model: [6, 7, 8, 9]
                                                        delegate: ChoiceButton {
                                                            required property int modelData
                                                            text: (modelData < 10 ? "0" : "") + modelData + ":00"
                                                            activeChoice: win.scheduleDayHour === modelData
                                                            onClicked: win.scheduleDayHour = modelData
                                                        }
                                                    }
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 120; text: qsTr("Switch to Dark"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    Repeater {
                                                        model: [18, 19, 20, 21, 22]
                                                        delegate: ChoiceButton {
                                                            required property int modelData
                                                            text: modelData + ":00"
                                                            activeChoice: win.scheduleNightHour === modelData
                                                            onClicked: win.scheduleNightHour = modelData
                                                        }
                                                    }
                                                }
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                PrimaryButton {
                                                    text: qsTr("Save Schedule")
                                                    onClicked: backend.setAutoThemeHours(win.scheduleEnabled, win.scheduleDayHour, win.scheduleNightHour)
                                                }
                                                ChoiceButton {
                                                    text: qsTr("Apply Now")
                                                    onClicked: backend.applyAutoThemeNow()
                                                }
                                            }
                                        }

                                        Item { Layout.fillHeight: true }
                                    }
                                }
                            }
                    }
                }

                    // 2: Effects & Motion
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.currentSection === 2 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    anchors.fill: parent
                                    anchors.margins: win.contentMargin
                                    contentWidth: width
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
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                ChoiceButton { text: qsTr("Snappy"); activeChoice: backend.animationPreset === "snappy"; onClicked: backend.setAnimationPreset("snappy") }
                                                ChoiceButton { text: qsTr("Fluid"); activeChoice: backend.animationPreset === "fluid"; onClicked: backend.setAnimationPreset("fluid") }
                                                ChoiceButton { text: qsTr("Relaxed"); activeChoice: backend.animationPreset === "relaxed"; onClicked: backend.setAnimationPreset("relaxed") }
                                                ChoiceButton { text: qsTr("Off"); activeChoice: backend.animationPreset === "off"; onClicked: backend.setAnimationPreset("off") }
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
                                                    onToggled: backend.setBlur(checked, backend.blurStrength)
                                                }
                                                Item { Layout.fillWidth: true }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 160; text: qsTr("Blur Strength (%1)").arg(backend.blurStrength); color: win.mutedText }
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
                                                    onToggled: backend.setShadowEnabled(checked)
                                                }
                                                Item { Layout.fillWidth: true }
                                            }
                                        }

                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("Geometry & Opacity"); font.pixelSize: 15; font.bold: true }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 160; text: qsTr("Corner Radius (%1 px)").arg(backend.cornerRadius); color: win.mutedText }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    from: 0
                                                    to: 20
                                                    stepSize: 1
                                                    value: backend.cornerRadius
                                                    onMoved: backend.setCornerRadius(Math.round(value))
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 160; text: qsTr("Window Gaps (%1 px)").arg(backend.windowGaps); color: win.mutedText }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    from: 0
                                                    to: 20
                                                    stepSize: 1
                                                    value: backend.windowGaps
                                                    onMoved: backend.setWindowGaps(Math.round(value))
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 160; text: qsTr("Active Opacity (%1%)").arg(Math.round(backend.activeOpacity * 100)); color: win.mutedText }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    from: 0.75
                                                    to: 1.0
                                                    stepSize: 0.01
                                                    value: backend.activeOpacity
                                                    onMoved: backend.setOpacities(value, backend.inactiveOpacity)
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 160; text: qsTr("Inactive Opacity (%1%)").arg(Math.round(backend.inactiveOpacity * 100)); color: win.mutedText }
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
                    }
                }

                    // 3: Bar & Dock
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.currentSection === 3 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    anchors.fill: parent
                                    anchors.margins: win.contentMargin
                                    contentWidth: width
                                    contentHeight: col3.implicitHeight
                                    clip: true

                                    ColumnLayout {
                                        id: col3
                                        width: parent.width
                                        spacing: 18

                                        Label { Layout.fillWidth: true; text: qsTr("Bar & Dock"); font.pixelSize: 24; font.bold: true }

                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("Status Bar"); font.pixelSize: 15; font.bold: true }
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 130; text: qsTr("Engine"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: qsTr("Opro Bar"); activeChoice: backend.activeBarId === "opro.bar"; onClicked: backend.setActiveBar("opro.bar") }
                                                }
                                            }
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 130; text: qsTr("Position"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: qsTr("Top"); activeChoice: backend.barPosition === "top"; onClicked: backend.setBarPosition("top") }
                                                    ChoiceButton { text: qsTr("Bottom"); activeChoice: backend.barPosition === "bottom"; onClicked: backend.setBarPosition("bottom") }
                                                    ChoiceButton { text: qsTr("Left"); activeChoice: backend.barPosition === "left"; onClicked: backend.setBarPosition("left") }
                                                    ChoiceButton { text: qsTr("Right"); activeChoice: backend.barPosition === "right"; onClicked: backend.setBarPosition("right") }
                                                }
                                            }
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 130; text: qsTr("Background"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: qsTr("Glassy"); activeChoice: backend.barBackground === "glassy"; onClicked: backend.setBarBackground("glassy") }
                                                    ChoiceButton { text: qsTr("Opaque"); activeChoice: backend.barBackground === "opaque"; onClicked: backend.setBarBackground("opaque") }
                                                    ChoiceButton { text: qsTr("None"); activeChoice: backend.barBackground === "none"; onClicked: backend.setBarBackground("none") }
                                                }
                                            }
                                        }

                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("App Dock"); font.pixelSize: 15; font.bold: true }
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 130; text: qsTr("Visibility"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: qsTr("Auto"); activeChoice: backend.dockVisibility === "first-app"; onClicked: backend.setDockVisibility("first-app") }
                                                    ChoiceButton { text: qsTr("Always"); activeChoice: backend.dockVisibility === "always"; onClicked: backend.setDockVisibility("always") }
                                                    ChoiceButton { text: qsTr("Hidden"); activeChoice: backend.dockVisibility === "hidden"; onClicked: backend.setDockVisibility("hidden") }
                                                    ChoiceButton { text: qsTr("Off"); activeChoice: backend.dockVisibility === "off"; onClicked: backend.setDockVisibility("off") }
                                                }
                                            }
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 130; text: qsTr("Position"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: qsTr("Bottom"); activeChoice: backend.dockPosition === "bottom"; onClicked: backend.setDockPosition("bottom") }
                                                    ChoiceButton { text: qsTr("Left"); activeChoice: backend.dockPosition === "left"; onClicked: backend.setDockPosition("left") }
                                                    ChoiceButton { text: qsTr("Right"); activeChoice: backend.dockPosition === "right"; onClicked: backend.setDockPosition("right") }
                                                    ChoiceButton { text: qsTr("Top"); activeChoice: backend.dockPosition === "top"; onClicked: backend.setDockPosition("top") }
                                                }
                                            }
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 130; text: qsTr("Shelf"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: qsTr("Glassy"); activeChoice: backend.dockBackground === "glassy"; onClicked: backend.setDockBackground("glassy") }
                                                    ChoiceButton { text: qsTr("Auto"); activeChoice: backend.dockBackground === "auto"; onClicked: backend.setDockBackground("auto") }
                                                    ChoiceButton { text: qsTr("None"); activeChoice: backend.dockBackground === "none"; onClicked: backend.setDockBackground("none") }
                                                }
                                            }
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label {
                                                    Layout.preferredWidth: win.compact ? -1 : 150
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
                                            id: dockPinnedCard
                                            readonly property var filteredDockAppList: {
                                                const _a = backend.installedApps
                                                const _p = backend.dockPinned
                                                const _q = win.dockAppQuery
                                                return win.filteredDockApps()
                                            }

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
                                                            visible: !win.compact
                                                            text: modelData
                                                            font.pixelSize: 11
                                                            color: win.mutedText
                                                            elide: Text.ElideRight
                                                            Layout.maximumWidth: 180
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

                                            OproEmptyState {
                                                visible: backend.dockPinned.length === 0
                                                titleText: qsTr("No apps pinned yet. Search below to pin your favorites.")
                                                surfaceColor: win.surfaceColor
                                                borderColor: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.4)
                                                mutedColor: win.mutedText
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                TextField {
                                                    id: dockAppFilter
                                                    objectName: "dockAppFilter"
                                                    Component.onCompleted: oproControls.dockAppFilter = dockAppFilter
                                                    Layout.fillWidth: true
                                                    placeholderText: qsTr("Search installed apps to pin…")
                                                    onTextChanged: win.dockAppQuery = text
                                                }

                                                ChoiceButton {
                                                    visible: win.dockAppQuery.length > 0
                                                    text: qsTr("Clear")
                                                    onClicked: dockAppFilter.text = ""
                                                }
                                            }

                                            Repeater {
                                                objectName: "dockAppSearchRepeater"
                                                model: dockPinnedCard.filteredDockAppList

                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 40
                                                    radius: 8
                                                    color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.03)

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 12
                                                        anchors.rightMargin: 8
                                                        spacing: 8

                                                        Label { Layout.fillWidth: true; text: modelData.name; elide: Text.ElideRight }
                                                        Label { visible: !win.compact; text: modelData.id; font.pixelSize: 11; color: win.mutedText; elide: Text.ElideRight; Layout.maximumWidth: 180 }
                                                        Label {
                                                            visible: !!modelData.pinned
                                                            text: qsTr("Pinned")
                                                            font.pixelSize: 11
                                                            font.bold: true
                                                            color: theme.colors.green || theme.accent
                                                        }
                                                        ChoiceButton {
                                                            visible: !!modelData.pinned
                                                            text: qsTr("Remove")
                                                            onClicked: backend.unpinDockApp(modelData.id)
                                                        }
                                                        ChoiceButton {
                                                            visible: !modelData.pinned
                                                            text: qsTr("+ Pin")
                                                            activeChoice: true
                                                            onClicked: backend.pinDockApp(modelData.id)
                                                        }
                                                    }
                                                }
                                            }

                                            Label {
                                                objectName: "dockAppSearchEmpty"
                                                Layout.fillWidth: true
                                                visible: win.dockAppQuery.trim().length > 0 && dockPinnedCard.filteredDockAppList.length === 0
                                                text: qsTr("No installed apps match \"%1\"").arg(win.dockAppQuery.trim())
                                                color: win.mutedText
                                                font.pixelSize: 12
                                                horizontalAlignment: Text.AlignHCenter
                                                topPadding: 6
                                                bottomPadding: 6
                                            }
                                        }

                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("Dynamic Island & Snap HUD"); font.pixelSize: 15; font.bold: true }

                                            Switch {
                                                checked: backend.islandMedia
                                                text: qsTr("Dynamic Island: Media Equalizer")
                                                onToggled: backend.setIslandFlags(checked, backend.islandReminders, backend.islandRecording)
                                            }
                                            Switch {
                                                checked: backend.islandReminders
                                                text: qsTr("Dynamic Island: Reminder Countdown")
                                                onToggled: backend.setIslandFlags(backend.islandMedia, checked, backend.islandRecording)
                                            }
                                            Switch {
                                                checked: backend.islandRecording
                                                text: qsTr("Dynamic Island: Recording Indicator")
                                                onToggled: backend.setIslandFlags(backend.islandMedia, backend.islandReminders, checked)
                                            }
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 180; text: qsTr("Snap Layouts Outer Gap (%1 px)").arg(backend.snapOuterGap); color: win.mutedText; wrapMode: Text.Wrap }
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
                    }
                }

                    // 4: Displays & Audio
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.currentSection === 4 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    anchors.fill: parent
                                    anchors.margins: win.contentMargin
                                    contentWidth: width
                                    contentHeight: col4.implicitHeight
                                    clip: true

                                    ColumnLayout {
                                        id: col4
                                        width: parent.width
                                        spacing: 18

                                        Label { Layout.fillWidth: true; text: qsTr("Displays & Audio"); font.pixelSize: 24; font.bold: true }

                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("Sound & Brightness"); font.pixelSize: 15; font.bold: true }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                GridLayout {
                                                    Layout.fillWidth: true
                                                    columns: win.compact ? 1 : 2
                                                    columnSpacing: 8
                                                    rowSpacing: 6
                                                    Label { Layout.preferredWidth: win.compact ? -1 : 150; text: backend.audioMuted ? qsTr("Volume (Muted)") : qsTr("Volume (%1%)").arg(backend.volumePercent); color: win.mutedText }
                                                    Slider {
                                                        Layout.fillWidth: true
                                                        from: 0; to: 100; stepSize: 1
                                                        value: backend.volumePercent
                                                        onMoved: backend.setVolume(Math.round(value))
                                                    }
                                                }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton {
                                                        text: backend.audioMuted ? qsTr("Unmute") : qsTr("Mute")
                                                        activeChoice: backend.audioMuted
                                                        onClicked: backend.toggleMute()
                                                    }
                                                    ChoiceButton {
                                                        text: qsTr("Opro Audio")
                                                        onClicked: backend.launchSuiteApp("opro-audio")
                                                    }
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 150; text: qsTr("Brightness (%1%)").arg(backend.brightnessPercent); color: win.mutedText }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    from: 5; to: 100; stepSize: 1
                                                    value: backend.brightnessPercent
                                                    onMoved: backend.setBrightness(Math.round(value))
                                                }
                                            }
                                        }

                                        SectionCard {
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Display Arrangement")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 15
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton {
                                                        text: qsTr("Identify")
                                                        enabled: backend.monitors.length > 0
                                                        onClicked: backend.identifyDisplays()
                                                    }
                                                    ChoiceButton {
                                                        text: qsTr("Side-by-Side")
                                                        enabled: win.displayDraft.length > 1
                                                        onClicked: {
                                                            backend.alignDisplays(false)
                                                            win.displayLayoutDirty = false
                                                        }
                                                    }
                                                    ChoiceButton {
                                                        text: qsTr("Stack")
                                                        enabled: win.displayDraft.length > 1
                                                        onClicked: {
                                                            backend.alignDisplays(true)
                                                            win.displayLayoutDirty = false
                                                        }
                                                    }
                                                    ChoiceButton {
                                                        text: qsTr("Refresh")
                                                        onClicked: {
                                                            win.displayLayoutDirty = false
                                                            backend.refresh()
                                                        }
                                                    }
                                                }
                                            }

                                            Rectangle {
                                                id: displayCanvas
                                                objectName: "displayArrangementCanvas"
                                                LayoutMirroring.enabled: false
                                                LayoutMirroring.childrenInherit: true
                                                Layout.fillWidth: true
                                                implicitHeight: win.compact ? 200 : 248
                                                radius: Math.max(6, win.smallRadius > 0 ? win.smallRadius : 8)
                                                color: Qt.rgba(theme.background.r, theme.background.g, theme.background.b, theme.light ? 0.55 : 0.45)
                                                border.width: 1
                                                border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.35)
                                                clip: true

                                                property real dragScale: 0.1
                                                property real dragOffsetX: 28
                                                property real dragOffsetY: 28

                                                readonly property var bounds: {
                                                    const mons = win.displayDraft || []
                                                    if (mons.length === 0)
                                                        return { minX: 0, minY: 0, spanW: 1920, spanH: 1080 }
                                                    let mnX = mons[0].x
                                                    let mnY = mons[0].y
                                                    let mxX = mons[0].x + mons[0].logicalWidth
                                                    let mxY = mons[0].y + mons[0].logicalHeight
                                                    for (let i = 1; i < mons.length; ++i) {
                                                        mnX = Math.min(mnX, mons[i].x)
                                                        mnY = Math.min(mnY, mons[i].y)
                                                        mxX = Math.max(mxX, mons[i].x + mons[i].logicalWidth)
                                                        mxY = Math.max(mxY, mons[i].y + mons[i].logicalHeight)
                                                    }
                                                    return {
                                                        minX: mnX,
                                                        minY: mnY,
                                                        spanW: Math.max(640, mxX - mnX),
                                                        spanH: Math.max(480, mxY - mnY)
                                                    }
                                                }

                                                readonly property real liveScale: Math.min(
                                                    Math.max(40, width - 64) / bounds.spanW,
                                                    Math.max(40, height - 56) / bounds.spanH
                                                )
                                                readonly property real liveOffsetX: (width - bounds.spanW * liveScale) / 2.0 - bounds.minX * liveScale
                                                readonly property real liveOffsetY: (height - bounds.spanH * liveScale) / 2.0 - bounds.minY * liveScale

                                                readonly property real curScale: win.draggedMonitor !== "" ? dragScale : liveScale
                                                readonly property real curOffsetX: win.draggedMonitor !== "" ? dragOffsetX : liveOffsetX
                                                readonly property real curOffsetY: win.draggedMonitor !== "" ? dragOffsetY : liveOffsetY

                                                Canvas {
                                                    id: displayGridCanvas
                                                    anchors.fill: parent
                                                    onWidthChanged: requestPaint()
                                                    onHeightChanged: requestPaint()
                                                    Connections {
                                                        target: theme
                                                        function onChanged() { displayGridCanvas.requestPaint() }
                                                    }
                                                    onPaint: {
                                                        const ctx = getContext("2d")
                                                        ctx.clearRect(0, 0, width, height)
                                                        ctx.strokeStyle = Qt.alpha(theme.foreground, 0.06)
                                                        ctx.lineWidth = 1
                                                        for (let gx = 24; gx < width; gx += 28) {
                                                            ctx.beginPath()
                                                            ctx.moveTo(gx, 0)
                                                            ctx.lineTo(gx, height)
                                                            ctx.stroke()
                                                        }
                                                        for (let gy = 24; gy < height; gy += 28) {
                                                            ctx.beginPath()
                                                            ctx.moveTo(0, gy)
                                                            ctx.lineTo(width, gy)
                                                            ctx.stroke()
                                                        }
                                                    }
                                                }

                                                Repeater {
                                                    model: win.displayDraft
                                                    delegate: Rectangle {
                                                        id: monTile
                                                        required property var modelData
                                                        required property int index
                                                        readonly property bool isSel: backend.selectedMonitorName === modelData.name
                                                        readonly property bool isDragging: win.draggedMonitor === modelData.name

                                                        x: displayCanvas.curOffsetX + modelData.x * displayCanvas.curScale
                                                        y: displayCanvas.curOffsetY + modelData.y * displayCanvas.curScale
                                                        width: Math.max(82, modelData.logicalWidth * displayCanvas.curScale)
                                                        height: Math.max(58, modelData.logicalHeight * displayCanvas.curScale)
                                                        z: isDragging ? 10 : (isSel ? 5 : 1)
                                                        radius: Math.max(4, win.smallRadius > 0 ? win.smallRadius : 6)
                                                        color: isSel
                                                            ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, theme.light ? 0.16 : 0.22)
                                                            : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.08 : 0.10)
                                                        border.width: isSel ? 2 : 1
                                                        border.color: isSel ? theme.accent : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.55)

                                                        Column {
                                                            anchors.centerIn: parent
                                                            width: Math.max(40, parent.width - 12)
                                                            spacing: 3

                                                            Row {
                                                                anchors.horizontalCenter: parent.horizontalCenter
                                                                spacing: 5
                                                                Rectangle {
                                                                    width: 18
                                                                    height: 18
                                                                    radius: 9
                                                                    color: monTile.isSel ? theme.accent : Qt.alpha(theme.foreground, 0.18)
                                                                    Label {
                                                                        anchors.centerIn: parent
                                                                        text: Number(monTile.index + 1).toLocaleString(Qt.locale(), "f", 0)
                                                                        textFormat: Text.PlainText
                                                                        font.pixelSize: 10
                                                                        font.bold: true
                                                                        color: monTile.isSel ? theme.accentForeground : theme.foreground
                                                                    }
                                                                }
                                                                Label {
                                                                    anchors.verticalCenter: parent.verticalCenter
                                                                    text: monTile.modelData.name
                                                                    textFormat: Text.PlainText
                                                                    font.pixelSize: 12
                                                                    font.bold: true
                                                                    color: theme.foreground
                                                                }
                                                            }

                                                            Label {
                                                                width: parent.width
                                                                horizontalAlignment: Text.AlignHCenter
                                                                text: monTile.modelData.width + "×" + monTile.modelData.height
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 10
                                                                color: win.mutedText
                                                                elide: Text.ElideRight
                                                            }

                                                            Label {
                                                                width: parent.width
                                                                horizontalAlignment: Text.AlignHCenter
                                                                text: monTile.modelData.scale + "×" + (monTile.modelData.rotationDeg > 0 ? " · " + monTile.modelData.rotationDeg + "°" : "")
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 10
                                                                color: monTile.isSel ? theme.accent : win.mutedText
                                                                elide: Text.ElideRight
                                                            }
                                                        }

                                                        Rectangle {
                                                            anchors.horizontalCenter: parent.horizontalCenter
                                                            anchors.bottom: parent.bottom
                                                            anchors.bottomMargin: 4
                                                            width: Math.min(34, parent.width * 0.35)
                                                            height: 3
                                                            radius: 2
                                                            color: monTile.isSel ? theme.accent : Qt.alpha(theme.foreground, 0.25)
                                                        }

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            preventStealing: true
                                                            cursorShape: monTile.isDragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                                            property real startCanvasX: 0
                                                            property real startCanvasY: 0
                                                            property int startLogX: 0
                                                            property int startLogY: 0

                                                            onPressed: function(mouse) {
                                                                backend.selectMonitor(monTile.modelData.name)
                                                                const pt = mapToItem(displayCanvas, mouse.x, mouse.y)
                                                                startCanvasX = pt.x
                                                                startCanvasY = pt.y
                                                                startLogX = monTile.modelData.x
                                                                startLogY = monTile.modelData.y
                                                                displayCanvas.dragScale = displayCanvas.liveScale
                                                                displayCanvas.dragOffsetX = displayCanvas.liveOffsetX
                                                                displayCanvas.dragOffsetY = displayCanvas.liveOffsetY
                                                                win.draggedMonitor = monTile.modelData.name
                                                            }
                                                            onPositionChanged: function(mouse) {
                                                                if (win.draggedMonitor !== monTile.modelData.name)
                                                                    return
                                                                const pt = mapToItem(displayCanvas, mouse.x, mouse.y)
                                                                const dx = Math.round((pt.x - startCanvasX) / displayCanvas.dragScale)
                                                                const dy = Math.round((pt.y - startCanvasY) / displayCanvas.dragScale)
                                                                const updated = []
                                                                for (let k = 0; k < win.displayDraft.length; ++k) {
                                                                    const copy = Object.assign({}, win.displayDraft[k])
                                                                    if (copy.name === monTile.modelData.name) {
                                                                        copy.x = startLogX + dx
                                                                        copy.y = startLogY + dy
                                                                    }
                                                                    updated.push(copy)
                                                                }
                                                                win.displayDraft = updated
                                                            }
                                                            onReleased: {
                                                                win.draggedMonitor = ""
                                                                win.displayDraft = backend.snapDraftLayout(win.displayDraft)
                                                                win.displayLayoutDirty = true
                                                            }
                                                            onCanceled: {
                                                                win.draggedMonitor = ""
                                                            }
                                                        }
                                                    }
                                                }

                                                ColumnLayout {
                                                    anchors.centerIn: parent
                                                    width: parent.width - 48
                                                    visible: win.displayDraft.length === 0
                                                    spacing: 10
                                                    Label {
                                                        Layout.fillWidth: true
                                                        horizontalAlignment: Text.AlignHCenter
                                                        wrapMode: Text.Wrap
                                                        color: win.mutedText
                                                        textFormat: Text.PlainText
                                                        text: backend.monitors.length === 0
                                                            ? qsTr("Open Opro Settings inside an active Hyprland session to inspect and arrange connected displays.")
                                                            : qsTr("All active outputs are currently mirrored or disabled.")
                                                    }
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                visible: backend.monitors.length > 0
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.preferredWidth: win.compact ? -1 : 260
                                                    text: win.displayLayoutDirty
                                                        ? qsTr("Unsaved arrangement changes — click Apply Layout to commit positions.")
                                                        : qsTr("Drag displays above to snap edges and rearrange physical positions.")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.displayLayoutDirty ? theme.accent : win.mutedText
                                                    horizontalAlignment: Text.AlignLeft
                                                    wrapMode: Text.Wrap
                                                }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton {
                                                        visible: win.displayLayoutDirty
                                                        text: qsTr("Reset")
                                                        onClicked: win.syncDisplayDraft()
                                                    }
                                                    PrimaryButton {
                                                        text: qsTr("Apply Layout")
                                                        enabled: win.displayLayoutDirty && win.displayDraft.length > 1
                                                        onClicked: {
                                                            backend.applyMonitorLayout(win.displayDraft)
                                                            win.displayLayoutDirty = false
                                                        }
                                                    }
                                                }
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                visible: backend.hasExternalMonitor && backend.internalMonitorName.length > 0
                                                spacing: 12
                                                Switch {
                                                    checked: backend.mirrorModeEnabled
                                                    text: qsTr("Mirror internal display")
                                                    onToggled: backend.setMirrorMode(checked)
                                                }
                                                Switch {
                                                    checked: backend.internalMonitorEnabled
                                                    text: qsTr("Enable laptop panel (%1)").arg(backend.internalMonitorName)
                                                    onToggled: backend.setInternalMonitorEnabled(checked)
                                                }
                                            }
                                        }

                                        SectionCard {
                                            visible: backend.monitors.length > 0

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 4
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.preferredWidth: win.compact ? -1 : 200
                                                    text: qsTr("Selected Display")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 15
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Label {
                                                    visible: Boolean(backend.selectedMonitor && backend.selectedMonitor.name)
                                                    Layout.fillWidth: win.compact
                                                    text: backend.selectedMonitor && backend.selectedMonitor.name
                                                        ? qsTr("%1×%2 logical @ (%3, %4)")
                                                            .arg(Number(backend.selectedMonitor.logicalWidth || 0).toLocaleString(Qt.locale(), "f", 0))
                                                            .arg(Number(backend.selectedMonitor.logicalHeight || 0).toLocaleString(Qt.locale(), "f", 0))
                                                            .arg(Number(backend.selectedMonitor.x || 0).toLocaleString(Qt.locale(), "f", 0))
                                                            .arg(Number(backend.selectedMonitor.y || 0).toLocaleString(Qt.locale(), "f", 0))
                                                        : ""
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 12
                                                    color: win.mutedText
                                                    wrapMode: Text.Wrap
                                                }
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Repeater {
                                                    model: backend.monitors
                                                    delegate: ChoiceButton {
                                                        required property var modelData
                                                        text: modelData.name + (modelData.disabled ? " (" + qsTr("Off") + ")" : "")
                                                        activeChoice: backend.selectedMonitorName === modelData.name
                                                        onClicked: backend.selectMonitor(modelData.name)
                                                    }
                                                }
                                            }

                                            Label {
                                                Layout.fillWidth: true
                                                visible: Boolean(backend.selectedMonitor && backend.selectedMonitor.description)
                                                text: backend.selectedMonitor && backend.selectedMonitor.description ? backend.selectedMonitor.description : ""
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedText
                                                horizontalAlignment: Text.AlignLeft
                                                elide: Text.ElideRight
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 10
                                                rowSpacing: 6
                                                Label {
                                                    Layout.preferredWidth: win.compact ? -1 : 150
                                                    text: qsTr("Resolution & Refresh")
                                                    textFormat: Text.PlainText
                                                    color: win.mutedText
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                ComboBox {
                                                    id: modeCombo
                                                    Layout.fillWidth: true
                                                    model: (backend.selectedMonitor && backend.selectedMonitor.availableModes) ? backend.selectedMonitor.availableModes : []
                                                    currentIndex: {
                                                        const modes = model || []
                                                        const cur = backend.selectedMonitor ? backend.selectedMonitor.currentMode : ""
                                                        const idx = modes.indexOf(cur)
                                                        return idx >= 0 ? idx : 0
                                                    }
                                                    contentItem: Label {
                                                        leftPadding: 10
                                                        rightPadding: 10
                                                        text: modeCombo.displayText
                                                        textFormat: Text.PlainText
                                                        font: modeCombo.font
                                                        color: theme.foreground
                                                        horizontalAlignment: Text.AlignLeft
                                                        verticalAlignment: Text.AlignVCenter
                                                        elide: Text.ElideRight
                                                    }
                                                    onActivated: function(idx) {
                                                        if (backend.selectedMonitor && backend.selectedMonitor.name && model[idx])
                                                            backend.applyMonitorMode(backend.selectedMonitor.name, model[idx])
                                                    }
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label {
                                                    Layout.preferredWidth: win.compact ? -1 : 150
                                                    text: qsTr("Display Scale")
                                                    textFormat: Text.PlainText
                                                    color: win.mutedText
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    Repeater {
                                                        model: [1, 1.25, 1.5, 1.6, 2]
                                                        delegate: ChoiceButton {
                                                            required property real modelData
                                                            text: modelData + "×"
                                                            activeChoice: backend.selectedMonitor && Math.abs(Number(backend.selectedMonitor.scale) - modelData) < 0.03
                                                            onClicked: backend.applyMonitorScale(backend.selectedMonitor.name, modelData)
                                                        }
                                                    }
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label {
                                                    Layout.preferredWidth: win.compact ? -1 : 150
                                                    text: qsTr("Orientation")
                                                    textFormat: Text.PlainText
                                                    color: win.mutedText
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    Repeater {
                                                        model: [
                                                            { deg: 0, label: qsTr("Landscape") },
                                                            { deg: 90, label: qsTr("Portrait 90°") },
                                                            { deg: 180, label: qsTr("Flipped 180°") },
                                                            { deg: 270, label: qsTr("Portrait 270°") }
                                                        ]
                                                        delegate: ChoiceButton {
                                                            required property var modelData
                                                            text: modelData.label
                                                            activeChoice: backend.selectedMonitor && Number(backend.selectedMonitor.rotationDeg) === modelData.deg
                                                            onClicked: backend.applyMonitorRotation(backend.selectedMonitor.name, modelData.deg)
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        SectionCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Display Profiles")
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 15
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                ChoiceButton {
                                                    text: qsTr("Open Opro Monitor")
                                                    onClicked: backend.launchSuiteApp("opro-monitor")
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                TextField {
                                                    id: profileNameField
                                                    objectName: "profileNameField"
                                                    Component.onCompleted: oproControls.profileNameField = profileNameField
                                                    Layout.fillWidth: true
                                                    placeholderText: qsTr("Profile name (e.g. Desk Dual, Docked)…")
                                                }
                                                PrimaryButton {
                                                    text: qsTr("Save Layout")
                                                    enabled: profileNameField.text.trim().length > 0 && backend.monitors.length > 0
                                                    onClicked: {
                                                        backend.saveDisplayProfile(profileNameField.text)
                                                        profileNameField.text = ""
                                                    }
                                                }
                                            }

                                            Repeater {
                                                model: backend.displayProfiles
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: 46
                                                    radius: Math.max(6, win.smallRadius > 0 ? win.smallRadius : 6)
                                                    color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.05)

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 12
                                                        anchors.rightMargin: 10
                                                        spacing: 8
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.name
                                                            textFormat: Text.PlainText
                                                            font.bold: true
                                                            horizontalAlignment: Text.AlignLeft
                                                            elide: Text.ElideRight
                                                        }
                                                        Label {
                                                            visible: !win.compact
                                                            text: qsTr("%Ln displays", "", modelData.monitors ? modelData.monitors.length : 0)
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 11
                                                            color: win.mutedText
                                                        }
                                                        ChoiceButton {
                                                            text: qsTr("Apply")
                                                            onClicked: backend.applyDisplayProfile(modelData.name)
                                                        }
                                                        ChoiceButton {
                                                            text: qsTr("Delete")
                                                            onClicked: backend.deleteDisplayProfile(modelData.name)
                                                        }
                                                    }
                                                }
                                            }

                                            Label {
                                                Layout.fillWidth: true
                                                visible: backend.displayProfiles.length === 0
                                                text: qsTr("Save named multi-monitor layouts to switch between docked, desk, or portable setups in one click.")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedText
                                                wrapMode: Text.Wrap
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }

                                        SectionCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label { text: qsTr("Night Light"); font.pixelSize: 15; font.bold: true }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Automatically warm screen colors via hyprsunset between dusk and dawn.")
                                                        wrapMode: Text.Wrap
                                                        color: win.mutedText
                                                        font.pixelSize: 12
                                                    }
                                                }
                                                Switch {
                                                    checked: backend.nightLightEnabled
                                                    text: backend.nightLightEnabled ? qsTr("Warm screen filter enabled") : qsTr("Warm screen filter disabled")
                                                    onToggled: backend.toggleNightLight()
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: qsTr("Schedule Day / Night"); font.pixelSize: 13; font.bold: true }
                                                Switch {
                                                    checked: win.nlScheduled
                                                    onToggled: win.nlScheduled = checked
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 132; text: qsTr("Turn On (Night)"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    Repeater {
                                                        model: [18, 19, 20, 21, 22]
                                                        delegate: ChoiceButton {
                                                            required property int modelData
                                                            text: modelData + ":00"
                                                            activeChoice: win.nlStartHour === modelData
                                                            onClicked: win.nlStartHour = modelData
                                                        }
                                                    }
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 132; text: qsTr("Turn Off (Morning)"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    Repeater {
                                                        model: [6, 7, 8, 9]
                                                        delegate: ChoiceButton {
                                                            required property int modelData
                                                            text: (modelData < 10 ? "0" : "") + modelData + ":00"
                                                            activeChoice: win.nlEndHour === modelData
                                                            onClicked: win.nlEndHour = modelData
                                                        }
                                                    }
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 132; text: qsTr("Warmth"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: qsTr("Warm (3200K)"); activeChoice: win.nlTemp === 3200; onClicked: win.nlTemp = 3200 }
                                                    ChoiceButton { text: qsTr("Balanced (4000K)"); activeChoice: win.nlTemp === 4000; onClicked: win.nlTemp = 4000 }
                                                    ChoiceButton { text: qsTr("Gentle (4500K)"); activeChoice: win.nlTemp === 4500; onClicked: win.nlTemp = 4500 }
                                                }
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                PrimaryButton {
                                                    text: qsTr("Save Schedule")
                                                    onClicked: backend.setNightLightSchedule(win.nlScheduled, win.nlStartHour, win.nlEndHour, win.nlTemp)
                                                }
                                                ChoiceButton {
                                                    text: qsTr("Apply Now")
                                                    onClicked: backend.applyNightLightScheduleNow()
                                                }
                                            }
                                        }

                                        Item { Layout.fillHeight: true }
                                    }
                                }
                            }
                    }
                }

                    // 5: Network & Power
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.currentSection === 5 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    anchors.fill: parent
                                    anchors.margins: win.contentMargin
                                    contentWidth: width
                                    contentHeight: col5.implicitHeight
                                    clip: true

                                    ColumnLayout {
                                        id: col5
                                        width: parent.width
                                        spacing: 18

                                        Label { Layout.fillWidth: true; text: qsTr("Network & Power"); font.pixelSize: 24; font.bold: true }

                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("Power Mode"); font.pixelSize: 15; font.bold: true }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                ChoiceButton { text: qsTr("Power Saver"); activeChoice: backend.powerProfile === "power-saver"; onClicked: backend.setPowerProfile("power-saver") }
                                                ChoiceButton { text: qsTr("Balanced"); activeChoice: backend.powerProfile === "balanced"; onClicked: backend.setPowerProfile("balanced") }
                                                ChoiceButton { text: qsTr("Performance"); activeChoice: backend.powerProfile === "performance"; onClicked: backend.setPowerProfile("performance") }
                                            }

                                            Switch {
                                                checked: backend.stayAwakeEnabled
                                                text: backend.stayAwakeEnabled ? qsTr("Keep computer awake (enabled)") : qsTr("Allow automatic sleep")
                                                onToggled: backend.toggleStayAwake()
                                            }
                                        }

                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("Idle & Lock Timeouts"); font.pixelSize: 15; font.bold: true }
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 130; text: qsTr("Screensaver"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: qsTr("2 min"); activeChoice: backend.idleScreensaverSeconds === 120; onClicked: backend.setIdleTimeouts(120, backend.idleLockSeconds) }
                                                    ChoiceButton { text: qsTr("5 min"); activeChoice: backend.idleScreensaverSeconds === 300; onClicked: backend.setIdleTimeouts(300, backend.idleLockSeconds) }
                                                    ChoiceButton { text: qsTr("10 min"); activeChoice: backend.idleScreensaverSeconds === 600; onClicked: backend.setIdleTimeouts(600, backend.idleLockSeconds) }
                                                    ChoiceButton { text: qsTr("Off"); activeChoice: backend.idleScreensaverSeconds === 0; onClicked: backend.setIdleTimeouts(0, backend.idleLockSeconds) }
                                                }
                                            }
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 130; text: qsTr("Lock after"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: qsTr("5 min"); activeChoice: backend.idleLockSeconds === 300; onClicked: backend.setIdleTimeouts(backend.idleScreensaverSeconds, 300) }
                                                    ChoiceButton { text: qsTr("10 min"); activeChoice: backend.idleLockSeconds === 600; onClicked: backend.setIdleTimeouts(backend.idleScreensaverSeconds, 600) }
                                                    ChoiceButton { text: qsTr("15 min"); activeChoice: backend.idleLockSeconds === 900; onClicked: backend.setIdleTimeouts(backend.idleScreensaverSeconds, 900) }
                                                    ChoiceButton { text: qsTr("30 min"); activeChoice: backend.idleLockSeconds === 1800; onClicked: backend.setIdleTimeouts(backend.idleScreensaverSeconds, 1800) }
                                                }
                                            }
                                            Switch {
                                                checked: backend.lockShowMedia
                                                text: qsTr("Show Media Controls on Lock Screen")
                                                onToggled: backend.setLockShowMedia(checked)
                                            }
                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 192; text: qsTr("Power HUD Confirmation"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: qsTr("Off"); activeChoice: backend.powerConfirmSeconds === 0; onClicked: backend.setPowerConfirmSeconds(0) }
                                                    ChoiceButton { text: qsTr("3 s"); activeChoice: backend.powerConfirmSeconds === 3; onClicked: backend.setPowerConfirmSeconds(3) }
                                                    ChoiceButton { text: qsTr("5 s"); activeChoice: backend.powerConfirmSeconds === 5; onClicked: backend.setPowerConfirmSeconds(5) }
                                                    ChoiceButton { text: qsTr("8 s"); activeChoice: backend.powerConfirmSeconds === 8; onClicked: backend.setPowerConfirmSeconds(8) }
                                                }
                                            }
                                        }

                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("Quick Panels"); font.pixelSize: 15; font.bold: true }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                ChoiceButton { text: qsTr("Wi-Fi & Network"); onClicked: backend.launchSuiteApp("opro-network") }
                                                ChoiceButton { text: qsTr("Bluetooth"); onClicked: backend.launchSuiteApp("opro-devices", ["--bluetooth"]) }
                                                ChoiceButton { text: qsTr("Battery & Power"); onClicked: backend.openPanel("opro.power") }
                                            }
                                        }

                                        Item { Layout.fillHeight: true }
                                    }
                                }
                            }
                    }
                }

                    // 6: Input, Language, Default Apps & Shortcuts
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.currentSection === 6 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    anchors.fill: parent
                                    anchors.margins: win.contentMargin
                                    contentWidth: width
                                    contentHeight: col6.implicitHeight
                                    clip: true

                                    ColumnLayout {
                                        id: col6
                                        width: parent.width
                                        spacing: 14

                                        Label { Layout.fillWidth: true; text: qsTr("Input & Shortcuts"); font.pixelSize: 24; font.bold: true }

                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("Language & Keyboard Layouts"); font.pixelSize: 15; font.bold: true }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 10
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 140; text: qsTr("Display Language"); color: win.mutedText }
                                                ComboBox {
                                                    id: languageBox
                                                    objectName: "languageBox"
                                                    Layout.fillWidth: true
                                                    Layout.preferredWidth: win.compact ? -1 : 280
                                                    Layout.preferredHeight: 36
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

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 6
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 140; text: qsTr("Keyboard Layouts"); color: win.mutedText }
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

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 6
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 140; text: qsTr("Switch Shortcut"); color: win.mutedText }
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
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Label { Layout.fillWidth: true; text: qsTr("Touchpad"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 12
                                                    Switch {
                                                        checked: backend.naturalScroll
                                                        text: qsTr("Natural Scrolling")
                                                        onToggled: backend.setTouchpad(checked, backend.scrollFactor)
                                                    }
                                                    Label { text: qsTr("Speed %1x").arg(backend.scrollFactor.toFixed(1)); color: win.mutedText }
                                                }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    from: 0.2; to: 1.5; stepSize: 0.1
                                                    value: backend.scrollFactor
                                                    onMoved: backend.setTouchpad(backend.naturalScroll, value)
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 140; text: qsTr("Browser"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: "Chromium"; activeChoice: backend.defaultBrowser === "chromium"; onClicked: backend.setDefaultBrowser("chromium") }
                                                    ChoiceButton { text: "Chrome"; activeChoice: backend.defaultBrowser === "chrome"; onClicked: backend.setDefaultBrowser("chrome") }
                                                    ChoiceButton { text: "Firefox"; activeChoice: backend.defaultBrowser === "firefox"; onClicked: backend.setDefaultBrowser("firefox") }
                                                    ChoiceButton { text: "Brave"; activeChoice: backend.defaultBrowser === "brave"; onClicked: backend.setDefaultBrowser("brave") }
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 140; text: qsTr("Terminal"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: "Foot"; activeChoice: backend.defaultTerminal === "foot"; onClicked: backend.setDefaultTerminal("foot") }
                                                    ChoiceButton { text: "Ghostty"; activeChoice: backend.defaultTerminal === "ghostty"; onClicked: backend.setDefaultTerminal("ghostty") }
                                                    ChoiceButton { text: "Kitty"; activeChoice: backend.defaultTerminal === "kitty"; onClicked: backend.setDefaultTerminal("kitty") }
                                                    ChoiceButton { text: "Alacritty"; activeChoice: backend.defaultTerminal === "alacritty"; onClicked: backend.setDefaultTerminal("alacritty") }
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.compact ? 1 : 2
                                                columnSpacing: 8
                                                rowSpacing: 6
                                                Label { Layout.preferredWidth: win.compact ? -1 : 140; text: qsTr("Editor"); color: win.mutedText }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton { text: "Plain"; activeChoice: backend.defaultEditor === "plain"; onClicked: backend.setDefaultEditor("plain") }
                                                    ChoiceButton { text: "VS Code"; activeChoice: backend.defaultEditor === "code"; onClicked: backend.setDefaultEditor("code") }
                                                    ChoiceButton { text: "Zed"; activeChoice: backend.defaultEditor === "zed"; onClicked: backend.setDefaultEditor("zed") }
                                                    ChoiceButton { text: "Neovim"; activeChoice: backend.defaultEditor === "nvim"; onClicked: backend.setDefaultEditor("nvim") }
                                                }
                                            }
                                        }

                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("Default File Associations"); font.pixelSize: 15; font.bold: true }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Choose which application opens each file type (~/.config/mimeapps.list).")
                                                wrapMode: Text.Wrap
                                                color: win.mutedText
                                                font.pixelSize: 12
                                            }

                                            Repeater {
                                                model: backend.fileAssociations
                                                delegate: ColumnLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 4

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 10
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: win.assocCategoryLabel(modelData.id)
                                                            textFormat: Text.PlainText
                                                            font.bold: true
                                                            font.pixelSize: 13
                                                        }
                                                        Label {
                                                            text: modelData.primaryMime || ""
                                                            textFormat: Text.PlainText
                                                            color: win.mutedText
                                                            font.family: "monospace"
                                                            font.pixelSize: 11
                                                            elide: Text.ElideRight
                                                        }
                                                    }

                                                    ComboBox {
                                                        Layout.fillWidth: true
                                                        enabled: modelData.candidates && modelData.candidates.length > 0
                                                        model: modelData.candidates || []
                                                        textRole: "name"
                                                        currentIndex: win.candidateIndex(modelData.candidates, modelData.currentDesktopId)
                                                        onActivated: function(idx) {
                                                            const cands = modelData.candidates || []
                                                            if (idx >= 0 && idx < cands.length)
                                                                backend.setFileAssociation(modelData.id, cands[idx].desktopId)
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        SectionCard {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Label { text: qsTr("Login Startup Apps"); font.pixelSize: 15; font.bold: true }
                                                Rectangle {
                                                    implicitWidth: startupCountLbl.implicitWidth + 14
                                                    implicitHeight: 22
                                                    radius: 11
                                                    color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.16)
                                                    Label {
                                                        id: startupCountLbl
                                                        anchors.centerIn: parent
                                                        text: String(backend.startupApps.length)
                                                        textFormat: Text.PlainText
                                                        font.pixelSize: 11
                                                        font.bold: true
                                                        color: theme.accent
                                                    }
                                                }
                                                Item { Layout.fillWidth: true }
                                                ChoiceButton {
                                                    text: qsTr("Add Custom…")
                                                    onClicked: addStartupDialog.open()
                                                }
                                            }

                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Apps and commands started automatically when your desktop session begins.")
                                                wrapMode: Text.Wrap
                                                color: win.mutedText
                                                font.pixelSize: 12
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                ComboBox {
                                                    id: startupAppPicker
                                                    Layout.fillWidth: true
                                                    enabled: backend.installedApps.length > 0
                                                    model: backend.installedApps
                                                    textRole: "name"
                                                }
                                                PrimaryButton {
                                                    text: qsTr("Add App")
                                                    enabled: backend.installedApps.length > 0 && startupAppPicker.currentIndex >= 0
                                                    onClicked: {
                                                        const idx = startupAppPicker.currentIndex
                                                        if (idx >= 0 && idx < backend.installedApps.length)
                                                            backend.addStartupAppFromInstalled(backend.installedApps[idx].id)
                                                    }
                                                }
                                            }

                                            Label {
                                                Layout.fillWidth: true
                                                visible: backend.startupApps.length === 0
                                                text: qsTr("No login startup entries configured yet.")
                                                color: win.mutedText
                                                font.pixelSize: 12
                                            }

                                            Repeater {
                                                model: backend.startupApps
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: startupRow.implicitHeight + 16
                                                    radius: 8
                                                    color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04)
                                                    border.width: 1
                                                    border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.30)

                                                    RowLayout {
                                                        id: startupRow
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 12
                                                        anchors.rightMargin: 12
                                                        anchors.topMargin: 8
                                                        anchors.bottomMargin: 8
                                                        spacing: 10

                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 2
                                                            RowLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 8
                                                                Label {
                                                                    text: modelData.name || ""
                                                                    textFormat: Text.PlainText
                                                                    font.bold: true
                                                                    font.pixelSize: 13
                                                                    elide: Text.ElideRight
                                                                }
                                                                Rectangle {
                                                                    implicitWidth: srcLbl.implicitWidth + 12
                                                                    implicitHeight: 20
                                                                    radius: 6
                                                                    color: modelData.source === "user"
                                                                        ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.16)
                                                                        : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                                                                    Label {
                                                                        id: srcLbl
                                                                        anchors.centerIn: parent
                                                                        text: win.startupSourceLabel(modelData.source)
                                                                        textFormat: Text.PlainText
                                                                        font.pixelSize: 10
                                                                        font.bold: true
                                                                        color: modelData.source === "user" ? theme.accent : win.mutedText
                                                                    }
                                                                }
                                                            }
                                                            Label {
                                                                Layout.fillWidth: true
                                                                text: modelData.exec || modelData.comment || ""
                                                                textFormat: Text.PlainText
                                                                font.family: modelData.exec ? "monospace" : ""
                                                                font.pixelSize: 11
                                                                color: win.mutedText
                                                                elide: Text.ElideRight
                                                            }
                                                        }

                                                        Switch {
                                                            checked: !!modelData.enabled
                                                            onToggled: backend.setStartupAppEnabled(modelData.id, checked)
                                                        }

                                                        ChoiceButton {
                                                            visible: !!modelData.removable
                                                            text: qsTr("Remove")
                                                            onClicked: backend.removeStartupApp(modelData.id)
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // Touchpad Gestures Editor
                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("Touchpad Gestures"); font.pixelSize: 15; font.bold: true }
                                            Label { Layout.fillWidth: true; text: qsTr("Customize multi-finger swipe actions. Changes reload Hyprland live."); color: win.mutedText; font.pixelSize: 12; wrapMode: Text.Wrap }

                                            Repeater {
                                                model: [
                                                    { slot: "3up", title: qsTr("3-Finger Swipe Up"), current: backend.gesture3Up },
                                                    { slot: "3down", title: qsTr("3-Finger Swipe Down"), current: backend.gesture3Down },
                                                    { slot: "4up", title: qsTr("4-Finger Swipe Up"), current: backend.gesture4Up }
                                                ]
                                                delegate: ColumnLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    Label { Layout.fillWidth: true; text: modelData.title; color: win.mutedText; wrapMode: Text.Wrap }
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 6
                                                        ChoiceButton { text: qsTr("Overview"); activeChoice: modelData.current === "overview"; onClicked: backend.setGestureAction(modelData.slot, "overview") }
                                                        ChoiceButton { text: qsTr("Launcher"); activeChoice: modelData.current === "launcher"; onClicked: backend.setGestureAction(modelData.slot, "launcher") }
                                                        ChoiceButton { text: qsTr("Drawer"); activeChoice: modelData.current === "drawer"; onClicked: backend.setGestureAction(modelData.slot, "drawer") }
                                                        ChoiceButton { text: qsTr("Capture"); activeChoice: modelData.current === "capture"; onClicked: backend.setGestureAction(modelData.slot, "capture") }
                                                        ChoiceButton { text: qsTr("Off"); activeChoice: modelData.current === "off"; onClicked: backend.setGestureAction(modelData.slot, "off") }
                                                    }
                                                }
                                            }
                                        }

                                        // Custom Shortcuts Editor
                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("Custom Shortcuts"); font.pixelSize: 15; font.bold: true }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: win.width < 960 ? 1 : 4
                                                columnSpacing: 8
                                                rowSpacing: 8
                                                TextField { id: customKeyField; Layout.fillWidth: win.width < 960; Layout.preferredWidth: win.width < 960 ? -1 : 160; placeholderText: qsTr("Super + Shift + C") }
                                                TextField { id: customLabelField; Layout.fillWidth: win.width < 960; Layout.preferredWidth: win.width < 960 ? -1 : 150; placeholderText: qsTr("Label") }
                                                TextField { id: customCmdField; Layout.fillWidth: true; placeholderText: qsTr("Command to run…") }
                                                PrimaryButton {
                                                    Layout.fillWidth: win.width < 960
                                                    text: qsTr("+ Add")
                                                    enabled: customKeyField.text.trim().length > 0 && customCmdField.text.trim().length > 0
                                                    onClicked: {
                                                        backend.addCustomShortcut(customKeyField.text, customLabelField.text, customCmdField.text)
                                                        customKeyField.text = ""
                                                        customLabelField.text = ""
                                                        customCmdField.text = ""
                                                    }
                                                }
                                            }

                                            Repeater {
                                                model: backend.customShortcuts
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: customRowCol.implicitHeight + 20
                                                    radius: 8
                                                    color: win.surfaceColor
                                                    border.width: 1
                                                    border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.35)

                                                    ColumnLayout {
                                                        id: customRowCol
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        anchors.top: parent.top
                                                        anchors.margins: 10
                                                        spacing: 6

                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            Label { Layout.fillWidth: true; text: modelData.label || modelData.keys; font.bold: true; elide: Text.ElideRight }
                                                            Rectangle {
                                                                implicitWidth: ckLbl.implicitWidth + 14
                                                                implicitHeight: 22
                                                                radius: 6
                                                                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                                                                Label { id: ckLbl; anchors.centerIn: parent; text: modelData.keys; font.pixelSize: 11; font.bold: true }
                                                            }
                                                            ChoiceButton { text: qsTr("Remove"); onClicked: backend.removeCustomShortcut(modelData.id) }
                                                        }

                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.command || ""
                                                            font.family: "monospace"
                                                            font.pixelSize: 11
                                                            color: win.mutedText
                                                            elide: Text.ElideRight
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        TextField {
                                            id: shortcutFilter
                                            objectName: "shortcutFilter"
                                            Component.onCompleted: oproControls.shortcutFilter = shortcutFilter
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Filter shortcuts…")
                                            onTextChanged: win.shortcutQuery = text
                                        }

                                        ListView {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 280
                                            clip: true
                                            spacing: 6
                                            model: [
                                                { keys: "Super + Space", action: qsTr("Open Opro Launcher (Apps, Windows, Commands, Math)") },
                                                { keys: "Alt + Tab", action: qsTr("Live Window Switcher Carousel") },
                                                { keys: "Super + Tab", action: qsTr("Mission Control / Workspace Overview") },
                                                { keys: "Super + N", action: qsTr("Open Notifications & Widgets Drawer") },
                                                { keys: "Super + Z", action: qsTr("Open Snap Layouts HUD") },
                                                { keys: "Super + Esc", action: qsTr("Open Power & Session HUD") },
                                                { keys: "Super + Shift + V", action: qsTr("Open Visual Clipboard Manager") },
                                                { keys: "Super + I / Super + ,", action: qsTr("Open Opro Settings") },
                                                { keys: "Super + E", action: qsTr("Open File Manager") },
                                                { keys: "Super + L", action: qsTr("Lock Screen") },
                                                { keys: "Super + Shift + S", action: qsTr("Open Capture & Record Studio") },
                                                { keys: "Super + M", action: qsTr("Minimize Active Window to Dock") },
                                                { keys: "Super + Q", action: qsTr("Close Active Window") },
                                                { keys: "Super + T", action: qsTr("Toggle Floating / Tiling on Window") },
                                                { keys: "Super + Alt + L", action: qsTr("Cycle Workspace Layout (Tile / Float / Scroll)") },
                                                { keys: "Ctrl + Shift + Esc", action: qsTr("Open System Monitor") }
                                            ].filter(function(item) {
                                                var q = win.shortcutQuery.trim().toLowerCase()
                                                return q === "" || item.keys.toLowerCase().indexOf(q) !== -1 || item.action.toLowerCase().indexOf(q) !== -1
                                            })

                                            delegate: Rectangle {
                                                id: shortcutDelegate
                                                required property var modelData
                                                width: ListView.view ? ListView.view.width : 0
                                                height: 42
                                                radius: 8
                                                color: win.surfaceColor
                                                border.width: 1
                                                border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.35)

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 14
                                                    anchors.rightMargin: 14
                                                    spacing: 8
                                                    Label { Layout.fillWidth: true; text: modelData.action; elide: Text.ElideRight }
                                                    Rectangle {
                                                        readonly property real maxBadgeWidth: Math.max(96, shortcutDelegate.width * 0.5)
                                                        Layout.preferredWidth: Math.min(keyLbl.implicitWidth + 16, maxBadgeWidth)
                                                        Layout.preferredHeight: 24
                                                        radius: 6
                                                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                                                        Label {
                                                            id: keyLbl
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 8
                                                            anchors.rightMargin: 8
                                                            verticalAlignment: Text.AlignVCenter
                                                            horizontalAlignment: Text.AlignHCenter
                                                            text: modelData.keys
                                                            font.pixelSize: 11
                                                            font.bold: true
                                                            elide: Text.ElideRight
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Item { Layout.fillHeight: true }
                                    }
                                }
                            }
                    }
                }

                    // 7: System & Reset + Doctor
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.currentSection === 7 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    anchors.fill: parent
                                    anchors.margins: win.contentMargin
                                    contentWidth: width
                                    contentHeight: col7.implicitHeight
                                    clip: true

                                    ColumnLayout {
                                        id: col7
                                        width: parent.width
                                        spacing: 18

                                        OproSectionHeader {
                                            titleText: qsTr("System & Reset")
                                            titleSize: 24
                                            mutedColor: win.mutedText
                                        }

                                        SectionCard {
                                            Label { Layout.fillWidth: true; text: qsTr("About This System"); font.pixelSize: 15; font.bold: true }
                                            Label { Layout.fillWidth: true; text: qsTr("Opro version: %1").arg(backend.oproVersion); color: win.mutedText }
                                            Label { Layout.fillWidth: true; text: qsTr("Platform: %1").arg(backend.platformLabel); color: win.mutedText }
                                            Label { Layout.fillWidth: true; text: qsTr("Active preset: %1").arg(backend.activePreset); color: win.mutedText }
                                            Label { Layout.fillWidth: true; text: qsTr("Active theme: %1").arg(backend.activeTheme); color: win.mutedText }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                ChoiceButton { text: qsTr("Run Health Check"); onClicked: backend.runDoctor() }
                                                ChoiceButton { text: qsTr("Open Welcome Tour"); onClicked: { win.welcomeStep = 0; welcomeDialog.open() } }
                                            }
                                        }

                                        SectionCard {
                                            id: updatesCard
                                            property bool logExpanded: false
                                            function fmtElapsed(sec) {
                                                var s = Math.max(0, Math.floor(Number(sec) || 0))
                                                var m = Math.floor(s / 60)
                                                var r = s % 60
                                                return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("System & Opro Updates")
                                                    font.pixelSize: 15
                                                    font.bold: true
                                                }
                                                Rectangle {
                                                    radius: 999
                                                    implicitHeight: 24
                                                    implicitWidth: updBadgeLbl.implicitWidth + 18
                                                    color: backend.hasAnyUpdates
                                                        ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.20)
                                                        : (backend.updateState === "error"
                                                            ? Qt.rgba(0.95, 0.35, 0.35, 0.18)
                                                            : (backend.updateState === "up-to-date" || backend.updateState === "updated"
                                                                ? Qt.rgba(0.30, 0.85, 0.56, 0.18)
                                                                : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.10)))
                                                    Label {
                                                        id: updBadgeLbl
                                                        anchors.centerIn: parent
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: backend.hasAnyUpdates
                                                            ? theme.accent
                                                            : (backend.updateState === "error" ? "#ff7b7b" : (backend.updateState === "up-to-date" || backend.updateState === "updated" ? "#4cd98e" : win.mutedText))
                                                        text: {
                                                            if (backend.updateState === "checking") return qsTr("Checking…")
                                                            if (backend.updateState === "updating") return qsTr("Updating…")
                                                            if (backend.hasAnyUpdates) return qsTr("%1 pending").arg(backend.totalUpdatesCount)
                                                            if (backend.updateState === "updated") return qsTr("Updated")
                                                            if (backend.updateState === "error") return qsTr("Check failed")
                                                            if (backend.updateState === "up-to-date") return qsTr("Up to date")
                                                            return qsTr("v%1").arg(backend.oproVersion)
                                                        }
                                                    }
                                                }
                                            }

                                            // Opro Suite sub-row
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Label {
                                                    text: qsTr("Opro Suite")
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    wrapMode: Text.Wrap
                                                    color: win.mutedText
                                                    font.pixelSize: 12
                                                    text: {
                                                        if (backend.updateState === "checking") return qsTr("Checking GitHub releases for a newer version of Opro…")
                                                        if (backend.updateState === "updating") return qsTr("Downloading and installing Opro v%1. Your preset, themes, and custom settings will be preserved.").arg(backend.latestOproVersion)
                                                        if (backend.updateState === "available") return qsTr("Opro v%1 is available (you have v%2).").arg(backend.latestOproVersion).arg(backend.oproVersion)
                                                        if (backend.updateState === "updated") return qsTr("Updated cleanly! Restart Opro Settings to load the new version.")
                                                        if (backend.updateState === "error") return backend.updateSummary !== "" ? backend.updateSummary : qsTr("Couldn't check for updates right now. Check your internet connection and try again.")
                                                        if (backend.updateState === "up-to-date") return qsTr("You're running the latest version of Opro (v%1).").arg(backend.oproVersion)
                                                        return qsTr("Installed: v%1").arg(backend.oproVersion)
                                                    }
                                                }
                                            }

                                            // System Packages sub-row
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Label {
                                                    text: qsTr("System Packages")
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    wrapMode: Text.Wrap
                                                    color: backend.systemUpdatesCount > 0 ? theme.foreground : win.mutedText
                                                    font.pixelSize: 12
                                                    text: {
                                                        if (backend.systemUpdatesCount > 0) {
                                                            var pmTxt = backend.systemPackageManager !== "" ? (" (" + backend.systemPackageManager + ")") : ""
                                                            var brkTxt = backend.systemUpdateSummary !== "" ? (" · " + backend.systemUpdateSummary) : ""
                                                            return qsTr("%1 update(s) available").arg(backend.systemUpdatesCount) + pmTxt + brkTxt
                                                        }
                                                        if (backend.updateState === "up-to-date" || backend.updateState === "available")
                                                            return qsTr("System packages are up to date")
                                                        return qsTr("Works across Arch, Fedora, Debian/Ubuntu, and openSUSE.")
                                                    }
                                                }
                                            }

                                            Label {
                                                Layout.fillWidth: true
                                                visible: backend.updateState === "available" && backend.updateSummary !== ""
                                                wrapMode: Text.Wrap
                                                color: theme.foreground
                                                font.pixelSize: 12
                                                text: backend.updateSummary
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                PrimaryButton {
                                                    enabled: !backend.updateRunning
                                                    text: backend.updateRunning
                                                        ? qsTr("Updating…")
                                                        : backend.updateButtonLabel
                                                    onClicked: {
                                                        updatesCard.logExpanded = false
                                                        backend.runUnifiedUpdate()
                                                    }
                                                }
                                                PrimaryButton {
                                                    visible: backend.updateState === "updated"
                                                    text: qsTr("Restart Opro Settings")
                                                    onClicked: backend.restartApp()
                                                }
                                                ChoiceButton {
                                                    visible: backend.updateState === "updated" && backend.updateRebootRequired
                                                    text: qsTr("Reboot Now")
                                                    onClicked: backend.rebootSystem()
                                                }
                                                ChoiceButton {
                                                    visible: backend.updateRunning
                                                    text: qsTr("Cancel")
                                                    onClicked: backend.cancelUnifiedUpdate()
                                                }
                                                ChoiceButton {
                                                    enabled: !backend.updateChecking && !backend.updateRunning
                                                    text: backend.updateChecking ? qsTr("Checking…") : qsTr("Check for Updates")
                                                    onClicked: backend.checkForOproUpdates(false)
                                                }
                                                ChoiceButton {
                                                    visible: backend.updateReleaseUrl !== ""
                                                    text: qsTr("Release Notes")
                                                    onClicked: backend.openUpdateReleaseNotes()
                                                }
                                            }

                                            // Polished live progress panel
                                            Rectangle {
                                                Layout.fillWidth: true
                                                visible: backend.updateRunning || backend.updateProgress > 0
                                                implicitHeight: updProgCol.implicitHeight + 20
                                                radius: win.smallRadius + 4
                                                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.04 : 0.06)
                                                border.width: 1
                                                border.color: backend.updateState === "error"
                                                    ? Qt.rgba(0.95, 0.35, 0.35, 0.38)
                                                    : Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, backend.updateRunning ? 0.38 : 0.22)

                                                ColumnLayout {
                                                    id: updProgCol
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: 10
                                                    spacing: 8

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 8
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: backend.updateStepLabel !== "" ? backend.updateStepLabel : qsTr("Updating…")
                                                            font.pixelSize: 12
                                                            font.weight: Font.DemiBold
                                                            elide: Text.ElideRight
                                                        }
                                                        Label {
                                                            visible: backend.updateRunning || backend.updateElapsedSeconds > 0
                                                            text: updatesCard.fmtElapsed(backend.updateElapsedSeconds)
                                                            color: win.mutedText
                                                            font.family: "monospace"
                                                            font.pixelSize: 11
                                                        }
                                                        Label {
                                                            text: Math.round(backend.updateProgress * 100) + "%"
                                                            color: backend.updateState === "error" ? "#ff7b7b" : theme.accent
                                                            font.pixelSize: 12
                                                            font.bold: true
                                                        }
                                                    }

                                                    Rectangle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: 8
                                                        radius: 4
                                                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.12)
                                                        clip: true
                                                        Rectangle {
                                                            id: updBarFill
                                                            height: parent.height
                                                            radius: 4
                                                            width: Math.max(parent.width * Math.max(0, Math.min(1, backend.updateProgress)), backend.updateRunning ? 16 : 0)
                                                            color: backend.updateState === "error" ? "#ff7b7b" : (backend.updateState === "updated" ? "#4cd98e" : theme.accent)
                                                            Behavior on width { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                                                        }
                                                    }

                                                    Flow {
                                                        Layout.fillWidth: true
                                                        visible: backend.updatePhases.length > 0
                                                        spacing: 6
                                                        Repeater {
                                                            model: backend.updatePhases
                                                            delegate: Rectangle {
                                                                required property var modelData
                                                                readonly property string st: modelData.state || "pending"
                                                                radius: 999
                                                                implicitHeight: 20
                                                                implicitWidth: phRow.implicitWidth + 14
                                                                color: st === "done" ? Qt.rgba(0.30, 0.85, 0.56, 0.18)
                                                                     : (st === "active" ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.22)
                                                                     : (st === "error" ? Qt.rgba(0.95, 0.35, 0.35, 0.20)
                                                                     : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.07)))
                                                                Row {
                                                                    id: phRow
                                                                    anchors.centerIn: parent
                                                                    spacing: 4
                                                                    Label {
                                                                        visible: st === "done" || st === "error" || st === "active"
                                                                        text: st === "done" ? "✓" : (st === "error" ? "✕" : "•")
                                                                        font.pixelSize: 10
                                                                        font.bold: true
                                                                        color: st === "done" ? "#4cd98e" : (st === "error" ? "#ff7b7b" : theme.accent)
                                                                    }
                                                                    Label {
                                                                        text: modelData.label
                                                                        font.pixelSize: 10
                                                                        font.weight: st === "active" ? Font.DemiBold : Font.Normal
                                                                        color: st === "pending" ? win.mutedText : theme.foreground
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                visible: backend.updateLog !== ""
                                                ChoiceButton {
                                                    text: (updatesCard.logExpanded || backend.updateState === "error") ? qsTr("Hide log") : qsTr("Show log")
                                                    onClicked: updatesCard.logExpanded = !(updatesCard.logExpanded || backend.updateState === "error")
                                                }
                                                Item { Layout.fillWidth: true }
                                            }

                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 140
                                                visible: backend.updateLog !== "" && (updatesCard.logExpanded || backend.updateState === "error")
                                                radius: win.smallRadius + 4
                                                color: Qt.rgba(0, 0, 0, theme.light ? 0.06 : 0.35)
                                                border.width: 1
                                                border.color: win.hairlineColor
                                                clip: true
                                                Flickable {
                                                    id: updLogFlick
                                                    anchors.fill: parent
                                                    anchors.margins: 10
                                                    contentWidth: width
                                                    contentHeight: updLogLbl.implicitHeight
                                                    boundsBehavior: Flickable.StopAtBounds
                                                    Label {
                                                        id: updLogLbl
                                                        width: updLogFlick.width
                                                        text: backend.updateLog
                                                        textFormat: Text.PlainText
                                                        wrapMode: Text.WrapAnywhere
                                                        font.family: "monospace"
                                                        font.pixelSize: 11
                                                        color: theme.foreground
                                                        onImplicitHeightChanged: {
                                                            if (updLogFlick.contentHeight > updLogFlick.height)
                                                                updLogFlick.contentY = updLogFlick.contentHeight - updLogFlick.height
                                                        }
                                                    }
                                                }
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
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: qsTr("Backup & Profile Portability"); font.pixelSize: 15; font.bold: true }
                                                ChoiceButton { text: qsTr("Open Opro Backup"); onClicked: backend.launchSuiteApp("opro-backup") }
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Export your preset, effects, language, custom theme, and dock pins to a single archive, or restore on another machine.")
                                                wrapMode: Text.Wrap
                                                color: win.mutedText
                                                font.pixelSize: 12
                                            }

                                            Flow {
                                                Layout.fillWidth: true; spacing: 10
                                                PrimaryButton { text: qsTr("Export Setup (.tar.gz)"); onClicked: backend.exportProfile() }
                                                ChoiceButton {
                                                    text: qsTr("Export To…")
                                                    onClicked: filePicker.pickDirectory("exportProfile", qsTr("Choose Export Folder"), "")
                                                }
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

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                TextField {
                                                    id: importPathField
                                                    objectName: "importPathField"
                                                    Component.onCompleted: oproControls.importPathField = importPathField
                                                    Layout.fillWidth: true
                                                    placeholderText: qsTr("Path to opro-profile-*.tar.gz…")
                                                }
                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ChoiceButton {
                                                        text: qsTr("Browse…")
                                                        onClicked: filePicker.pickFile("importProfile", qsTr("Choose Profile Archive"), "")
                                                    }
                                                    ChoiceButton {
                                                        text: qsTr("Import & Restore")
                                                        activeChoice: importPathField.text.trim().length > 0
                                                        onClicked: backend.importProfile(importPathField.text)
                                                    }
                                                }
                                            }
                                        }

                                        Item { Layout.fillHeight: true }
                                    }
                                }
                            }
                    }
                }
                }
            }

            // Bottom feedback bar
            OproStatusBanner {
                showBusy: backend.busy
                showDismiss: !backend.busy
                messageText: backend.errorMessage !== "" ? backend.errorMessage : backend.statusMessage
                isError: backend.errorMessage !== ""
                tone: backend.errorMessage !== "" ? "error" : "info"
                dismissLabel: qsTr("Dismiss")
                borderColor: win.hairlineColor
                onDismissed: backend.clearFeedback()
            }
        }
    }

    Dialog {
        id: helpDialog
        objectName: "helpDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Keyboard Shortcuts")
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
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, theme.light ? 0.36 : 0.62)
        }
        background: Rectangle {
            color: theme.background
            border.width: 1
            border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.7)
            radius: Math.max(12, win.cardRadius + 2)
        }
        onOpened: {
            win.welcomeStep = 0
            win.welcomeComboFocused = false
        }
        onClosed: win.welcomeComboFocused = false

        Item {
            implicitWidth: Math.min(720, win.width - 72)
            implicitHeight: welcomeCol.implicitHeight
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            ColumnLayout {
                id: welcomeCol
                anchors.fill: parent
                spacing: 14

                // Top 4-step progress bar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: {
                            var _l = translator.language
                            return [
                                { idx: 0, label: qsTr("1. Layout") },
                                { idx: 1, label: qsTr("2. Look") },
                                { idx: 2, label: qsTr("3. Safety & Suite") },
                                { idx: 3, label: qsTr("4. Shortcuts") }
                            ]
                        }

                        delegate: Rectangle {
                            required property var modelData
                            objectName: "welcomeStepTab_" + modelData.idx
                            readonly property bool activeStep: win.welcomeStep === modelData.idx
                            readonly property bool doneStep: win.welcomeStep > modelData.idx
                            Layout.fillWidth: true
                            Layout.preferredHeight: 30
                            radius: 8
                            activeFocusOnTab: true
                            color: activeStep
                                ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.22)
                                : (doneStep
                                    ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.10)
                                    : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.05))
                            border.width: (activeStep || activeFocus) ? 2 : 1
                            border.color: (activeStep || activeFocus) ? theme.accent : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.35)

                            Accessible.role: Accessible.PageTab
                            Accessible.name: modelData.label
                            Accessible.selectable: true
                            Accessible.selected: activeStep
                            Accessible.focusable: true

                            Keys.onReturnPressed: function(event) { event.accepted = true; win.welcomeStep = modelData.idx }
                            Keys.onEnterPressed: function(event) { event.accepted = true; win.welcomeStep = modelData.idx }
                            Keys.onSpacePressed: function(event) { event.accepted = true; win.welcomeStep = modelData.idx }

                            Label {
                                anchors.centerIn: parent
                                text: modelData.label
                                textFormat: Text.PlainText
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

                // 4-step scrollable container (fits tightly per step and scales down at 800x540)
                ScrollView {
                    Layout.fillWidth: true
                    readonly property real activeStepHeight: (welcomeStack.children[win.welcomeStep] && welcomeStack.children[win.welcomeStep].implicitHeight > 0)
                        ? welcomeStack.children[win.welcomeStep].implicitHeight
                        : welcomeStack.implicitHeight
                    Layout.preferredHeight: Math.min(activeStepHeight, Math.max(240, win.height - 220))
                    contentWidth: availableWidth
                    clip: true

                    StackLayout {
                        id: welcomeStack
                        objectName: "welcomeStack"
                        width: parent.width
                        currentIndex: win.welcomeStep

                        // Step 0: Where are you coming from?
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: (welcomeDialog.opened && win.welcomeStep === 0) || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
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
                                        spacing: 10

                                        Label {
                                            text: qsTr("Display Language")
                                            color: win.mutedText
                                            font.pixelSize: 12
                                        }

                                        ComboBox {
                                            id: welcomeLanguageBox
                                            objectName: "welcomeLanguageBox"
                                            Layout.preferredWidth: Math.min(240, Math.max(160, win.width * 0.3))
                                            Layout.preferredHeight: 32
                                            model: backend.availableLanguages
                                            textRole: "label"
                                            currentIndex: win.languageIndexForCode(backend.activeLanguage)
                                            Accessible.name: qsTr("Display Language")
                                            function syncComboFocus() {
                                                win.welcomeComboFocused = activeFocus || (popup && popup.visible)
                                            }
                                            onActiveFocusChanged: syncComboFocus()
                                            onActivated: function(idx) {
                                                if (idx >= 0 && idx < backend.availableLanguages.length)
                                                    backend.setLanguage(backend.availableLanguages[idx].code)
                                            }
                                            Connections {
                                                target: welcomeLanguageBox.popup
                                                function onVisibleChanged() { welcomeLanguageBox.syncComboFocus() }
                                            }
                                            Connections {
                                                target: backend
                                                function onStateChanged() {
                                                    welcomeLanguageBox.currentIndex = win.languageIndexForCode(backend.activeLanguage)
                                                }
                                            }
                                        }

                                        Item { Layout.fillWidth: true }
                                    }

                                    GridLayout {
                                        Layout.fillWidth: true
                                        columns: win.compact ? 1 : 3
                                        columnSpacing: 12
                                        rowSpacing: 12

                                        Repeater {
                                            model: {
                                                var _l = translator.language
                                                return [
                                                    { id: "hybrid", title: qsTr("Hybrid"), desc: qsTr("Floating top bar + auto-hide dock + best of both.") },
                                                    { id: "macos", title: qsTr("macOS"), desc: qsTr("Top menu bar, traffic-light controls, Spotlight & dock.") },
                                                    { id: "windows", title: qsTr("Windows 11"), desc: qsTr("Centered bottom taskbar, Start menu & 2-line clock.") }
                                                ]
                                            }

                                            delegate: Rectangle {
                                                required property var modelData
                                                objectName: "welcomePresetCard_" + modelData.id
                                                readonly property bool selected: backend.activePreset === modelData.id
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 158
                                                radius: win.cardRadius
                                                activeFocusOnTab: true
                                                color: selected
                                                    ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.14)
                                                    : win.surfaceColor
                                                border.width: (selected || activeFocus) ? 2 : 1
                                                border.color: (selected || activeFocus)
                                                    ? theme.accent
                                                    : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.45)

                                                Accessible.role: Accessible.RadioButton
                                                Accessible.name: modelData.title
                                                Accessible.description: modelData.desc
                                                Accessible.checkable: true
                                                Accessible.checked: selected
                                                Accessible.focusable: true

                                                Keys.onReturnPressed: function(event) { event.accepted = true; backend.applyPreset(modelData.id) }
                                                Keys.onEnterPressed: function(event) { event.accepted = true; backend.applyPreset(modelData.id) }
                                                Keys.onSpacePressed: function(event) { event.accepted = true; backend.applyPreset(modelData.id) }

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
                    }
                }

                        // Step 1: Pick your look
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: (welcomeDialog.opened && win.welcomeStep === 1) || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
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
                                        columns: win.compact ? 1 : 2
                                        columnSpacing: 12
                                        rowSpacing: 12

                                        Repeater {
                                            model: win.splitFamilies(backend.themeFamilies, true)

                                            delegate: Rectangle {
                                                id: welFamCard
                                                required property var modelData
                                                readonly property var darkV: modelData.dark || ({})
                                                readonly property var lightV: modelData.light || ({})
                                                readonly property bool selected: Boolean(modelData.isActive)
                                                readonly property bool selectedLight: selected && modelData.activeMode === "light"
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 88
                                                radius: win.cardRadius
                                                color: darkV.background || "#0f121a"
                                                border.width: selected ? 2 : 1
                                                border.color: selected
                                                    ? (selectedLight ? (lightV.accent || "#1d63eb") : (darkV.accent || "#5e9eff"))
                                                    : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.24)

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    spacing: 10

                                                    Row {
                                                        spacing: -8
                                                        Rectangle { width: 24; height: 24; radius: 12; color: welFamCard.darkV.accent || "#5e9eff"; border.width: 1; border.color: "#0b0e14" }
                                                        Rectangle { width: 24; height: 24; radius: 12; color: welFamCard.lightV.accent || "#1d63eb"; border.width: 1; border.color: "#ffffff" }
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Label { Layout.fillWidth: true; text: welFamCard.modelData.name; color: welFamCard.darkV.foreground || "#eef2fa"; font.pixelSize: 14; font.bold: true }
                                                        Label { Layout.fillWidth: true; text: qsTr("Dark & Light"); color: welFamCard.darkV.foreground || "#eef2fa"; opacity: 0.72; font.pixelSize: 11 }
                                                    }

                                                    Row {
                                                        spacing: 4
                                                        Repeater {
                                                            model: {
                                                                var _l = translator.language
                                                                return [
                                                                    { key: "dark", label: qsTr("Dark"), active: welFamCard.selected && welFamCard.modelData.activeMode === "dark", acc: welFamCard.darkV.accent || "#5e9eff" },
                                                                    { key: "light", label: qsTr("Light"), active: welFamCard.selected && welFamCard.modelData.activeMode === "light", acc: welFamCard.lightV.accent || "#1d63eb" }
                                                                ]
                                                            }
                                                            delegate: Rectangle {
                                                                required property var modelData
                                                                objectName: "welcomeThemeChip_" + welFamCard.modelData.familyId + "_" + modelData.key
                                                                implicitWidth: wChipLbl.implicitWidth + 12
                                                                height: 24
                                                                radius: 7
                                                                activeFocusOnTab: true
                                                                color: modelData.active ? modelData.acc : Qt.rgba(1, 1, 1, 0.10)
                                                                border.width: (modelData.active || activeFocus) ? 2 : 1
                                                                border.color: (modelData.active || activeFocus) ? modelData.acc : Qt.rgba(1, 1, 1, 0.22)

                                                                Accessible.role: Accessible.RadioButton
                                                                Accessible.name: welFamCard.modelData.name + " " + modelData.label
                                                                Accessible.checkable: true
                                                                Accessible.checked: modelData.active
                                                                Accessible.focusable: true

                                                                Keys.onReturnPressed: function(event) { event.accepted = true; backend.setThemeVariant(welFamCard.modelData.familyId, modelData.key) }
                                                                Keys.onEnterPressed: function(event) { event.accepted = true; backend.setThemeVariant(welFamCard.modelData.familyId, modelData.key) }
                                                                Keys.onSpacePressed: function(event) { event.accepted = true; backend.setThemeVariant(welFamCard.modelData.familyId, modelData.key) }
                                                                Label {
                                                                    id: wChipLbl
                                                                    anchors.centerIn: parent
                                                                    text: modelData.label
                                                                    color: modelData.active ? (modelData.key === "light" ? "#ffffff" : "#0b0e14") : "#eef2fa"
                                                                    font.pixelSize: 11
                                                                    font.bold: modelData.active
                                                                }
                                                                MouseArea {
                                                                    anchors.fill: parent
                                                                    cursorShape: Qt.PointingHandCursor
                                                                    onClicked: backend.setThemeVariant(welFamCard.modelData.familyId, modelData.key)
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

                        // Step 2: 8-App Opro Suite & Quick Safety Setup
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: (welcomeDialog.opened && win.welcomeStep === 2) || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                                ColumnLayout {
                                    spacing: 10

                                    OproSectionHeader {
                                        titleSize: 19
                                        titleText: qsTr("Your 10-App Suite & Safety Setup")
                                        subtitleText: qsTr("Explore every native Opro utility and enable optional auto-backups and firewall protection.")
                                        mutedColor: win.mutedText
                                    }

                                    GridLayout {
                                        Layout.fillWidth: true
                                        columns: win.compact ? 1 : 2
                                        columnSpacing: 8
                                        rowSpacing: 8

                                        Repeater {
                                            objectName: "welcomeSuiteRepeater"
                                            model: {
                                                var _l = translator.language
                                                return [
                                                    { id: "opro-settings", title: qsTr("Opro Settings"), desc: qsTr("Presets, themes, effects, dock & displays"), current: true },
                                                    { id: "opro-store", title: qsTr("Opro Store"), desc: qsTr("Native, AUR, Flatpak, Snap & Mise software center"), current: false },
                                                    { id: "opro-devices", title: qsTr("Opro Devices"), desc: qsTr("Hardware inventory, USB, PCI & serial ports"), current: false },
                                                    { id: "opro-monitor", title: qsTr("Opro Monitor"), desc: qsTr("Tasks, CPU/GPU telemetry, services & ports"), current: false },
                                                    { id: "opro-backup", title: qsTr("Opro Backup"), desc: qsTr("Btrfs snapshots, config archives & rsync"), current: false },
                                                    { id: "opro-network", title: qsTr("Opro Network"), desc: qsTr("Wi-Fi, hotspot, DNS, VPN, Tailscale & UFW"), current: false },
                                                    { id: "opro-disks", title: qsTr("Opro Disks"), desc: qsTr("Partitions, LUKS, space analyzer & USB flasher"), current: false },
                                                    { id: "opro-audio", title: qsTr("Opro Audio"), desc: qsTr("PipeWire mixer, routing, mic meter & codecs"), current: false },
                                                    { id: "opro-files", title: qsTr("Opro Files"), desc: qsTr("Dual-pane file manager, Quick Look & archives"), current: false },
                                                    { id: "opro-installer", title: qsTr("Opro Setup"), desc: qsTr("Guided install, updates, repair & rollback"), current: false }
                                                ]
                                            }

                                            delegate: Rectangle {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 54
                                                radius: 8
                                                color: win.surfaceColor
                                                border.width: 1
                                                border.color: modelData.current
                                                    ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.50)
                                                    : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.40)

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 10
                                                    spacing: 8

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 1
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.title
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            font.bold: true
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.desc
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 10
                                                            color: win.mutedText
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }

                                                    OproPillBadge {
                                                        visible: modelData.current
                                                        labelText: qsTr("Here")
                                                        badgeColor: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.18)
                                                        textColor: theme.accent
                                                    }

                                                    OproOutlineButton {
                                                        visible: !modelData.current
                                                        buttonHeight: 28
                                                        minButtonWidth: 56
                                                        leftPadding: 10
                                                        rightPadding: 10
                                                        text: qsTr("Open")
                                                        onClicked: backend.launchSuiteApp(modelData.id)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    OproCard {
                                        cardPadding: 12
                                        cardSpacing: 8
                                        surfaceColor: win.surfaceColor
                                        borderColor: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.45)

                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("Quick Safety Setup")
                                            textFormat: Text.PlainText
                                            font.pixelSize: 13
                                            font.bold: true
                                            horizontalAlignment: Text.AlignLeft
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Automatic Desktop Backups")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedText
                                                elide: Text.ElideRight
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            OproOutlineButton {
                                                buttonHeight: 28; minButtonWidth: 54; leftPadding: 10; rightPadding: 10
                                                text: qsTr("Off")
                                                activeChoice: backend.backupScheduleFrequency === "off"
                                                onClicked: backend.setBackupSchedule("off", 10)
                                            }
                                            OproOutlineButton {
                                                buttonHeight: 28; minButtonWidth: 60; leftPadding: 10; rightPadding: 10
                                                text: qsTr("Daily")
                                                activeChoice: backend.backupScheduleFrequency === "daily"
                                                onClicked: backend.setBackupSchedule("daily", 10)
                                            }
                                            OproOutlineButton {
                                                buttonHeight: 28; minButtonWidth: 68; leftPadding: 10; rightPadding: 10
                                                text: qsTr("Weekly")
                                                activeChoice: backend.backupScheduleFrequency === "weekly"
                                                onClicked: backend.setBackupSchedule("weekly", 10)
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("UFW Firewall Safety Profile")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                color: win.mutedText
                                                elide: Text.ElideRight
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            OproPillBadge {
                                                labelText: backend.firewallState === "active"
                                                    ? qsTr("Active")
                                                    : (backend.firewallState === "missing" ? qsTr("Not installed") : qsTr("Inactive"))
                                                badgeColor: backend.firewallState === "active"
                                                    ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.18)
                                                    : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.09)
                                                textColor: backend.firewallState === "active" ? theme.accent : win.mutedText
                                            }
                                            OproOutlineButton {
                                                buttonHeight: 28; minButtonWidth: 88; leftPadding: 10; rightPadding: 10
                                                enabled: backend.firewallState !== "missing"
                                                text: qsTr("Safe Default")
                                                onClicked: backend.applyFirewallSafetyProfile("public")
                                            }
                                            OproOutlineButton {
                                                buttonHeight: 28; minButtonWidth: 78; leftPadding: 10; rightPadding: 10
                                                enabled: backend.firewallState !== "missing"
                                                text: qsTr("Allow SSH")
                                                onClicked: backend.applyFirewallSafetyProfile("home")
                                            }
                                            OproOutlineButton {
                                                buttonHeight: 28; minButtonWidth: 72; leftPadding: 10; rightPadding: 10
                                                text: qsTr("Firewall…")
                                                onClicked: backend.launchSuiteApp("opro-network", ["--firewall"])
                                            }
                                        }
                                    }
                                }
                    }
                }

                        // Step 3: Shortcuts to feel at home
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: (welcomeDialog.opened && win.welcomeStep === 3) || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                                ColumnLayout {
                                    spacing: 10

                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Shortcuts to feel at home")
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
                                        model: {
                                            var _l = translator.language
                                            return [
                                                { keys: "Super + Space", action: qsTr("Open Opro Launcher (Apps, Windows, Commands, Math)") },
                                                { keys: "Super + I / Super + ,", action: qsTr("Open Opro Settings") },
                                                { keys: "Super + N", action: qsTr("Open Notification & Suite Status Drawer") },
                                                { keys: "Super + E", action: qsTr("Open File Manager") },
                                                { keys: "Super + Shift + S", action: qsTr("Open Capture & Record Studio") },
                                                { keys: "Super + L", action: qsTr("Lock Screen") }
                                            ]
                                        }

                                        delegate: Rectangle {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 38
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
                }
                    }
                }

                // Footer navigation row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ChoiceButton {
                        text: win.welcomeStep === 0 ? qsTr("Skip") : qsTr("Back")
                        Accessible.name: text
                        onClicked: {
                            if (win.welcomeStep === 0) welcomeDialog.close()
                            else win.welcomeStep--
                        }
                    }

                    Item { Layout.fillWidth: true }

                    PrimaryButton {
                        objectName: "welcomeNextBtn"
                        text: win.welcomeStep < 3 ? qsTr("Next") : qsTr("Finish Setup")
                        Accessible.name: text
                        onClicked: {
                            if (win.welcomeStep < 3) win.welcomeStep++
                            else welcomeDialog.close()
                        }
                    }
                }
            }
        }
    }

    Dialog {
        id: displayRevertDialog
        objectName: "displayRevertDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        implicitWidth: 460
        padding: 20
        title: qsTr("Keep These Display Settings?")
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
                text: displayRevertDialog.title
                textFormat: Text.PlainText
                font.pixelSize: 17
                font.bold: true
                color: theme.foreground
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
            }
        }

        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.foreground
            radius: win.cardRadius
        }

        onRejected: {
            if (backend.revertSecondsRemaining > 0)
                backend.revertDisplayChanges()
        }

        contentItem: ColumnLayout {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            spacing: 10
            Label {
                Layout.fillWidth: true
                text: backend.pendingRevertSummary
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.pixelSize: 13
                horizontalAlignment: Text.AlignLeft
            }
            Label {
                Layout.fillWidth: true
                text: qsTr("Reverting to previous display settings in %1 s…")
                    .arg(Number(backend.revertSecondsRemaining).toLocaleString(Qt.locale(), "f", 0))
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: theme.accent
                font.bold: true
                horizontalAlignment: Text.AlignLeft
            }
        }

        footer: DialogButtonBox {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            background: Item {}
            ChoiceButton {
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                text: qsTr("Revert Now")
                onClicked: backend.revertDisplayChanges()
            }
            PrimaryButton {
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
                text: qsTr("Keep Changes")
                onClicked: backend.keepDisplayChanges()
            }
        }
    }

    Dialog {
        id: addStartupDialog
        objectName: "addStartupDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 440
        title: qsTr("Add Custom Startup Command")
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.foreground
            radius: win.cardRadius
        }
        standardButtons: Dialog.Ok | Dialog.Cancel
        onAccepted: {
            backend.addCustomStartupApp(startupCustomNameField.text, startupCustomCmdField.text, startupCustomCommentField.text)
            startupCustomNameField.text = ""
            startupCustomCmdField.text = ""
            startupCustomCommentField.text = ""
        }

        Item {
            implicitWidth: 400
            implicitHeight: addStartupCol.implicitHeight
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            ColumnLayout {
                id: addStartupCol
                anchors.fill: parent
                spacing: 10

                Label { Layout.fillWidth: true; text: qsTr("Application or label name"); color: win.mutedText; font.pixelSize: 12 }
                TextField {
                    id: startupCustomNameField
                    Layout.fillWidth: true
                    placeholderText: qsTr("e.g. Syncthing Tray")
                }

                Label { Layout.fillWidth: true; text: qsTr("Command to run at login"); color: win.mutedText; font.pixelSize: 12 }
                TextField {
                    id: startupCustomCmdField
                    Layout.fillWidth: true
                    placeholderText: qsTr("e.g. syncthingtray --minimized")
                }

                Label { Layout.fillWidth: true; text: qsTr("Description (optional)"); color: win.mutedText; font.pixelSize: 12 }
                TextField {
                    id: startupCustomCommentField
                    Layout.fillWidth: true
                    placeholderText: qsTr("Runs in background on desktop login")
                }
            }
        }
    }

    Connections {
        target: filePicker
        function onPicked(requestId, path) {
            if (requestId === "exportProfile")
                backend.exportProfile(path)
            else if (requestId === "importProfile")
                (oproControls.importPathField || win.oproDummyControl).text = path;
            else if (requestId === "importWallpaper")
                backend.importCustomWallpaper(path)
        }
        function onFailed(requestId, error) {
            backend.reportError(error)
        }
    }

    // Native frosted-glass Administrator Password modal for inline GUI updates
    Rectangle {
        id: updateAuthOverlay
        anchors.fill: parent
        visible: backend.updateAuthVisible
        color: Qt.rgba(0, 0, 0, 0.52)
        z: 200

        MouseArea { anchors.fill: parent }

        onVisibleChanged: {
            if (visible) {
                updPwField.text = ""
                updPwField.forceActiveFocus()
            } else {
                updPwField.text = ""
            }
        }

        Rectangle {
            width: Math.min(430, parent.width - 64)
            implicitHeight: updAuthCol.implicitHeight + 44
            anchors.centerIn: parent
            radius: win.cardRadius
            color: theme.background
            border.width: 1
            border.color: backend.updateAuthError ? Qt.rgba(0.95, 0.35, 0.35, 0.55) : Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.45)

            ColumnLayout {
                id: updAuthCol
                anchors.fill: parent
                anchors.margins: 22
                spacing: 14

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    Label {
                        text: "🔒"
                        font.pixelSize: 20
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label {
                            text: qsTr("Administrator Password")
                            font.pixelSize: 16
                            font.bold: true
                        }
                        Label {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            font.pixelSize: 12
                            color: backend.updateAuthError ? "#ff7b7b" : win.mutedText
                            text: backend.updateAuthMessage !== "" ? backend.updateAuthMessage : qsTr("Enter your password to continue updating.")
                        }
                    }
                }

                TextField {
                    id: updPwField
                    Layout.fillWidth: true
                    echoMode: TextInput.Password
                    placeholderText: qsTr("Password")
                    onAccepted: {
                        var v = updPwField.text
                        updPwField.text = ""
                        backend.submitUpdatePassword(v)
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Item { Layout.fillWidth: true }
                    ChoiceButton {
                        text: qsTr("Cancel")
                        onClicked: {
                            updPwField.text = ""
                            backend.cancelUpdateAuth()
                        }
                    }
                    PrimaryButton {
                        text: qsTr("Authenticate")
                        onClicked: {
                            var v = updPwField.text
                            updPwField.text = ""
                            backend.submitUpdatePassword(v)
                        }
                    }
                }
            }
        }
    }
}
