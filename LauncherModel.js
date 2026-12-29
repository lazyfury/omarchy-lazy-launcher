.pragma library

// ---------------------------------------------------------------------------
// Built-in commands. `argv` entries are passed to Quickshell.execDetached as
// an argument vector, never through a shell. `featured` commands are the ones
// offered on the empty-query screen, in this order.
// ---------------------------------------------------------------------------
var FEATURED_IDS = ["settings", "clipboard", "theme", "system"];

var COMMANDS = [
    {
        id: "settings", icon: "󰒓", order: 0, featured: true,
        titleKey: "cmd.settings.title", subtitleKey: "cmd.settings.subtitle",
        keywords: "launcher settings preferences options config customize appearance search behaviour behavior 设置 偏好 选项 外观 搜索",
        action: { type: "settings" }
    },
    {
        id: "menu", icon: "󰀻", order: 1,
        titleKey: "cmd.menu.title", subtitleKey: "cmd.menu.subtitle",
        keywords: "omarchy menu apps all commands launcher 菜单 应用 全部 命令",
        action: { type: "argv", argv: ["omarchy-shell", "shell", "toggle", "omarchy.menu", "{\"menu\":\"root\"}"] }
    },
    {
        id: "clipboard", icon: "󰅍", order: 2, featured: true,
        titleKey: "cmd.clipboard.title", subtitleKey: "cmd.clipboard.subtitle",
        keywords: "clipboard history copy paste manager 剪贴板 历史 复制 粘贴",
        action: { type: "argv", argv: ["omarchy-shell", "shell", "toggle", "omarchy.clipboard"] }
    },
    {
        id: "theme", icon: "󰔎", order: 3, featured: true,
        titleKey: "cmd.theme.title", subtitleKey: "cmd.theme.subtitle",
        keywords: "theme appearance colors style change dark light palette 主题 外观 配色 颜色 深色 浅色",
        action: { type: "argv", argv: ["omarchy-shell", "shell", "summon", "omarchy.image-picker", "{\"source\":\"themes\"}"] }
    },
    {
        id: "wallpaper", icon: "󰸉", order: 4,
        titleKey: "cmd.wallpaper.title", subtitleKey: "cmd.wallpaper.subtitle",
        keywords: "wallpaper background image picture change 壁纸 背景 图片",
        action: { type: "argv", argv: ["omarchy-shell", "shell", "summon", "omarchy.image-picker", "{\"source\":\"backgrounds\"}"] }
    },
    {
        id: "system", icon: "󰐥", order: 5, featured: true,
        titleKey: "cmd.system.title", subtitleKey: "cmd.system.subtitle",
        keywords: "power system lock suspend sleep hibernate reboot shutdown logout 电源 系统 锁定 睡眠 休眠 重启 关机 注销",
        action: { type: "argv", argv: ["omarchy-shell", "shell", "toggle", "omarchy.menu", "{\"menu\":\"system\"}"] }
    },
    {
        id: "setup", icon: "󱕂", order: 6,
        titleKey: "cmd.setup.title", subtitleKey: "cmd.setup.subtitle",
        keywords: "setup settings system configuration keyboard network security region display 设置 系统 键盘 网络 安全 区域",
        action: { type: "argv", argv: ["omarchy-shell", "shell", "toggle", "omarchy.menu", "{\"menu\":\"setup\"}"] }
    },
    {
        id: "screenshot", icon: "󰄀", order: 7,
        titleKey: "cmd.screenshot.title", subtitleKey: "cmd.screenshot.subtitle",
        keywords: "screenshot capture screen shot snip region 截图 截屏 屏幕 捕捉",
        action: { type: "argv", argv: ["omarchy-capture-screenshot"] }
    },
    {
        id: "emoji", icon: "󰇵", order: 8,
        titleKey: "cmd.emoji.title", subtitleKey: "cmd.emoji.subtitle",
        keywords: "emoji emoticon smiley symbol 表情 符号",
        action: { type: "argv", argv: ["omarchy-shell", "shell", "toggle", "omarchy.emojis"] }
    },
    {
        id: "keybindings", icon: "󰌌", order: 9,
        titleKey: "cmd.keybindings.title", subtitleKey: "cmd.keybindings.subtitle",
        keywords: "keybindings shortcuts hotkeys keyboard keys 快捷键 按键",
        action: { type: "argv", argv: ["omarchy-shell", "shell", "summon", "omarchy.menu", "{\"mode\":\"keybindings\"}"] }
    },
    {
        id: "manual", icon: "󰗚", order: 10,
        titleKey: "cmd.manual.title", subtitleKey: "cmd.manual.subtitle",
        keywords: "manual docs help guide documentation 手册 文档 帮助 指南",
        action: { type: "argv", argv: ["omarchy-launch-manual"] }
    },
    {
        id: "lock", icon: "󰌾", order: 11,
        titleKey: "cmd.lock.title", subtitleKey: "cmd.lock.subtitle",
        keywords: "lock screen secure away 锁定 锁屏",
        action: { type: "argv", argv: ["omarchy-system-lock"] }
    }
];

var COMMANDS_BY_ID = {};
for (var commandIndex = 0; commandIndex < COMMANDS.length; commandIndex++)
    COMMANDS_BY_ID[COMMANDS[commandIndex].id] = COMMANDS[commandIndex];

// ---------------------------------------------------------------------------
// Web engines
// ---------------------------------------------------------------------------
var ENGINES = {
    google: { name: "Google", searchUrl: "https://www.google.com/search?q=" },
    duckduckgo: { name: "DuckDuckGo", searchUrl: "https://duckduckgo.com/?q=" },
    brave: { name: "Brave", searchUrl: "https://search.brave.com/search?q=" }
};

function engineName(engine) {
    var found = ENGINES[String(engine || "")];
    return found ? found.name : ENGINES.google.name;
}

function webSearchUrl(engine, query) {
    var found = ENGINES[String(engine || "")] || ENGINES.google;
    return found.searchUrl + encodeURIComponent(String(query || ""));
}

function looksLikeUrl(query) {
    var q = String(query || "").trim();
    if (!q || /\s/.test(q)) return false;
    if (/^[a-z][a-z0-9+.-]*:\/\/\S+$/i.test(q)) return true;
    if (/^(localhost|(\d{1,3}\.){3}\d{1,3})(:\d+)?([\/?#].*)?$/i.test(q)) return true;
    // A bare host with a dotted name and a known-looking TLD or explicit port.
    if (/^[a-z0-9-]+(\.[a-z0-9-]+)+(:\d+)?([\/?#].*)?$/i.test(q)) {
        var host = q.split(/[\/?#]/)[0].replace(/:\d+$/, "");
        if (/\.(localhost|local|internal)$/i.test(host)) return true;
        return /\.[a-z]{2,}$/i.test(host);
    }
    return false;
}

function urlForQuery(query) {
    var q = String(query || "").trim();
    if (/^[a-z][a-z0-9+.-]*:\/\//i.test(q)) return q;
    return "https://" + q;
}

// ---------------------------------------------------------------------------
// Matching and ranking
// ---------------------------------------------------------------------------
function fold(value) {
    return String(value === undefined || value === null ? "" : value)
        .toLowerCase()
        .replace(/\s+/g, " ")
        .replace(/^\s+|\s+$/g, "");
}

function acronym(value) {
    var words = String(value || "").toLowerCase().match(/[a-z0-9]+/g);
    if (!words) return "";
    var out = "";
    for (var i = 0; i < words.length; i++) out += words[i].charAt(0);
    return out;
}

function isSubsequence(needle, haystack) {
    var n = 0;
    for (var i = 0; i < haystack.length && n < needle.length; i++) {
        if (haystack.charAt(i) === needle.charAt(n)) n++;
    }
    return n === needle.length;
}

// A Latin search term has to start a word in the haystack, so "install" does
// not match "uninstall" and "lock" does not match "block". Prefixes are fine
// ("term" still finds "Terminal"), as are non-Latin substrings.
function termOccurs(haystack, term) {
    if (!term) return false;
    if (!/^[a-z0-9]+$/.test(term)) return haystack.indexOf(term) !== -1;
    var from = 0;
    while (from <= haystack.length) {
        var at = haystack.indexOf(term, from);
        if (at < 0) return false;
        if (at === 0 || !/[a-z0-9]/.test(haystack.charAt(at - 1))) return true;
        from = at + 1;
    }
    return false;
}

// Score how well `title` and its searchable `haystack` answer `query`.
// Returns -1 when some query term is missing everywhere, otherwise a positive
// relevance where exact and prefix title matches beat body matches, acronyms
// and loose subsequences.
function scoreMatch(title, haystack, query) {
    var q = fold(query);
    if (!q) return 0;
    var t = fold(title);
    var h = fold(haystack);
    var acr = acronym(title);
    if (!h) h = t;

    var terms = q.split(" ");
    var subsequenceOnly = false;
    for (var i = 0; i < terms.length; i++) {
        var term = terms[i];
        if (!term) continue;
        if (termOccurs(h, term) || acr.indexOf(term) !== -1) continue;
        // A single loosely spelled term may still match the title as a
        // subsequence ("trmnl" -> "Terminal").
        if (terms.length === 1 && term.length >= 2 && isSubsequence(term, t)) {
            subsequenceOnly = true
            continue
        }
        return -1
    }
    if (subsequenceOnly) return 650 - Math.min(60, t.length)

    if (t === q) return 1300;
    if (t.indexOf(q) === 0) return 1180 - Math.min(60, t.length);
    var boundary = (" " + t).indexOf(" " + q);
    if (boundary !== -1) return 1060 - Math.min(60, t.length) - boundary;

    var titleIndex = t.indexOf(q);
    if (titleIndex !== -1) return 950 - Math.min(80, titleIndex * 2);

    var hayIndex = h.indexOf(q);
    if (hayIndex !== -1) return 820 - Math.min(120, hayIndex);

    if (acr && acr.indexOf(q) === 0) return 780 - Math.min(30, acr.length);
    if (acr && acr.indexOf(q) !== -1) return 720 - Math.min(30, acr.indexOf(q) * 2);

    if (q.length >= 2 && isSubsequence(q, t)) return 650 - Math.min(60, t.length);
    return 560 - Math.min(60, t.length);
}

// A small nudge for things the user reaches for often. Kept well below an
// exact or prefix match so learning never buries a better answer.
function usageBoost(usage, key, now) {
    if (!usage || !key) return 0;
    var entry = usage[key];
    if (!entry) return 0;
    var count = Number(entry.count);
    if (!isFinite(count) || count <= 0) return 0;
    var boost = Math.min(140, Math.log(1 + count) * 42);
    var last = Number(entry.last);
    if (isFinite(last) && last > 0 && now && now - last < 14 * 86400000) boost += 18;
    return Math.min(150, boost);
}

var KIND_RANK = { calculator: 0, app: 1, window: 2, command: 3, native: 4, web: 5 };

// Pick the best `maxResults` candidates overall, then group them by kind (or
// by `group` when an item belongs to a named subgroup, such as native menu
// sections). Groups are ordered by their strongest result so the first row in
// the list is always the top-ranked answer, whichever source it came from.
function groupCandidates(candidates, maxResults) {
    var sorted = candidates.slice().sort(function(a, b) {
        if (b.score !== a.score) return b.score - a.score;
        if ((a.order || 0) !== (b.order || 0)) return (a.order || 0) - (b.order || 0);
        return String(a.title || "").localeCompare(String(b.title || ""));
    });

    var limit = Math.max(1, Number(maxResults) || 8);
    var picked = sorted.slice(0, limit);
    var byGroup = {};
    var groups = [];
    for (var i = 0; i < picked.length; i++) {
        var item = picked[i];
        var groupKey = item.group || item.kind;
        var group = byGroup[groupKey];
        if (!group) {
            group = {
                key: groupKey,
                kind: item.kind,
                title: item.groupTitle || "",
                items: [],
                topScore: item.score
            };
            byGroup[groupKey] = group;
            groups.push(group);
        }
        group.items.push(item);
    }
    groups.sort(function(a, b) {
        if (b.topScore !== a.topScore) return b.topScore - a.topScore;
        return (KIND_RANK[a.kind] || 9) - (KIND_RANK[b.kind] || 9);
    });
    return groups;
}

// ---------------------------------------------------------------------------
// Calculator: a small safe expression parser (no eval / Function).
// Supports + - * / ^, parentheses, postfix % (as /100), constants pi and e,
// functions sqrt, cbrt, abs, round, floor, ceil, ln, log, sin, cos, tan,
// asin, acos, atan, exp, min and max.
// ---------------------------------------------------------------------------
var CALC_FUNCTIONS = {
    sqrt: 1, cbrt: 1, abs: 1, round: 1, floor: 1, ceil: 1, ln: 1, log: 1,
    sin: 1, cos: 1, tan: 1, asin: 1, acos: 1, atan: 1, exp: 1,
    min: 2, max: 2
};

function normalizeExpression(raw) {
    return String(raw || "")
        .replace(/[×✕·]/g, "*")
        .replace(/÷/g, "/")
        .replace(/[−–—]/g, "-")
        .replace(/，/g, ",")
        .replace(/\s+/g, "")
        .replace(/=+$/, "");
}

function looksLikeCalculation(expression) {
    var source = normalizeExpression(expression);
    if (!source || source.length > 240) return false;
    if (/^(pi|e)$/i.test(source)) return true;
    // A bare number (with optional sign) is not worth a result row.
    if (/^[+-]?(\d+(\.\d*)?|\.\d+)$/.test(source)) return false;
    // Any operator, parenthesis or function call makes it worth evaluating;
    // an unknown function or malformed expression will simply return null.
    if (/[+\-*/^%()]/.test(source)) return /[0-9a-z]/i.test(source);
    return /^[a-z]+\d/i.test(source) || /[0-9)][a-z(]/i.test(source);
}

function calcResult(raw) {
    var source = normalizeExpression(raw);
    if (!source || source.length > 240) return null;
    var calculationLike = looksLikeCalculation(source);
    if (!calculationLike) return null;

    var tokens = [];
    var position = 0;

    function tokenize() {
        while (position < source.length) {
            var rest = source.slice(position);
            var m = rest.match(/^(\d+(?:\.\d*)?|\.\d+)/);
            if (m) {
                tokens.push({ type: "number", value: parseFloat(m[1]) });
                position += m[1].length;
                continue;
            }
            m = rest.match(/^[a-z]+/i);
            if (m) {
                tokens.push({ type: "name", value: m[0].toLowerCase() });
                position += m[0].length;
                continue;
            }
            var ch = source.charAt(position);
            if ("+-*/^%(),".indexOf(ch) !== -1) {
                tokens.push({ type: "op", value: ch });
                position++;
                continue;
            }
            throw new Error("unexpected character");
        }
    }

    var index = 0;
    var depth = 0;

    function peek() {
        return index < tokens.length ? tokens[index] : null;
    }

    function isOp(token, value) {
        return !!token && token.type === "op" && token.value === value;
    }

    function matchOp(value) {
        if (isOp(peek(), value)) {
            index++;
            return true;
        }
        return false;
    }

    function parseExpression() {
        var left = parseTerm();
        while (true) {
            var token = peek();
            if (isOp(token, "+")) {
                index++;
                left += parseTerm();
            } else if (isOp(token, "-")) {
                index++;
                left -= parseTerm();
            } else {
                return left;
            }
        }
    }

    function parseTerm() {
        var left = parseUnary();
        while (true) {
            var token = peek();
            if (isOp(token, "*")) {
                index++;
                left *= parseUnary();
            } else if (isOp(token, "/")) {
                index++;
                var divisor = parseUnary();
                left /= divisor;
            } else if (isOp(token, "%") && nextStartsValue(index + 1)) {
                // Modulo only when a value follows; otherwise the % belonged
                // to the previous factor as a percent suffix.
                index++;
                left %= parseUnary();
            } else {
                return left;
            }
        }
    }

    function nextStartsValue(at) {
        var token = at < tokens.length ? tokens[at] : null;
        if (!token) return false;
        if (token.type === "number" || token.type === "name") return true;
        return token.type === "op" && token.value === "(";
    }

    function parseUnary() {
        if (matchOp("+")) return parseUnary();
        if (matchOp("-")) return -parseUnary();
        return parsePower();
    }

    function parsePower() {
        var base = parsePostfix();
        if (matchOp("^")) {
            var exponent = parseUnary();
            return Math.pow(base, exponent);
        }
        return base;
    }

    function parsePostfix() {
        var value = parsePrimary();
        while (isOp(peek(), "%") && !nextStartsValue(index + 1)) {
            index++;
            value /= 100;
        }
        return value;
    }

    function parsePrimary() {
        var token = peek();
        if (!token) throw new Error("unexpected end");
        if (token.type === "number") {
            index++;
            return token.value;
        }
        if (token.type === "name") {
            index++;
            var name = token.value;
            if (isOp(peek(), "(")) {
                if (!Object.prototype.hasOwnProperty.call(CALC_FUNCTIONS, name))
                    throw new Error("unknown function");
                index++;
                var args = [];
                if (!isOp(peek(), ")")) {
                    args.push(parseExpression());
                    while (matchOp(",")) args.push(parseExpression());
                }
                if (!matchOp(")")) throw new Error("missing closing parenthesis");
                var expected = CALC_FUNCTIONS[name];
                if (expected === 1 && args.length !== 1) throw new Error("wrong argument count");
                if (expected === 2 && args.length < 2) throw new Error("wrong argument count");
                return applyFunction(name, args);
            }
            if (name === "pi") return Math.PI;
            if (name === "e") return Math.E;
            throw new Error("unknown name");
        }
        if (token.type === "op" && token.value === "(") {
            index++;
            depth++;
            if (depth > 64) throw new Error("too deep");
            var value = parseExpression();
            if (!matchOp(")")) throw new Error("missing closing parenthesis");
            depth--;
            return value;
        }
        throw new Error("unexpected token");
    }

    try {
        tokenize();
        if (tokens.length === 0) return null;
        var result = parseExpression();
        if (index !== tokens.length) return null;
        if (typeof result !== "number" || !isFinite(result)) return null;
        if (Math.abs(result) > 1e15) return null;
        // Trim floating point noise such as 0.30000000000000004.
        var rounded = Number(result.toPrecision(12));
        if (Object.is && Object.is(rounded, -0)) rounded = 0;
        if (rounded === 0) rounded = 0;
        return {
            value: rounded,
            text: formatNumber(rounded),
            expression: source
        };
    } catch (error) {
        return null;
    }
}

function applyFunction(name, args) {
    switch (name) {
    case "sqrt": return Math.sqrt(args[0]);
    case "cbrt": return Math.cbrt(args[0]);
    case "abs": return Math.abs(args[0]);
    case "round": return Math.round(args[0]);
    case "floor": return Math.floor(args[0]);
    case "ceil": return Math.ceil(args[0]);
    case "ln": return Math.log(args[0]);
    case "log": return Math.log10 ? Math.log10(args[0]) : Math.log(args[0]) / Math.LN10;
    case "sin": return Math.sin(args[0]);
    case "cos": return Math.cos(args[0]);
    case "tan": return Math.tan(args[0]);
    case "asin": return Math.asin(args[0]);
    case "acos": return Math.acos(args[0]);
    case "atan": return Math.atan(args[0]);
    case "exp": return Math.exp(args[0]);
    case "min": return Math.min.apply(Math, args);
    case "max": return Math.max.apply(Math, args);
    default: throw new Error("unknown function");
    }
}

function formatNumber(value) {
    var n = Number(value);
    if (!isFinite(n)) return "";
    n = Number(n.toPrecision(12));
    if (n === 0) return "0";
    if (Math.abs(n) >= 1e12 || Math.abs(n) < 1e-9) return n.toExponential(6).replace(/\.?0+e/, "e");
    var text = String(n);
    // Plain decimal string; avoid binary float artifacts already trimmed by
    // toPrecision above. Very small values fall through to scientific form.
    if (/e/i.test(text)) return String(Number(n.toPrecision(10)));
    return text;
}

function isExpressionTooLong(raw) {
    return String(raw || "").length > 240;
}
