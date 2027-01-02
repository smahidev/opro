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
        property var catalogFilterField: null
        property var installedFilterField: null
    }

    id: win
    width: 1120
    height: 740
    minimumWidth: 640
    minimumHeight: 420
    visible: true
    title: qsTr("Opro Store")
    color: theme.background

    readonly property bool compact: width < 820
    readonly property bool showArchSources: backend.archAvailable || backend.aurAvailable
        || (!backend.aptAvailable && !backend.dnfAvailable && !backend.zypperAvailable)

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

    property int section: typeof initialSection === "number" ? Math.max(0, Math.min(4, initialSection)) : 0
    property string curatedCategory: "all"
    property string installedFilterText: ""

    readonly property bool modalOpen: detailDialog.opened || pkgbuildDialog.opened || helpDialog.opened
    readonly property bool typing: modalOpen || searchField.activeFocus || (oproControls.installedFilterField || win.oproDummyControl).activeFocus || (oproControls.catalogFilterField || win.oproDummyControl).activeFocus

    Component.onCompleted: {
        if (typeof initialQuery === "string" && initialQuery.length > 0)
            searchField.text = initialQuery
    }

    onSectionChanged: {
        if (section === 1) {
            const q = searchField.text.trim() || backend.searchQuery.trim()
            if (q.length > 0 && backend.lastSearchFilter !== backend.sourceFilter)
                backend.search(q, backend.sourceFilter)
        }
    }

    function sourceLabel(src) {
        if (src === "arch") return "Arch"
        if (src === "aur") return "AUR"
        if (src === "apt") return "APT"
        if (src === "dnf") return "DNF"
        if (src === "zypper") return "Zypper"
        if (src === "flatpak") return "Flatpak"
        if (src === "snap") return "Snap"
        if (src === "mise") return "Mise"
        return src || ""
    }

    function sourceColor(src) {
        if (src === "arch") return theme.colors.blue || theme.accent
        if (src === "aur") return theme.colors.magenta || theme.colors.yellow || theme.accent
        if (src === "apt") return theme.colors.orange || "#e95420"
        if (src === "dnf") return theme.colors.blue || "#51a2da"
        if (src === "zypper") return theme.colors.green || "#73ba25"
        if (src === "flatpak") return theme.colors.cyan || theme.colors.blue || theme.accent
        if (src === "snap") return theme.colors.orange || theme.colors.green || theme.accent
        if (src === "mise") return theme.colors.green || "#2ee6a6"
        return theme.accent
    }

    function isSourceReady(src) {
        if (src === "arch") return backend.archAvailable
        if (src === "aur") return backend.aurAvailable
        if (src === "apt") return backend.aptAvailable
        if (src === "dnf") return backend.dnfAvailable
        if (src === "zypper") return backend.zypperAvailable
        if (src === "flatpak") return backend.flatpakAvailable && backend.flathubConfigured
        if (src === "snap") return backend.snapAvailable && backend.snapServiceActive
        if (src === "mise") return backend.miseAvailable
        return false
    }

    function canOneClickSetup(src) {
        return (src === "flatpak" || src === "snap" || src === "mise") && !isSourceReady(src)
    }

    function setupButtonText(src) {
        if (src === "flatpak")
            return backend.flatpakAvailable ? qsTr("Add Flathub Repo") : qsTr("Install Flatpak & Flathub")
        if (src === "snap")
            return backend.snapAvailable ? qsTr("Start snapd Service") : qsTr("Install Snap (snapd)")
        if (src === "mise")
            return qsTr("Install Mise")
        return qsTr("Setup")
    }

    function canRunOneClickSetup(src) {
        if (src === "flatpak")
            return backend.flatpakAvailable || backend.archAvailable || backend.aptAvailable || backend.dnfAvailable || backend.zypperAvailable
        if (src === "snap")
            return backend.snapAvailable || backend.aurAvailable || backend.aptAvailable || backend.dnfAvailable
        if (src === "mise")
            return backend.archAvailable || backend.zypperAvailable
        return false
    }

    function enableSource(src) {
        if (src === "flatpak") backend.enableFlatpak()
        else if (src === "snap") backend.enableSnap()
        else if (src === "mise") backend.enableMise()
    }

    function statusBannerText() {
        var code = backend.statusCode
        var arg = backend.statusArg
        if (code === "installOk") return qsTr("Installed %1").arg(arg)
        if (code === "removeOk") return qsTr("Removed %1").arg(arg)
        if (code === "updateOk") return qsTr("Updated %1").arg(arg)
        if (code === "updateAllOk") return qsTr("All sources are updated")
        if (code === "enableFlatpakOk") return qsTr("Flatpak and Flathub are enabled")
        if (code === "enableSnapOk") return qsTr("Snap (snapd) is enabled")
        if (code === "enableMiseOk") return qsTr("Mise runtime manager is enabled")
        if (code === "cleanOrphansOk") return qsTr("%Ln orphan packages removed", "", parseInt(arg) || 0)
        if (code === "cleanCacheOk") return qsTr("Package cache cleaned")
        if (code === "opFailed") return qsTr("Could not complete the operation: %1").arg(arg)
        if (code === "opCancelled") return qsTr("Operation cancelled")
        if (code === "invalidPkg") return qsTr("Invalid package name: %1").arg(arg)
        if (code === "backendMissing") return qsTr("Install %1 to use this software source").arg(arg)
        if (code === "aurRequiredForSnap") return qsTr("Install yay or paru before enabling Snap")
        if (code === "noOrphans") return qsTr("No orphan packages to remove")
        if (code === "busy") return qsTr("Another package task is currently running")
        return ""
    }

    function pkgbuildErrorText(errCode) {
        if (errCode === "offlinePkgbuild") return qsTr("AUR PKGBUILD lookup is disabled in offline mode")
        if (errCode === "invalidPkg") return qsTr("Invalid package name: %1").arg(backend.pkgbuildPackage)
        if (errCode === "pkgbuildFetchFailed") return qsTr("Unable to fetch PKGBUILD from aur.archlinux.org")
        return ""
    }

    function openPackage(pkg) {
        var target = {
            source: pkg.installed && pkg.installedSource ? pkg.installedSource : pkg.source,
            name: pkg.installed && pkg.installedName ? pkg.installedName : pkg.name,
            title: pkg.title || pkg.name,
            iconName: pkg.iconName || "",
            iconUrl: pkg.iconUrl || "",
            repo: pkg.repo || sourceLabel(pkg.source),
            version: pkg.version || "",
            summary: pkg.summary || "",
            url: pkg.url || "",
            maintainer: pkg.maintainer || "",
            license: pkg.license || "",
            size: pkg.size || "",
            depends: pkg.depends || "",
            packageBase: pkg.packageBase || pkg.name,
            alternatives: pkg.alternatives || [],
            installed: !!pkg.installed
        }
        backend.loadPackageDetails(target)
        detailDialog.open()
    }

    function filteredCuratedList() {
        const list = backend.curatedApps || []
        const cat = win.curatedCategory
        const src = backend.sourceFilter || "all"
        const out = []
        for (let i = 0; i < list.length; i++) {
            const app = list[i]
            if (cat !== "all" && app.category !== cat)
                continue
            if (src === "all") {
                out.push(app)
                continue
            }
            const alts = app.alternatives || []
            let matched = null
            for (let j = 0; j < alts.length; j++) {
                if (alts[j].source === src) {
                    matched = alts[j]
                    break
                }
            }
            if (!matched && app.source === src) {
                matched = {
                    source: app.source,
                    name: app.name,
                    repo: app.repo,
                    installed: app.installed && app.installedSource === app.source
                }
            }
            if (!matched)
                continue
            const inst = !!matched.installed
            out.push({
                id: app.id,
                title: app.title,
                category: app.category,
                glyph: app.glyph,
                iconName: app.iconName,
                iconUrl: app.iconUrl,
                summary: app.summary,
                source: matched.source,
                name: matched.name,
                repo: matched.repo || win.sourceLabel(matched.source),
                alternatives: alts,
                installed: inst,
                installedSource: inst ? matched.source : "",
                installedName: inst ? matched.name : ""
            })
        }
        return out
    }

    function filteredUpdatesList() {
        const list = backend.updates || []
        const src = backend.sourceFilter || "all"
        if (src === "all")
            return list
        const out = []
        for (let i = 0; i < list.length; i++) {
            if (list[i].source === src)
                out.push(list[i])
        }
        return out
    }

    function filteredInstalledList() {
        const list = backend.installedPackages || []
        const q = win.installedFilterText.trim().toLowerCase()
        const src = backend.sourceFilter
        const out = []
        for (let i = 0; i < list.length; i++) {
            const item = list[i]
            if (src !== "all" && item.source !== src)
                continue
            if (q.length > 0) {
                const nameMatch = (item.name || "").toLowerCase().indexOf(q) >= 0
                const titleMatch = (item.title || "").toLowerCase().indexOf(q) >= 0
                const sumMatch = (item.summary || "").toLowerCase().indexOf(q) >= 0
                if (!nameMatch && !titleMatch && !sumMatch)
                    continue
            }
            out.push(item)
        }
        return out
    }

    function filteredSearchList() {
        const list = backend.searchResults || []
        const src = backend.sourceFilter
        if (src === "all")
            return list
        const out = []
        for (let i = 0; i < list.length; i++) {
            if (list[i].source === src)
                out.push(list[i])
        }
        return out
    }

    Shortcut { sequence: "1"; enabled: !win.typing; onActivated: win.section = 0 }
    Shortcut { sequence: "2"; enabled: !win.typing; onActivated: win.section = 1 }
    Shortcut { sequence: "3"; enabled: !win.typing; onActivated: win.section = 2 }
    Shortcut { sequence: "4"; enabled: !win.typing; onActivated: win.section = 3 }
    Shortcut { sequence: "5"; enabled: !win.typing; onActivated: win.section = 4 }
    Shortcut { sequence: "/"; enabled: !win.typing; onActivated: searchField.forceActiveFocus() }
    Shortcut { sequence: "Ctrl+F"; enabled: !win.modalOpen; onActivated: searchField.forceActiveFocus() }
    Shortcut { sequence: "R"; enabled: !win.typing; onActivated: backend.refreshAll() }
    Shortcut { sequence: "U"; enabled: !win.typing; onActivated: { win.section = 3; backend.checkUpdates() } }
    Shortcut { sequence: "L"; enabled: !win.typing; onActivated: backend.logDrawerOpen = !backend.logDrawerOpen }
    Shortcut { sequence: "?"; enabled: !win.typing; onActivated: helpDialog.open() }
    Shortcut { sequence: "Q"; enabled: !win.typing; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }
    Shortcut {
        sequence: "Escape"
        enabled: !win.modalOpen && (searchField.activeFocus || (oproControls.installedFilterField || win.oproDummyControl).activeFocus || (oproControls.catalogFilterField || win.oproDummyControl).activeFocus)
        onActivated: win.contentItem.forceActiveFocus()
    }

    component StoreCard: Rectangle {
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

    component PillChip: Button {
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

    component AccentButton: OproAccentButton { buttonHeight: 34; minButtonWidth: 88 }

    component OutlineButton: OproOutlineButton { buttonHeight: 32; minButtonWidth: 36 }

    component SourceBadge: Rectangle {
        id: badgeRoot
        required property string src
        implicitWidth: badgeLbl.implicitWidth + 12
        implicitHeight: 20
        radius: win.chipRadius
        color: Qt.rgba(win.sourceColor(src).r, win.sourceColor(src).g, win.sourceColor(src).b, theme.light ? 0.16 : 0.22)
        border.width: 1
        border.color: Qt.rgba(win.sourceColor(src).r, win.sourceColor(src).g, win.sourceColor(src).b, 0.48)

        Label {
            id: badgeLbl
            anchors.centerIn: parent
            text: win.sourceLabel(badgeRoot.src)
            textFormat: Text.PlainText
            font.pixelSize: 10
            font.bold: true
            color: win.sourceColor(badgeRoot.src)
        }
    }

    component AppIcon: Rectangle {
        id: iconRoot
        required property string sourceName
        required property string pkgName
        property string iconHint: ""
        property string iconUrl: ""
        property int iconSize: 36
        Layout.preferredWidth: iconSize
        Layout.preferredHeight: iconSize
        radius: Math.max(8, Math.round(iconSize * 0.22))
        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, theme.light ? 0.05 : 0.08)
        border.width: 1
        border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.28)
        clip: true

        Image {
            anchors.fill: parent
            anchors.margins: 4
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
            asynchronous: true
            cache: false
            sourceSize.width: iconRoot.iconSize * 2
            sourceSize.height: iconRoot.iconSize * 2
            source: {
                const _rev = backend.iconRevision
                return backend.iconUrlFor(iconRoot.sourceName, iconRoot.pkgName, iconRoot.iconHint, iconRoot.iconUrl)
            }
        }
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // Left Navigation Sidebar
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
                                text: "\u{F03D7}"
                                font.pixelSize: 18
                                color: theme.accent
                            }
                        }

                        ColumnLayout {
                            visible: !win.compact
                            Layout.fillWidth: true
                            spacing: 1
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Opro Store")
                                font.pixelSize: 16
                                font.bold: true
                                elide: Text.ElideRight
                            }
                            Label {
                                Layout.fillWidth: true
                                text: "\u2066v" + (Qt.application.version ? Qt.application.version : "1.16.0") + "\u2069"
                                font.pixelSize: 11
                                color: win.mutedText
                            }
                        }
                    }

                    // Active sources mini status bar
                    Rectangle {
                        visible: !win.compact
                        Layout.fillWidth: true
                        implicitHeight: sourcesStatusFlow.implicitHeight + 12
                        radius: win.smallRadius
                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04)

                        Flow {
                            id: sourcesStatusFlow
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 8

                            Repeater {
                                model: {
                                    var items = []
                                    if (win.showArchSources) {
                                        items.push({ label: "Arch", on: backend.archAvailable })
                                        items.push({ label: "AUR", on: backend.aurAvailable })
                                    }
                                    if (backend.aptAvailable)
                                        items.push({ label: "APT", on: true })
                                    if (backend.dnfAvailable)
                                        items.push({ label: "DNF", on: true })
                                    if (backend.zypperAvailable)
                                        items.push({ label: "Zypper", on: true })
                                    items.push({ label: "Flatpak", on: backend.flatpakAvailable && backend.flathubConfigured })
                                    items.push({ label: "Snap", on: backend.snapAvailable && backend.snapServiceActive })
                                    items.push({ label: "Mise", on: backend.miseAvailable })
                                    return items
                                }
                                delegate: RowLayout {
                                    required property var modelData
                                    spacing: 4
                                    Rectangle {
                                        Layout.preferredWidth: 6
                                        Layout.preferredHeight: 6
                                        radius: 3
                                        color: modelData.on ? (theme.colors.green || "#9ece6a") : win.mutedText
                                        opacity: modelData.on ? 1.0 : 0.45
                                    }
                                    Label {
                                        text: modelData.label
                                        font.pixelSize: 10
                                        color: modelData.on ? theme.foreground : win.mutedText
                                    }
                                }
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
                            var _lang = translator.language
                            return [
                                { idx: 0, title: qsTr("Discover"), icon: "\u2726", key: "1", count: 0, highlight: false },
                                { idx: 1, title: qsTr("Search"), icon: "\u2315", key: "2", count: 0, highlight: false },
                                { idx: 2, title: qsTr("Installed"), icon: "\u25a3", key: "3", count: backend.installedCount, highlight: false },
                                { idx: 3, title: qsTr("Updates"), icon: "\u21bb", key: "4", count: backend.updatesCount, highlight: backend.updatesCount > 0 },
                                { idx: 4, title: qsTr("Sources"), icon: "\u2699", key: "5", count: backend.enabledSourceCount, highlight: false }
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
                            height: 40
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
                                    implicitWidth: Math.max(20, cntLbl.implicitWidth + 10)
                                    implicitHeight: 18
                                    radius: 9
                                    color: modelData.highlight
                                        ? theme.accent
                                        : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.12)
                                    Label {
                                        id: cntLbl
                                        anchors.centerIn: parent
                                        text: Number(modelData.count).toLocaleString(Qt.locale(), 'f', 0)
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: modelData.highlight ? theme.accentForeground : theme.foreground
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
                                color: navItem.modelData.highlight ? theme.accent : win.mutedText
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
                            text: win.compact ? "\u2630" : (backend.operationRunning ? qsTr("Running...") : qsTr("Build Log"))
                            ToolTip.visible: hovered && win.compact
                            ToolTip.text: backend.operationRunning ? qsTr("Running...") : qsTr("Build Log")
                            onClicked: backend.logDrawerOpen = !backend.logDrawerOpen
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

            // Right Main Workspace + Log Drawer
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Top Unified Search & Source Filter Bar (hidden on Sources; search hidden on Installed to avoid duplicate bars)
                Rectangle {
                    visible: win.section !== 4
                    Layout.fillWidth: true
                    implicitHeight: topBarCol.implicitHeight + 20
                    color: win.surfaceColor

                    ColumnLayout {
                        id: topBarCol
                        anchors.fill: parent
                        anchors.margins: win.compact ? 10 : 14
                        spacing: 10

                        RowLayout {
                            visible: win.section !== 2
                            Layout.fillWidth: true
                            spacing: 8

                            TextField {
                                id: searchField
                                objectName: "searchField"
                                Layout.fillWidth: true
                                Layout.preferredHeight: 38
                                topPadding: 8
                                bottomPadding: 8
                                leftPadding: 12
                                rightPadding: 12
                                placeholderText: qsTr("Search system, Flatpak, Snap, and Mise packages…")
                                Accessible.name: placeholderText
                                horizontalAlignment: Text.AlignLeft
                                background: Rectangle {
                                    radius: Math.max(6, theme.radius)
                                    color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.06)
                                    border.width: searchField.activeFocus ? 1.5 : 1
                                    border.color: searchField.activeFocus
                                        ? theme.accent
                                        : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.65)
                                }
                                onAccepted: {
                                    win.section = 1
                                    backend.search(text, backend.sourceFilter)
                                }
                            }

                            OutlineButton {
                                visible: searchField.text.length > 0 || backend.searchQuery.length > 0
                                text: qsTr("Clear")
                                onClicked: {
                                    searchField.text = ""
                                    backend.clearSearch()
                                }
                            }

                            AccentButton {
                                text: qsTr("Search")
                                onClicked: {
                                    win.section = 1
                                    backend.search(searchField.text, backend.sourceFilter)
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: {
                                    var _lang = translator.language
                                    var items = [{ id: "all", label: qsTr("All") }]
                                    if (win.showArchSources) {
                                        items.push({ id: "arch", label: "Arch" })
                                        items.push({ id: "aur", label: "AUR" })
                                    }
                                    if (backend.aptAvailable)
                                        items.push({ id: "apt", label: "APT" })
                                    if (backend.dnfAvailable)
                                        items.push({ id: "dnf", label: "DNF" })
                                    if (backend.zypperAvailable)
                                        items.push({ id: "zypper", label: "Zypper" })
                                    items.push({ id: "flatpak", label: "Flatpak" })
                                    items.push({ id: "snap", label: "Snap" })
                                    items.push({ id: "mise", label: "Mise" })
                                    return items
                                }
                                delegate: PillChip {
                                    required property var modelData
                                    objectName: "sourceChip_" + modelData.id
                                    text: modelData.label
                                    selected: backend.sourceFilter === modelData.id
                                    onClicked: {
                                        backend.sourceFilter = modelData.id
                                        if (win.section === 1) {
                                            const q = searchField.text.trim() || backend.searchQuery.trim()
                                            if (q.length > 0)
                                                backend.search(q, modelData.id)
                                        }
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }

                            BusyIndicator {
                                running: backend.searching || backend.loadingInstalled || backend.checkingUpdates
                                visible: running
                                Layout.preferredWidth: 22
                                Layout.preferredHeight: 22
                            }
                        }

                        // Inline 1-click provider setup callout when filtering a missing backend
                        Rectangle {
                            id: sourceSetupCallout
                            Layout.fillWidth: true
                            visible: win.canOneClickSetup(backend.sourceFilter)
                            implicitHeight: setupCalloutRow.implicitHeight + 16
                            radius: win.smallRadius
                            color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.10)
                            border.width: 1
                            border.color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.36)

                            ColumnLayout {
                                id: setupCalloutRow
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 8

                                Label {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    font.pixelSize: 12
                                    horizontalAlignment: Text.AlignLeft
                                    text: {
                                        const _l = translator.language
                                        if (backend.sourceFilter === "flatpak") {
                                            return backend.flatpakAvailable
                                                ? qsTr("Flatpak is installed, but the Flathub repository is not configured yet.")
                                                : qsTr("Flatpak is not installed yet. Install Flatpak & Flathub in one click to search and install sandboxed apps.")
                                        }
                                        if (backend.sourceFilter === "snap") {
                                            return backend.snapAvailable
                                                ? qsTr("Snap is installed, but snapd.socket is currently inactive.")
                                                : qsTr("Snap (snapd) is not installed yet. Install snapd in one click to browse Snapcraft.")
                                        }
                                        if (backend.sourceFilter === "mise") {
                                            return qsTr("Mise runtime manager is not installed yet. Install Mise in one click to search and manage dev runtimes.")
                                        }
                                        return ""
                                    }
                                }

                                AccentButton {
                                    Layout.fillWidth: win.compact
                                    enabled: win.canRunOneClickSetup(backend.sourceFilter) && !backend.operationRunning
                                    text: {
                                        const _l = translator.language
                                        return win.setupButtonText(backend.sourceFilter)
                                    }
                                    onClicked: win.enableSource(backend.sourceFilter)
                                }
                            }
                        }

                        // Dismissible operation status banner
                        OproStatusBanner {
                            framed: true
                            visible: backend.statusCode.length > 0
                            messageText: {
                                var _l = translator.language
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

                // 5-Section Content Stack
                StackLayout {
                    id: pages
                    objectName: "pages"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: win.section

                    // 0. Discover
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.section === 0 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Timer {
                                    id: catalogAutoLoadTimer
                                    interval: 150
                                    repeat: false
                                    onTriggered: {
                                        if (win.section === 0 && backend.catalogHasMore && !backend.catalogLoading)
                                            backend.loadMoreCatalog()
                                    }
                                }

                                Flickable {
                                    id: discoverFlick
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    clip: true
                                    contentWidth: width
                                    contentHeight: discoverCol.implicitHeight + 16
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                    onContentYChanged: {
                                        if (win.section === 0 && backend.catalogHasMore && !backend.catalogLoading
                                            && contentY > 0 && contentHeight > height
                                            && contentY + height >= contentHeight - 360) {
                                            catalogAutoLoadTimer.restart()
                                        }
                                    }

                                    ColumnLayout {
                                        id: discoverCol
                                        width: discoverFlick.width
                                        spacing: 16

                                        readonly property var activeCurated: {
                                            const _c = backend.curatedApps
                                            const _cat = win.curatedCategory
                                            const _f = backend.sourceFilter
                                            return win.filteredCuratedList()
                                        }

                                        onActiveCuratedChanged: {
                                            const maxScroll = Math.max(0, featuredFlick.contentWidth - featuredFlick.width)
                                            if (featuredFlick.contentX > maxScroll)
                                                featuredFlick.contentX = 0
                                        }

                                        StoreCard {
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 10

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 4
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Software Center")
                                                        font.pixelSize: 22
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Curated apps plus unified native, Flatpak, Snap, and Mise search")
                                                        color: win.mutedText
                                                        wrapMode: Text.Wrap
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 12
                                                        Label {
                                                            text: {
                                                                var _l = translator.language
                                                                return qsTr("%Ln installed", "", backend.installedCount)
                                                            }
                                                            font.pixelSize: 12
                                                            font.bold: true
                                                            color: theme.accent
                                                        }
                                                        Label {
                                                            text: {
                                                                var _l = translator.language
                                                                return qsTr("%Ln updates", "", backend.updatesCount)
                                                            }
                                                            font.pixelSize: 12
                                                            font.bold: true
                                                            color: backend.updatesCount > 0 ? (theme.colors.yellow || theme.accent) : win.mutedText
                                                        }
                                                        Label {
                                                            text: {
                                                                var _l = translator.language
                                                                return qsTr("%Ln sources active", "", backend.enabledSourceCount)
                                                            }
                                                            font.pixelSize: 12
                                                            color: win.mutedText
                                                        }
                                                    }
                                                }

                                                AccentButton {
                                                    Layout.fillWidth: win.compact
                                                    text: qsTr("Check Updates")
                                                    onClicked: {
                                                        win.section = 3
                                                        backend.checkUpdates()
                                                    }
                                                }
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                visible: !win.isSourceReady("flatpak") || !win.isSourceReady("snap") || !win.isSourceReady("mise")

                                                Label {
                                                    text: qsTr("One-click provider setup:")
                                                    color: win.mutedText
                                                    font.pixelSize: 12
                                                    height: 32
                                                    verticalAlignment: Text.AlignVCenter
                                                }
                                                OutlineButton {
                                                    visible: !win.isSourceReady("flatpak")
                                                    enabled: win.canRunOneClickSetup("flatpak") && !backend.operationRunning
                                                    text: {
                                                        const _l = translator.language
                                                        return win.setupButtonText("flatpak")
                                                    }
                                                    onClicked: backend.enableFlatpak()
                                                }
                                                OutlineButton {
                                                    visible: !win.isSourceReady("snap")
                                                    enabled: win.canRunOneClickSetup("snap") && !backend.operationRunning
                                                    text: {
                                                        const _l = translator.language
                                                        return win.setupButtonText("snap")
                                                    }
                                                    onClicked: backend.enableSnap()
                                                }
                                                OutlineButton {
                                                    visible: !win.isSourceReady("mise")
                                                    enabled: win.canRunOneClickSetup("mise") && !backend.operationRunning
                                                    text: qsTr("Install Mise")
                                                    onClicked: backend.enableMise()
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Label {
                                                text: qsTr("Featured")
                                                font.pixelSize: 16
                                                font.bold: true
                                                horizontalAlignment: Text.AlignLeft
                                            }

                                            Label {
                                                text: "\u2066(" + discoverCol.activeCurated.length + ")\u2069"
                                                font.pixelSize: 12
                                                color: win.mutedText
                                            }

                                            Item { Layout.fillWidth: true }

                                            OutlineButton {
                                                text: "<"
                                                enabled: featuredFlick.contentX > 0
                                                onClicked: featuredFlick.contentX = Math.max(0, featuredFlick.contentX - 580)
                                            }

                                            OutlineButton {
                                                text: ">"
                                                enabled: featuredFlick.contentWidth > featuredFlick.width
                                                         && featuredFlick.contentX + featuredFlick.width < featuredFlick.contentWidth - 2
                                                onClicked: featuredFlick.contentX = Math.min(
                                                    Math.max(0, featuredFlick.contentWidth - featuredFlick.width),
                                                    featuredFlick.contentX + 580)
                                            }
                                        }

                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Repeater {
                                                model: {
                                                    var _l = translator.language
                                                    return [
                                                        { id: "all", label: qsTr("All") },
                                                        { id: "browsers", label: qsTr("Browsers") },
                                                        { id: "dev", label: qsTr("Dev Tools") },
                                                        { id: "runtimes", label: qsTr("Runtimes (mise)") },
                                                        { id: "ai", label: qsTr("AI Tools") },
                                                        { id: "creative", label: qsTr("Creative") },
                                                        { id: "gaming", label: qsTr("Gaming") },
                                                        { id: "media", label: qsTr("Media") },
                                                        { id: "productivity", label: qsTr("Productivity") }
                                                    ]
                                                }
                                                delegate: PillChip {
                                                    required property var modelData
                                                    text: modelData.label
                                                    selected: win.curatedCategory === modelData.id
                                                    onClicked: win.curatedCategory = modelData.id
                                                }
                                            }
                                        }

                                        Flickable {
                                            id: featuredFlick
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 168
                                            visible: discoverCol.activeCurated.length > 0
                                            clip: true
                                            contentWidth: featuredRow.implicitWidth
                                            contentHeight: 162
                                            flickableDirection: Flickable.HorizontalFlick
                                            boundsBehavior: Flickable.StopAtBounds
                                            ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

                                            Row {
                                                id: featuredRow
                                                spacing: 12

                                                Repeater {
                                                    objectName: "discoverRepeater"
                                                    model: discoverCol.activeCurated

                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        width: 280
                                                        height: 158
                                                        radius: win.cardRadius
                                                        color: win.surfaceColor
                                                        border.width: 1
                                                        border.color: cardMouse.containsMouse
                                                            ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.6)
                                                            : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, theme.light ? 0.5 : 0.4)

                                                        MouseArea {
                                                            id: cardMouse
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: win.openPackage(modelData)
                                                        }

                                                        ColumnLayout {
                                                            anchors.fill: parent
                                                            anchors.margins: 14
                                                            spacing: 8

                                                            RowLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 10

                                                                AppIcon {
                                                                    iconSize: 40
                                                                    sourceName: modelData.installed && modelData.installedSource ? modelData.installedSource : modelData.source
                                                                    pkgName: modelData.installed && modelData.installedName ? modelData.installedName : modelData.name
                                                                    iconHint: modelData.iconName || ""
                                                                    iconUrl: modelData.iconUrl || ""
                                                                }

                                                                ColumnLayout {
                                                                    Layout.fillWidth: true
                                                                    spacing: 2
                                                                    Label {
                                                                        Layout.fillWidth: true
                                                                        text: modelData.title
                                                                        textFormat: Text.PlainText
                                                                        font.pixelSize: 14
                                                                        font.bold: true
                                                                        elide: Text.ElideRight
                                                                        horizontalAlignment: Text.AlignLeft
                                                                    }
                                                                    Label {
                                                                        Layout.fillWidth: true
                                                                        text: "\u2066" + modelData.name + "\u2069"
                                                                        textFormat: Text.PlainText
                                                                        font.pixelSize: 11
                                                                        color: win.mutedText
                                                                        elide: Text.ElideRight
                                                                        horizontalAlignment: Text.AlignLeft
                                                                    }
                                                                }
                                                            }

                                                            Label {
                                                                Layout.fillWidth: true
                                                                Layout.fillHeight: true
                                                                text: modelData.summary
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 12
                                                                color: win.mutedText
                                                                wrapMode: Text.Wrap
                                                                maximumLineCount: 2
                                                                elide: Text.ElideRight
                                                                horizontalAlignment: Text.AlignLeft
                                                            }

                                                            RowLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 6

                                                                SourceBadge {
                                                                    src: modelData.installed && modelData.installedSource ? modelData.installedSource : modelData.source
                                                                }

                                                                Item { Layout.fillWidth: true }

                                                                OutlineButton {
                                                                    visible: !!modelData.installed
                                                                    text: qsTr("Installed")
                                                                    onClicked: win.openPackage(modelData)
                                                                }

                                                                OutlineButton {
                                                                    visible: !modelData.installed && win.canOneClickSetup(modelData.source)
                                                                    enabled: win.canRunOneClickSetup(modelData.source) && !backend.operationRunning
                                                                    text: qsTr("Setup")
                                                                    onClicked: win.enableSource(modelData.source)
                                                                }

                                                                AccentButton {
                                                                    visible: !modelData.installed && !win.canOneClickSetup(modelData.source)
                                                                    enabled: !backend.operationRunning
                                                                    text: qsTr("Install")
                                                                    onClicked: backend.installPackage(modelData.source, modelData.name)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        StoreCard {
                                            Layout.fillWidth: true
                                            visible: discoverCol.activeCurated.length === 0

                                            Label {
                                                Layout.fillWidth: true
                                                horizontalAlignment: Text.AlignHCenter
                                                text: qsTr("No curated apps match the current filter")
                                                color: win.mutedText
                                                font.pixelSize: 14
                                            }

                                            OutlineButton {
                                                objectName: "resetCuratedFiltersBtn"
                                                Layout.alignment: Qt.AlignHCenter
                                                text: qsTr("Reset filters")
                                                onClicked: {
                                                    win.curatedCategory = "all"
                                                    backend.sourceFilter = "all"
                                                }
                                            }
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 1
                                            color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.28)
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                Label {
                                                    text: {
                                                        var _l = translator.language
                                                        return backend.sourceFilter === "all"
                                                            ? qsTr("All Packages")
                                                            : qsTr("%1 Packages").arg(win.sourceLabel(backend.sourceFilter))
                                                    }
                                                    font.pixelSize: 16
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignLeft
                                                }

                                                Label {
                                                    text: {
                                                        var _l = translator.language
                                                        if (backend.catalogLoading && backend.catalogItems.length === 0)
                                                            return qsTr("Loading catalog…")
                                                        if (backend.catalogTotalCount > backend.catalogItems.length)
                                                            return qsTr("Showing %1 of %2").arg(backend.catalogItems.length).arg(backend.catalogTotalCount)
                                                        if (backend.catalogItems.length > 0)
                                                            return qsTr("Showing %1").arg(backend.catalogItems.length)
                                                        return ""
                                                    }
                                                    font.pixelSize: 12
                                                    color: win.mutedText
                                                }

                                                BusyIndicator {
                                                    running: backend.catalogLoading
                                                    visible: running
                                                    width: 18
                                                    height: 18
                                                }
                                            }

                                            TextField {
                                                id: catalogFilterField
                                                objectName: "catalogFilterField"
                                                Component.onCompleted: oproControls.catalogFilterField = catalogFilterField
                                                Layout.fillWidth: true
                                                placeholderText: qsTr("Filter packages…")
                                                horizontalAlignment: Text.AlignLeft
                                                onTextChanged: backend.catalogFilter = text
                                            }
                                        }

                                        GridLayout {
                                            Layout.fillWidth: true
                                            visible: backend.catalogItems.length > 0
                                            columns: Math.max(1, Math.min(3, Math.floor((discoverFlick.width + 12) / 310)))
                                            columnSpacing: 12
                                            rowSpacing: 12

                                            Repeater {
                                                objectName: "catalogRepeater"
                                                model: backend.catalogItems

                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 154
                                                    radius: win.cardRadius
                                                    color: win.surfaceColor
                                                    border.width: 1
                                                    border.color: catMouse.containsMouse
                                                        ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.6)
                                                        : Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, theme.light ? 0.5 : 0.4)

                                                    MouseArea {
                                                        id: catMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.openPackage(modelData)
                                                    }

                                                    ColumnLayout {
                                                        anchors.fill: parent
                                                        anchors.margins: 12
                                                        spacing: 8

                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 10

                                                            AppIcon {
                                                                iconSize: 36
                                                                sourceName: modelData.source
                                                                pkgName: modelData.name
                                                                iconHint: modelData.iconName || ""
                                                                iconUrl: modelData.iconUrl || ""
                                                            }

                                                            ColumnLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 2
                                                                Label {
                                                                    Layout.fillWidth: true
                                                                    text: modelData.title || modelData.name
                                                                    textFormat: Text.PlainText
                                                                    font.pixelSize: 13
                                                                    font.bold: true
                                                                    elide: Text.ElideRight
                                                                    horizontalAlignment: Text.AlignLeft
                                                                }
                                                                Label {
                                                                    Layout.fillWidth: true
                                                                    text: "\u2066" + modelData.name + (modelData.version ? (" \u2022 " + modelData.version) : "") + "\u2069"
                                                                    textFormat: Text.PlainText
                                                                    font.pixelSize: 11
                                                                    color: win.mutedText
                                                                    elide: Text.ElideRight
                                                                    horizontalAlignment: Text.AlignLeft
                                                                }
                                                            }
                                                        }

                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.fillHeight: true
                                                            text: modelData.summary || ""
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedText
                                                            wrapMode: Text.Wrap
                                                            maximumLineCount: 2
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignLeft
                                                        }

                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 6

                                                            SourceBadge { src: modelData.source }

                                                            Item { Layout.fillWidth: true }

                                                            OutlineButton {
                                                                visible: !!modelData.installed
                                                                text: qsTr("Installed")
                                                                onClicked: win.openPackage(modelData)
                                                            }

                                                            OutlineButton {
                                                                visible: !modelData.installed && win.canOneClickSetup(modelData.source)
                                                                enabled: win.canRunOneClickSetup(modelData.source) && !backend.operationRunning
                                                                text: qsTr("Setup")
                                                                onClicked: win.enableSource(modelData.source)
                                                            }

                                                            AccentButton {
                                                                visible: !modelData.installed && !win.canOneClickSetup(modelData.source)
                                                                enabled: !backend.operationRunning
                                                                text: qsTr("Install")
                                                                onClicked: backend.installPackage(modelData.source, modelData.name)
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        StoreCard {
                                            Layout.fillWidth: true
                                            visible: !backend.catalogLoading && backend.catalogItems.length === 0

                                            Label {
                                                Layout.fillWidth: true
                                                horizontalAlignment: Text.AlignHCenter
                                                wrapMode: Text.Wrap
                                                color: win.mutedText
                                                font.pixelSize: 13
                                                text: {
                                                    var _l = translator.language
                                                    return backend.catalogFilter.trim().length > 0
                                                        ? qsTr("No packages match the current filter")
                                                        : qsTr("Enable online access or install a package source to browse packages")
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            visible: backend.catalogItems.length > 0
                                            spacing: 10

                                            Label {
                                                text: {
                                                    var _l = translator.language
                                                    if (backend.catalogTotalCount > backend.catalogItems.length)
                                                        return qsTr("Showing %1 of %2").arg(backend.catalogItems.length).arg(backend.catalogTotalCount)
                                                    return qsTr("Showing %1").arg(backend.catalogItems.length)
                                                }
                                                font.pixelSize: 12
                                                color: win.mutedText
                                            }

                                            BusyIndicator {
                                                running: backend.catalogLoading
                                                visible: running
                                                Layout.preferredWidth: 18
                                                Layout.preferredHeight: 18
                                            }

                                            Item { Layout.fillWidth: true }

                                            OutlineButton {
                                                objectName: "loadMoreCatalogBtn"
                                                visible: backend.catalogHasMore
                                                enabled: !backend.catalogLoading
                                                text: qsTr("Load More")
                                                onClicked: backend.loadMoreCatalog()
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // 1. Unified Search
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
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    spacing: 12

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Label {
                                            Layout.fillWidth: true
                                            text: {
                                                var _l = translator.language
                                                if (backend.searching)
                                                    return qsTr("Searching across enabled sources…")
                                                var items = win.filteredSearchList()
                                                if (backend.searchQuery.length === 0)
                                                    return qsTr("Search")
                                                if (backend.searchTotalCount > items.length
                                                    && (backend.sourceFilter === "all" || backend.lastSearchFilter === backend.sourceFilter))
                                                    return qsTr("Showing %1 of %2").arg(items.length).arg(backend.searchTotalCount)
                                                return qsTr("%Ln results", "", items.length)
                                            }
                                            font.pixelSize: 15
                                            font.bold: true
                                            horizontalAlignment: Text.AlignLeft
                                        }
                                    }

                                    Item {
                                        id: searchResultsArea
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        readonly property var activeResults: {
                                            const _r = backend.searchResults
                                            const _f = backend.sourceFilter
                                            return win.filteredSearchList()
                                        }

                                        Timer {
                                            id: searchAutoLoadTimer
                                            interval: 150
                                            repeat: false
                                            onTriggered: {
                                                if (win.section === 1 && backend.searchHasMore && !backend.searching)
                                                    backend.loadMoreSearch()
                                            }
                                        }

                                        ListView {
                                            id: searchList
                                            objectName: "searchList"
                                            anchors.fill: parent
                                            clip: true
                                            spacing: 8
                                            visible: searchResultsArea.activeResults.length > 0
                                            model: searchResultsArea.activeResults
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                            onContentYChanged: {
                                                if (win.section === 1 && backend.searchHasMore && !backend.searching
                                                    && contentY > 0 && contentHeight > height
                                                    && contentY + height >= contentHeight - 240) {
                                                    searchAutoLoadTimer.restart()
                                                }
                                            }
                                            footer: Item {
                                                width: searchList.width
                                                height: backend.searchHasMore ? 48 : 0
                                                visible: backend.searchHasMore

                                                OutlineButton {
                                                    objectName: "loadMoreSearchBtn"
                                                    anchors.centerIn: parent
                                                    visible: backend.searchHasMore
                                                    enabled: !backend.searching
                                                    text: qsTr("Load More")
                                                    onClicked: backend.loadMoreSearch()
                                                }
                                            }

                                            delegate: Rectangle {
                                                required property var modelData
                                                width: ListView.view.width
                                                implicitHeight: sRow.implicitHeight + 20
                                                radius: win.cardRadius
                                                color: win.surfaceColor
                                                border.width: 1
                                                border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.42)

                                                RowLayout {
                                                    id: sRow
                                                    anchors.fill: parent
                                                    anchors.margins: 10
                                                    spacing: 12

                                                    AppIcon {
                                                        iconSize: 36
                                                        sourceName: modelData.source
                                                        pkgName: modelData.name
                                                        iconHint: modelData.iconName || ""
                                                        iconUrl: modelData.iconUrl || ""
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 3

                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            Label {
                                                                text: modelData.title || modelData.name
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 14
                                                                font.bold: true
                                                                elide: Text.ElideRight
                                                                horizontalAlignment: Text.AlignLeft
                                                            }
                                                            SourceBadge { src: modelData.source }
                                                            Label {
                                                                visible: (modelData.version || "").length > 0
                                                                text: "\u2066" + (modelData.version || "") + "\u2069"
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 11
                                                                color: win.mutedText
                                                            }
                                                            Label {
                                                                visible: !!modelData.installed
                                                                text: qsTr("Installed")
                                                                font.pixelSize: 11
                                                                font.bold: true
                                                                color: theme.colors.green || theme.accent
                                                            }
                                                            Item { Layout.fillWidth: true }
                                                        }

                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.summary || ""
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedText
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }

                                                    OutlineButton {
                                                        text: qsTr("Details")
                                                        onClicked: win.openPackage(modelData)
                                                    }

                                                    OutlineButton {
                                                        visible: !!modelData.installed
                                                        destructive: true
                                                        enabled: !backend.operationRunning
                                                        text: qsTr("Remove")
                                                        onClicked: backend.removePackage(modelData.source, modelData.name)
                                                    }

                                                    OutlineButton {
                                                        visible: !modelData.installed && win.canOneClickSetup(modelData.source)
                                                        enabled: win.canRunOneClickSetup(modelData.source) && !backend.operationRunning
                                                        text: qsTr("Setup")
                                                        onClicked: win.enableSource(modelData.source)
                                                    }

                                                    AccentButton {
                                                        visible: !modelData.installed && !win.canOneClickSetup(modelData.source)
                                                        enabled: !backend.operationRunning
                                                        text: qsTr("Install")
                                                        onClicked: backend.installPackage(modelData.source, modelData.name)
                                                    }
                                                }
                                            }
                                        }

                                        Label {
                                            anchors.centerIn: parent
                                            width: Math.min(parent.width - 48, 460)
                                            visible: !backend.searching && searchResultsArea.activeResults.length === 0
                                            horizontalAlignment: Text.AlignHCenter
                                            wrapMode: Text.Wrap
                                            color: win.mutedText
                                            font.pixelSize: 14
                                            text: {
                                                var _l = translator.language
                                                if (backend.searchQuery.length === 0)
                                                    return qsTr("Type a package name or keyword above and press Enter")
                                                return qsTr("No packages matched \"%1\"").arg(backend.searchQuery)
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // 2. Installed Packages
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
                                    id: installedCol
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    spacing: 12

                                    readonly property var activeInstalled: {
                                        const _i = backend.installedPackages
                                        const _f = backend.sourceFilter
                                        const _q = win.installedFilterText
                                        return win.filteredInstalledList()
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        TextField {
                                            id: installedFilterField
                                            objectName: "installedFilterField"
                                            Component.onCompleted: oproControls.installedFilterField = installedFilterField
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Filter installed packages by name or summary…")
                                            horizontalAlignment: Text.AlignLeft
                                            onTextChanged: win.installedFilterText = text
                                        }

                                        Label {
                                            text: {
                                                const _l = translator.language
                                                return qsTr("%Ln packages installed", "", installedCol.activeInstalled.length)
                                            }
                                            font.pixelSize: 12
                                            color: win.mutedText
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        ListView {
                                            id: installedList
                                            objectName: "installedList"
                                            anchors.fill: parent
                                            clip: true
                                            spacing: 8
                                            visible: installedCol.activeInstalled.length > 0
                                            model: installedCol.activeInstalled
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                            delegate: Rectangle {
                                                required property var modelData
                                                width: ListView.view.width
                                                implicitHeight: iRow.implicitHeight + 20
                                                radius: win.cardRadius
                                                color: win.surfaceColor
                                                border.width: 1
                                                border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.4)

                                                RowLayout {
                                                    id: iRow
                                                    anchors.fill: parent
                                                    anchors.margins: 10
                                                    spacing: 12

                                                    AppIcon {
                                                        iconSize: 34
                                                        sourceName: modelData.source
                                                        pkgName: modelData.name
                                                        iconHint: modelData.iconName || ""
                                                        iconUrl: modelData.iconUrl || ""
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            Label {
                                                                text: modelData.title || modelData.name
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 13
                                                                font.bold: true
                                                                horizontalAlignment: Text.AlignLeft
                                                            }
                                                            SourceBadge { src: modelData.source }
                                                            Label {
                                                                text: "\u2066" + (modelData.version || "") + "\u2069"
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 11
                                                                color: win.mutedText
                                                            }
                                                            Label {
                                                                visible: (modelData.size || "").length > 0
                                                                text: "\u2066" + (modelData.size || "") + "\u2069"
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 11
                                                                color: win.mutedText
                                                            }
                                                            Item { Layout.fillWidth: true }
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.summary || ""
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedText
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }

                                                    OutlineButton {
                                                        text: qsTr("Details")
                                                        onClicked: win.openPackage(modelData)
                                                    }
                                                    OutlineButton {
                                                        destructive: true
                                                        enabled: !backend.operationRunning
                                                        text: qsTr("Remove")
                                                        onClicked: backend.removePackage(modelData.source, modelData.name)
                                                    }
                                                }
                                            }
                                        }

                                        Label {
                                            anchors.centerIn: parent
                                            visible: !backend.loadingInstalled && installedCol.activeInstalled.length === 0
                                            color: win.mutedText
                                            font.pixelSize: 14
                                            text: qsTr("No installed packages match the current filter")
                                        }
                                    }
                                }
                            }
                    }
                }

                    // 3. Updates & Maintenance
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.section === 3 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                ColumnLayout {
                                    id: updatesCol
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    spacing: 12

                                    readonly property var activeUpdates: {
                                        const _u = backend.updates
                                        const _f = backend.sourceFilter
                                        return win.filteredUpdatesList()
                                    }

                                    StoreCard {
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 10

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("System Updates")
                                                    font.pixelSize: 18
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: {
                                                        var _l = translator.language
                                                        const count = updatesCol.activeUpdates.length
                                                        if (count > 0)
                                                            return qsTr("%Ln updates available", "", count)
                                                        if (backend.sourceFilter !== "all" && backend.updatesCount > 0)
                                                            return qsTr("No %1 updates available").arg(win.sourceLabel(backend.sourceFilter))
                                                        return qsTr("Everything is up to date")
                                                    }
                                                    font.pixelSize: 13
                                                    color: win.mutedText
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                OutlineButton {
                                                    enabled: !backend.checkingUpdates && !backend.operationRunning
                                                    text: qsTr("Check Updates")
                                                    onClicked: backend.checkUpdates()
                                                }
                                                AccentButton {
                                                    enabled: !backend.operationRunning
                                                    text: qsTr("Update All")
                                                    onClicked: backend.updateAll()
                                                }
                                            }
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        ListView {
                                            objectName: "updatesList"
                                            anchors.fill: parent
                                            clip: true
                                            spacing: 8
                                            visible: updatesCol.activeUpdates.length > 0
                                            model: updatesCol.activeUpdates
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
                                                    spacing: 12

                                                    AppIcon {
                                                        iconSize: 34
                                                        sourceName: modelData.source
                                                        pkgName: modelData.name
                                                        iconHint: modelData.iconName || ""
                                                        iconUrl: modelData.iconUrl || ""
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 8
                                                            Label {
                                                                text: modelData.title || modelData.name
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 13
                                                                font.bold: true
                                                                horizontalAlignment: Text.AlignLeft
                                                            }
                                                            SourceBadge { src: modelData.source }
                                                            Item { Layout.fillWidth: true }
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.currentVersion
                                                                ? ("\u2066" + modelData.currentVersion + " -> " + (modelData.version || "") + "\u2069")
                                                                : ("\u2066" + (modelData.version || "") + "\u2069")
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: win.mutedText
                                                            horizontalAlignment: Text.AlignLeft
                                                        }
                                                    }

                                                    AccentButton {
                                                        enabled: !backend.operationRunning
                                                        text: qsTr("Update")
                                                        onClicked: backend.updatePackage(modelData.source, modelData.name)
                                                    }
                                                }
                                            }
                                        }

                                        Label {
                                            anchors.centerIn: parent
                                            visible: !backend.checkingUpdates && updatesCol.activeUpdates.length === 0
                                            font.pixelSize: 14
                                            color: win.mutedText
                                            text: {
                                                var _l = translator.language
                                                if (backend.sourceFilter !== "all" && backend.updatesCount > 0)
                                                    return qsTr("No %1 updates available").arg(win.sourceLabel(backend.sourceFilter))
                                                return qsTr("Everything is up to date")
                                            }
                                        }
                                    }

                                    StoreCard {
                                        Label {
                                            text: qsTr("System Maintenance")
                                            font.pixelSize: 15
                                            font.bold: true
                                            horizontalAlignment: Text.AlignLeft
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Orphan Packages")
                                                    font.pixelSize: 13
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: {
                                                        var _l = translator.language
                                                        return backend.orphanCount > 0
                                                            ? qsTr("%Ln unused dependencies found", "", backend.orphanCount)
                                                            : qsTr("No unused dependencies")
                                                    }
                                                    font.pixelSize: 12
                                                    color: win.mutedText
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                            }
                                            OutlineButton {
                                                enabled: backend.orphanCount > 0 && !backend.operationRunning
                                                text: qsTr("Remove Orphans")
                                                onClicked: backend.cleanOrphans()
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    text: qsTr("Package Cache")
                                                    font.pixelSize: 13
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                                Label {
                                                    text: qsTr("Clean cached package archives to reclaim disk space")
                                                    font.pixelSize: 12
                                                    color: win.mutedText
                                                    wrapMode: Text.Wrap
                                                    Layout.fillWidth: true
                                                    horizontalAlignment: Text.AlignLeft
                                                }
                                            }
                                            OutlineButton {
                                                enabled: backend.nativeMaintenanceAvailable && !backend.operationRunning
                                                text: qsTr("Clean Cache")
                                                onClicked: backend.cleanCache()
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }

                    // 4. Sources Configuration & 1-Click Enablement
Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    asynchronous: false
                    property bool oproLoaded: false
                    active: win.section === 4 || oproLoaded
                    onLoaded: oproLoaded = true
                    sourceComponent: Component {
                            Item {
                                Flickable {
                                    id: sourcesFlick
                                    anchors.fill: parent
                                    anchors.margins: win.compact ? 10 : 18
                                    clip: true
                                    contentWidth: width
                                    contentHeight: sourcesCol.implicitHeight + 16
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                    ColumnLayout {
                                        id: sourcesCol
                                        width: sourcesFlick.width
                                        spacing: 12

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 4
                                            Label {
                                                text: qsTr("Package Sources")
                                                font.pixelSize: 20
                                                font.bold: true
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: qsTr("Configure which package repositories Opro Store searches, installs, and updates.")
                                                color: win.mutedText
                                                wrapMode: Text.Wrap
                                                horizontalAlignment: Text.AlignLeft
                                            }
                                        }

                                        StoreCard {
                                            visible: win.showArchSources
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 12
                                                SourceBadge { src: "arch" }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        text: qsTr("Arch Repositories (pacman)")
                                                        font.pixelSize: 15
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Official core, extra, and multilib Arch Linux packages.")
                                                        font.pixelSize: 12
                                                        color: win.mutedText
                                                        wrapMode: Text.Wrap
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                                Label {
                                                    text: backend.archAvailable ? qsTr("Active") : qsTr("Not installed")
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                    color: backend.archAvailable ? (theme.colors.green || theme.accent) : win.mutedText
                                                }
                                            }
                                        }

                                        StoreCard {
                                            visible: win.showArchSources
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 12
                                                SourceBadge { src: "aur" }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        text: qsTr("AUR (Arch User Repository)")
                                                        font.pixelSize: 15
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: {
                                                            const _l = translator.language
                                                            if (backend.aurAvailable) {
                                                                const parts = backend.aurHelper.split("/")
                                                                return qsTr("Community-maintained PKGBUILDs built with %1.").arg(parts[parts.length - 1] || "yay")
                                                            }
                                                            return qsTr("Community-maintained PKGBUILDs; install yay or paru to build AUR packages.")
                                                        }
                                                        font.pixelSize: 12
                                                        color: win.mutedText
                                                        wrapMode: Text.Wrap
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                                Label {
                                                    text: backend.aurAvailable ? qsTr("Active") : qsTr("Not installed")
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                    color: backend.aurAvailable ? (theme.colors.green || theme.accent) : win.mutedText
                                                }
                                            }
                                        }

                                        StoreCard {
                                            visible: backend.aptAvailable
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 12
                                                SourceBadge { src: "apt" }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        text: qsTr("Debian / Ubuntu Repositories (APT)")
                                                        font.pixelSize: 15
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Official system and PPA packages managed with apt and dpkg.")
                                                        font.pixelSize: 12
                                                        color: win.mutedText
                                                        wrapMode: Text.Wrap
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                                Label {
                                                    text: qsTr("Active")
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                    color: theme.colors.green || theme.accent
                                                }
                                            }
                                        }

                                        StoreCard {
                                            visible: backend.dnfAvailable
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 12
                                                SourceBadge { src: "dnf" }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        text: qsTr("Fedora Repositories (DNF)")
                                                        font.pixelSize: 15
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Official Fedora, RPM Fusion, and COPR packages managed with dnf.")
                                                        font.pixelSize: 12
                                                        color: win.mutedText
                                                        wrapMode: Text.Wrap
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                                Label {
                                                    text: qsTr("Active")
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                    color: theme.colors.green || theme.accent
                                                }
                                            }
                                        }

                                        StoreCard {
                                            visible: backend.zypperAvailable
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 12
                                                SourceBadge { src: "zypper" }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        text: qsTr("openSUSE Repositories (Zypper)")
                                                        font.pixelSize: 15
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Official openSUSE and OBS packages managed with zypper.")
                                                        font.pixelSize: 12
                                                        color: win.mutedText
                                                        wrapMode: Text.Wrap
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                                Label {
                                                    text: qsTr("Active")
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                    color: theme.colors.green || theme.accent
                                                }
                                            }
                                        }

                                        StoreCard {
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                SourceBadge { src: "flatpak" }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        text: qsTr("Flatpak & Flathub")
                                                        font.pixelSize: 15
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Sandboxed desktop applications from Flathub with zero system conflicts.")
                                                        font.pixelSize: 12
                                                        color: win.mutedText
                                                        wrapMode: Text.Wrap
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                                Label {
                                                    text: !backend.flatpakAvailable
                                                        ? qsTr("Not installed")
                                                        : (backend.flathubConfigured ? qsTr("Ready") : qsTr("Repository missing"))
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                    color: (backend.flatpakAvailable && backend.flathubConfigured)
                                                        ? (theme.colors.green || theme.accent)
                                                        : win.mutedText
                                                }
                                                AccentButton {
                                                    visible: !backend.flatpakAvailable || !backend.flathubConfigured
                                                    enabled: win.canRunOneClickSetup("flatpak") && !backend.operationRunning
                                                    text: {
                                                        const _l = translator.language
                                                        return win.setupButtonText("flatpak")
                                                    }
                                                    onClicked: backend.enableFlatpak()
                                                }
                                            }
                                        }

                                        StoreCard {
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                SourceBadge { src: "snap" }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        text: qsTr("Snap (snapd)")
                                                        font.pixelSize: 15
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Universal containerized applications managed by Snapcraft.")
                                                        font.pixelSize: 12
                                                        color: win.mutedText
                                                        wrapMode: Text.Wrap
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                                Label {
                                                    text: !backend.snapAvailable
                                                        ? qsTr("Not installed")
                                                        : (backend.snapServiceActive ? qsTr("Ready") : qsTr("Service inactive"))
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                    color: (backend.snapAvailable && backend.snapServiceActive)
                                                        ? (theme.colors.green || theme.accent)
                                                        : win.mutedText
                                                }
                                                AccentButton {
                                                    visible: !backend.snapAvailable || !backend.snapServiceActive
                                                    enabled: win.canRunOneClickSetup("snap") && !backend.operationRunning
                                                    text: {
                                                        const _l = translator.language
                                                        return win.setupButtonText("snap")
                                                    }
                                                    onClicked: backend.enableSnap()
                                                }
                                            }
                                        }

                                        StoreCard {
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 10
                                                SourceBadge { src: "mise" }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Label {
                                                        text: qsTr("Mise (Dev Runtimes & Tools)")
                                                        font.pixelSize: 15
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: qsTr("Polyglot runtime and CLI tool version manager (Node.js, Python, Go, Rust, Flutter, Java, CLI tools).")
                                                        font.pixelSize: 12
                                                        color: win.mutedText
                                                        wrapMode: Text.Wrap
                                                        horizontalAlignment: Text.AlignLeft
                                                    }
                                                }
                                                Label {
                                                    text: {
                                                        const _l = translator.language
                                                        if (!backend.miseAvailable)
                                                            return qsTr("Not installed")
                                                        return backend.miseVersion.length > 0
                                                            ? qsTr("Active (%1)").arg(backend.miseVersion)
                                                            : qsTr("Active")
                                                    }
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                    color: backend.miseAvailable ? (theme.colors.green || theme.accent) : win.mutedText
                                                }
                                                AccentButton {
                                                    visible: !backend.miseAvailable
                                                    enabled: win.canRunOneClickSetup("mise") && !backend.operationRunning
                                                    text: qsTr("Install Mise")
                                                    onClicked: backend.enableMise()
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                    }
                }
                }

                // Collapsible Live Streaming Task Output Drawer
                Rectangle {
                    id: logDrawer
                    objectName: "logDrawer"
                    visible: backend.logDrawerOpen
                    Layout.fillWidth: true
                    Layout.preferredHeight: 196
                    color: win.sidebarColor

                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 1
                        color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.5)
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Label {
                                text: qsTr("Task Output") + (backend.operationTarget ? " \u2022 \u2066" + backend.operationTarget + "\u2069" : "")
                                font.pixelSize: 12
                                font.bold: true
                                horizontalAlignment: Text.AlignLeft
                            }

                            Label {
                                text: backend.operationRunning
                                    ? qsTr("Running")
                                    : (backend.operationExitCode === 0 ? qsTr("Completed") : qsTr("Failed"))
                                font.pixelSize: 11
                                font.bold: true
                                color: backend.operationRunning
                                    ? theme.accent
                                    : (backend.operationExitCode === 0 ? (theme.colors.green || theme.accent) : (theme.colors.red || "#f7768e"))
                            }

                            Item { Layout.fillWidth: true }

                            OutlineButton {
                                visible: backend.operationRunning
                                destructive: true
                                text: qsTr("Cancel")
                                onClicked: backend.cancelOperation()
                            }
                            OutlineButton {
                                text: qsTr("Clear")
                                onClicked: backend.clearLog()
                            }
                            OutlineButton {
                                text: qsTr("Hide")
                                onClicked: backend.logDrawerOpen = false
                            }
                        }

                        ScrollView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            LayoutMirroring.enabled: false

                            TextArea {
                                id: logOutputArea
                                readOnly: true
                                text: backend.operationLog
                                textFormat: TextEdit.PlainText
                                font.family: "monospace"
                                font.pixelSize: 11
                                wrapMode: TextEdit.Wrap
                                onTextChanged: cursorPosition = length
                            }
                        }
                    }
                }
            }
        }
    }

    // Package Details Dialog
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
            Accessible.name: detailContent.pkg.title || detailContent.pkg.name || ""
            id: detailContent
            implicitWidth: Math.min(560, win.width - 32)
            spacing: 12
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            readonly property var pkg: backend.selectedPackage || ({})

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                AppIcon {
                    iconSize: 48
                    visible: (detailContent.pkg.name || "").length > 0
                    sourceName: detailContent.pkg.source || backend.nativeSource || "arch"
                    pkgName: detailContent.pkg.name || ""
                    iconHint: detailContent.pkg.iconName || ""
                    iconUrl: detailContent.pkg.iconUrl || ""
                }
                Label {
                    Layout.fillWidth: true
                    text: detailContent.pkg.title || detailContent.pkg.name || ""
                    textFormat: Text.PlainText
                    font.pixelSize: 20
                    font.bold: true
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignLeft
                }
                SourceBadge {
                    visible: (detailContent.pkg.source || "").length > 0
                    src: detailContent.pkg.source || backend.nativeSource || "arch"
                }
                BusyIndicator {
                    running: backend.loadingDetails
                    visible: running
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20
                }
            }

            Label {
                Layout.fillWidth: true
                text: detailContent.pkg.summary || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: win.mutedText
                horizontalAlignment: Text.AlignLeft
            }

            // Source variant switcher when curated package exists in multiple backends
            RowLayout {
                Layout.fillWidth: true
                visible: (detailContent.pkg.alternatives || []).length > 1
                spacing: 6

                Label {
                    text: qsTr("Also available from:")
                    font.pixelSize: 12
                    color: win.mutedText
                }
                Repeater {
                    model: detailContent.pkg.alternatives || []
                    delegate: PillChip {
                        required property var modelData
                        text: win.sourceLabel(modelData.source)
                        selected: (detailContent.pkg.source || "") === modelData.source
                        onClicked: backend.switchSelectedSource(modelData.source, modelData.name)
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 16
                rowSpacing: 6

                Label { text: qsTr("Repository"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label { Layout.fillWidth: true; text: "\u2066" + (detailContent.pkg.repo || "") + "\u2069"; textFormat: Text.PlainText; font.pixelSize: 12; horizontalAlignment: Text.AlignLeft }

                Label { text: qsTr("Version"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label { Layout.fillWidth: true; text: "\u2066" + (detailContent.pkg.version || "-") + "\u2069"; textFormat: Text.PlainText; font.pixelSize: 12; horizontalAlignment: Text.AlignLeft }

                Label { text: qsTr("License"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label { Layout.fillWidth: true; text: "\u2066" + (detailContent.pkg.license || "-") + "\u2069"; textFormat: Text.PlainText; font.pixelSize: 12; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignLeft }

                Label { text: qsTr("Size"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label { Layout.fillWidth: true; text: "\u2066" + (detailContent.pkg.size || "-") + "\u2069"; textFormat: Text.PlainText; font.pixelSize: 12; horizontalAlignment: Text.AlignLeft }

                Label { text: qsTr("Maintainer"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label { Layout.fillWidth: true; text: "\u2066" + (detailContent.pkg.maintainer || "-") + "\u2069"; textFormat: Text.PlainText; font.pixelSize: 12; elide: Text.ElideRight; horizontalAlignment: Text.AlignLeft }

                Label { text: qsTr("Homepage"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label {
                    Layout.fillWidth: true
                    readonly property string hpUrl: String(detailContent.pkg.url || "").trim()
                    readonly property bool linkable: hpUrl.indexOf("https://") === 0 || hpUrl.indexOf("http://") === 0
                    text: "\u2066" + (hpUrl.length > 0 ? hpUrl : "-") + "\u2069"
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    font.underline: linkable && hpMouse.containsMouse
                    color: linkable ? theme.accent : theme.foreground
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignLeft
                    MouseArea {
                        id: hpMouse
                        anchors.fill: parent
                        enabled: parent.linkable
                        hoverEnabled: true
                        cursorShape: parent.linkable ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: if (parent.linkable) Qt.openUrlExternally(parent.hpUrl)
                    }
                }

                Label { text: qsTr("Dependencies"); font.bold: true; font.pixelSize: 12; color: win.mutedText }
                Label { Layout.fillWidth: true; text: "\u2066" + (detailContent.pkg.depends || "-") + "\u2069"; textFormat: Text.PlainText; font.pixelSize: 12; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight; horizontalAlignment: Text.AlignLeft }
            }
        }

        footer: Item {
            implicitHeight: 54
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.bottomMargin: 12
                spacing: 8

                OutlineButton {
                    objectName: "inspectPkgbuildButton"
                    visible: (detailContent.pkg.source || "") === "aur"
                    text: qsTr("Inspect PKGBUILD")
                    onClicked: {
                        backend.fetchPkgbuild(detailContent.pkg.packageBase || detailContent.pkg.name)
                        pkgbuildDialog.open()
                    }
                }

                Item { Layout.fillWidth: true }

                OutlineButton {
                    text: qsTr("Close")
                    onClicked: detailDialog.close()
                }

                OutlineButton {
                    visible: !!detailContent.pkg.installed
                    destructive: true
                    enabled: !backend.operationRunning
                    text: qsTr("Remove")
                    onClicked: {
                        backend.removePackage(detailContent.pkg.source, detailContent.pkg.name)
                        detailDialog.close()
                    }
                }

                AccentButton {
                    objectName: "launchPkgButton"
                    visible: !!detailContent.pkg.installed
                             && backend.canLaunchPackage(detailContent.pkg.source || "", detailContent.pkg.name || "", detailContent.pkg.iconName || "")
                    text: qsTr("Open")
                    onClicked: {
                        backend.launchPackage(detailContent.pkg.source || "", detailContent.pkg.name || "", detailContent.pkg.iconName || "")
                        detailDialog.close()
                    }
                }

                AccentButton {
                    visible: !detailContent.pkg.installed && win.canOneClickSetup(detailContent.pkg.source)
                    enabled: win.canRunOneClickSetup(detailContent.pkg.source) && !backend.operationRunning
                    text: {
                        const _l = translator.language
                        return win.setupButtonText(detailContent.pkg.source)
                    }
                    onClicked: {
                        win.enableSource(detailContent.pkg.source)
                        detailDialog.close()
                    }
                }

                AccentButton {
                    visible: !detailContent.pkg.installed && !win.canOneClickSetup(detailContent.pkg.source)
                    enabled: !backend.operationRunning
                    text: qsTr("Install")
                    onClicked: {
                        backend.installPackage(detailContent.pkg.source, detailContent.pkg.name)
                        detailDialog.close()
                    }
                }
            }
        }
    }

    // AUR PKGBUILD Inspection Dialog
    Dialog {
        id: pkgbuildDialog
        objectName: "pkgbuildDialog"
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
            Accessible.name: qsTr("PKGBUILD Review")
            implicitWidth: Math.min(660, win.width - 32)
            implicitHeight: Math.min(440, win.height - 32)
            spacing: 10
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Label {
                    Layout.fillWidth: true
                    text: qsTr("PKGBUILD Review") + " \u2022 \u2066" + backend.pkgbuildPackage + "\u2069"
                    textFormat: Text.PlainText
                    font.pixelSize: 16
                    font.bold: true
                    horizontalAlignment: Text.AlignLeft
                }
                BusyIndicator {
                    running: backend.pkgbuildLoading
                    visible: running
                    Layout.preferredWidth: 22
                    Layout.preferredHeight: 22
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: win.smallRadius
                color: win.sidebarColor
                border.width: 1
                border.color: Qt.rgba(win.hairlineColor.r, win.hairlineColor.g, win.hairlineColor.b, 0.4)

                Label {
                    anchors.centerIn: parent
                    width: parent.width - 32
                    visible: backend.pkgbuildLoading || backend.pkgbuildError.length > 0
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: backend.pkgbuildError.length > 0 ? (theme.colors.red || "#f7768e") : win.mutedText
                    text: backend.pkgbuildLoading
                        ? qsTr("Loading PKGBUILD…")
                        : win.pkgbuildErrorText(backend.pkgbuildError)
                }

                ScrollView {
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    visible: !backend.pkgbuildLoading && backend.pkgbuildError.length === 0
                    LayoutMirroring.enabled: false

                    TextArea {
                        readOnly: true
                        text: backend.pkgbuildContent
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        font.family: "monospace"
                        font.pixelSize: 12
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
                    onClicked: pkgbuildDialog.close()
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
                            { k: "1", d: qsTr("Discover tab") },
                            { k: "2", d: qsTr("Search tab") },
                            { k: "3", d: qsTr("Installed tab") },
                            { k: "4", d: qsTr("Updates tab") },
                            { k: "5", d: qsTr("Sources tab") },
                            { k: "/ , Ctrl+F", d: qsTr("Focus search box") },
                            { k: "R", d: qsTr("Refresh packages & updates") },
                            { k: "U", d: qsTr("Check Updates") },
                            { k: "L", d: qsTr("Toggle build log drawer") },
                            { k: "?", d: qsTr("Show keyboard shortcuts") },
                            { k: "Q , Ctrl+Q", d: qsTr("Quit Opro Store") }
                        ]
                    }

                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 90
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
}
