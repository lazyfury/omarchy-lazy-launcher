import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "LauncherSchema.js" as Schema

// The launcher's settings panel: four pages of controls shown inside the same
// card. It is fully keyboard driven as well as mouse driven.
FocusScope {
    id: view

    property var controller: null
    property int categoryIndex: 0
    property int focusIndex: 0
    property string resetConfirm: ""
    property bool usageCleared: false

    readonly property var categories: [
        { id: "general", icon: "󱕂", titleKey: "settings.category.general", descKey: "settings.category.general.desc" },
        { id: "appearance", icon: "󰏘", titleKey: "settings.category.appearance", descKey: "settings.category.appearance.desc" },
        { id: "search", icon: "󰍉", titleKey: "settings.category.search", descKey: "settings.category.search.desc" },
        { id: "behaviour", icon: "󰳽", titleKey: "settings.category.behaviour", descKey: "settings.category.behaviour.desc" }
    ]

    readonly property var pages: ({
        general: ["position", "width", "showPreview", "showFooter"],
        appearance: ["density", "showIcons", "showSubtitles", "cardOpacity", "scrimOpacity"],
        search: ["includeApps", "includeWindows", "includeCommands", "includeNativeMenu", "includeCalculator", "includeWeb", "webOnlyWhenNoResults", "maxResults", "webEngine"],
        behaviour: ["rememberUsage", "resetUsage", "resetAll"]
    })

    readonly property int safeCategoryIndex: Math.max(0, Math.min(view.categoryIndex, view.categories.length - 1))
    readonly property var currentCategory: view.categories[view.safeCategoryIndex]
    readonly property var controls: view.pages[view.currentCategory.id] || []
    readonly property string currentControl: view.controls.length > 0
        ? view.controls[Math.max(0, Math.min(view.focusIndex, view.controls.length - 1))] : ""
    readonly property bool narrow: view.width < Style.space(760)
    readonly property real sidebarWidth: view.narrow ? Style.space(166) : Style.space(196)
    readonly property real controlAreaWidth: view.narrow ? Style.space(186) : Style.space(232)
    readonly property string versionText: {
        var manifest = view.controller ? view.controller.manifest : null
        return "v" + String(manifest && manifest.version ? manifest.version : "1.0.0")
    }

    function tr(key, fallback) {
        return view.controller ? view.controller.tr(key, fallback) : (fallback !== undefined ? fallback : key)
    }

    function labelFor(name) {
        return view.tr("setting." + name + ".label")
    }

    function descriptionFor(name) {
        return view.tr("setting." + name + ".desc")
    }

    function optionLabel(name, value) {
        return view.tr("option." + name + "." + value, String(value))
    }

    function unitFor(name) {
        return name === "cardOpacity" || name === "scrimOpacity" ? view.tr("settings.unit.percent") : ""
    }

    function isButton(name) {
        return name === "resetUsage" || name === "resetAll"
    }

    function controlKind(name) {
        if (view.isButton(name)) return "button"
        return Schema.kind(name)
    }

    function controlValue(name) {
        if (view.isButton(name) || !view.controller) return undefined
        return view.controller.settingValue(name)
    }

    function buttonLabel(name) {
        if (name === "resetUsage")
            return view.usageCleared ? view.tr("setting.resetUsage.done") : view.tr("setting.resetUsage.label")
        if (name === "resetAll")
            return view.resetConfirm === "all" ? view.tr("setting.resetAll.confirm") : view.tr("setting.resetAll.label")
        return view.labelFor(name)
    }

    // ------------------------------------------------------------ navigation
    function categoryIndexOf(id) {
        for (var i = 0; i < view.categories.length; i++)
            if (view.categories[i].id === id) return i
        return -1
    }

    function selectCategoryById(id) {
        var index = view.categoryIndexOf(String(id || ""))
        if (index >= 0) view.selectCategory(index)
    }

    function selectCategory(index) {
        var count = view.categories.length
        var next = ((index % count) + count) % count
        if (view.categoryIndex === next) return
        view.categoryIndex = next
        view.focusIndex = 0
        view.resetConfirm = ""
        view.usageCleared = false
        resetConfirmTimer.stop()
        settingsPointerGate.reset()
        Qt.callLater(function() {
            settingsFlick.contentY = 0
            view.ensureFocusVisible()
            if (view.visible) keyCatcher.forceActiveFocus()
        })
    }

    function setFocusIndex(index) {
        var count = view.controls.length
        if (count === 0) return
        var next = Math.max(0, Math.min(count - 1, index))
        if (next === view.focusIndex) return
        view.focusIndex = next
        if (view.resetConfirm !== "" || view.usageCleared) {
            view.resetConfirm = ""
            view.usageCleared = false
            resetConfirmTimer.stop()
        }
        Qt.callLater(view.ensureFocusVisible)
    }

    function moveFocus(delta) {
        var count = view.controls.length
        if (count === 0) return
        view.setFocusIndex(((view.focusIndex + delta) % count + count) % count)
    }

    function ensureFocusVisible() {
        var item = controlsRepeater.itemAt(view.focusIndex)
        if (!item) return
        var top = item.y
        var bottom = top + item.height
        var currentY = settingsFlick.contentY
        var height = settingsFlick.height
        var maxY = Math.max(0, settingsFlick.contentHeight - height)
        if (top < currentY)
            settingsFlick.contentY = Math.max(0, top)
        else if (bottom > currentY + height)
            settingsFlick.contentY = Math.min(maxY, bottom - height)
    }

    function focusView() {
        if (!view.visible) return
        settingsPointerGate.reset()
        keyCatcher.forceActiveFocus()
        Qt.callLater(function() {
            if (view.visible && !keyCatcher.activeFocus) keyCatcher.forceActiveFocus()
        })
        Qt.callLater(view.ensureFocusVisible)
    }

    // ------------------------------------------------------------ control actions
    function adjustCurrent(direction) {
        var name = view.currentControl
        if (!name || view.isButton(name)) return
        if (Schema.isBoolean(name)) {
            view.controller.setSetting(name, direction > 0)
        } else if (Schema.isEnum(name)) {
            view.controller.setSetting(name, Schema.nextEnum(name, view.controller.settingValue(name), direction))
        } else if (Schema.isInteger(name)) {
            view.controller.setSetting(name, Schema.stepInteger(name, view.controller.settingValue(name), direction))
        }
    }

    function activateRowAt(rowIndex) {
        view.setFocusIndex(rowIndex)
        var name = view.controls[Math.max(0, Math.min(view.focusIndex, view.controls.length - 1))]
        if (!name) return
        if (view.isButton(name)) {
            if (name === "resetUsage") {
                view.controller.resetUsage()
                view.usageCleared = true
                view.resetConfirm = ""
                resetConfirmTimer.restart()
            } else if (name === "resetAll") {
                if (view.resetConfirm === "all") {
                    view.resetConfirm = ""
                    view.usageCleared = false
                    resetConfirmTimer.stop()
                    view.controller.resetAllSettings()
                } else {
                    view.resetConfirm = "all"
                    view.usageCleared = false
                    resetConfirmTimer.restart()
                }
            }
            return
        }
        if (Schema.isBoolean(name)) {
            view.controller.setSetting(name, !view.controller.settingValue(name))
            return
        }
        if (Schema.isEnum(name)) {
            view.controller.setSetting(name, Schema.nextEnum(name, view.controller.settingValue(name), 1))
            return
        }
        if (Schema.isInteger(name)) {
            view.controller.setSetting(name, Schema.stepInteger(name, view.controller.settingValue(name), 1))
        }
    }

    function activateCurrent() {
        view.activateRowAt(view.focusIndex)
    }

    function handleKey(event) {
        var key = event.key
        if (key === Qt.Key_Escape) {
            view.controller.closeSettings()
            event.accepted = true
            return
        }
        if (key === Qt.Key_Tab || key === Qt.Key_Backtab) {
            var backwards = key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) !== 0
            view.selectCategory(view.categoryIndex + (backwards ? -1 : 1))
            event.accepted = true
            return
        }
        if (key === Qt.Key_Up) {
            view.moveFocus(-1)
            event.accepted = true
            return
        }
        if (key === Qt.Key_Down) {
            view.moveFocus(1)
            event.accepted = true
            return
        }
        if (key === Qt.Key_Home) {
            view.setFocusIndex(0)
            event.accepted = true
            return
        }
        if (key === Qt.Key_End) {
            view.setFocusIndex(view.controls.length - 1)
            event.accepted = true
            return
        }
        var readingKey = Util.readingKey(event)
        if (readingKey === Qt.Key_Left) {
            view.adjustCurrent(-1)
            event.accepted = true
            return
        }
        if (readingKey === Qt.Key_Right) {
            view.adjustCurrent(1)
            event.accepted = true
            return
        }
        if (key === Qt.Key_Space || key === Qt.Key_Return || key === Qt.Key_Enter) {
            view.activateCurrent()
            event.accepted = true
            return
        }
    }

    Timer {
        id: resetConfirmTimer
        interval: 3500
        repeat: false
        onTriggered: {
            view.resetConfirm = ""
            view.usageCleared = false
        }
    }

    onVisibleChanged: {
        if (!visible) {
            view.resetConfirm = ""
            view.usageCleared = false
            resetConfirmTimer.stop()
        }
    }

    // ------------------------------------------------------------ inline pieces
    component SettingSlider: Item {
        id: slider

        property real from: 0
        property real to: 100
        property real value: 0
        property real stepSize: 1
        property string suffix: ""
        property bool focused: false
        property int rowIndex: 0
        property color foreground: Commons.Color.foreground
        property color accent: Commons.Color.accent
        property bool dragging: false
        property real liveValue: value

        signal committed(real nextValue)

        implicitWidth: Style.space(220)
        implicitHeight: Style.space(30)

        readonly property real span: Math.max(0.0001, to - from)
        readonly property real normalized: Math.max(0, Math.min(1, (liveValue - from) / span))
        readonly property bool mirrored: LayoutMirroring.enabled

        onValueChanged: if (!dragging) liveValue = value

        function stepped(raw) {
            var clamped = Math.max(from, Math.min(to, raw))
            if (stepSize > 0)
                clamped = from + Math.round((clamped - from) / stepSize) * stepSize
            return Math.max(from, Math.min(to, clamped))
        }

        function valueAt(position) {
            var usable = Math.max(1, trackArea.width - handle.width)
            var fraction = Math.max(0, Math.min(1, (position - handle.width / 2) / usable))
            if (slider.mirrored) fraction = 1 - fraction
            return stepped(from + fraction * span)
        }

        RowLayout {
            anchors.fill: parent
            spacing: Style.space(8)

            Item {
                id: trackArea
                Layout.fillWidth: true
                Layout.fillHeight: true

                Rectangle {
                    id: trackRect
                    x: handle.width / 2
                    width: Math.max(0, trackArea.width - handle.width)
                    height: Style.space(3)
                    radius: height / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: Util.alpha(slider.foreground, 0.16)
                }

                Rectangle {
                    readonly property real handleCenter: handle.x + handle.width / 2
                    x: slider.mirrored ? handleCenter : trackRect.x
                    width: slider.mirrored
                        ? Math.max(0, trackRect.x + trackRect.width - handleCenter)
                        : Math.max(0, handleCenter - trackRect.x)
                    height: trackRect.height
                    radius: trackRect.radius
                    anchors.verticalCenter: parent.verticalCenter
                    color: slider.accent
                }

                Rectangle {
                    id: handle
                    width: Style.space(12)
                    height: width
                    radius: width / 2
                    x: (trackArea.width - width) * (slider.mirrored ? 1 - slider.normalized : slider.normalized)
                    anchors.verticalCenter: parent.verticalCenter
                    color: slider.accent
                    border.width: slider.focused ? 2 : 0
                    border.color: Util.alpha(slider.foreground, 0.9)
                    scale: sliderMouse.containsMouse || slider.dragging ? 1.12 : 1.0
                    Behavior on scale {
                        NumberAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic }
                    }
                }

                MouseArea {
                    id: sliderMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: function(mouse) {
                        view.setFocusIndex(slider.rowIndex)
                        slider.dragging = true
                        slider.liveValue = slider.valueAt(mouse.x)
                    }
                    onPositionChanged: function(mouse) {
                        if (slider.dragging) slider.liveValue = slider.valueAt(mouse.x)
                    }
                    onReleased: function(mouse) {
                        if (!slider.dragging) return
                        slider.dragging = false
                        slider.liveValue = slider.valueAt(mouse.x)
                        slider.committed(slider.liveValue)
                    }
                    onCanceled: {
                        slider.dragging = false
                        slider.liveValue = slider.value
                    }
                }
            }

            Text {
                Layout.preferredWidth: Style.space(46)
                Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: Math.round(slider.liveValue) + slider.suffix
                color: slider.focused ? slider.accent : slider.foreground
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
            }
        }
    }

    component SettingRow: Item {
        id: row

        property string rowName: ""
        property int rowIndex: 0

        readonly property string kind: view.controlKind(rowName)
        readonly property bool focused: view.focusIndex === rowIndex
        readonly property var rawValue: view.controlValue(rowName)
        readonly property string label: view.labelFor(rowName)
        readonly property string desc: view.descriptionFor(rowName)
        readonly property var options: Schema.isEnum(rowName) ? Schema.options(rowName) : []
        readonly property real controlWidth: (kind === "boolean")
            ? Style.space(52)
            : Math.min(view.controlAreaWidth, kind === "button" ? view.controlAreaWidth : view.controlAreaWidth)

        width: parent ? parent.width : 0
        height: implicitHeight
        implicitHeight: Math.max(labelColumn.implicitHeight, controlHolder.implicitHeight) + Style.space(20)

        readonly property color fg: view.controller.foreground
        readonly property color accent: view.controller.accent
        readonly property color muted: view.controller.mutedForeground

        CornerRectangle {
            anchors.fill: parent
            radius: Style.cornerRadius
            color: row.focused ? Util.alpha(row.fg, 0.075) : "transparent"
            border.width: row.focused ? 1 : 0
            border.color: Util.alpha(row.accent, 0.62)
        }

        MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: (row.kind === "boolean" || row.kind === "button") ? Qt.PointingHandCursor : Qt.ArrowCursor
            onPositionChanged: function(mouse) {
                if (!settingsPointerGate.moved(rowMouse, mouse)) return
                view.setFocusIndex(row.rowIndex)
            }
            onClicked: {
                view.setFocusIndex(row.rowIndex)
                if (row.kind === "boolean" || row.kind === "button") view.activateRowAt(row.rowIndex)
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(12)
            anchors.rightMargin: Style.space(12)
            anchors.topMargin: Style.space(10)
            anchors.bottomMargin: Style.space(10)
            spacing: Style.space(16)

            ColumnLayout {
                id: labelColumn
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: Style.space(4)

                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: row.label
                    color: row.fg
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.subtitle
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: row.desc !== ""
                    textFormat: Text.PlainText
                    text: row.desc
                    color: row.muted
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.caption
                    lineHeight: 1.2
                    wrapMode: Text.Wrap
                }
            }

            Item {
                id: controlHolder
                Layout.preferredWidth: row.controlWidth
                Layout.alignment: Qt.AlignVCenter
                implicitHeight: row.kind === "integer"
                    ? sliderControl.implicitHeight
                    : (row.kind === "enum" ? Math.max(Style.space(28), optionsFlow.implicitHeight) : Style.space(28))

                ToggleSwitch {
                    visible: row.kind === "boolean"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    checked: row.rawValue === true
                    interactive: false
                    foreground: row.fg
                    accent: row.accent
                    trackHeight: Style.space(22)
                }

                Flow {
                    id: optionsFlow
                    visible: row.kind === "enum"
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(5)

                    Repeater {
                        model: row.options

                        delegate: CornerRectangle {
                            id: optionPill
                            required property var modelData
                            readonly property bool active: String(modelData) === String(row.rawValue)

                            width: optionText.implicitWidth + Style.space(16)
                            height: Style.space(27)
                            radius: Style.cornerRadius
                            color: optionPill.active ? view.controller.selectedBgColor : Util.alpha(row.fg, 0.055)
                            fillGradient: optionPill.active ? view.controller.selectedBgGradient : null
                            border.width: optionPill.active ? 0 : 1
                            border.color: Util.alpha(row.fg, 0.12)

                            Text {
                                id: optionText
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: view.optionLabel(row.rowName, String(optionPill.modelData))
                                color: optionPill.active ? view.controller.selectedFgColor : row.fg
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.caption
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    view.setFocusIndex(row.rowIndex)
                                    view.controller.setSetting(row.rowName, String(optionPill.modelData))
                                }
                            }
                        }
                    }
                }

                SettingSlider {
                    id: sliderControl
                    visible: row.kind === "integer"
                    anchors.fill: parent
                    from: Schema.spec(row.rowName) && Schema.spec(row.rowName).min !== undefined ? Schema.spec(row.rowName).min : 0
                    to: Schema.spec(row.rowName) && Schema.spec(row.rowName).max !== undefined ? Schema.spec(row.rowName).max : 100
                    stepSize: Schema.spec(row.rowName) && Schema.spec(row.rowName).step ? Schema.spec(row.rowName).step : 1
                    value: Number(row.rawValue) || 0
                    suffix: view.unitFor(row.rowName)
                    focused: row.focused
                    rowIndex: row.rowIndex
                    foreground: row.fg
                    accent: row.accent
                    onCommitted: function(nextValue) {
                        view.controller.setSetting(row.rowName, nextValue)
                    }
                }

                CornerRectangle {
                    visible: row.kind === "button"
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: Style.space(30)
                    radius: Style.cornerRadius
                    color: row.focused ? Util.alpha(row.accent, 0.16) : Util.alpha(row.fg, 0.055)
                    border.width: 1
                    border.color: row.focused ? Util.alpha(row.accent, 0.7) : Util.alpha(row.fg, 0.12)

                    Text {
                        anchors.centerIn: parent
                        width: parent.width - Style.space(16)
                        horizontalAlignment: Text.AlignHCenter
                        textFormat: Text.PlainText
                        text: view.buttonLabel(row.rowName)
                        color: (row.rowName === "resetAll" && view.resetConfirm === "all")
                            ? Commons.Color.urgent : row.fg
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.bodySmall
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------ layout
    PointerMoveGate {
        id: settingsPointerGate
        referenceItem: view
    }

    Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
            view.handleKey(event)
        }
    }

    Item {
        id: sidebar
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: settingsFooter.top
        anchors.leftMargin: Style.space(16)
        anchors.topMargin: Style.space(18)
        anchors.bottomMargin: Style.space(8)
        width: view.sidebarWidth

        Column {
            width: parent.width
            spacing: Style.space(3)

            RowLayout {
                width: parent.width
                spacing: Style.space(8)

                Text {
                    Layout.alignment: Qt.AlignVCenter
                    textFormat: Text.PlainText
                    text: "󰒓"
                    color: view.controller.accent
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.heading
                }

                Text {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    textFormat: Text.PlainText
                    text: view.tr("settings.title")
                    color: view.controller.foreground
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.heading
                    elide: Text.ElideRight
                }
            }

            Text {
                width: parent.width
                textFormat: Text.PlainText
                text: view.tr("settings.subtitle")
                color: view.controller.mutedForeground
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
                lineHeight: 1.1
                wrapMode: Text.Wrap
            }

            Item { width: 1; height: Style.space(8) }

            Repeater {
                model: view.categories

                delegate: Item {
                    id: navRow
                    required property var modelData
                    required property int index

                    readonly property bool active: view.categoryIndex === index

                    width: sidebar.width
                    height: Style.space(34)

                    CornerRectangle {
                        anchors.fill: parent
                        radius: Style.cornerRadius
                        color: navRow.active
                            ? view.controller.selectedBgColor
                            : (navMouse.containsMouse ? Util.alpha(view.controller.foreground, 0.06) : "transparent")
                        fillGradient: navRow.active ? view.controller.selectedBgGradient : null
                        border.width: 0
                    }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: Style.space(10)
                        anchors.rightMargin: Style.space(9)
                        spacing: Style.space(8)

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Style.space(17)
                            horizontalAlignment: Text.AlignHCenter
                            textFormat: Text.PlainText
                            text: navRow.modelData.icon
                            color: navRow.active ? view.controller.selectedFgColor : view.controller.foreground
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.body
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - Style.space(17) - parent.spacing * 2 - indicator.width
                            textFormat: Text.PlainText
                            text: view.tr(navRow.modelData.titleKey)
                            color: navRow.active ? view.controller.selectedFgColor : view.controller.foreground
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.subtitle
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            id: indicator
                            anchors.verticalCenter: parent.verticalCenter
                            visible: navRow.active
                            width: Style.space(5)
                            height: width
                            radius: width / 2
                            color: view.controller.selectedFgColor
                        }
                    }

                    MouseArea {
                        id: navMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            view.selectCategory(navRow.index)
                            keyCatcher.forceActiveFocus()
                        }
                    }
                }
            }
        }

        Text {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.bottom: parent.bottom
            textFormat: Text.PlainText
            text: view.versionText
            color: Util.alpha(view.controller.foreground, 0.28)
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
        }
    }

    Rectangle {
        id: sidebarDivider
        anchors.left: sidebar.right
        anchors.leftMargin: Style.space(14)
        anchors.top: parent.top
        anchors.bottom: settingsFooter.top
        anchors.topMargin: Style.space(18)
        anchors.bottomMargin: Style.space(8)
        width: 1
        color: Util.alpha(view.controller.foreground, 0.10)
    }

    Item {
        id: contentPane
        anchors.left: sidebarDivider.right
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: settingsFooter.top
        anchors.leftMargin: Style.space(1)
        anchors.rightMargin: Style.space(4)
        anchors.topMargin: Style.space(18)
        anchors.bottomMargin: Style.space(8)

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(20)
            anchors.rightMargin: Style.space(16)
            spacing: Style.space(6)

            RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(8)

                Text {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    textFormat: Text.PlainText
                    text: view.tr(view.currentCategory.titleKey)
                    color: view.controller.foreground
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.heading
                    elide: Text.ElideRight
                }

                PanelActionButton {
                    Layout.alignment: Qt.AlignVCenter
                    iconText: Commons.I18n.rightToLeft ? "󰁔" : "󰁍"
                    tooltipText: view.tr("settings.back")
                    foreground: Util.alpha(view.controller.foreground, 0.62)
                    hoverColor: view.controller.accent
                    fontFamily: Style.font.menuFamily
                    fontSize: Style.font.body
                    size: Style.space(28)
                    onClicked: view.controller.closeSettings()
                }
            }

            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: view.tr(view.currentCategory.descKey)
                color: view.controller.mutedForeground
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
                lineHeight: 1.15
                wrapMode: Text.Wrap
            }

            Item { Layout.fillWidth: true; Layout.preferredHeight: Style.space(2) }

            Flickable {
                id: settingsFlick
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                interactive: false
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: width
                contentHeight: controlsColumn.height

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    target: null
                    onWheel: function(event) {
                        Util.wheelScroll(settingsFlick, event, Style.space(64))
                    }
                }

                Column {
                    id: controlsColumn
                    width: settingsFlick.width
                    spacing: Style.space(4)

                    Repeater {
                        id: controlsRepeater
                        model: view.controls

                        delegate: SettingRow {
                            rowName: modelData
                            rowIndex: index
                        }
                    }

                    Item { width: 1; height: Style.space(6) }
                }
            }
        }
    }

    Rectangle {
        id: settingsFooterDivider
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: settingsFooter.top
        height: 1
        color: Util.alpha(view.controller.foreground, 0.10)
    }

    Item {
        id: settingsFooter
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Style.space(36)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(16)
            anchors.rightMargin: Style.space(14)
            spacing: Style.space(8)

            Text {
                Layout.alignment: Qt.AlignVCenter
                textFormat: Text.PlainText
                text: "󰄬"
                color: view.controller.accent
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.bodySmall
            }

            Text {
                Layout.alignment: Qt.AlignVCenter
                textFormat: Text.PlainText
                text: view.tr("settings.autoSave")
                color: Util.alpha(view.controller.foreground, 0.46)
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
            }

            Item { Layout.fillWidth: true }

            Row {
                Layout.alignment: Qt.AlignVCenter
                spacing: Style.space(10)

                LauncherKeyHint {
                    keys: "Tab"
                    label: view.tr("keys.page")
                    foreground: view.controller.foreground
                    fontFamily: Style.font.menuFamily
                }

                LauncherKeyHint {
                    keys: "↑↓"
                    label: view.tr("keys.navigate")
                    foreground: view.controller.foreground
                    fontFamily: Style.font.menuFamily
                }

                LauncherKeyHint {
                    keys: "←→"
                    label: view.tr("keys.adjust")
                    foreground: view.controller.foreground
                    fontFamily: Style.font.menuFamily
                }

                LauncherKeyHint {
                    keys: "Space"
                    label: view.tr("keys.toggle")
                    foreground: view.controller.foreground
                    fontFamily: Style.font.menuFamily
                }

                LauncherKeyHint {
                    keys: "esc"
                    label: view.tr("keys.back")
                    foreground: view.controller.foreground
                    fontFamily: Style.font.menuFamily
                }
            }
        }
    }
}
