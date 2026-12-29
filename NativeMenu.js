.pragma library

// Native Omarchy menu bridge for Lazy Launcher.
//
// Reads the shipped menu definition (plus the user's extension file and the
// active language catalog), flattens the Install / Remove / Plugins / Update /
// Learn / System sections into searchable commands, and evaluates the shell
// `when:` / `checked:` / `disabled:` guards in one batched process so only
// actions that apply to this machine show up.

var SECTIONS = [
    {
        root: "install", key: "install", icon: "󰇚", english: "Install",
        keywords: "install installer installs add setup software package app 安装 装 软件 应用 添加"
    },
    {
        root: "remove", key: "remove", icon: "󰭌", english: "Remove",
        keywords: "remove uninstall uninstaller delete uninstalls 卸载 移除 删除 卸"
    },
    {
        root: "setup.plugin", key: "plugins", icon: "󰐱", english: "Plugins",
        keywords: "plug plugs plugin plugins extension extensions addon addons 插件 扩展"
    },
    {
        root: "update", key: "update", icon: "󰚰", english: "Update",
        keywords: "update updates upgrade upgrades refresh 更新 升级 刷新"
    },
    {
        root: "learn", key: "learn", icon: "󱓷", english: "Learn",
        keywords: "learn learning docs documentation manual guide help 学习 文档 帮助 指南"
    },
    {
        root: "system", key: "system", icon: "󰐥", english: "System",
        keywords: "system power 系统 电源"
    }
];

var SYSTEM_CONFIRM_IDS = [
    "system.suspend", "system.hibernate", "system.logout", "system.reboot",
    "system.firmware", "system.tiny", "system.shutdown"
];

function normalizeAliases(value) {
    if (Array.isArray(value)) {
        var out = [];
        for (var i = 0; i < value.length; i++) if (value[i]) out.push(String(value[i]));
        return out;
    }
    if (typeof value === "string" && value) return [value];
    return [];
}

// Remove // and /* */ comments plus trailing commas while leaving string
// contents alone, so menu labels with URLs or slashes survive.
function stripJsonc(raw) {
    var s = String(raw || "");
    var out = "";
    var i = 0;
    var inString = false;
    while (i < s.length) {
        var ch = s.charAt(i);
        if (inString) {
            out += ch;
            if (ch === "\\") {
                if (i + 1 < s.length) {
                    out += s.charAt(i + 1);
                    i += 2;
                    continue;
                }
            } else if (ch === "\"") {
                inString = false;
            }
            i++;
            continue;
        }
        if (ch === "\"") {
            inString = true;
            out += ch;
            i++;
            continue;
        }
        if (ch === "/" && s.charAt(i + 1) === "/") {
            while (i < s.length && s.charAt(i) !== "\n") i++;
            continue;
        }
        if (ch === "/" && s.charAt(i + 1) === "*") {
            i += 2;
            while (i < s.length && !(s.charAt(i) === "*" && s.charAt(i + 1) === "/")) i++;
            i = Math.min(s.length, i + 2);
            continue;
        }
        out += ch;
        i++;
    }

    var result = "";
    var inStr = false;
    for (var j = 0; j < out.length; j++) {
        var c = out.charAt(j);
        if (inStr) {
            result += c;
            if (c === "\\") {
                if (j + 1 < out.length) result += out.charAt(++j);
            } else if (c === "\"") {
                inStr = false;
            }
            continue;
        }
        if (c === "\"") {
            inStr = true;
            result += c;
            continue;
        }
        if (c === ",") {
            var k = j + 1;
            while (k < out.length && /\s/.test(out.charAt(k))) k++;
            if (out.charAt(k) === "}" || out.charAt(k) === "]") continue;
        }
        result += c;
    }
    return result;
}

function normalizeItem(id, raw, order) {
    var value = raw || {};
    var parent = value.parent;
    if (parent === undefined)
        parent = id.indexOf(".") >= 0 ? id.split(".").slice(0, -1).join(".") : "root";
    var label = value.label !== undefined && value.label !== null && String(value.label) !== "" ? String(value.label) : id;
    return {
        id: id,
        parent: String(parent),
        kind: value.action ? "action" : (value.target ? "link" : "menu"),
        icon: value.icon ? String(value.icon) : "",
        iconFont: value.iconFont ? String(value.iconFont) : "",
        label: label,
        nativeLabel: label,
        title: value.title ? String(value.title) : "",
        target: value.target ? String(value.target) : "",
        description: value.description ? String(value.description) : "",
        action: value.action ? String(value.action) : "",
        provider: value.provider ? String(value.provider) : "",
        aliases: normalizeAliases(value.aliases),
        searchTerms: normalizeAliases(value.searchTerms),
        when: value.when ? String(value.when) : "",
        checked: value.checked ? String(value.checked) : "",
        disabled: value.disabled ? String(value.disabled) : "",
        alt: value.alt ? String(value.alt) : "",
        ctrl: value.ctrl ? String(value.ctrl) : "",
        important: value.important === true,
        localSearch: value.localSearch === true,
        belowList: value.belowList === true,
        order: order || 0
    };
}

// Parse a menu JSONC file into an ordered array of entries. Returns null when
// the text is not a menu (for example a file caught mid-write); an empty menu
// is a valid empty array.
function parseItems(raw) {
    var text = stripJsonc(raw);
    if (!text.replace(/\s+/g, "")) return [];
    var parsed;
    try {
        parsed = JSON.parse(text);
    } catch (error) {
        return null;
    }
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return null;
    var source = parsed.items && typeof parsed.items === "object" && !Array.isArray(parsed.items) ? parsed.items : parsed;
    var out = [];
    var order = 0;
    for (var id in source) {
        if (!Object.prototype.hasOwnProperty.call(source, id)) continue;
        var entry = source[id];
        if (!entry || typeof entry !== "object" || Array.isArray(entry)) continue;
        out.push(normalizeItem(String(id), entry, order++));
    }
    return out;
}

function parseCatalog(raw) {
    try {
        var parsed = JSON.parse(String(raw || "{}"));
        return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {};
    } catch (error) {
        return {};
    }
}

function mergeItems(defaultItems, userItems) {
    var items = {};
    var order = [];
    var sources = [defaultItems || [], userItems || []];
    for (var s = 0; s < sources.length; s++) {
        var source = sources[s];
        for (var i = 0; i < source.length; i++) {
            var entry = source[i];
            if (!entry || !entry.id) continue;
            if (!items[entry.id]) order.push(entry.id);
            var prior = items[entry.id] || {};
            var merged = {};
            for (var k in prior) merged[k] = prior[k];
            for (var k2 in entry) merged[k2] = entry[k2];
            merged.id = entry.id;
            items[entry.id] = merged;
        }
    }
    for (var o = 0; o < order.length; o++) items[order[o]].order = o;
    return { items: items, order: order };
}

function addUnique(list, value) {
    if (!value) return;
    var text = String(value);
    if (list.indexOf(text) === -1) list.push(text);
}

function applyCatalog(items, order, catalog) {
    for (var i = 0; i < order.length; i++) {
        var entry = items[order[i]];
        var translated = catalog ? catalog[entry.id] : null;
        if (!entry || !translated || typeof translated !== "object") continue;
        if (translated.label) {
            var label = String(translated.label);
            if (label !== entry.label) addUnique(entry.searchTerms, entry.label);
            entry.nativeLabel = entry.label;
            entry.label = label;
        }
        if (translated.title) entry.title = String(translated.title);
        if (translated.description) entry.description = String(translated.description);
        var extraAliases = normalizeAliases(translated.aliases);
        for (var a = 0; a < extraAliases.length; a++) addUnique(entry.aliases, extraAliases[a]);
        var extraTerms = normalizeAliases(translated.searchTerms);
        for (var t = 0; t < extraTerms.length; t++) addUnique(entry.searchTerms, extraTerms[t]);
    }
}

function shellQuote(value) {
    return "'" + String(value === undefined || value === null ? "" : value).replace(/'/g, "'\\''") + "'";
}

function nativeMenuRouteAction(route) {
    return "omarchy-shell shell summon omarchy.menu " + shellQuote(JSON.stringify({ menu: String(route) }));
}

function shouldConfirm(sectionKey, id, action) {
    if (sectionKey === "remove") return true;
    if (id.indexOf("update.config.") === 0) return true;
    for (var i = 0; i < SYSTEM_CONFIRM_IDS.length; i++) if (id === SYSTEM_CONFIRM_IDS[i]) return true;
    // Defense in depth for user extensions that override one of these rows
    // with a raw system command.
    var command = String(action || "");
    if (/^omarchy-system\s+(suspend|hibernate|logout|reboot|shutdown|firmware)\b/.test(command)) return true;
    if (/^omarchy-system-tiny\b/.test(command)) return true;
    return false;
}

function guardValue(guardResults, id, tag) {
    var entry = guardResults ? guardResults[id] : null;
    if (!entry) return undefined;
    return entry[tag];
}

function entryTerms(entry) {
    var out = [entry.label, entry.nativeLabel, entry.id.replace(/\./g, " "), entry.title, entry.description, entry.action, entry.provider];
    var i;
    for (i = 0; i < entry.aliases.length; i++) out.push(entry.aliases[i]);
    for (i = 0; i < entry.searchTerms.length; i++) out.push(entry.searchTerms[i]);
    return out.join(" ");
}

function pickIcon(entry, inheritedIcon, sectionIcon) {
    if (entry.icon && !entry.iconFont) return entry.icon;
    if (inheritedIcon) return inheritedIcon;
    return sectionIcon;
}

function scan(defaultRaw, userRaw, catalogRaw, guardResults) {
    var defaults = parseItems(defaultRaw);
    if (defaults === null) return null;
    var user = parseItems(userRaw);
    if (user === null) user = [];
    var catalog = parseCatalog(catalogRaw);
    var merged = mergeItems(defaults, user);
    applyCatalog(merged.items, merged.order, catalog);

    var children = {};
    for (var o = 0; o < merged.order.length; o++) {
        var id = merged.order[o];
        var entry = merged.items[id];
        if (!entry) continue;
        if (!children[entry.parent]) children[entry.parent] = [];
        children[entry.parent].push(entry);
    }

    var commands = [];
    var guards = [];
    var order = 0;

    for (var s = 0; s < SECTIONS.length; s++) {
        var section = SECTIONS[s];
        var rootEntry = merged.items[section.root];
        if (!rootEntry) continue;

        var queue = [rootEntry];
        while (queue.length > 0) {
            var current = queue.shift();
            if (current.when) guards.push({ id: current.id, tag: "w", expr: current.when });
            if (current.checked) guards.push({ id: current.id, tag: "c", expr: current.checked });
            if (current.disabled) guards.push({ id: current.id, tag: "d", expr: current.disabled });
            var kids = children[current.id] || [];
            for (var k = 0; k < kids.length; k++) queue.push(kids[k]);
        }

        function visit(entry, context) {
            if (entry.when && guardValue(guardResults, entry.id, "when") === false) return;
            var isAction = entry.kind === "action" && !!entry.action;
            var isProvider = !isAction && !!entry.provider;
            var isLink = entry.kind === "link" && !isAction;
            var nextIcon = entry.icon && !entry.iconFont ? entry.icon : context.inheritedIcon;
            var next = {
                labels: context.labels.concat([entry.label]),
                nativeLabels: context.nativeLabels.concat([entry.nativeLabel || entry.label]),
                terms: [context.terms, entryTerms(entry)].join(" "),
                inheritedIcon: nextIcon
            };

            if ((isAction || isProvider) && !isLink) {
                // A disabled row means the software is already installed.
                // Keep it listed with ✓ like the native menu does, but make
                // it non-runnable so selecting it can never reinstall or
                // trigger the wrong action.
                var installed = isAction && !!entry.disabled && guardValue(guardResults, entry.id, "disabled") === true;
                var checked = !!entry.checked && guardValue(guardResults, entry.id, "checked") === true;
                var leafLabel = entry.label + (checked || installed ? " ✓" : "");
                var subtitle = context.labels.join(" · ");
                var path = context.labels.concat([leafLabel]).join(" · ");
                var rawAction = isProvider ? nativeMenuRouteAction(entry.id) : entry.action;
                var searchText = [
                    section.keywords, context.terms, entryTerms(entry)
                ].join(" ").toLowerCase();
                commands.push({
                    kind: "native",
                    group: "native:" + section.key,
                    groupTitle: context.labels.length > 0 ? context.labels[0] : entry.label,
                    key: "native:" + entry.id,
                    nativeId: entry.id,
                    section: section.key,
                    title: leafLabel,
                    subtitle: subtitle,
                    description: entry.description || "",
                    matchTitle: context.nativeLabels.concat([entry.nativeLabel || entry.label, entry.label]).join(" "),
                    searchText: searchText,
                    icon: pickIcon(entry, context.inheritedIcon, section.icon),
                    iconFont: "",
                    rawAction: rawAction,
                    nativeProvider: isProvider,
                    nativeInstalled: installed,
                    path: path,
                    kindLabelKey: "kind.native",
                    actionLabelKey: isProvider ? "native.openInMenu" : (installed ? "native.installed" : "native.action"),
                    confirm: !installed && shouldConfirm(section.key, entry.id, rawAction),
                    order: order++
                });
            }

            // A link or a submenu carries on to its children. A leaf's route
            // in the shipped menu is its action; any children it might gain
            // from a user extension still stay reachable.
            var childrenList = children[entry.id] || [];
            for (var c = 0; c < childrenList.length; c++) visit(childrenList[c], next);
        }

        var baseContext = {
            labels: [],
            nativeLabels: [],
            terms: [section.keywords, entryTerms(rootEntry)].join(" "),
            inheritedIcon: ""
        };
        visit(rootEntry, baseContext);
    }

    return { commands: commands, guards: guards };
}

// Run every guard in a handful of parallel bash subshells, one process for the
// whole batch. Package presence is answered from one package set built at the
// start, so the many `omarchy-pkg-present` guards do not each spawn pacman.
function guardScript(guards) {
    if (!guards || guards.length === 0) return "";
    var prelude = [
        "declare -A __ll_pkgs=()",
        "while IFS= read -r __ll_p; do [[ -n $__ll_p ]] && __ll_pkgs[$__ll_p]=1; done < <(pacman -Qq 2>/dev/null)",
        "while IFS= read -r __ll_p; do [[ -n $__ll_p ]] && __ll_pkgs[$__ll_p]=1; done < <(LC_ALL=C pacman -Qi 2>/dev/null | awk '/^[A-Za-z]/ { provides = ($0 ~ /^Provides/); sub(/^[^:]*: /, \"\") } provides && $0 != \"None\" { n = split($0, p, \" \"); for (i = 1; i <= n; i++) { sub(/[<>=].*/, \"\", p[i]); print p[i] } }')",
        "omarchy-pkg-present() { local p; for p in \"$@\"; do [[ -n ${__ll_pkgs[$p]-} ]] || return 1; done; return 0; }",
        "omarchy-pkg-missing() { local p; for p in \"$@\"; do [[ -n ${__ll_pkgs[$p]-} ]] || return 0; done; return 1; }",
        "omarchy-cmd-present() { local c; for c in \"$@\"; do command -v \"$c\" &>/dev/null || return 1; done; return 0; }",
        "omarchy-cmd-missing() { local c; for c in \"$@\"; do command -v \"$c\" &>/dev/null || return 0; done; return 1; }"
    ].join("\n");

    var lines = [];
    for (var i = 0; i < guards.length; i++) {
        var guard = guards[i];
        var token = guard.id + ":" + guard.tag;
        lines.push("if { " + guard.expr + "; } >/dev/null 2>&1; then printf '%s\\n' " + shellQuote(token + ":1") + "; else printf '%s\\n' " + shellQuote(token + ":0") + "; fi");
    }

    var groupCount = Math.min(6, lines.length);
    if (groupCount < 1) groupCount = 1;
    var groups = [];
    for (var g = 0; g < groupCount; g++) groups.push("");
    for (var j = 0; j < lines.length; j++) groups[j % groupCount] += lines[j] + "\n";

    var script = prelude + "\n__ll_groups=()\n";
    for (var k = 0; k < groups.length; k++) {
        script += "{\n" + groups[k] + "} &\n__ll_groups+=($!)\n";
    }
    script += "__ll_failed=0\nfor __ll_group in \"${__ll_groups[@]}\"; do wait \"$__ll_group\" || __ll_failed=1; done\n((__ll_failed == 0))\n";
    return script;
}

function parseGuardOutput(raw) {
    var results = {};
    var lines = String(raw || "").split("\n");
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].replace(/^\s+|\s+$/g, "");
        if (!line) continue;
        var second = line.lastIndexOf(":");
        if (second < 0) continue;
        var value = line.substring(second + 1) === "1";
        var rest = line.substring(0, second);
        var first = rest.lastIndexOf(":");
        if (first < 0) continue;
        var id = rest.substring(0, first);
        var tag = rest.substring(first + 1);
        var field = tag === "w" ? "when" : (tag === "c" ? "checked" : (tag === "d" ? "disabled" : ""));
        if (!id || !field) continue;
        var entry = results[id] || {};
        entry[field] = value;
        results[id] = entry;
    }
    return results;
}
