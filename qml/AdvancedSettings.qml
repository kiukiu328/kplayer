pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Dialogs

Dialog {
    id: root
    required property var player
    required property var shortcutBindings
    property string captureDirectory: ""
    signal captureDirectorySaved(string directory)
    property string subtitleLanguage: ""
    property real maximumSpeed: 16
    property real playbackSpeed: 1
    property bool previewEnabled: true
    signal previewSaved(bool enabled)
    signal speedSaved(real speed, real maximum)
    property int subtitleTrackNumber: 0
    property string subtitleTrackName: ""
    property string subtitleRules: ""
    property bool subtitleStyleOverride: false
    property var currentSubtitleTrack: null
    property var pendingSubtitleTrack: null
    property string pendingRuleKind: ""
    signal subtitleSaved(string language, int track, bool overrideStyle, string trackName, string rules)
    property int currentPage: 0
    onCurrentPageChanged: {
        const view = settingsScroll.contentItem as Flickable
        if (view)
            view.contentY = 0
    }
    property point dragOffset: Qt.point(0, 0)
    x: Math.max(0, Math.min(parent.width - width,
                           (parent.width - width) / 2 + dragOffset.x))
    y: Math.max(0, Math.min(parent.height - height,
                           (parent.height - height) / 2 + dragOffset.y))
    readonly property var pageTitles: [qsTr("一般"), qsTr("播放"), qsTr("字幕"), qsTr("Shortcuts")]
    readonly property var pageDescriptions: [
        qsTr("Choose your language and where captured frames are saved."),
        qsTr("Adjust playback speed and timeline previews."),
        qsTr("Choose subtitle preferences and automatic selection rules."),
        qsTr("Select an action to edit its keys. Changes apply when you save.")
    ]
    readonly property string saveButtonText: qsTr("Save")
    readonly property string cancelButtonText: qsTr("Cancel")
    title: qsTr("進階設定")
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape
    font.family: Theme.fontFamily
    palette.window: Theme.chromeBackground
    palette.windowText: Theme.textPrimary
    palette.text: Theme.textPrimary
    palette.base: Theme.searchBackground
    palette.button: Theme.buttonBackground
    palette.buttonText: Theme.textPrimary
    palette.highlight: Theme.accent
    palette.highlightedText: Theme.chromeBackground

    onAboutToShow: {
        dragOffset = Qt.point(0, 0)
        speedLimit.value = Math.round(maximumSpeed * 10)
        customSpeed.value = Math.round(playbackSpeed * 10)
        seekPreview.checked = previewEnabled
        captureDirectoryInput.text = captureDirectory
        interfaceLanguage.currentIndex = AppLanguage.language === "en" ? 1 : 0
        subtitleSettings.reset(subtitleLanguage, subtitleTrackNumber, subtitleTrackName,
                               subtitleRules, subtitleStyleOverride)
        shortcutSettings.reset()
        const view = settingsScroll.contentItem as Flickable
        view.contentY = 0
    }
    onOpened: {
        if (pendingSubtitleTrack) {
            subtitleSettings.addCurrentRule(pendingRuleKind, pendingSubtitleTrack)
            pendingSubtitleTrack = null
            pendingRuleKind = ""
        }
    }
    onClosed: {
        captureFolderDialog.close()
        pendingSubtitleTrack = null
        pendingRuleKind = ""
    }
    function openForCurrentSubtitleRule() {
        openForSubtitleRule("")
    }
    function openForSubtitleRule(kind: string) {
        if (!currentSubtitleTrack)
            return
        currentPage = 2
        if (opened) {
            subtitleSettings.addCurrentRule(kind, currentSubtitleTrack)
        } else {
            pendingSubtitleTrack = currentSubtitleTrack
            pendingRuleKind = kind
            open()
        }
    }
    onAccepted: {
        if (!shortcutSettings.apply())
            return
        speedSaved(customSpeed.value / 10, speedLimit.value / 10)
        previewSaved(seekPreview.checked)
        captureDirectorySaved(captureDirectoryInput.text)
        AppLanguage.language = interfaceLanguage.currentIndex === 1 ? "en" : "zh_TW"
        subtitleSaved(subtitleSettings.normalizedLanguage, subtitleSettings.trackNumber,
                      subtitleSettings.overrideStyle, subtitleSettings.trackName.trim(),
                      subtitleSettings.serializedRules())
    }

    FolderDialog {
        id: captureFolderDialog
        objectName: "captureFolderDialog"
        title: qsTr("Choose frame capture folder")
        onAccepted: captureDirectoryInput.text = root.player.capturePathFromUrl(selectedFolder)
    }

    padding: 0
    background: Rectangle {
        color: Theme.chromeBackground
        border.color: Theme.buttonBackground
        radius: 12
    }
    footer: Item {
        implicitHeight: 68
        Rectangle {
            width: parent.width
            height: 1
            color: Theme.tabBackground
        }
        RowLayout {
            anchors { fill: parent; margins: 16 }
            spacing: 10
            Label {
                Layout.fillWidth: true
                Layout.maximumWidth: 400
                visible: root.width >= 650
                text: !shortcutSettings.shortcutsValid ? qsTr("Resolve shortcut conflicts before saving.")
                    : shortcutSettings.changedCount > 0
                        ? qsTr("%1 shortcut actions changed. Save to apply.").arg(shortcutSettings.changedCount)
                        : qsTr("Changes apply when you save.")
                color: shortcutSettings.shortcutsValid ? Theme.textMuted : Theme.accent
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }
            Item { Layout.fillWidth: true }
            Button {
                id: cancelButton
                objectName: "advancedSettingsCancelButton"
                text: root.cancelButtonText
                implicitWidth: Math.max(96, contentItem.implicitWidth + 32)
                implicitHeight: 40
                onClicked: root.reject()
                background: Rectangle {
                    radius: 6
                    color: cancelButton.hovered ? Theme.buttonHover : Theme.searchBackground
                    border.color: cancelButton.activeFocus ? Theme.accent : Theme.buttonBackground
                }
            }
            Button {
                id: saveButton
                objectName: "advancedSettingsSaveButton"
                text: root.saveButtonText
                enabled: subtitleSettings.rulesValid && shortcutSettings.shortcutsValid
                implicitWidth: Math.max(96, contentItem.implicitWidth + 32)
                implicitHeight: 40
                font.bold: true
                palette.buttonText: enabled ? Theme.chromeBackground : Theme.textMuted
                onClicked: root.accept()
                background: Rectangle {
                    radius: 6
                    color: saveButton.enabled ? Theme.accent : Theme.buttonBackground
                    border.color: saveButton.activeFocus ? Theme.textPrimary : Theme.transparent
                }
            }
        }
    }
    header: Item {
        implicitHeight: 56
        MouseArea {
            objectName: "settingsDragHandle"
            anchors.fill: parent
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            preventStealing: true
            property point pressPosition
            property point startPosition
            onPressed: (mouse) => {
                pressPosition = mapToItem(root.parent, mouse.x, mouse.y)
                startPosition = Qt.point(root.x, root.y)
            }
            onPositionChanged: (mouse) => {
                if (pressed) {
                    const position = mapToItem(root.parent, mouse.x, mouse.y)
                    root.dragOffset = Qt.point(
                        startPosition.x + position.x - pressPosition.x
                            - (root.parent.width - root.width) / 2,
                        startPosition.y + position.y - pressPosition.y
                            - (root.parent.height - root.height) / 2)
                }
            }
        }
        Label {
            anchors.left: parent.left
            anchors.leftMargin: 24
            anchors.verticalCenter: parent.verticalCenter
            text: root.title
            color: Theme.textPrimary
            font.pixelSize: 20
            font.bold: true
        }
        IconButton {
            objectName: "advancedSettingsCloseButton"
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            width: 36; height: 36
            iconName: "close"
            iconSize: 18
            label: root.cancelButtonText
            onClicked: root.reject()
        }
    }

    component SettingsCard: Rectangle {
        id: card
        default property alias contents: cardColumn.data
        property string heading
        implicitHeight: cardColumn.implicitHeight + 40
        color: Theme.tabBackground
        border.color: Theme.buttonBackground
        radius: 12
        Column {
            id: cardColumn
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 14
            Label {
                text: card.heading
                color: Theme.textPrimary
                font.pixelSize: 18
                font.bold: true
            }
            Rectangle { width: parent.width; height: 1; color: Theme.buttonBackground }
        }
    }

    component SettingsComboBox: ComboBox {
        id: combo
        delegate: ItemDelegate {
            id: entry
            required property var model
            required property int index
            objectName: combo.objectName + "Option" + index
            width: ListView.view.width
            text: model[combo.textRole]
            font.weight: combo.currentIndex === index ? Font.DemiBold : Font.Normal
            highlighted: combo.highlightedIndex === index
            hoverEnabled: combo.hoverEnabled
            palette.text: Theme.textPrimary
            palette.highlightedText: Theme.accent
            background: Rectangle {
                color: entry.highlighted || entry.hovered || entry.down
                    ? Theme.chromeHover : Theme.searchBackground
            }
        }
    }

    contentItem: RowLayout {
        spacing: 0
        Rectangle {
            Layout.preferredWidth: root.width < 650 ? 120 : 156
            Layout.fillHeight: true
            color: Theme.searchBackground
            Column {
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: 8
                Label {
                    text: qsTr("KPlayer")
                    color: Theme.textPrimary
                    font.pixelSize: 22
                    font.bold: true
                    leftPadding: 12
                    bottomPadding: 12
                    topPadding: 8
                }
                Repeater {
                    model: root.pageTitles
                    delegate: Button {
                        id: navigationButton
                        objectName: "settingsPage" + index
                        required property int index
                        required property string modelData
                        width: parent.width
                        height: 44
                        text: modelData
                        checkable: true
                        checked: root.currentPage === navigationButton.index
                        onClicked: root.currentPage = navigationButton.index
                        contentItem: Label {
                            text: navigationButton.text
                            leftPadding: 12
                            verticalAlignment: Text.AlignVCenter
                            color: root.currentPage === navigationButton.index ? Theme.accent : Theme.textPrimary
                            font.pixelSize: 14
                        }
                        background: Rectangle {
                            radius: 8
                            color: root.currentPage === navigationButton.index ? Theme.panelBackground
                                  : navigationButton.hovered ? Theme.chromeHover : Theme.transparent
                            Rectangle {
                                width: 3
                                height: 22
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                radius: 1
                                color: Theme.accent
                                visible: root.currentPage === navigationButton.index
                            }
                        }
                    }
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: root.width < 650 || root.height < 550 ? 16 : 24
            spacing: 8
            Label {
                text: root.pageTitles[root.currentPage]
                color: Theme.textPrimary
                font.pixelSize: 26
                font.bold: true
            }
            Label {
                Layout.fillWidth: true
                text: root.pageDescriptions[root.currentPage]
                visible: root.height >= 550
                color: Theme.textMuted
                font.pixelSize: 13
                wrapMode: Text.WordWrap
                Layout.bottomMargin: 8
            }
            ShortcutSettings {
                id: shortcutSettings
                objectName: "shortcutSettings"
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.currentPage === 3
                bindings: root.shortcutBindings
            }
            ScrollView {
                id: settingsScroll
                objectName: "advancedSettingsScroll"
                visible: root.currentPage !== 3
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: availableWidth
                clip: true
                Column {
                    width: settingsScroll.availableWidth
                    padding: 0
                    spacing: 20
                    SettingsCard {
                        width: parent.width - parent.padding * 2
                        visible: root.currentPage === 0
                        heading: qsTr("語言")
                        GridLayout {
                            width: parent.width
                            columns: root.width < 650 ? 1 : 2
                            columnSpacing: 20
                            rowSpacing: 18
                            Label {
                                text: qsTr("介面語言")
                                color: Theme.textPrimary
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                            }
                            SettingsComboBox {
                                id: interfaceLanguage
                                objectName: "interfaceLanguageChoice"
                                Layout.preferredWidth: root.width < 650 ? 150 : 220
                                model: ["中文", "English"]
                                Accessible.name: qsTr("介面語言")
                            }
                        }
                    }
                    SettingsCard {
                        width: parent.width - parent.padding * 2
                        visible: root.currentPage === 0
                        heading: qsTr("Frame capture")
                        Label {
                            text: qsTr("Save folder")
                            color: Theme.textPrimary
                        }
                        RowLayout {
                            width: parent.width
                            spacing: 10
                            TextField {
                                id: captureDirectoryInput
                                objectName: "captureDirectoryInput"
                                Layout.fillWidth: true
                                selectByMouse: true
                                color: Theme.textPrimary
                                Accessible.name: qsTr("Save folder")
                                background: Rectangle {
                                    radius: 6
                                    color: Theme.searchBackground
                                    border.color: captureDirectoryInput.activeFocus
                                        ? Theme.accent : Theme.buttonBackground
                                }
                            }
                            Button {
                                id: captureBrowseButton
                                objectName: "captureDirectoryBrowseButton"
                                text: qsTr("Browse…")
                                onClicked: {
                                    captureFolderDialog.currentFolder = root.player.capturePathToUrl(captureDirectoryInput.text)
                                    captureFolderDialog.open()
                                }
                                background: Rectangle {
                                    radius: 6
                                    color: captureBrowseButton.hovered ? Theme.buttonHover : Theme.buttonBackground
                                    border.color: captureBrowseButton.activeFocus ? Theme.accent : Theme.transparent
                                }
                            }
                        }
                        Label {
                            width: parent.width
                            text: qsTr("Default: Pictures/KPlayer. Leave blank to restore the default folder.")
                            wrapMode: Text.WordWrap
                            color: Theme.textMuted
                            font.pixelSize: Theme.smallFontSize
                        }
                    }
                    SettingsCard {
                        width: parent.width - parent.padding * 2
                        visible: root.currentPage === 1
                        heading: qsTr("播放速度")
                        GridLayout {
                            width: parent.width
                            columns: root.width < 650 ? 1 : 2
                            columnSpacing: 20
                            rowSpacing: 18
                            Label { text: qsTr("最高播放速度 (×)"); color: Theme.textPrimary; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                            SpinBox {
                                id: speedLimit
                                objectName: "maximumSpeedInput"
                                Layout.preferredWidth: root.width < 650 ? 150 : 220
                                from: 10
                                to: 1000
                                stepSize: 10
                                editable: true
                                validator: DoubleValidator { bottom: 1; top: 100; decimals: 1; locale: speedLimit.locale.name }
                                textFromValue: (value, locale) => Number(value / 10).toLocaleString(locale, 'f', 1)
                                valueFromText: (text, locale) => Math.round(Number.fromLocaleString(locale, text) * 10)
                                Accessible.name: qsTr("最高播放速度 (×)")
                            }
                            Label { text: qsTr("播放速度 (×)"); color: Theme.textPrimary; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                            SpinBox {
                                id: customSpeed
                                objectName: "customSpeedInput"
                                Layout.preferredWidth: root.width < 650 ? 150 : 220
                                from: 2
                                to: speedLimit.value
                                stepSize: 1
                                editable: true
                                validator: DoubleValidator { bottom: 0.2; top: speedLimit.value / 10; decimals: 1; locale: customSpeed.locale.name }
                                textFromValue: (value, locale) => Number(value / 10).toLocaleString(locale, 'f', 1)
                                valueFromText: (text, locale) => Math.round(Number.fromLocaleString(locale, text) * 10)
                                Accessible.name: qsTr("播放速度 (×)")
                            }
                        }
                    }
                    SettingsCard {
                        width: parent.width - parent.padding * 2
                        visible: root.currentPage === 1
                        heading: qsTr("時間軸預覽")
                        CheckBox {
                            id: seekPreview
                            objectName: "seekPreviewInput"
                            width: parent.width
                            text: qsTr("顯示時間軸影片預覽")
                        }
                    }
                    SubtitleSettings {
                        id: subtitleSettings
                        objectName: "subtitleSettings"
                        width: parent.width - parent.padding * 2
                        visible: root.currentPage === 2
                        currentSubtitleTrack: root.currentSubtitleTrack
                        shortcutBindings: root.shortcutBindings
                        viewport: settingsScroll.contentItem as Flickable
                        onRevealRequested: (y, height) => {
                            const view = settingsScroll.contentItem as Flickable
                            const top = subtitleSettings.mapToItem(view.contentItem, 0, y).y
                            if (top < view.contentY)
                                view.contentY = top
                            else if (top + height > view.contentY + view.height)
                                view.contentY = top + height - view.height
                        }
                    }
                }
            }
        }
    }
}
