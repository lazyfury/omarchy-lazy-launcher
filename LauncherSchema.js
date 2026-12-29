.pragma library

// Every launcher setting, its default and its accepted values. Reading,
// writing, IPC validation and the settings pages all derive from this table.
// A spec with `options` is an enum, one with `min`/`max` an integer, and one
// with only `fallback` a boolean.
var specs = {
    position: {
        fallback: "top",
        options: ["top", "center"]
    },
    width: {
        fallback: "cozy",
        options: ["compact", "cozy", "wide"]
    },
    density: {
        fallback: "comfortable",
        options: ["comfortable", "compact"]
    },
    showPreview: { fallback: true },
    showFooter: { fallback: true },
    showIcons: { fallback: true },
    showSubtitles: { fallback: true },
    cardOpacity: { fallback: 96, min: 70, max: 100, step: 1 },
    scrimOpacity: { fallback: 42, min: 0, max: 85, step: 1 },
    includeApps: { fallback: true },
    includeCommands: { fallback: true },
    includeNativeMenu: { fallback: true },
    includeWindows: { fallback: true },
    includeCalculator: { fallback: true },
    includeWeb: { fallback: true },
    webOnlyWhenNoResults: { fallback: true },
    maxResults: { fallback: 8, min: 4, max: 12, step: 1 },
    webEngine: {
        fallback: "google",
        options: ["google", "duckduckgo", "brave"]
    },
    rememberUsage: { fallback: true }
};

function spec(name) {
    var found = specs[String(name || "")];
    if (!found) return null;
    return found;
}

function has(name) {
    return !!spec(name);
}

function isEnum(name) {
    var s = spec(name);
    return !!(s && Array.isArray(s.options));
}

function isInteger(name) {
    var s = spec(name);
    return !!(s && s.min !== undefined && s.max !== undefined);
}

function isBoolean(name) {
    var s = spec(name);
    return !!s && !isEnum(name) && !isInteger(name);
}

function kind(name) {
    if (isEnum(name)) return "enum";
    if (isInteger(name)) return "integer";
    return "boolean";
}

function options(name) {
    var s = spec(name);
    return s && Array.isArray(s.options) ? s.options : [];
}

function clamp(name, numeric) {
    var s = spec(name);
    var n = Number(numeric);
    if (!isFinite(n)) return s.fallback;
    var step = Number(s.step) > 0 ? Number(s.step) : 1;
    var stepped = Math.round(n / step) * step;
    var low = Math.min(s.min, s.max);
    var high = Math.max(s.min, s.max);
    return Math.max(low, Math.min(high, Math.round(stepped)));
}

// The value the launcher actually uses: anything missing or invalid reads as
// the fallback.
function read(entry, name) {
    var s = spec(name);
    if (!s) return undefined;
    var raw = entry ? entry[name] : undefined;
    if (isEnum(name)) {
        var text = String(raw);
        var values = s.options;
        for (var i = 0; i < values.length; i++)
            if (values[i] === text) return text;
        return s.fallback;
    }
    if (isInteger(name)) {
        var numeric = raw === null || raw === undefined || raw === "" ? NaN : Number(raw);
        return isFinite(numeric) ? clamp(name, numeric) : s.fallback;
    }
    return s.fallback ? raw !== false : raw === true;
}

function normalize(name, value) {
    var s = spec(name);
    if (!s) return undefined;
    if (isEnum(name)) {
        var text = String(value);
        return s.options.indexOf(text) !== -1 ? text : undefined;
    }
    if (isInteger(name)) {
        var numeric = Number(value);
        return isFinite(numeric) ? clamp(name, numeric) : undefined;
    }
    if (typeof value === "boolean") return value;
    var textValue = String(value).toLowerCase().replace(/^\s+|\s+$/g, "");
    if (textValue === "true" || textValue === "on" || textValue === "1" || textValue === "yes") return true;
    if (textValue === "false" || textValue === "off" || textValue === "0" || textValue === "no") return false;
    return undefined;
}

function nextEnum(name, current, direction) {
    var values = options(name);
    if (!values.length) return current;
    var index = values.indexOf(String(current));
    if (index === -1) index = 0;
    var count = values.length;
    var next = ((index + (direction < 0 ? -1 : 1)) % count + count) % count;
    return values[next];
}

function stepInteger(name, current, direction) {
    var s = spec(name);
    if (!s || s.min === undefined) return current;
    var step = Number(s.step) > 0 ? Number(s.step) : 1;
    var base = Number(current);
    if (!isFinite(base)) base = s.fallback;
    return clamp(name, base + (direction < 0 ? -step : step));
}

function entryName(entry) {
    return entry && typeof entry === "object" ? String(entry.id || "") : "";
}
