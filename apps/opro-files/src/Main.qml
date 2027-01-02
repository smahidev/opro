import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import OproUi 1.0

ApplicationWindow {
    id: win
    width: 1180
    height: 760
    minimumWidth: 640
    minimumHeight: 420
    visible: true
    title: qsTr("Opro Files")
    color: theme.background
    LayoutMirroring.enabled: translator.language === "ar"
    LayoutMirroring.childrenInherit: true

    readonly property bool compact: width < 820

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property color surfaceColor: Qt.tint(theme.background, Qt.alpha(theme.foreground, theme.light ? 0.04 : 0.05))
    readonly property color sidebarColor: Qt.tint(theme.background, Qt.alpha(theme.foreground, theme.light ? 0.02 : 0.03))
    readonly property color mutedText: theme.colors.dark_foreground || Qt.alpha(theme.foreground, 0.65)
    readonly property color hairlineColor: Qt.alpha(theme.foreground, 0.13)
    readonly property int cardRadius: Math.max(8, Math.min(14, theme.radius > 0 ? theme.radius : 10))

    property bool editingPath: false
    property string pendingActionPath: ""
    property string pendingActionName: ""
    readonly property bool dialogOpen: newFolderDialog.visible || renameDialog.visible || deleteDialog.visible
    readonly property bool typing: editingPath || searchField.activeFocus || dialogOpen

    function startNewFolder() {
        newFolderField.text = ""
        newFolderDialog.visible = true
        newFolderField.forceActiveFocus()
    }

    function startRename(path, name) {
        if (!path) return
        win.pendingActionPath = path
        win.pendingActionName = name
        renameField.text = name
        renameDialog.visible = true
        renameField.forceActiveFocus()
        renameField.selectAll()
    }

    function startDeleteConfirm(path, name) {
        if (!path) return
        win.pendingActionPath = path
        win.pendingActionName = name
        deleteDialog.visible = true
    }

    function openContextMenu(item, x, y) {
        contextMenu.itemPath = item.path
        contextMenu.itemName = item.name
        contextMenu.itemIsDir = !!item.isDir
        contextMenu.popup(x, y)
    }

    // Keyboard shortcuts
    Shortcut { sequence: "Space"; enabled: !win.typing; onActivated: backend.toggleQuickLook() }
    Shortcut { sequence: "Escape"; enabled: backend.quickLookOpen || win.editingPath || win.dialogOpen; onActivated: {
        if (win.dialogOpen) { newFolderDialog.visible = false; renameDialog.visible = false; deleteDialog.visible = false }
        else if (backend.quickLookOpen) backend.closeQuickLook()
        else if (win.editingPath) win.editingPath = false
    } }
    Shortcut { sequence: "Up"; enabled: !win.typing && !contextMenu.opened && backend.itemCount > 0; onActivated: {
        if (backend.quickLookOpen) backend.stepQuickLook(-1)
        else {
            const next = Math.max(0, backend.selectedIndex - 1)
            backend.selectIndex(next)
            if (backend.viewMode === "list") fileList.positionViewAtIndex(next, ListView.Contain)
        }
    } }
    Shortcut { sequence: "Down"; enabled: !win.typing && !contextMenu.opened && backend.itemCount > 0; onActivated: {
        if (backend.quickLookOpen) backend.stepQuickLook(1)
        else {
            const next = Math.min(backend.itemCount - 1, backend.selectedIndex + 1)
            backend.selectIndex(next)
            if (backend.viewMode === "list") fileList.positionViewAtIndex(next, ListView.Contain)
        }
    } }
    Shortcut { sequence: "Return"; enabled: !win.typing && !backend.quickLookOpen && !contextMenu.opened && backend.selectedPath !== ""; onActivated: backend.openItem(backend.selectedPath) }
    Shortcut { sequence: "Enter"; enabled: !win.typing && !backend.quickLookOpen && !contextMenu.opened && backend.selectedPath !== ""; onActivated: backend.openItem(backend.selectedPath) }
    Shortcut { sequence: "Backspace"; enabled: !win.typing && !backend.quickLookOpen; onActivated: backend.goUp() }
    Shortcut { sequence: "Alt+Left"; enabled: !win.dialogOpen; onActivated: backend.goBack() }
    Shortcut { sequence: "Alt+Right"; enabled: !win.dialogOpen; onActivated: backend.goForward() }
    Shortcut { sequence: "Alt+Up"; enabled: !win.dialogOpen; onActivated: backend.goUp() }
    Shortcut { sequence: "Ctrl+L"; enabled: !win.dialogOpen; onActivated: { win.editingPath = true; pathField.text = backend.currentPath; pathField.forceActiveFocus(); pathField.selectAll() } }
    Shortcut { sequence: "Ctrl+F"; enabled: !win.dialogOpen; onActivated: { searchField.forceActiveFocus(); searchField.selectAll() } }
    Shortcut { sequence: "Ctrl+H"; enabled: !win.dialogOpen; onActivated: backend.setShowHidden(!backend.showHidden) }
    Shortcut { sequence: "Ctrl+Shift+N"; enabled: !win.dialogOpen; onActivated: win.startNewFolder() }
    Shortcut { sequence: "Ctrl+C"; enabled: !win.typing && backend.selectedPath !== ""; onActivated: backend.copyPath(backend.selectedPath) }
    Shortcut { sequence: "Ctrl+X"; enabled: !win.typing && backend.selectedPath !== ""; onActivated: backend.cutPath(backend.selectedPath) }
    Shortcut { sequence: "Ctrl+V"; enabled: !win.typing && backend.hasClipboard; onActivated: backend.pasteHere() }
    Shortcut { sequence: "F2"; enabled: !win.typing && backend.selectedPath !== ""; onActivated: win.startRename(backend.selectedPath, backend.selectedItem.name || "") }
    Shortcut { sequence: "Delete"; enabled: !win.typing && backend.selectedPath !== ""; onActivated: backend.trashItem(backend.selectedPath) }
    Shortcut { sequence: "Ctrl+Shift+T"; enabled: !win.dialogOpen; onActivated: backend.openInTerminal(backend.currentPath) }
    Shortcut { sequence: "F5"; onActivated: backend.refresh() }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Left Sidebar
        Rectangle {
            Layout.preferredWidth: win.compact ? 148 : Math.min(224, Math.max(168, win.width * 0.24))
            Layout.fillHeight: true
            color: win.sidebarColor
            border.width: 0

            Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 1
                color: win.hairlineColor
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: win.compact ? 8 : 14
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Image {
                        source: "qrc:/opro-files.svg"
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        fillMode: Image.PreserveAspectFit
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Opro Files")
                            color: theme.foreground
                            font.pixelSize: 15
                            font.bold: true
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            text: backend.demoMode ? qsTr("Demo preview") : qsTr("Quick Look ready")
                            color: win.mutedText
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: parent.width
                        spacing: 14

                        // Places
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Text {
                                text: qsTr("Places")
                                color: win.mutedText
                                font.pixelSize: 11
                                font.bold: true
                                Layout.leftMargin: 8
                            }
                            Repeater {
                                model: backend.places
                                delegate: Rectangle {
                                    id: placeItem
                                    objectName: "place_" + index
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 32
                                    radius: 7
                                    activeFocusOnTab: true
                                    readonly property bool active: backend.currentPath === modelData.path
                                    color: active ? Qt.alpha(theme.accent, 0.2) : (placeMouse.containsMouse ? Qt.alpha(theme.foreground, 0.06) : "transparent")
                                    border.width: placeItem.activeFocus ? 2 : 0
                                    border.color: theme.accent
                                    Accessible.role: Accessible.PageTab
                                    Accessible.name: modelData.name
                                    Accessible.selectable: true
                                    Accessible.selected: placeItem.active
                                    Accessible.focusable: true
                                    Keys.onReturnPressed: backend.navigate(modelData.path)
                                    Keys.onEnterPressed: backend.navigate(modelData.path)
                                    Keys.onSpacePressed: backend.navigate(modelData.path)
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        spacing: 8
                                        Text { text: modelData.glyph; font.pixelSize: 13 }
                                        Text {
                                            text: modelData.name
                                            color: active ? theme.accent : theme.foreground
                                            font.pixelSize: 13
                                            font.bold: active
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                    MouseArea {
                                        id: placeMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: backend.navigate(modelData.path)
                                    }
                                }
                            }
                        }

                        // Bookmarks
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: qsTr("Bookmarks")
                                    color: win.mutedText
                                    font.pixelSize: 11
                                    font.bold: true
                                    Layout.leftMargin: 8
                                    Layout.fillWidth: true
                                }
                                Text {
                                    id: pinToggleBtn
                                    text: backend.isBookmarked(backend.currentPath) ? qsTr("Pinned") : qsTr("+ Pin")
                                    color: theme.accent
                                    font.pixelSize: 11
                                    Layout.rightMargin: 8
                                    activeFocusOnTab: true
                                    Accessible.role: Accessible.Button
                                    Accessible.name: text
                                    Accessible.focusable: true
                                    Keys.onReturnPressed: {
                                        if (backend.isBookmarked(backend.currentPath))
                                            backend.removeBookmark(backend.currentPath)
                                        else
                                            backend.addBookmark(backend.currentPath)
                                    }
                                    Keys.onEnterPressed: {
                                        if (backend.isBookmarked(backend.currentPath))
                                            backend.removeBookmark(backend.currentPath)
                                        else
                                            backend.addBookmark(backend.currentPath)
                                    }
                                    Keys.onSpacePressed: {
                                        if (backend.isBookmarked(backend.currentPath))
                                            backend.removeBookmark(backend.currentPath)
                                        else
                                            backend.addBookmark(backend.currentPath)
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (backend.isBookmarked(backend.currentPath))
                                                backend.removeBookmark(backend.currentPath)
                                            else
                                                backend.addBookmark(backend.currentPath)
                                        }
                                    }
                                }
                            }
                            Repeater {
                                model: backend.bookmarks
                                delegate: Rectangle {
                                    id: bookmarkItem
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 30
                                    radius: 7
                                    activeFocusOnTab: true
                                    readonly property bool active: backend.currentPath === modelData.path
                                    color: active ? Qt.alpha(theme.accent, 0.2) : (bmMouse.containsMouse ? Qt.alpha(theme.foreground, 0.06) : "transparent")
                                    border.width: bookmarkItem.activeFocus ? 2 : 0
                                    border.color: theme.accent
                                    Accessible.role: Accessible.PageTab
                                    Accessible.name: modelData.name
                                    Accessible.selectable: true
                                    Accessible.selected: bookmarkItem.active
                                    Accessible.focusable: true
                                    Keys.onReturnPressed: backend.navigate(modelData.path)
                                    Keys.onEnterPressed: backend.navigate(modelData.path)
                                    Keys.onSpacePressed: backend.navigate(modelData.path)
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 6
                                        spacing: 6
                                        Text { text: "★"; color: theme.accent; font.pixelSize: 11 }
                                        Text {
                                            text: modelData.name
                                            color: theme.foreground
                                            font.pixelSize: 12
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: "×"
                                            color: win.mutedText
                                            font.pixelSize: 13
                                            visible: bmMouse.containsMouse
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: backend.removeBookmark(modelData.path)
                                            }
                                        }
                                    }
                                    MouseArea {
                                        id: bmMouse
                                        anchors.fill: parent
                                        z: -1
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: backend.navigate(modelData.path)
                                    }
                                }
                            }
                            Text {
                                visible: backend.bookmarks.length === 0
                                Layout.fillWidth: true
                                Layout.leftMargin: 8
                                text: qsTr("No pinned folders yet")
                                color: win.mutedText
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                        }

                        // Mounted Drives
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Text {
                                text: qsTr("Drives")
                                color: win.mutedText
                                font.pixelSize: 11
                                font.bold: true
                                Layout.leftMargin: 8
                            }
                            Repeater {
                                model: backend.drives
                                delegate: Rectangle {
                                    id: driveItem
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 46
                                    radius: 8
                                    activeFocusOnTab: true
                                    color: driveMouse.containsMouse ? Qt.alpha(theme.foreground, 0.06) : Qt.alpha(theme.foreground, 0.03)
                                    border.width: driveItem.activeFocus ? 2 : 1
                                    border.color: driveItem.activeFocus ? theme.accent : win.hairlineColor
                                    Accessible.role: Accessible.Button
                                    Accessible.name: modelData.name
                                    Accessible.description: modelData.usedText
                                    Accessible.focusable: true
                                    Keys.onReturnPressed: backend.navigate(modelData.path)
                                    Keys.onEnterPressed: backend.navigate(modelData.path)
                                    Keys.onSpacePressed: backend.navigate(modelData.path)
                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 4
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text {
                                                text: modelData.name
                                                color: theme.foreground
                                                font.pixelSize: 12
                                                font.bold: true
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                            Text {
                                                text: modelData.usedText
                                                color: win.mutedText
                                                font.pixelSize: 10
                                            }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 4
                                            radius: 2
                                            color: Qt.alpha(theme.foreground, 0.14)
                                            Rectangle {
                                                width: Math.max(4, parent.width * Math.min(1, modelData.ratio))
                                                height: parent.height
                                                radius: 2
                                                color: modelData.ratio > 0.88 ? "#ff6b6b" : theme.accent
                                            }
                                        }
                                    }
                                    MouseArea {
                                        id: driveMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: backend.navigate(modelData.path)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Main Workspace Column
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // Top Toolbar
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: win.width < 1000 ? 94 : 56
                color: win.surfaceColor
                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: win.hairlineColor
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.topMargin: win.width < 1000 ? 7 : 0
                    anchors.bottomMargin: win.width < 1000 ? 7 : 0
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: win.width >= 1000
                        spacing: 6

                        OproOutlineButton {
                            text: "‹"
                            Accessible.name: "Back"
                            enabled: backend.canGoBack
                            implicitWidth: 34
                            onClicked: backend.goBack()
                        }
                        OproOutlineButton {
                            text: "›"
                            Accessible.name: "Forward"
                            enabled: backend.canGoForward
                            implicitWidth: 34
                            onClicked: backend.goForward()
                        }
                        OproOutlineButton {
                            text: "↑"
                            Accessible.name: "Up"
                            enabled: backend.canGoUp
                            implicitWidth: 34
                            onClicked: backend.goUp()
                        }

                        // Breadcrumb / Path Edit Bar
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 96
                            Layout.preferredHeight: 34
                            radius: 8
                            color: Qt.alpha(theme.background, 0.65)
                            border.width: 1
                            border.color: win.editingPath ? theme.accent : win.hairlineColor

                            RowLayout {
                                visible: !win.editingPath
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 2

                                Flickable {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.rightMargin: 8
                                    contentWidth: crumbRow.implicitWidth
                                    clip: true
                                    onContentWidthChanged: {
                                        if (contentWidth > width) contentX = contentWidth - width
                                    }
                                    Row {
                                        id: crumbRow
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 2
                                        Repeater {
                                            model: backend.breadcrumbs
                                            delegate: Row {
                                                spacing: 2
                                                Text {
                                                    visible: index > 1
                                                    text: "›"
                                                    color: win.mutedText
                                                    font.pixelSize: 13
                                                    anchors.verticalCenter: parent.verticalCenter
                                                }
                                                Rectangle {
                                                    id: crumbItem
                                                    width: crumbText.implicitWidth + 12
                                                    height: 24
                                                    radius: 6
                                                    activeFocusOnTab: true
                                                    color: crumbMouse.containsMouse ? Qt.alpha(theme.foreground, 0.08) : "transparent"
                                                    border.width: crumbItem.activeFocus ? 2 : 0
                                                    border.color: theme.accent
                                                    Accessible.role: Accessible.Button
                                                    Accessible.name: modelData.name
                                                    Accessible.focusable: true
                                                    Keys.onReturnPressed: backend.navigate(modelData.path)
                                                    Keys.onEnterPressed: backend.navigate(modelData.path)
                                                    Keys.onSpacePressed: backend.navigate(modelData.path)
                                                    Text {
                                                        id: crumbText
                                                        anchors.centerIn: parent
                                                        text: modelData.name
                                                        color: index === backend.breadcrumbs.length - 1 ? theme.foreground : win.mutedText
                                                        font.pixelSize: 12
                                                        font.bold: index === backend.breadcrumbs.length - 1
                                                    }
                                                    MouseArea {
                                                        id: crumbMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: backend.navigate(modelData.path)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                Text {
                                    text: "✎"
                                    color: win.mutedText
                                    font.pixelSize: 12
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            win.editingPath = true
                                            pathField.text = backend.currentPath
                                            pathField.forceActiveFocus()
                                            pathField.selectAll()
                                        }
                                    }
                                }
                            }

                            TextField {
                                id: pathField
                                visible: win.editingPath
                                anchors.fill: parent
                                font.pixelSize: 12
                                leftPadding: 10
                                rightPadding: 10
                                Accessible.name: "Path"
                                background: Item {}
                                onAccepted: {
                                    win.editingPath = false
                                    backend.navigate(text)
                                }
                                onActiveFocusChanged: {
                                    if (!activeFocus) win.editingPath = false
                                }
                            }
                        }

                        TextField {
                            id: searchField
                            objectName: "searchField"
                            Layout.preferredWidth: win.width < 1000 ? 112 : 144
                            Layout.minimumWidth: 96
                            Layout.preferredHeight: 34
                            placeholderText: qsTr("Search…")
                            Accessible.name: placeholderText
                            font.pixelSize: 12
                            text: backend.searchQuery
                            onTextChanged: backend.setSearchQuery(text)
                        }

                        OproOutlineButton {
                            visible: win.width >= 1000
                            text: backend.viewMode === "list" ? qsTr("Grid") : qsTr("List")
                            onClicked: backend.setViewMode(backend.viewMode === "list" ? "grid" : "list")
                        }
                        OproOutlineButton {
                            visible: win.width >= 1000
                            text: backend.showHidden ? qsTr("Hidden: On") : qsTr("Hidden")
                            onClicked: backend.setShowHidden(!backend.showHidden)
                        }
                        OproOutlineButton {
                            visible: win.width >= 1000
                            text: qsTr("Quick Look")
                            enabled: backend.selectedPath !== ""
                            onClicked: backend.toggleQuickLook()
                        }
                        OproAccentButton {
                            visible: win.width >= 1000
                            text: qsTr("+ Folder")
                            onClicked: win.startNewFolder()
                        }
                        OproOutlineButton {
                            visible: win.width >= 1000
                            text: qsTr("Terminal")
                            onClicked: backend.openInTerminal(backend.currentPath)
                        }
                    }

                    RowLayout {
                        visible: win.width < 1000
                        Layout.fillWidth: true
                        spacing: 6

                        OproOutlineButton {
                            Layout.fillWidth: true
                            text: backend.viewMode === "list" ? qsTr("Grid") : qsTr("List")
                            onClicked: backend.setViewMode(backend.viewMode === "list" ? "grid" : "list")
                        }
                        OproOutlineButton {
                            Layout.fillWidth: true
                            text: backend.showHidden ? qsTr("Hidden: On") : qsTr("Hidden")
                            onClicked: backend.setShowHidden(!backend.showHidden)
                        }
                        OproOutlineButton {
                            Layout.fillWidth: true
                            text: qsTr("Quick Look")
                            enabled: backend.selectedPath !== ""
                            onClicked: backend.toggleQuickLook()
                        }
                        OproAccentButton {
                            Layout.fillWidth: true
                            text: qsTr("+ Folder")
                            onClicked: win.startNewFolder()
                        }
                        OproOutlineButton {
                            Layout.fillWidth: win.width >= 760
                            Layout.preferredWidth: win.width >= 760 ? -1 : 36
                            leftPadding: win.width >= 760 ? 12 : 6
                            rightPadding: win.width >= 760 ? 12 : 6
                            text: win.width >= 760 ? qsTr("Terminal") : ">_"
                            ToolTip.visible: hovered && win.width < 760
                            ToolTip.text: qsTr("Terminal") + " (Ctrl+Shift+T)"
                            onClicked: backend.openInTerminal(backend.currentPath)
                        }
                    }
                }
            }

            // Error / Status Banner
            OproStatusBanner {
                Layout.fillWidth: true
                Layout.leftMargin: 14
                Layout.rightMargin: 14
                Layout.topMargin: 8
                visible: backend.errorMessage !== "" || backend.statusMessage !== ""
                messageText: backend.errorMessage !== "" ? backend.errorMessage : backend.statusMessage
                isError: backend.errorMessage !== ""
                framed: true
                showDismiss: false
            }

            // List View Header
            Rectangle {
                visible: backend.viewMode === "list"
                Layout.fillWidth: true
                Layout.preferredHeight: 32
                color: Qt.alpha(theme.foreground, 0.025)
                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: win.hairlineColor
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    spacing: win.compact ? 6 : 10
                    Text {
                        text: qsTr("Name") + (backend.sortBy === "name" ? (backend.sortAscending ? " ↑" : " ↓") : "")
                        color: win.mutedText; font.pixelSize: 11; font.bold: true
                        Layout.fillWidth: true
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: backend.setSortBy("name") }
                    }
                    Text {
                        visible: !win.compact
                        text: qsTr("Type") + (backend.sortBy === "type" ? (backend.sortAscending ? " ↑" : " ↓") : "")
                        color: win.mutedText; font.pixelSize: 11; font.bold: true
                        Layout.preferredWidth: 96
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: backend.setSortBy("type") }
                    }
                    Text {
                        text: qsTr("Size") + (backend.sortBy === "size" ? (backend.sortAscending ? " ↑" : " ↓") : "")
                        color: win.mutedText; font.pixelSize: 11; font.bold: true
                        Layout.preferredWidth: win.compact ? 72 : 86; horizontalAlignment: Text.AlignRight
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: backend.setSortBy("size") }
                    }
                    Text {
                        visible: !win.compact
                        text: qsTr("Modified") + (backend.sortBy === "modified" ? (backend.sortAscending ? " ↑" : " ↓") : "")
                        color: win.mutedText; font.pixelSize: 11; font.bold: true
                        Layout.preferredWidth: 112; horizontalAlignment: Text.AlignRight
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: backend.setSortBy("modified") }
                    }
                }
            }

            // Main File Area
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                OproEmptyState {
                    anchors.centerIn: parent
                    width: 360
                    visible: backend.itemCount === 0
                    titleText: backend.searchQuery !== "" ? qsTr("No matching files") : qsTr("This folder is empty")
                    subtitleText: backend.searchQuery !== "" ? qsTr("Try clearing the search filter.") : qsTr("Create a folder or paste items here.")
                }

                // List View
                ListView {
                    id: fileList
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    spacing: 2
                    visible: backend.viewMode === "list" && backend.itemCount > 0
                    model: backend.entries
                    delegate: Rectangle {
                        width: fileList.width
                        height: 38
                        radius: 7
                        readonly property bool selected: backend.selectedIndex === index
                        color: selected ? Qt.alpha(theme.accent, 0.22) : (rowMouse.containsMouse ? Qt.alpha(theme.foreground, 0.06) : "transparent")
                        border.width: selected ? 1 : 0
                        border.color: Qt.alpha(theme.accent, 0.45)
                        Accessible.role: Accessible.ListItem
                        Accessible.name: modelData.name
                        Accessible.description: (modelData.isDir ? qsTr("Folder") : (modelData.extension || qsTr("File"))) + " " + modelData.sizeText
                        Accessible.selectable: true
                        Accessible.selected: selected
                        Accessible.focusable: true

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: win.compact ? 6 : 10
                            Text {
                                text: modelData.glyph
                                font.pixelSize: 15
                                Layout.preferredWidth: 22
                                horizontalAlignment: Text.AlignHCenter
                            }
                            Text {
                                text: modelData.name
                                color: modelData.isHidden ? win.mutedText : theme.foreground
                                font.pixelSize: 13
                                font.bold: modelData.isDir
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                visible: !win.compact
                                text: modelData.isDir ? qsTr("Folder") : (modelData.extension || qsTr("File"))
                                color: win.mutedText
                                font.pixelSize: 11
                                Layout.preferredWidth: 96
                                elide: Text.ElideRight
                            }
                            Text {
                                text: modelData.sizeText
                                color: win.mutedText
                                font.pixelSize: 12
                                Layout.preferredWidth: win.compact ? 72 : 86
                                horizontalAlignment: Text.AlignRight
                            }
                            Text {
                                visible: !win.compact
                                text: modelData.modifiedText
                                color: win.mutedText
                                font.pixelSize: 12
                                Layout.preferredWidth: 112
                                horizontalAlignment: Text.AlignRight
                            }
                        }

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: function(mouse) {
                                backend.selectIndex(index)
                                if (mouse.button === Qt.RightButton)
                                    win.openContextMenu(modelData, mouse.x, mouse.y)
                            }
                            onDoubleClicked: function(mouse) {
                                if (mouse.button === Qt.LeftButton)
                                    backend.openItem(modelData.path)
                            }
                        }
                    }
                }

                // Grid View
                GridView {
                    id: fileGrid
                    anchors.fill: parent
                    anchors.margins: 12
                    clip: true
                    cellWidth: 144
                    cellHeight: 132
                    visible: backend.viewMode === "grid" && backend.itemCount > 0
                    model: backend.entries
                    delegate: Item {
                        width: fileGrid.cellWidth
                        height: fileGrid.cellHeight
                        readonly property bool selected: backend.selectedIndex === index
                        Accessible.role: Accessible.ListItem
                        Accessible.name: modelData.name
                        Accessible.description: (modelData.isDir ? qsTr("Folder") : (modelData.extension || qsTr("File"))) + " " + modelData.sizeText
                        Accessible.selectable: true
                        Accessible.selected: selected
                        Accessible.focusable: true
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 6
                            radius: 10
                            color: selected ? Qt.alpha(theme.accent, 0.22) : (tileMouse.containsMouse ? Qt.alpha(theme.foreground, 0.06) : Qt.alpha(theme.foreground, 0.025))
                            border.width: 1
                            border.color: selected ? Qt.alpha(theme.accent, 0.6) : win.hairlineColor

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 6
                                Item {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Image {
                                        anchors.fill: parent
                                        visible: modelData.thumbnailUrl !== ""
                                        source: modelData.thumbnailUrl
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        sourceSize.width: 128
                                        sourceSize.height: 96
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        visible: modelData.thumbnailUrl === ""
                                        text: modelData.glyph
                                        font.pixelSize: 36
                                    }
                                }
                                Text {
                                    text: modelData.name
                                    color: modelData.isHidden ? win.mutedText : theme.foreground
                                    font.pixelSize: 12
                                    font.bold: modelData.isDir
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideMiddle
                                    Layout.fillWidth: true
                                }
                            }

                            MouseArea {
                                id: tileMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: function(mouse) {
                                    backend.selectIndex(index)
                                    if (mouse.button === Qt.RightButton)
                                        win.openContextMenu(modelData, mouse.x, mouse.y)
                                }
                                onDoubleClicked: function(mouse) {
                                    if (mouse.button === Qt.LeftButton)
                                        backend.openItem(modelData.path)
                                }
                            }
                        }
                    }
                }
            }

            // Bottom Status Bar
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                color: win.surfaceColor
                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: win.hairlineColor
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 12
                    Text {
                        text: qsTr("%1 items (%2 folders, %3 files)").arg(backend.itemCount).arg(backend.folderCount).arg(backend.fileCount)
                        color: win.mutedText
                        font.pixelSize: 11
                    }
                    Item { Layout.fillWidth: true }
                    RowLayout {
                        visible: backend.hasClipboard
                        spacing: 6
                        Text {
                            text: backend.clipboardMode === "cut" ? qsTr("Cut ready") : qsTr("Copied")
                            color: theme.accent
                            font.pixelSize: 11
                            font.bold: true
                        }
                        OproOutlineButton {
                            text: qsTr("Paste Here")
                            buttonHeight: 24
                            onClicked: backend.pasteHere()
                        }
                    }
                    Text {
                        visible: !win.compact
                        text: qsTr("Space: Quick Look  •  Ctrl+L: Path  •  Ctrl+H: Hidden")
                        color: win.mutedText
                        font.pixelSize: 11
                    }
                }
            }
        }
    }

    // Context Menu
    Menu {
        id: contextMenu
        property string itemPath: ""
        property string itemName: ""
        property bool itemIsDir: false
        MenuItem { text: qsTr("Open"); onTriggered: backend.openItem(contextMenu.itemPath) }
        MenuItem { text: qsTr("Quick Look"); onTriggered: backend.openQuickLook(contextMenu.itemPath) }
        MenuSeparator {}
        MenuItem { text: qsTr("Copy"); onTriggered: backend.copyPath(contextMenu.itemPath) }
        MenuItem { text: qsTr("Cut"); onTriggered: backend.cutPath(contextMenu.itemPath) }
        MenuItem { text: qsTr("Rename"); onTriggered: win.startRename(contextMenu.itemPath, contextMenu.itemName) }
        MenuItem { text: qsTr("Copy Path"); onTriggered: backend.copyPathToClipboard(contextMenu.itemPath) }
        MenuItem { text: qsTr("Open in Terminal"); onTriggered: backend.openInTerminal(contextMenu.itemPath) }
        MenuSeparator {}
        MenuItem { text: qsTr("Move to Trash"); onTriggered: backend.trashItem(contextMenu.itemPath) }
        MenuItem { text: qsTr("Delete Permanently"); onTriggered: win.startDeleteConfirm(contextMenu.itemPath, contextMenu.itemName) }
    }

    // Spacebar Quick Look Frosted Overlay
    Rectangle {
        id: quickLookBackdrop
        anchors.fill: parent
        visible: backend.quickLookOpen
        color: Qt.alpha("#05070d", 0.58)
        z: 50

        MouseArea {
            anchors.fill: parent
            onClicked: backend.closeQuickLook()
        }

        Rectangle {
            id: quickLookCard
            width: Math.min(parent.width - 96, 780)
            height: Math.min(parent.height - 96, 560)
            anchors.centerIn: parent
            radius: win.cardRadius + 4
            color: win.surfaceColor
            border.width: 1
            border.color: Qt.alpha(theme.foreground, 0.2)

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 12

                // Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Text { text: backend.quickLookData.glyph || "📃"; font.pixelSize: 20 }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            text: backend.quickLookData.name || ""
                            color: theme.foreground
                            font.pixelSize: 16
                            font.bold: true
                            elide: Text.ElideMiddle
                            Layout.fillWidth: true
                        }
                        Text {
                            readonly property string dim: backend.quickLookData.imageDimensions || ""
                            text: (backend.quickLookData.mimeType || "")
                                  + "  •  " + (backend.quickLookData.sizeText || "")
                                  + (dim !== "" ? "  •  " + dim : "")
                            color: win.mutedText
                            font.pixelSize: 11
                        }
                    }
                    OproOutlineButton {
                        text: "↑"
                        implicitWidth: 32
                        onClicked: backend.stepQuickLook(-1)
                    }
                    OproOutlineButton {
                        text: "↓"
                        implicitWidth: 32
                        onClicked: backend.stepQuickLook(1)
                    }
                }

                // Body
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 10
                    color: Qt.alpha(theme.background, 0.72)
                    border.width: 1
                    border.color: win.hairlineColor
                    clip: true

                    // Image Preview
                    Image {
                        anchors.fill: parent
                        anchors.margins: 12
                        visible: backend.quickLookData.kind === "image"
                        source: backend.quickLookData.imageUrl || ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                    }

                    // Text / Code Preview
                    ScrollView {
                        anchors.fill: parent
                        anchors.margins: 12
                        visible: backend.quickLookData.kind === "text"
                        clip: true
                        TextArea {
                            readOnly: true
                            wrapMode: TextEdit.NoWrap
                            text: backend.quickLookData.textContent || ""
                            color: theme.foreground
                            font.family: "JetBrains Mono, monospace"
                            font.pixelSize: 12
                            background: Item {}
                            selectByMouse: true
                        }
                    }

                    // Directory Preview
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        visible: backend.quickLookData.kind === "directory"
                        spacing: 8
                        Text {
                            text: qsTr("%1 items inside").arg(backend.quickLookData.dirCount || 0)
                            color: theme.foreground
                            font.pixelSize: 14
                            font.bold: true
                        }
                        ScrollView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            ColumnLayout {
                                spacing: 4
                                Repeater {
                                    model: backend.quickLookData.dirChildren || []
                                    delegate: Text {
                                        text: "•  " + modelData
                                        color: win.mutedText
                                        font.pixelSize: 13
                                    }
                                }
                            }
                        }
                    }

                    // Generic File Info
                    ColumnLayout {
                        anchors.centerIn: parent
                        visible: backend.quickLookData.kind === "info"
                        spacing: 8
                        Text {
                            text: backend.quickLookData.glyph || "📃"
                            font.pixelSize: 54
                            Layout.alignment: Qt.AlignHCenter
                        }
                        Text {
                            text: qsTr("No inline preview available")
                            color: theme.foreground
                            font.pixelSize: 15
                            font.bold: true
                            Layout.alignment: Qt.AlignHCenter
                        }
                        Text {
                            text: qsTr("Permissions: %1  •  Modified: %2")
                                  .arg(backend.quickLookData.permissions || "")
                                  .arg(backend.quickLookData.modifiedText || "")
                            color: win.mutedText
                            font.pixelSize: 12
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }
                }

                // Footer
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        text: backend.quickLookData.kind === "text"
                              ? qsTr("%1 lines").arg(backend.quickLookData.lineCount || 0)
                              : (backend.quickLookData.permissions || "")
                        color: win.mutedText
                        font.pixelSize: 11
                    }
                    Item { Layout.fillWidth: true }
                    OproOutlineButton {
                        text: qsTr("Copy Path")
                        onClicked: backend.copyPathToClipboard(backend.quickLookData.path || "")
                    }
                    OproAccentButton {
                        text: qsTr("Open")
                        onClicked: backend.openItem(backend.quickLookData.path || "")
                    }
                    OproOutlineButton {
                        text: qsTr("Close")
                        onClicked: backend.closeQuickLook()
                    }
                }
            }
        }
    }

    // Inline New Folder Dialog
    Rectangle {
        id: newFolderDialog
        anchors.fill: parent
        visible: false
        color: Qt.alpha("#05070d", 0.55)
        z: 60
        Accessible.role: Accessible.Dialog
        Accessible.name: qsTr("New Folder")
        MouseArea { anchors.fill: parent; onClicked: newFolderDialog.visible = false }
        Rectangle {
            width: 380
            anchors.centerIn: parent
            height: nfCol.implicitHeight + 36
            radius: win.cardRadius
            color: win.surfaceColor
            border.width: 1
            border.color: win.hairlineColor
            MouseArea { anchors.fill: parent }
            ColumnLayout {
                id: nfCol
                anchors.fill: parent
                anchors.margins: 18
                spacing: 12
                Text { text: qsTr("New Folder"); color: theme.foreground; font.pixelSize: 15; font.bold: true }
                TextField {
                    id: newFolderField
                    Layout.fillWidth: true
                    placeholderText: qsTr("Folder name")
                    onAccepted: {
                        if (backend.createFolder(text)) newFolderDialog.visible = false
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    OproOutlineButton { text: qsTr("Cancel"); onClicked: newFolderDialog.visible = false }
                    OproAccentButton { text: qsTr("Create"); onClicked: { if (backend.createFolder(newFolderField.text)) newFolderDialog.visible = false } }
                }
            }
        }
    }

    // Inline Rename Dialog
    Rectangle {
        id: renameDialog
        anchors.fill: parent
        visible: false
        color: Qt.alpha("#05070d", 0.55)
        z: 60
        Accessible.role: Accessible.Dialog
        Accessible.name: qsTr("Rename Item")
        MouseArea { anchors.fill: parent; onClicked: renameDialog.visible = false }
        Rectangle {
            width: 380
            anchors.centerIn: parent
            height: rnCol.implicitHeight + 36
            radius: win.cardRadius
            color: win.surfaceColor
            border.width: 1
            border.color: win.hairlineColor
            MouseArea { anchors.fill: parent }
            ColumnLayout {
                id: rnCol
                anchors.fill: parent
                anchors.margins: 18
                spacing: 12
                Text { text: qsTr("Rename Item"); color: theme.foreground; font.pixelSize: 15; font.bold: true }
                TextField {
                    id: renameField
                    Layout.fillWidth: true
                    placeholderText: qsTr("New name")
                    onAccepted: {
                        if (backend.renameItem(win.pendingActionPath, text)) renameDialog.visible = false
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    OproOutlineButton { text: qsTr("Cancel"); onClicked: renameDialog.visible = false }
                    OproAccentButton { text: qsTr("Rename"); onClicked: { if (backend.renameItem(win.pendingActionPath, renameField.text)) renameDialog.visible = false } }
                }
            }
        }
    }

    // Confirm Permanent Delete Dialog
    Rectangle {
        id: deleteDialog
        anchors.fill: parent
        visible: false
        color: Qt.alpha("#05070d", 0.55)
        z: 60
        Accessible.role: Accessible.Dialog
        Accessible.name: qsTr("Delete Permanently?")
        MouseArea { anchors.fill: parent; onClicked: deleteDialog.visible = false }
        Rectangle {
            width: 400
            anchors.centerIn: parent
            height: dlCol.implicitHeight + 36
            radius: win.cardRadius
            color: win.surfaceColor
            border.width: 1
            border.color: win.hairlineColor
            MouseArea { anchors.fill: parent }
            ColumnLayout {
                id: dlCol
                anchors.fill: parent
                anchors.margins: 18
                spacing: 12
                Text { text: qsTr("Delete Permanently?"); color: theme.foreground; font.pixelSize: 15; font.bold: true }
                Text {
                    text: qsTr("This will permanently remove \"%1\" and cannot be undone.").arg(win.pendingActionName)
                    color: win.mutedText
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    OproOutlineButton { text: qsTr("Cancel"); onClicked: deleteDialog.visible = false }
                    OproAccentButton {
                        text: qsTr("Delete")
                        onClicked: {
                            deleteDialog.visible = false
                            backend.deletePermanently(win.pendingActionPath)
                        }
                    }
                }
            }
        }
    }
}
