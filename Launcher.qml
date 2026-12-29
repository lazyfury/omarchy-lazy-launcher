import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "LauncherModel.js" as Model
import "LauncherSchema.js" as Schema
import "NativeMenu.js" as NativeMenu

// Lazy Launcher: a search-first launcher for Omarchy Shell. Super+Space
// summons it through `omarchy-shell lazyfury.launcher toggle`; the same plugin
// hosts the detailed settings panel behind the gear button, Ctrl+, or
// `lazyfury.launcher settings <page>`.
Item {
    id: root

    property string omarchyPath: Quickshell.env("OMARCHY_PATH")
    property var shell: null
    property var manifest: null

    readonly property string pluginId: root.manifest && root.manifest.id ? String(root.manifest.id) : "lazyfury.launcher"
    readonly property string home: Quickshell.env("HOME")
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (root.home + "/.local/state")) + "/omarchy/lazy-launcher"
    readonly property string usagePath: root.stateDir + "/usage.json"
    readonly property var appLibrary: root.shell && root.shell.appLibrary ? root.shell.appLibrary : null
    readonly property var pluginEntry: pluginSettings.entry
    readonly property var strings: translations

    function tr(key, fallback) {
        return translations.t(key, fallback)
    }

    Commons.Translations {
        id: translations
        directory: Qt.resolvedUrl("i18n")
    }

    LauncherSettingsStore {
        id: pluginSettings
        pluginId: root.pluginId
        shell: root.shell
        onReloadRequested: Qt.callLater(shellConfigFile.reload)
    }

    FileView {
        id: shellConfigFile
        path: root.home + "/.config/omarchy/shell.json"
        watchChanges: true
        printErrors: false
        onLoaded: pluginSettings.load(text())
        onLoadFailed: function(error) {
            pluginSettings.loadFailed()
            console.warn("lazy-launcher: could not load shell.json: " + error)
        }
        onFileChanged: Qt.callLater(shellConfigFile.reload)
    }

    // ------------------------------------------------------------ lifecycle state
    property bool opened: false
    property bool settingsOpen: false
    property string filterText: ""
    property var groups: []
    property var rows: []
    property var resultItems: []
    property int selectedIndex: 0
    property bool cursorActive: true
    property bool rebuildKeepsSelection: false
    property var usage: ({})
    property bool usageReady: false
    property var windowItems: []

    // Native Omarchy menu bridge state
    property var nativeCommands: []
    property var nativeGuardResults: ({})
    property bool nativeGuardsReady: false
    property bool nativeGuardPending: false
    property string pendingConfirmKey: ""

    onSelectedIndexChanged: root.clearPendingConfirm()

    // ------------------------------------------------------------ settings
    function settingValue(name) {
        return Schema.read(root.pluginEntry, name)
    }

    function readSetting(name) {
        return root.settingValue(name)
    }

    readonly property string windowPosition: root.readSetting("position")
    readonly property string windowWidth: root.readSetting("width")
    readonly property string rowDensity: root.readSetting("density")
    readonly property bool showPreview: root.readSetting("showPreview")
    readonly property bool showFooter: root.readSetting("showFooter")
    readonly property bool showIcons: root.readSetting("showIcons")
    readonly property bool showSubtitles: root.readSetting("showSubtitles")
    readonly property int cardOpacity: root.readSetting("cardOpacity")
    readonly property int scrimOpacity: root.readSetting("scrimOpacity")
    readonly property bool includeApps: root.readSetting("includeApps")
    readonly property bool includeCommands: root.readSetting("includeCommands")
    readonly property bool includeNativeMenu: root.readSetting("includeNativeMenu")
    readonly property bool includeWindows: root.readSetting("includeWindows")
    readonly property bool includeCalculator: root.readSetting("includeCalculator")
    readonly property bool includeWeb: root.readSetting("includeWeb")
    readonly property bool webOnlyWhenNoResults: root.readSetting("webOnlyWhenNoResults")
    readonly property int maxResults: root.readSetting("maxResults")
    readonly property string webEngine: root.readSetting("webEngine")
    readonly property bool rememberUsage: root.readSetting("rememberUsage")

    readonly property string searchSignature: [
        root.includeApps, root.includeCommands, root.includeNativeMenu, root.includeWindows,
        root.includeCalculator, root.includeWeb, root.webOnlyWhenNoResults,
        root.maxResults, root.webEngine, root.rememberUsage
    ].join("|")

    onSearchSignatureChanged: {
        if (!root.opened || root.settingsOpen) return
        root.rebuildKeepsSelection = true
        Qt.callLater(root.rebuild)
    }

    function setSetting(name, value) {
        if (!Schema.has(name)) return false
        var normalized = Schema.normalize(name, value)
        if (normalized === undefined) return false
        var current = Schema.read(root.pluginEntry, name)
        if (normalized === current) return true
        return pluginSettings.update(name, normalized)
    }

    function applyIpcSetting(name, value) {
        if (!Schema.has(name)) return "unknown setting: " + name
        var normalized = Schema.normalize(name, value)
        if (normalized === undefined) return "invalid value for " + name
        return root.setSetting(name, normalized) ? "ok" : "error"
    }

    function resetUsage() {
        root.clearUsage()
        return true
    }

    function resetAllSettings() {
        for (var name in Schema.specs) root.setSetting(name, Schema.specs[name].fallback)
        return true
    }

    // ------------------------------------------------------------ theme surface
    // The [launcher] section of the theme's shell.toml mirrors [menu]. We
    // compose its colors here rather than hard-coding a palette, so theme
    // switches and custom theme colors reach the launcher live.
    function themeBase(key, alphaKey, fallback, fallbackAlpha) {
        var gradient = Commons.Color.fillGradient(key, alphaKey, fallback, fallbackAlpha)
        return Commons.Color.fillColor(gradient, key, alphaKey, fallback, fallbackAlpha)
    }

    function themeGradient(key, alphaKey, fallback, fallbackAlpha, opacity) {
        var gradient = Commons.Color.fillGradient(key, alphaKey, fallback, fallbackAlpha)
        if (!gradient) return null
        var colors = []
        for (var i = 0; i < gradient.colors.length; i++)
            colors.push(Util.alpha(Qt.color(gradient.colors[i]), opacity))
        return { colors: colors, angle: gradient.angle }
    }

    readonly property color foreground: Commons.Color.flatColor(Border.resolveValueRef(Border.value("launcher", "text")), Commons.Color.foreground)
    readonly property color accent: Commons.Color.accent
    readonly property color mutedForeground: Util.alpha(root.foreground, 0.56)
    readonly property color subtleForeground: Util.alpha(root.foreground, 0.36)
    readonly property color hairlineColor: Util.alpha(root.foreground, 0.10)

    readonly property color cardColor: Util.alpha(root.themeBase("launcher.background", "launcher.background-alpha", Commons.Color.background, 0.95), root.cardOpacity / 100)
    readonly property var cardGradient: root.themeGradient("launcher.background", "launcher.background-alpha", Commons.Color.background, 0.95, root.cardOpacity / 100)
    readonly property color selectedBgColor: root.themeBase("launcher.selected-background", "launcher.selected-background-alpha", Commons.Color.foreground, 0.08)
    readonly property var selectedBgGradient: root.themeGradient("launcher.selected-background", "launcher.selected-background-alpha", Commons.Color.foreground, 0.08, 1)
    readonly property color selectedFgColor: Commons.Color.flatColor(Border.resolveValueRef(Border.value("launcher", "selected-text")), Commons.Color.accent)
    readonly property color scrimColor: {
        var base = Commons.Color.flatColor(Border.resolveValueRef(Border.value("launcher", "scrim")), Commons.Color.background)
        return Util.alpha(base, root.scrimOpacity / 100)
    }
    readonly property var cardBorderSpec: Border.surfaceSpec("launcher", "border", root.accent, Math.max(1, Style.space(1)))
    readonly property var cardTexture: Border.texture("launcher")

    // ------------------------------------------------------------ geometry
    readonly property real desiredMainWidth: root.windowWidth === "compact" ? Style.space(620) : (root.windowWidth === "wide" ? Style.space(900) : Style.space(760))
    readonly property real desiredSettingsWidth: root.windowWidth === "compact" ? Style.space(720) : (root.windowWidth === "wide" ? Style.space(960) : Style.space(840))
    readonly property real cardWidth: Math.min(root.settingsOpen ? root.desiredSettingsWidth : root.desiredMainWidth, Math.max(Style.space(320), panel.width - Style.gapsOut * 2 - Style.space(20)))
    readonly property real maxCardHeight: Math.max(Style.space(280), panel.height - Style.gapsOut * 2 - Style.space(16))
    readonly property real mainCardHeight: Math.min(Style.space(528), root.maxCardHeight - Style.space(8))
    readonly property real settingsCardHeight: Math.min(Style.space(592), root.maxCardHeight)
    readonly property real cardHeight: root.settingsOpen ? root.settingsCardHeight : root.mainCardHeight
    readonly property real preferredTop: Math.max(Style.gapsOut * 2, Math.round(panel.height * 0.108))
    readonly property real cardTop: root.windowPosition === "center"
        ? Math.max(Style.gapsOut, Math.round((panel.height - root.cardHeight) / 2))
        : Math.max(Style.gapsOut, Math.min(root.preferredTop, panel.height - root.cardHeight - Style.gapsOut * 2))

    readonly property bool compactRows: root.rowDensity === "compact"
    readonly property int iconTileSize: root.compactRows ? Style.space(26) : Style.space(32)
    readonly property int rowHeight: root.compactRows ? Style.space(38) : Style.space(48)
    readonly property int rowSpacing: Style.space(2)
    readonly property int sectionHeight: root.compactRows ? Style.space(26) : Style.space(30)
    readonly property int headerHeight: Style.space(58)
    readonly property int footerHeight: Style.space(36)
    readonly property bool previewVisible: !root.settingsOpen && root.showPreview && root.selectedItem !== null && root.cardWidth >= Style.space(560)

    readonly property var selectedItem: root.resultItems.length > 0 && root.selectedIndex >= 0 && root.selectedIndex < root.resultItems.length
        ? root.resultItems[root.selectedIndex]
        : null

    // ------------------------------------------------------------ item presentation
    function itemTitle(item) {
        if (!item) return ""
        return item.titleKey ? root.tr(item.titleKey, item.title) : String(item.title || "")
    }

    function itemSubtitle(item) {
        if (!item) return ""
        return item.subtitleKey ? root.tr(item.subtitleKey, item.subtitle) : String(item.subtitle || "")
    }

    function isPendingConfirm(item) {
        return !!item && item.kind === "native" && root.pendingConfirmKey === item.key
    }

    function rowSubtitle(item) {
        if (!item) return ""
        if (root.isPendingConfirm(item)) return root.tr("native.confirmAgain")
        return root.itemSubtitle(item)
    }

    function itemKindLabel(item) {
        return item ? root.tr(item.kindLabelKey || "kind.command") : ""
    }

    function itemSourceLabel(item) {
        if (!item) return ""
        if (item.kind === "app") return root.tr("app.source")
        if (item.kind === "command") return root.tr("command.source")
        if (item.kind === "window") return root.tr("window.source")
        if (item.kind === "calculator") return root.tr("calc.source")
        if (item.kind === "native") return root.tr("native.source")
        if (item.kind === "web") return root.tr("web.source")
        return ""
    }

    function itemActionLabel(item) {
        if (!item) return ""
        if (root.isPendingConfirm(item)) return root.tr("native.confirmAgain")
        if (item.kind === "command" && item.id === "settings") return root.tr("command.openSettings")
        return root.tr(item.actionLabelKey || "command.action")
    }

    function previewHasAction(item) {
        return !!item && !(item.kind === "native" && item.nativeInstalled)
    }

    function previewDescription(item) {
        if (!item) return ""
        var desc = String(item.description || "").trim()
        if (!desc && item.kind === "native" && item.nativeProvider) desc = root.tr("native.providerDesc")
        if (desc === root.itemSubtitle(item)) desc = ""
        return desc
    }

    function detailsFor(item) {
        if (!item) return []
        var out = []
        out.push({ label: root.tr("preview.type"), value: root.itemKindLabel(item) })
        out.push({ label: root.tr("preview.source"), value: root.itemSourceLabel(item) })
        if (item.kind === "app") {
            out.push({ label: root.tr("app.desktopId"), value: String(item.id || "—") })
        } else if (item.kind === "window") {
            out.push({ label: root.tr("window.class"), value: item.windowClass || "—" })
            out.push({ label: root.tr("window.workspace"), value: item.workspaceLabel || "—" })
        } else if (item.kind === "calculator") {
            out.push({ label: root.tr("calc.expression"), value: item.expression || "" })
            out.push({ label: root.tr("calc.result"), value: item.resultText || "" })
        } else if (item.kind === "web") {
            if (item.engine) out.push({ label: root.tr("web.engine"), value: Model.engineName(item.engine) })
            out.push({
                label: item.engine ? root.tr("web.query") : root.tr("web.url"),
                value: item.engine ? (item.searchQuery || "") : (item.url || "")
            })
        } else if (item.kind === "native") {
            out.push({ label: root.tr("native.path"), value: item.path || item.subtitle || "" })
        }
        return out
    }

    // ------------------------------------------------------------ usage history
    function loadUsage(raw) {
        var next = {}
        try {
            var parsed = JSON.parse(raw || "{}")
            if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
                for (var key in parsed) {
                    var entry = parsed[key]
                    if (!entry || typeof entry !== "object") continue
                    var count = Number(entry.count)
                    if (!isFinite(count) || count <= 0) continue
                    var last = Number(entry.last)
                    next[key] = { count: Math.min(999, Math.round(count)), last: isFinite(last) ? last : 0 }
                }
            }
        } catch (error) {
            next = {}
        }
        root.usage = next
        root.usageReady = true
        if (root.opened && !root.settingsOpen) {
            root.rebuildKeepsSelection = false
            root.selectedIndex = 0
            root.rebuild()
        }
    }

    function recordUsage(item) {
        if (!item || !root.rememberUsage) return
        if (item.kind !== "app" && item.kind !== "command") return
        if (!item.key) return
        var next = {}
        for (var key in root.usage) next[key] = root.usage[key]
        var existing = next[item.key] || { count: 0, last: 0 }
        next[item.key] = {
            count: Math.min(999, (Number(existing.count) || 0) + 1),
            last: Date.now()
        }
        root.usage = next
        if (root.usageReady) usageFile.setText(JSON.stringify(next, null, 2) + "\n")
    }

    function clearUsage() {
        root.usage = {}
        if (root.usageReady) usageFile.setText("{}\n")
    }

    function sortedUsageKeys() {
        var keys = []
        for (var key in root.usage) keys.push(key)
        keys.sort(function(a, b) {
            var ua = root.usage[a] || ({})
            var ub = root.usage[b] || ({})
            var ca = Number(ua.count) || 0
            var cb = Number(ub.count) || 0
            if (cb !== ca) return cb - ca
            return (Number(ub.last) || 0) - (Number(ua.last) || 0)
        })
        return keys
    }

    FileView {
        id: usageFile
        path: ""
        watchChanges: false
        printErrors: false
        onLoaded: root.loadUsage(text())
        onLoadFailed: function(error) {
            root.usageReady = true
        }
    }

    Process {
        id: stateDirProc
        command: ["mkdir", "-p", root.stateDir]
        onExited: {
            if (usageFile.path !== root.usagePath) {
                usageFile.path = root.usagePath
                Qt.callLater(function() {
                    if (!root.usageReady && usageFile.path === root.usagePath) usageFile.reload()
                })
            }
        }
    }

    // ------------------------------------------------------------ open windows
    Process {
        id: clientsProc
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.loadWindows(text)
        }
    }

    function refreshWindows() {
        if (!clientsProc.running) clientsProc.running = true
    }

    function loadWindows(raw) {
        var list = []
        try {
            var parsed = JSON.parse(raw || "[]")
            if (Array.isArray(parsed)) {
                for (var i = 0; i < parsed.length; i++) {
                    var client = parsed[i]
                    if (!client || !client.address) continue
                    var title = String(client.title || "").trim()
                    var cls = String(client.class || client.initialClass || "").trim()
                    if (!title) title = cls || root.tr("window.fallbackTitle")
                    var ws = ""
                    if (client.workspace && typeof client.workspace === "object")
                        ws = String(client.workspace.name !== undefined ? client.workspace.name : (client.workspace.id !== undefined ? client.workspace.id : "")).trim()
                    else if (client.workspace !== undefined && client.workspace !== null)
                        ws = String(client.workspace).trim()
                    if (ws.indexOf("special:") === 0) ws = ws.slice(8)
                    var focusID = Number(client.focusHistoryID)
                    list.push({
                        address: String(client.address),
                        title: title,
                        cls: cls,
                        ws: ws,
                        focusID: isFinite(focusID) ? focusID : 9999,
                        searchText: [title, cls, ws].join(" ").toLowerCase()
                    })
                }
            }
        } catch (error) {
            list = []
        }
        list.sort(function(a, b) {
            if (a.focusID !== b.focusID) return a.focusID - b.focusID
            return a.title.localeCompare(b.title)
        })
        root.windowItems = list
        if (root.opened && !root.settingsOpen) {
            root.rebuildKeepsSelection = true
            root.rebuild()
        }
    }

    // ------------------------------------------------------------ native Omarchy menu
    // The bridge reads Omarchy's shipped menu definitions, the user extension
    // and the active language catalog, then flattens Install / Remove /
    // Plugins / Update / Learn / System into searchable actions. Guarded rows
    // stay hidden until one batched shell pass answers their when/checked/
    // disabled expressions.
    function clearPendingConfirm() {
        if (root.pendingConfirmKey !== "") root.pendingConfirmKey = ""
        if (pendingConfirmTimer.running) pendingConfirmTimer.stop()
    }

    function scheduleNativeRefresh() {
        nativeRefreshTimer.restart()
    }

    function nativeTexts() {
        return {
            defaultRaw: nativeDefaultMenuFile.text() || "",
            userRaw: nativeUserMenuFile.text() || "",
            catalogRaw: nativeMenuCatalogFile.text() || ""
        }
    }

    function nativeScanNow() {
        var texts = root.nativeTexts()
        return NativeMenu.scan(texts.defaultRaw, texts.userRaw, texts.catalogRaw, root.nativeGuardResults)
    }

    function applyNativeScan(scan) {
        root.nativeCommands = root.nativeGuardsReady && scan ? scan.commands : []
        if (root.opened && !root.settingsOpen) {
            root.rebuildKeepsSelection = true
            Qt.callLater(root.rebuild)
        }
    }

    function refreshNativeMenu(reevaluate) {
        var scan = root.nativeScanNow()
        if (scan === null) return
        root.nativeCommands = root.nativeGuardsReady ? scan.commands : []
        if (reevaluate) root.runNativeGuards(scan.guards)
        if (root.opened && !root.settingsOpen) {
            root.rebuildKeepsSelection = true
            Qt.callLater(root.rebuild)
        }
    }

    function runNativeGuards(guards) {
        var list = guards || []
        if (list.length === 0) {
            root.nativeGuardResults = ({})
            root.nativeGuardsReady = true
            var scan = root.nativeScanNow()
            if (scan !== null) root.applyNativeScan(scan)
            return
        }
        if (nativeGuardProc.running) {
            root.nativeGuardPending = true
            return
        }
        root.nativeGuardPending = false
        nativeGuardProc.collected = ""
        nativeGuardProc.command = ["bash", "-lc", NativeMenu.guardScript(list)]
        nativeGuardProc.running = true
    }

    function scoredCopy(item, score) {
        var copy = {}
        for (var key in item) copy[key] = item[key]
        copy.score = score
        return copy
    }

    FileView {
        id: nativeDefaultMenuFile
        path: root.omarchyPath + "/default/omarchy/omarchy-menu.jsonc"
        watchChanges: true
        preload: true
        printErrors: false
        onLoaded: root.scheduleNativeRefresh()
        onLoadFailed: root.scheduleNativeRefresh()
        onFileChanged: Qt.callLater(nativeDefaultMenuFile.reload)
    }

    FileView {
        id: nativeUserMenuFile
        path: root.home + "/.config/omarchy/extensions/omarchy-menu.jsonc"
        watchChanges: true
        preload: true
        printErrors: false
        onLoaded: root.scheduleNativeRefresh()
        onLoadFailed: root.scheduleNativeRefresh()
        onFileChanged: Qt.callLater(nativeUserMenuFile.reload)
    }

    FileView {
        id: nativeMenuCatalogFile
        path: root.omarchyPath + "/default/i18n/" + Commons.I18n.language + "/menu.json"
        watchChanges: true
        preload: true
        printErrors: false
        onLoaded: root.scheduleNativeRefresh()
        onLoadFailed: root.scheduleNativeRefresh()
        onFileChanged: Qt.callLater(nativeMenuCatalogFile.reload)
    }

    Timer {
        id: nativeRefreshTimer
        interval: 40
        repeat: false
        onTriggered: root.refreshNativeMenu(true)
    }

    Timer {
        id: pendingConfirmTimer
        interval: 4000
        repeat: false
        onTriggered: root.pendingConfirmKey = ""
    }

    Process {
        id: nativeGuardProc
        property string collected: ""
        stdout: SplitParser {
            onRead: function(line) {
                nativeGuardProc.collected += line + "\n"
            }
        }
        onExited: function(exitCode, exitStatus) {
            if (exitCode !== 0 || exitStatus !== 0) {
                if (root.nativeGuardPending) {
                    root.nativeGuardPending = false
                    Qt.callLater(function() { root.refreshNativeMenu(true) })
                }
                return
            }
            root.nativeGuardResults = NativeMenu.parseGuardOutput(nativeGuardProc.collected)
            root.nativeGuardsReady = true
            var scan = root.nativeScanNow()
            if (scan !== null) root.applyNativeScan(scan)
            if (root.nativeGuardPending) {
                root.nativeGuardPending = false
                Qt.callLater(function() { root.refreshNativeMenu(true) })
            }
        }
    }

    // ------------------------------------------------------------ item builders
    function commandItem(command) {
        var label = root.tr(command.titleKey)
        var sub = root.tr(command.subtitleKey)
        return {
            kind: "command",
            key: "cmd:" + command.id,
            id: command.id,
            title: label,
            subtitle: sub,
            titleKey: command.titleKey,
            subtitleKey: command.subtitleKey,
            kindLabelKey: "kind.command",
            actionLabelKey: command.action && command.action.type === "settings" ? "command.openSettings" : "command.action",
            icon: command.icon,
            iconSource: "",
            description: sub,
            keywords: command.keywords || "",
            searchText: [label, sub, command.keywords || "", command.id].join(" "),
            action: command.action,
            order: command.order || 0,
            score: 0
        }
    }

    function appItem(entry, order) {
        var name = root.appLibrary ? root.appLibrary.entryName(entry) : String(entry.name || entry.id || "")
        var generic = root.appLibrary ? root.appLibrary.entrySubtext(entry) : String(entry.genericName || "")
        var desc = String(entry.comment || "").trim()
        var kw = ""
        if (entry.keywords) kw = Array.isArray(entry.keywords) ? entry.keywords.join(" ") : String(entry.keywords)
        var iconSource = root.appLibrary ? (root.appLibrary.iconSource(entry.icon) || "") : ""
        var id = String(entry.id || "")
        return {
            kind: "app",
            key: "app:" + id,
            id: id,
            entry: entry,
            title: name,
            subtitle: generic || desc,
            titleKey: "",
            subtitleKey: "",
            kindLabelKey: "kind.application",
            actionLabelKey: "app.action",
            icon: "󰣆",
            iconSource: iconSource,
            description: desc,
            keywords: kw,
            searchText: [name, generic, desc, kw, id].join(" "),
            order: order || 0,
            score: 0
        }
    }

    function calcItem(calc) {
        return {
            kind: "calculator",
            key: "calc:" + calc.expression,
            id: "",
            title: calc.text,
            subtitle: root.tr("calc.subtitle").arg(calc.expression),
            titleKey: "",
            subtitleKey: "",
            kindLabelKey: "kind.calculator",
            actionLabelKey: "calc.action",
            icon: "󰪚",
            iconSource: "",
            description: root.tr("calc.description"),
            keywords: "",
            searchText: "",
            expression: calc.expression,
            resultText: calc.text,
            resultValue: calc.value,
            order: 0,
            score: 10000
        }
    }

    function windowItem(windowInfo, score, order) {
        var workspaceText = windowInfo.ws ? root.tr("window.workspaceLabel").arg(windowInfo.ws) : ""
        var parts = []
        if (windowInfo.cls) parts.push(windowInfo.cls)
        if (workspaceText) parts.push(workspaceText)
        return {
            kind: "window",
            key: "win:" + windowInfo.address,
            id: windowInfo.address,
            address: windowInfo.address,
            title: windowInfo.title,
            subtitle: parts.join(" · "),
            titleKey: "",
            subtitleKey: "",
            kindLabelKey: "kind.window",
            actionLabelKey: "window.action",
            icon: "󰖯",
            iconSource: "",
            description: root.tr("window.description"),
            keywords: "",
            searchText: windowInfo.searchText,
            windowClass: windowInfo.cls,
            workspace: windowInfo.ws,
            workspaceLabel: workspaceText,
            order: order || 0,
            score: score
        }
    }

    function webItem(query) {
        if (Model.looksLikeUrl(query)) {
            var url = Model.urlForQuery(query)
            return {
                kind: "web",
                key: "web:url:" + url,
                id: "",
                title: root.tr("web.openTitle").arg(query),
                subtitle: root.tr("web.openSubtitle"),
                titleKey: "",
                subtitleKey: "",
                kindLabelKey: "kind.web",
                actionLabelKey: "web.actionOpen",
                icon: "󰖟",
                iconSource: "",
                description: root.tr("web.descriptionOpen"),
                url: url,
                engine: "",
                searchQuery: "",
                searchText: "",
                order: 0,
                score: 0
            }
        }
        var engine = root.webEngine
        var engineLabel = Model.engineName(engine)
        return {
            kind: "web",
            key: "web:search:" + engine + ":" + query,
            id: "",
            title: root.tr("web.searchTitle").arg(engineLabel).arg(query),
            subtitle: root.tr("web.searchSubtitle"),
            titleKey: "",
            subtitleKey: "",
            kindLabelKey: "kind.web",
            actionLabelKey: "web.actionSearch",
            icon: "󰖟",
            iconSource: "",
            description: root.tr("web.descriptionSearch").arg(engineLabel),
            url: Model.webSearchUrl(engine, query),
            engine: engine,
            searchQuery: query,
            searchText: "",
            order: 0,
            score: 0
        }
    }

    function itemForUsageKey(key) {
        if (key.indexOf("cmd:") === 0) {
            var command = Model.COMMANDS_BY_ID[key.slice(4)]
            return command ? root.commandItem(command) : null
        }
        if (key.indexOf("app:") === 0 && root.appLibrary) {
            var id = key.slice(4)
            var rows = []
            try { rows = root.appLibrary.sortedEntries("") || [] } catch (error) { rows = [] }
            for (var i = 0; i < rows.length; i++) {
                var entry = rows[i] && rows[i].entry ? rows[i].entry : rows[i]
                if (entry && String(entry.id) === id) return root.appItem(entry, i)
            }
        }
        return null
    }

    function emptyGroups() {
        var groups = []
        var used = {}

        if (root.rememberUsage) {
            var keys = root.sortedUsageKeys()
            var suggestions = []
            for (var k = 0; k < keys.length && suggestions.length < 4; k++) {
                var suggestion = root.itemForUsageKey(keys[k])
                if (!suggestion) continue
                if (suggestion.kind === "app" && !root.includeApps) continue
                if (suggestion.kind === "command" && !root.includeCommands) continue
                used[suggestion.key] = true
                suggestions.push(suggestion)
            }
            if (suggestions.length > 0)
                groups.push({ kind: "suggestions", titleKey: "group.suggestions", items: suggestions })
        }

        var quick = []
        if (root.includeCommands) {
            for (var f = 0; f < Model.FEATURED_IDS.length; f++) {
                var command = Model.COMMANDS_BY_ID[Model.FEATURED_IDS[f]]
                if (!command) continue
                var quickItem = root.commandItem(command)
                if (used[quickItem.key]) continue
                used[quickItem.key] = true
                quick.push(quickItem)
            }
        }
        if (quick.length > 0)
            groups.push({ kind: "quick", titleKey: "group.quickCommands", items: quick })

        // The empty view is the full app drawer: every installed application
        // is listed below the quick commands, not just the first few.
        if (root.includeApps && root.appLibrary) {
            var rows = []
            try { rows = root.appLibrary.sortedEntries("") || [] } catch (error) { rows = [] }
            var apps = []
            for (var i = 0; i < rows.length; i++) {
                var entry = rows[i] && rows[i].entry ? rows[i].entry : rows[i]
                if (!entry) continue
                var app = root.appItem(entry, i)
                if (used[app.key]) continue
                used[app.key] = true
                apps.push(app)
            }
            if (apps.length > 0)
                groups.push({ kind: "applications", titleKey: "group.applications", items: apps })
        }
        return groups
    }

    function queryGroups(query) {
        var candidates = []
        var now = Date.now()

        if (root.includeCalculator) {
            var calc = Model.calcResult(query)
            if (calc) candidates.push(root.calcItem(calc))
        }

        if (root.includeApps && root.appLibrary) {
            var rows = []
            try { rows = root.appLibrary.sortedEntries("") || [] } catch (error) { rows = [] }
            for (var i = 0; i < rows.length; i++) {
                var entry = rows[i] && rows[i].entry ? rows[i].entry : rows[i]
                if (!entry) continue
                var app = root.appItem(entry, i)
                var appScore = Model.scoreMatch(app.title, app.searchText, query)
                if (appScore < 0) continue
                if (root.rememberUsage) appScore += Model.usageBoost(root.usage, app.key, now)
                app.score = appScore
                candidates.push(app)
            }
        }

        if (root.includeWindows) {
            for (var w = 0; w < root.windowItems.length; w++) {
                var win = root.windowItems[w]
                var winScore = Model.scoreMatch(win.title, win.searchText, query)
                if (winScore < 0) continue
                candidates.push(root.windowItem(win, winScore, w))
            }
        }

        if (root.includeCommands) {
            for (var c = 0; c < Model.COMMANDS.length; c++) {
                var command = Model.COMMANDS[c]
                var commandEntry = root.commandItem(command)
                var commandScore = Model.scoreMatch(commandEntry.title, commandEntry.searchText, query)
                if (commandScore < 0) continue
                if (root.rememberUsage) commandScore += Model.usageBoost(root.usage, commandEntry.key, now)
                commandEntry.score = commandScore
                candidates.push(commandEntry)
            }
        }

        if (root.includeNativeMenu && root.nativeCommands.length > 0) {
            for (var n = 0; n < root.nativeCommands.length; n++) {
                var nativeItem = root.nativeCommands[n]
                var nativeScore = Model.scoreMatch(nativeItem.matchTitle || nativeItem.title, nativeItem.searchText, query)
                if (nativeScore < 0) continue
                candidates.push(root.scoredCopy(nativeItem, nativeScore))
            }
        }

        var localCount = candidates.length
        var webEligible = root.includeWeb && (localCount === 0 || !root.webOnlyWhenNoResults)
        var limit = Math.max(1, root.maxResults - (webEligible ? 1 : 0))
        var groups = Model.groupCandidates(candidates, limit)
        var titleKeys = {
            calculator: "group.calculator",
            app: "group.applications",
            window: "group.windows",
            command: "group.commands",
            web: "group.web"
        }
        for (var g = 0; g < groups.length; g++) {
            if (!groups[g].title)
                groups[g].titleKey = titleKeys[groups[g].kind] || "group.commands"
        }
        if (webEligible) groups.push({ kind: "web", titleKey: "group.web", items: [root.webItem(query)] })
        return groups
    }

    function rebuild() {
        var query = root.filterText.trim()
        var anchorKey = root.rebuildKeepsSelection && root.selectedItem ? root.selectedItem.key : ""
        var groups = []
        try {
            groups = query === "" ? root.emptyGroups() : root.queryGroups(query)
        } catch (error) {
            console.warn("lazy-launcher: search failed: " + error)
            groups = []
        }

        var rows = []
        var items = []
        for (var g = 0; g < groups.length; g++) {
            var group = groups[g]
            if (!group.items || group.items.length === 0) continue
            rows.push({
                type: "header",
                key: "header:" + (group.key || group.kind),
                titleKey: group.titleKey || "",
                title: group.title || ""
            })
            for (var i = 0; i < group.items.length; i++) {
                var item = group.items[i]
                var index = items.length
                items.push(item)
                rows.push({ type: "item", key: item.key, resultIndex: index, item: item })
            }
        }

        root.rebuildKeepsSelection = true
        root.groups = groups
        root.resultItems = items
        root.rows = rows

        if (items.length === 0) {
            root.selectedIndex = 0
            root.cursorActive = false
        } else {
            if (anchorKey) {
                for (var k = 0; k < items.length; k++) {
                    if (items[k].key === anchorKey) {
                        root.selectedIndex = k
                        break
                    }
                }
            }
            if (root.selectedIndex < 0) root.selectedIndex = 0
            if (root.selectedIndex >= items.length) root.selectedIndex = items.length - 1
            root.cursorActive = true
        }
        pointerGate.reset()
        Qt.callLater(function() {
            if (root.opened && !root.settingsOpen) root.scrollToSelected()
        })
    }

    function rowIndexForResult(resultIndex) {
        for (var i = 0; i < root.rows.length; i++) {
            if (root.rows[i].type === "item" && root.rows[i].resultIndex === resultIndex) return i
        }
        return -1
    }

    function scrollToSelected() {
        if (!root.opened || root.settingsOpen) return
        var rowIndex = root.rowIndexForResult(root.selectedIndex)
        if (rowIndex >= 0) resultsList.positionViewAtIndex(rowIndex, ListView.Contain)
    }

    function moveSelection(delta) {
        var count = root.resultItems.length
        if (count === 0) return
        root.cursorActive = true
        root.selectedIndex = ((root.selectedIndex + delta) % count + count) % count
        Qt.callLater(root.scrollToSelected)
    }

    function selectAbsolute(index) {
        var count = root.resultItems.length
        if (count === 0) return
        root.cursorActive = true
        root.selectedIndex = Math.max(0, Math.min(count - 1, index))
        Qt.callLater(root.scrollToSelected)
    }

    // ------------------------------------------------------------ open / close
    function focusSearch() {
        if (!root.opened || root.settingsOpen) return
        searchInput.forceActiveFocus()
        searchInput.cursorPosition = searchInput.text.length
    }

    function open(payloadJson) {
        var payload = {}
        try {
            var parsed = JSON.parse(payloadJson || "{}")
            if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) payload = parsed
        } catch (error) {
            payload = {}
        }
        var wantsSettings = payload.settings === true || payload.page === "settings" || typeof payload.category === "string"

        root.clearPendingConfirm()
        root.settingsOpen = false
        root.filterText = ""
        if (searchInput.text !== "") searchInput.text = ""
        root.rebuildKeepsSelection = false
        root.selectedIndex = 0
        root.cursorActive = true
        root.opened = true

        if (root.appLibrary && typeof root.appLibrary.refreshIcons === "function") root.appLibrary.refreshIcons()
        root.refreshWindows()
        root.rebuild()
        root.refreshNativeMenu(true)

        if (wantsSettings) {
            root.settingsOpen = true
            if (typeof payload.category === "string" && payload.category !== "") settingsView.selectCategoryById(payload.category)
            Qt.callLater(function() {
                if (root.opened && root.settingsOpen) settingsView.focusView()
            })
        } else {
            Qt.callLater(root.focusSearch)
        }
    }

    function close() {
        root.clearPendingConfirm()
        root.opened = false
        root.settingsOpen = false
    }

    function dismiss() {
        if (!root.opened) return
        root.close()
        if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.pluginId)
    }

    function present(payloadJson) {
        var payload = payloadJson || "{}"
        if (root.opened) {
            root.open(payload)
            return
        }
        if (root.shell && typeof root.shell.summon === "function") root.shell.summon(root.pluginId, payload)
        else root.open(payload)
    }

    function openSettings(category) {
        if (!root.opened) {
            var payload = { settings: true }
            if (typeof category === "string" && category !== "") payload.category = category
            root.present(JSON.stringify(payload))
            return
        }
        root.settingsOpen = true
        if (typeof category === "string" && category !== "") settingsView.selectCategoryById(category)
        Qt.callLater(function() {
            if (root.opened && root.settingsOpen) settingsView.focusView()
        })
    }

    function closeSettings() {
        if (!root.settingsOpen) return
        root.settingsOpen = false
        root.rebuildKeepsSelection = true
        root.rebuild()
        Qt.callLater(root.focusSearch)
    }

    // ------------------------------------------------------------ search input
    function setQuery(text) {
        var next = String(text === undefined || text === null ? "" : text)
        if (root.filterText === next) return
        root.clearPendingConfirm()
        root.filterText = next
        root.rebuildKeepsSelection = false
        root.selectedIndex = 0
        root.cursorActive = true
        pointerGate.reset()
        root.rebuild()
        Qt.callLater(function() {
            if (resultsList) resultsList.positionViewAtBeginning()
        })
    }

    function clearQuery() {
        if (searchInput.text !== "") searchInput.text = ""
        else root.setQuery("")
        root.focusSearch()
    }

    function handleSearchKey(event) {
        var key = event.key
        if (key === Qt.Key_Escape) {
            if (root.filterText !== "") root.clearQuery()
            else root.dismiss()
            event.accepted = true
        } else if (key === Qt.Key_Down) {
            root.moveSelection(1)
            event.accepted = true
        } else if (key === Qt.Key_Up) {
            root.moveSelection(-1)
            event.accepted = true
        } else if (key === Qt.Key_PageDown) {
            root.moveSelection(5)
            event.accepted = true
        } else if (key === Qt.Key_PageUp) {
            root.moveSelection(-5)
            event.accepted = true
        } else if (key === Qt.Key_Home) {
            root.selectAbsolute(0)
            event.accepted = true
        } else if (key === Qt.Key_End) {
            root.selectAbsolute(root.resultItems.length - 1)
            event.accepted = true
        } else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
            root.activateSelected()
            event.accepted = true
        } else if ((event.modifiers & Qt.ControlModifier) && key === Qt.Key_Comma) {
            root.openSettings()
            event.accepted = true
        } else if (key === Qt.Key_Tab) {
            event.accepted = true
        }
    }

    function activateSelected() {
        if (root.cursorActive && root.selectedItem) {
            root.activateItem(root.selectedItem)
        } else if (root.resultItems.length > 0) {
            root.cursorActive = true
            root.activateItem(root.resultItems[Math.max(0, root.selectedIndex)])
        }
    }

    function activateItem(item) {
        if (!item) return

        if (item.kind === "native") {
            if (item.nativeInstalled) return
            if (item.confirm && root.pendingConfirmKey !== item.key) {
                root.pendingConfirmKey = item.key
                pendingConfirmTimer.restart()
                return
            }
            root.clearPendingConfirm()
            if (!item.rawAction) return
            root.dismiss()
            Util.execDetached(item.rawAction)
            return
        }

        if (item.kind === "app") {
            root.recordUsage(item)
            root.dismiss()
            if (root.appLibrary) root.appLibrary.launch(item.id, item.title)
            else Util.execArgv(["gtk-launch", item.id + ".desktop"])
            return
        }

        if (item.kind === "command") {
            var action = item.action || {}
            if (action.type === "settings") {
                root.openSettings()
                return
            }
            root.recordUsage(item)
            root.dismiss()
            if (action.argv && action.argv.length > 0) Util.execArgv(action.argv)
            return
        }

        if (item.kind === "window") {
            root.dismiss()
            focusWindowProc.command = [
                "bash", "-c",
                "sleep 0.08; exec hyprctl dispatch focuswindow \"$1\"",
                "lazy-launcher-focus", "address:" + item.address
            ]
            focusWindowProc.running = true
            return
        }

        if (item.kind === "calculator") {
            root.dismiss()
            copyProc.toastPending = true
            copyProc.command = [
                "bash", "-c",
                "printf '%s' \"$1\" | wl-copy",
                "lazy-launcher-copy", String(item.resultText)
            ]
            copyProc.running = true
            return
        }

        if (item.kind === "web") {
            root.dismiss()
            if (item.url) Util.execArgv(["omarchy-launch-browser", item.url])
        }
    }

    Process {
        id: copyProc
        property bool toastPending: false
        onExited: {
            if (!toastPending) return
            toastPending = false
            Util.execArgv(["omarchy", "osd", "-i", "󰆏", "-m", root.tr("toast.copied"), "-d", "1200"])
        }
    }

    Process {
        id: focusWindowProc
    }

    Connections {
        target: root.appLibrary
        function onAppsChanged() {
            if (!root.opened || root.settingsOpen) return
            root.rebuildKeepsSelection = true
            Qt.callLater(root.rebuild)
        }
    }

    ShellIpc {
        target: "lazyfury.launcher"

        function open(): void {
            root.present("{}")
        }

        function close(): void {
            root.dismiss()
        }

        function toggle(): void {
            if (root.opened) root.dismiss()
            else root.present("{}")
        }

        function settings(page: string): void {
            root.present(JSON.stringify({ settings: true, category: String(page || "") }))
        }

        function query(text: string): void {
            if (!root.opened || root.settingsOpen) root.present("{}")
            if (root.opened && !root.settingsOpen) {
                if (searchInput.text !== text) searchInput.text = text
                else root.setQuery(text)
            }
        }

        function setting(name: string, value: string): string {
            return root.applyIpcSetting(name, value)
        }

        function ping(): string {
            return "ok"
        }
    }

    Component.onCompleted: {
        stateDirProc.running = true
    }

    PointerMoveGate {
        id: pointerGate
        referenceItem: card
    }

    OverlayWindow {
        id: panel
        shown: root.opened
        WlrLayershell.namespace: "lazyfury-launcher"

        Rectangle {
            anchors.fill: parent
            color: root.scrimColor
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.dismiss()
        }

        BorderSurface {
            id: card
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.cardTop
            width: root.cardWidth
            height: root.cardHeight
            radius: Style.cornerRadius
            color: root.cardColor
            fillGradient: root.cardGradient
            borderSpec: root.cardBorderSpec
            texture: root.cardTexture
            shadowSection: "launcher"

            // Clicks on empty card space stay in the launcher instead of
            // reaching the scrim behind it. Interactive children draw above.
            MouseArea {
                anchors.fill: parent
                onClicked: {}
            }

            // ------------------------------------------------------ search view
            Item {
                id: searchView
                anchors.fill: parent
                visible: !root.settingsOpen

                Column {
                    anchors.fill: parent
                    spacing: 0

                    Item {
                        id: searchHeader
                        width: parent.width
                        height: root.headerHeight

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Style.space(18)
                            anchors.rightMargin: Style.space(9)
                            spacing: Style.space(10)

                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                textFormat: Text.PlainText
                                text: "󰍉"
                                color: root.accent
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.heading
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                Text {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: searchInput.text.length === 0
                                    textFormat: Text.PlainText
                                    text: root.tr("launcher.placeholder")
                                    color: Util.alpha(root.foreground, 0.36)
                                    font.family: Style.font.menuFamily
                                    font.pixelSize: Style.font.heading
                                    elide: Text.ElideRight
                                }

                                TextInput {
                                    id: searchInput
                                    anchors.fill: parent
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: root.foreground
                                    selectionColor: Util.alpha(root.accent, 0.38)
                                    selectedTextColor: root.foreground
                                    font.family: Style.font.menuFamily
                                    font.pixelSize: Style.font.heading
                                    clip: true
                                    selectByMouse: true
                                    activeFocusOnTab: true
                                    onTextChanged: root.setQuery(text)
                                    Keys.onPressed: function(event) {
                                        root.handleSearchKey(event)
                                    }
                                }
                            }

                            PanelActionButton {
                                id: gearButton
                                Layout.alignment: Qt.AlignVCenter
                                iconText: "󰒓"
                                tooltipText: root.tr("launcher.settingsTooltip")
                                foreground: Util.alpha(root.foreground, 0.62)
                                hoverColor: root.accent
                                fontFamily: Style.font.menuFamily
                                fontSize: Style.font.iconLarge
                                size: Style.space(34)
                                onClicked: root.openSettings()
                            }
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: 1
                        color: root.hairlineColor
                    }

                    Item {
                        id: mainArea
                        width: parent.width
                        height: parent.height - root.headerHeight - 1 - (root.showFooter ? root.footerHeight + 1 : 0)

                        Row {
                            id: mainRow
                            anchors.fill: parent
                            spacing: 0

                            Item {
                                id: resultsPane
                                width: root.previewVisible ? Math.floor(mainRow.width * 0.56) : mainRow.width
                                height: mainRow.height

                                ListView {
                                    id: resultsList
                                    anchors.fill: parent
                                    anchors.leftMargin: Style.space(8)
                                    anchors.rightMargin: Style.space(8)
                                    anchors.topMargin: Style.space(8)
                                    anchors.bottomMargin: Style.space(8)
                                    clip: true
                                    spacing: root.rowSpacing
                                    boundsBehavior: Flickable.StopAtBounds
                                    model: root.rows
                                    visible: root.resultItems.length > 0

                                    WheelHandler {
                                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                        target: null
                                        onWheel: function(event) {
                                            Util.wheelScroll(resultsList, event, root.rowHeight * 3)
                                        }
                                    }

                                    delegate: Item {
                                        id: rowDelegate
                                        required property var modelData
                                        required property int index

                                        readonly property bool isHeader: modelData.type === "header"
                                        readonly property bool isItem: modelData.type === "item"
                                        readonly property var item: isItem ? modelData.item : null
                                        readonly property bool selected: isItem && root.cursorActive && modelData.resultIndex === root.selectedIndex

                                        width: resultsList.width
                                        height: isHeader ? root.sectionHeight : root.rowHeight

                                        // Section header
                                        Item {
                                            anchors.fill: parent
                                            anchors.leftMargin: Style.space(14)
                                            anchors.rightMargin: Style.space(14)
                                            visible: rowDelegate.isHeader

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: parent.width
                                                textFormat: Text.PlainText
                                                text: rowDelegate.isHeader && rowDelegate.modelData && rowDelegate.modelData.titleKey
                                                    ? root.tr(rowDelegate.modelData.titleKey).toUpperCase()
                                                    : (rowDelegate.isHeader && rowDelegate.modelData && rowDelegate.modelData.title
                                                        ? String(rowDelegate.modelData.title).toUpperCase()
                                                        : "")
                                                color: root.subtleForeground
                                                font.family: Style.font.menuFamily
                                                font.pixelSize: Style.font.caption
                                                font.letterSpacing: 0.7
                                                elide: Text.ElideRight
                                            }
                                        }

                                        // Result row
                                        CornerRectangle {
                                            id: rowSurface
                                            anchors.fill: parent
                                            anchors.leftMargin: Style.space(4)
                                            anchors.rightMargin: Style.space(4)
                                            anchors.topMargin: 1
                                            anchors.bottomMargin: 1
                                            visible: rowDelegate.isItem
                                            radius: Style.cornerRadius
                                            color: rowDelegate.selected ? root.selectedBgColor : "transparent"
                                            fillGradient: rowDelegate.selected ? root.selectedBgGradient : null
                                            border.width: 0

                                            Row {
                                                id: rowContent
                                                anchors.fill: parent
                                                anchors.leftMargin: Style.space(9)
                                                anchors.rightMargin: Style.space(10)
                                                spacing: Style.space(9)

                                                LauncherIcon {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    visible: root.showIcons
                                                    size: root.showIcons ? root.iconTileSize : 0
                                                    iconSource: rowDelegate.item ? (rowDelegate.item.iconSource || "") : ""
                                                    glyph: rowDelegate.item ? (rowDelegate.item.icon || "󰣆") : ""
                                                    foreground: root.foreground
                                                    background: rowDelegate.selected ? Util.alpha(root.selectedFgColor, 0.16) : Util.alpha(root.foreground, 0.06)
                                                    glyphColor: rowDelegate.selected
                                                        ? root.selectedFgColor
                                                        : (rowDelegate.item && rowDelegate.item.kind === "calculator" ? root.accent : root.foreground)
                                                }

                                                Column {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: rowContent.width - (root.showIcons ? root.iconTileSize + rowContent.spacing : 0)
                                                    spacing: root.compactRows ? 0 : Style.space(2)

                                                    Text {
                                                        width: parent.width
                                                        textFormat: Text.PlainText
                                                        text: root.itemTitle(rowDelegate.item)
                                                        color: rowDelegate.selected ? root.selectedFgColor : root.foreground
                                                        font.family: Style.font.menuFamily
                                                        font.pixelSize: Style.font.subtitle
                                                        elide: Text.ElideRight
                                                    }

                                                    Text {
                                                        width: parent.width
                                                        visible: root.showSubtitles && root.rowSubtitle(rowDelegate.item) !== ""
                                                        textFormat: Text.PlainText
                                                        text: root.showSubtitles ? root.rowSubtitle(rowDelegate.item) : ""
                                                        color: rowDelegate.selected ? Util.alpha(root.selectedFgColor, 0.74) : root.mutedForeground
                                                        font.family: Style.font.menuFamily
                                                        font.pixelSize: Style.font.caption
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: rowMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onPositionChanged: function(mouse) {
                                                    if (!rowDelegate.item) return
                                                    if (!pointerGate.moved(rowMouse, mouse)) return
                                                    root.cursorActive = true
                                                    root.selectedIndex = rowDelegate.modelData.resultIndex
                                                }
                                                onClicked: {
                                                    if (!rowDelegate.item) return
                                                    root.cursorActive = true
                                                    root.selectedIndex = rowDelegate.modelData.resultIndex
                                                    root.activateSelected()
                                                }
                                            }
                                        }
                                    }
                                }

                                Column {
                                    anchors.centerIn: parent
                                    width: parent.width - Style.space(48)
                                    spacing: Style.space(8)
                                    visible: root.resultItems.length === 0

                                    Text {
                                        width: parent.width
                                        horizontalAlignment: Text.AlignHCenter
                                        textFormat: Text.PlainText
                                        text: "󰍉"
                                        color: Util.alpha(root.foreground, 0.32)
                                        font.family: Style.font.menuFamily
                                        font.pixelSize: Style.font.displayLarge
                                    }

                                    Text {
                                        width: parent.width
                                        horizontalAlignment: Text.AlignHCenter
                                        textFormat: Text.PlainText
                                        text: root.filterText.trim() === ""
                                            ? root.tr("launcher.empty")
                                            : root.tr("launcher.noResults").arg(root.filterText.trim())
                                        color: root.foreground
                                        font.family: Style.font.menuFamily
                                        font.pixelSize: Style.font.title
                                        wrapMode: Text.Wrap
                                    }

                                    Text {
                                        width: parent.width
                                        horizontalAlignment: Text.AlignHCenter
                                        textFormat: Text.PlainText
                                        text: root.filterText.trim() === ""
                                            ? root.tr("launcher.emptyHint")
                                            : root.tr("launcher.noResultsHint")
                                        color: root.mutedForeground
                                        font.family: Style.font.menuFamily
                                        font.pixelSize: Style.font.caption
                                        wrapMode: Text.Wrap
                                    }
                                }
                            }

                            Rectangle {
                                visible: root.previewVisible
                                width: visible ? 1 : 0
                                height: mainRow.height
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.topMargin: Style.space(12)
                                anchors.bottomMargin: Style.space(12)
                                color: root.hairlineColor
                            }

                            // ---------------------------------------------- preview pane
                            Item {
                                id: previewPane
                                width: root.previewVisible ? mainRow.width - resultsPane.width - 1 : 0
                                height: mainRow.height
                                visible: root.previewVisible
                                clip: true

                                readonly property var item: root.selectedItem

                                Column {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.leftMargin: Style.space(20)
                                    anchors.rightMargin: Style.space(20)
                                    anchors.topMargin: Style.space(18)
                                    spacing: Style.space(8)

                                    Row {
                                        id: previewHero
                                        width: parent.width
                                        spacing: Style.space(13)

                                        LauncherIcon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            size: Style.space(54)
                                            iconSource: previewPane.item ? (previewPane.item.iconSource || "") : ""
                                            glyph: previewPane.item ? (previewPane.item.icon || "󰣆") : ""
                                            foreground: root.foreground
                                            background: Util.alpha(root.accent, 0.16)
                                            glyphColor: root.accent
                                        }

                                        Column {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: previewHero.width - Style.space(54) - previewHero.spacing
                                            spacing: Style.space(4)

                                            Text {
                                                width: parent.width
                                                textFormat: Text.PlainText
                                                text: previewPane.item ? root.itemKindLabel(previewPane.item).toUpperCase() : ""
                                                color: root.accent
                                                font.family: Style.font.menuFamily
                                                font.pixelSize: Style.font.caption
                                                font.letterSpacing: 0.7
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                width: parent.width
                                                textFormat: Text.PlainText
                                                text: previewPane.item ? root.itemTitle(previewPane.item) : ""
                                                color: root.foreground
                                                font.family: Style.font.menuFamily
                                                font.pixelSize: Style.font.heading
                                                wrapMode: Text.Wrap
                                                maximumLineCount: 2
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                width: parent.width
                                                visible: text !== ""
                                                textFormat: Text.PlainText
                                                text: previewPane.item ? root.itemSubtitle(previewPane.item) : ""
                                                color: root.mutedForeground
                                                font.family: Style.font.menuFamily
                                                font.pixelSize: Style.font.caption
                                                wrapMode: Text.Wrap
                                                maximumLineCount: 2
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    Item { width: 1; height: Style.space(2) }

                                    Rectangle {
                                        width: parent.width
                                        height: 1
                                        color: root.hairlineColor
                                    }

                                    Item { width: 1; height: Style.space(1) }

                                    Text {
                                        width: parent.width
                                        visible: text !== ""
                                        textFormat: Text.PlainText
                                        text: root.previewDescription(previewPane.item)
                                        color: Util.alpha(root.foreground, 0.80)
                                        font.family: Style.font.menuFamily
                                        font.pixelSize: Style.font.body
                                        lineHeight: 1.15
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 3
                                        elide: Text.ElideRight
                                    }

                                    Column {
                                        id: previewDetails
                                        width: parent.width
                                        spacing: Style.space(5)
                                        visible: detailsRepeater.count > 0

                                        Repeater {
                                            id: detailsRepeater
                                            model: root.detailsFor(previewPane.item)

                                            delegate: Row {
                                                required property var modelData
                                                width: previewDetails.width
                                                spacing: Style.space(8)

                                                Text {
                                                    width: Math.round(Style.space(76))
                                                    textFormat: Text.PlainText
                                                    text: modelData.label
                                                    color: root.subtleForeground
                                                    font.family: Style.font.menuFamily
                                                    font.pixelSize: Style.font.caption
                                                    elide: Text.ElideRight
                                                }

                                                Text {
                                                    width: parent.width - Math.round(Style.space(76)) - parent.spacing
                                                    textFormat: Text.PlainText
                                                    text: modelData.value
                                                    color: Util.alpha(root.foreground, 0.84)
                                                    font.family: Style.font.menuFamily
                                                    font.pixelSize: Style.font.caption
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }
                                    }

                                    Item { width: 1; height: Style.space(2) }

                                    Text {
                                        width: parent.width
                                        visible: root.previewHasAction(previewPane.item)
                                        textFormat: Text.PlainText
                                        text: root.tr("preview.actions").toUpperCase()
                                        color: root.subtleForeground
                                        font.family: Style.font.menuFamily
                                        font.pixelSize: Style.font.caption
                                        font.letterSpacing: 0.7
                                    }

                                    CornerRectangle {
                                        width: parent.width
                                        height: Style.space(34)
                                        visible: root.previewHasAction(previewPane.item)
                                        radius: Style.cornerRadius
                                        color: Util.alpha(root.foreground, 0.055)
                                        border.width: 1
                                        border.color: Util.alpha(root.foreground, 0.10)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: Style.space(10)
                                            anchors.rightMargin: Style.space(10)
                                            spacing: Style.space(8)

                                            Text {
                                                Layout.alignment: Qt.AlignVCenter
                                                textFormat: Text.PlainText
                                                text: "↵"
                                                color: root.isPendingConfirm(previewPane.item) ? Commons.Color.urgent : root.accent
                                                font.family: Style.font.menuFamily
                                                font.pixelSize: Style.font.title
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.alignment: Qt.AlignVCenter
                                                textFormat: Text.PlainText
                                                text: previewPane.item ? root.itemActionLabel(previewPane.item) : ""
                                                color: root.isPendingConfirm(previewPane.item) ? Commons.Color.urgent : root.foreground
                                                font.family: Style.font.menuFamily
                                                font.pixelSize: Style.font.bodySmall
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                Layout.alignment: Qt.AlignVCenter
                                                textFormat: Text.PlainText
                                                text: "Enter"
                                                color: root.subtleForeground
                                                font.family: Style.font.menuFamily
                                                font.pixelSize: Style.font.caption
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: root.showFooter
                        width: parent.width
                        height: visible ? 1 : 0
                        color: root.hairlineColor
                    }

                    Item {
                        id: footer
                        visible: root.showFooter
                        width: parent.width
                        height: root.showFooter ? root.footerHeight : 0

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Style.space(16)
                            anchors.rightMargin: Style.space(14)
                            spacing: Style.space(7)

                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                textFormat: Text.PlainText
                                text: "󰓈"
                                color: root.accent
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.bodySmall
                            }

                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                textFormat: Text.PlainText
                                text: "Lazy Launcher"
                                color: root.subtleForeground
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.caption
                                font.letterSpacing: 0.4
                            }

                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                visible: root.resultItems.length > 0
                                textFormat: Text.PlainText
                                text: root.resultItems.length > 0 ? (root.selectedIndex + 1) + " / " + root.resultItems.length : ""
                                color: Util.alpha(root.foreground, 0.30)
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.caption
                            }

                            Item { Layout.fillWidth: true }

                            Row {
                                Layout.alignment: Qt.AlignVCenter
                                spacing: Style.space(12)

                                LauncherKeyHint {
                                    keys: "↑↓"
                                    label: root.tr("keys.navigate")
                                    foreground: root.foreground
                                    fontFamily: Style.font.menuFamily
                                }

                                LauncherKeyHint {
                                    keys: "↵"
                                    label: root.tr("keys.open")
                                    foreground: root.foreground
                                    fontFamily: Style.font.menuFamily
                                }

                                LauncherKeyHint {
                                    keys: "Ctrl ,"
                                    label: root.tr("keys.settings")
                                    foreground: root.foreground
                                    fontFamily: Style.font.menuFamily
                                }

                                LauncherKeyHint {
                                    keys: "esc"
                                    label: root.tr("keys.close")
                                    foreground: root.foreground
                                    fontFamily: Style.font.menuFamily
                                }
                            }
                        }
                    }
                }
            }

            // ------------------------------------------------------ settings view
            LauncherSettings {
                id: settingsView
                anchors.fill: parent
                visible: root.settingsOpen
                controller: root
            }
        }
    }
}
