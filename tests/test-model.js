#!/usr/bin/env node
// Unit checks for the pure launcher logic: calculator parser, matching,
// grouping, URL detection, settings validation and translation catalogs.
// QML-only files are not exercised here; the live launcher covers those.
'use strict';

const fs = require('fs');
const path = require('path');
const assert = require('assert');

const root = path.resolve(__dirname, '..');

function loadLibrary(file, names) {
    const source = fs.readFileSync(path.join(root, file), 'utf8').replace(/^\.pragma library\s*/, '');
    return new Function(source + '\nreturn {' + names.join(',') + '};')();
}

const Model = loadLibrary('LauncherModel.js', [
    'COMMANDS', 'COMMANDS_BY_ID', 'FEATURED_IDS', 'ENGINES',
    'calcResult', 'scoreMatch', 'usageBoost', 'groupCandidates',
    'looksLikeUrl', 'urlForQuery', 'webSearchUrl', 'engineName'
]);
const Schema = loadLibrary('LauncherSchema.js', [
    'specs', 'spec', 'has', 'kind', 'options', 'read', 'normalize',
    'nextEnum', 'stepInteger', 'isEnum', 'isInteger', 'isBoolean'
]);
const Native = loadLibrary('NativeMenu.js', [
    'scan', 'guardScript', 'parseGuardOutput', 'parseItems', 'stripJsonc',
    'shellQuote', 'nativeMenuRouteAction', 'SECTIONS'
]);

let checks = 0;
function check(name, fn) {
    checks++;
    try {
        fn();
    } catch (error) {
        console.error('FAIL ' + name + '\n  ' + error.message);
        process.exitCode = 1;
    }
}

// ---------------------------------------------------------------- calculator
const calcCases = [
    ['2+2', '4'], ['2+3*4', '14'], ['(2+3)*4', '20'], ['2^10', '1024'],
    ['2^-2', '0.25'], ['-2^2', '-4'], ['2^3^2', '512'],
    ['sqrt(144)', '12'], ['sqrt(144) + 5', '17'], ['ln(e)', '1'],
    ['0.1+0.2', '0.3'], ['15% * 200', '30'], ['50%+10', '10.5'],
    ['17 % 5', '2'], ['50%', '0.5'], ['200*15%', '30'], ['10/4', '2.5'],
    ['2×3', '6'], ['10÷4', '2.5'], ['min(3, 7, 2)', '2'], ['max(1,9)', '9'],
    ['round(2.6)', '3'], ['pi', String(Number(Math.PI.toPrecision(12)))],
    ['1/0', null], ['2+', null], ['abc', null], ['42', null], ['-5', null],
    ['sqrt(-1)', null], ['sqrt()', null], ['sqrt(1,2)', null],
    ['unknown(2)', null], ['', null], ['.', null], ['2 3', null],
    ['2(3)', null], ['(((1)))', '1']
];
for (const [expression, expected] of calcCases) {
    check('calc ' + JSON.stringify(expression), function() {
        const result = Model.calcResult(expression);
        assert.strictEqual(result ? result.text : null, expected);
    });
}
check('calc rejects oversized input', function() {
    assert.strictEqual(Model.calcResult('1+' + '1+'.repeat(200) + '1'), null);
});

// ---------------------------------------------------------------- matching
const matchCases = [
    ['Settings', 'Settings', 'settings', true],
    ['Launcher Settings', 'Launcher Settings preferences', 'settings', true],
    ['Launcher Settings', 'Launcher Settings preferences', 'launcher settings', true],
    ['Visual Studio Code', 'Visual Studio Code editor', 'vsc', true],
    ['Firefox', 'Firefox web browser', 'zzz', false],
    ['文件', '文件 文件管理器', '文件', true],
    ['Terminal', 'Terminal command line', 'term', true],
    ['Terminal', 'Terminal command line', 'trmnl', true],
    ['Terminal', 'Terminal command line', 'xyz', false]
];
for (const [title, haystack, query, matches] of matchCases) {
    check('score ' + title + ' / ' + query, function() {
        assert.strictEqual(Model.scoreMatch(title, haystack, query) >= 0, matches);
    });
}
check('exact title outranks body match', function() {
    assert.ok(Model.scoreMatch('Settings', 'Settings', 'settings')
        > Model.scoreMatch('Settings Help', 'Settings Help preferences', 'settings'));
});
check('prefix outranks acronym-ish body match', function() {
    assert.ok(Model.scoreMatch('Firefox', 'Firefox', 'fire')
        > Model.scoreMatch('Profile Editor', 'Profile Editor fire', 'fire'));
});
check('latin search terms only match at word starts', function() {
    assert.strictEqual(Model.scoreMatch('Remove', 'Remove uninstall Chrome', 'install'), -1);
    assert.ok(Model.scoreMatch('Install Chrome', 'Install Browser Chrome', 'install') >= 0);
    assert.ok(Model.scoreMatch('Terminal', 'Terminal emulator', 'term') >= 0);
    assert.ok(Model.scoreMatch('Lock', 'Lock the screen', 'lock') >= 0);
});
check('usage boost is bounded', function() {
    const empty = Model.usageBoost({}, 'app:x', 0);
    assert.strictEqual(empty, 0);
    const low = Model.usageBoost({ 'app:x': { count: 1, last: 0 } }, 'app:x', 0);
    const high = Model.usageBoost({ 'app:x': { count: 999, last: Date.now() } }, 'app:x', Date.now());
    assert.ok(low > 0 && high > low && high <= 150);
});

// ---------------------------------------------------------------- grouping
check('groupCandidates caps and orders by strongest result', function() {
    const candidates = [
        { kind: 'app', title: 'A', score: 1000, order: 0 },
        { kind: 'command', title: 'B', score: 1300, order: 1 },
        { kind: 'app', title: 'C', score: 900, order: 2 },
        { kind: 'window', title: 'D', score: 800, order: 3 }
    ];
    const groups = Model.groupCandidates(candidates, 3);
    assert.strictEqual(groups.length, 2);
    assert.strictEqual(groups[0].kind, 'command');
    assert.strictEqual(groups[1].kind, 'app');
    assert.strictEqual(groups[1].items.length, 2);
});
check('groupCandidates keeps ties deterministic', function() {
    const groups = Model.groupCandidates([
        { kind: 'window', title: 'W', score: 500, order: 0 },
        { kind: 'command', title: 'C', score: 500, order: 1 }
    ], 8);
    assert.deepStrictEqual(groups.map(function(g) { return g.kind; }), ['window', 'command']);
});
check('groupCandidates separates named subgroups and keeps their titles', function() {
    const groups = Model.groupCandidates([
        { kind: 'native', group: 'native:install', groupTitle: '安装', title: 'Chrome', score: 900, order: 0 },
        { kind: 'native', group: 'native:remove', groupTitle: '移除', title: 'Chrome', score: 900, order: 1 },
        { kind: 'app', title: 'Chrome', score: 1100, order: 0 }
    ], 8);
    assert.deepStrictEqual(groups.map(function(g) { return g.key; }), ['app', 'native:install', 'native:remove']);
    assert.strictEqual(groups[1].title, '安装');
    assert.strictEqual(groups[2].title, '移除');
    assert.deepStrictEqual(groups.map(function(g) { return g.kind; }), ['app', 'native', 'native']);
});

// ---------------------------------------------------------------- URLs
const urlCases = [
    ['example.com', true], ['https://example.com/a?b=1', true],
    ['http://localhost:8080/x', true], ['localhost:3000', true],
    ['192.168.1.1', true], ['foo.localhost', true],
    ['hello world', false], ['foo', false], ['2+2', false],
    ['README', false], ['file.tar.gz', true]
];
for (const [query, expected] of urlCases) {
    check('looksLikeUrl ' + JSON.stringify(query), function() {
        assert.strictEqual(Model.looksLikeUrl(query), expected);
    });
}
check('urlForQuery adds scheme only when missing', function() {
    assert.strictEqual(Model.urlForQuery('example.com'), 'https://example.com');
    assert.strictEqual(Model.urlForQuery('https://example.com'), 'https://example.com');
});
check('webSearchUrl encodes query', function() {
    assert.strictEqual(Model.webSearchUrl('google', 'a b&c'), 'https://www.google.com/search?q=a%20b%26c');
    assert.strictEqual(Model.engineName('duckduckgo'), 'DuckDuckGo');
    assert.strictEqual(Model.engineName('unknown'), 'Google');
});

// ---------------------------------------------------------------- commands
check('commands have unique ids, valid actions and featured ids exist', function() {
    const ids = new Set();
    for (const command of Model.COMMANDS) {
        assert.ok(!ids.has(command.id), 'duplicate command id ' + command.id);
        ids.add(command.id);
        assert.ok(command.icon && command.titleKey && command.subtitleKey);
        const action = command.action;
        assert.ok(action && (action.type === 'settings' || (action.type === 'argv' && Array.isArray(action.argv) && action.argv.length > 0)));
        assert.ok(Model.COMMANDS_BY_ID[command.id] === command);
    }
    for (const id of Model.FEATURED_IDS) assert.ok(Model.COMMANDS_BY_ID[id], 'missing featured ' + id);
});

// ---------------------------------------------------------------- settings schema
check('schema defaults and kinds', function() {
    assert.strictEqual(Schema.read(null, 'position'), 'top');
    assert.strictEqual(Schema.read({ position: 'center' }, 'position'), 'center');
    assert.strictEqual(Schema.read({ position: 'bogus' }, 'position'), 'top');
    assert.strictEqual(Schema.read({}, 'showPreview'), true);
    assert.strictEqual(Schema.read({ showPreview: false }, 'showPreview'), false);
    assert.strictEqual(Schema.read({ showPreview: 'false' }, 'showPreview'), true);
    assert.strictEqual(Schema.read({ maxResults: 99 }, 'maxResults'), 12);
    assert.strictEqual(Schema.read({ maxResults: 1 }, 'maxResults'), 4);
    assert.strictEqual(Schema.read({ maxResults: 'x' }, 'maxResults'), 8);
    assert.strictEqual(Schema.kind('position'), 'enum');
    assert.strictEqual(Schema.kind('maxResults'), 'integer');
    assert.strictEqual(Schema.kind('showPreview'), 'boolean');
});
check('schema normalize validates IPC values', function() {
    assert.strictEqual(Schema.normalize('showPreview', 'off'), false);
    assert.strictEqual(Schema.normalize('showPreview', 'on'), true);
    assert.strictEqual(Schema.normalize('showPreview', 'maybe'), undefined);
    assert.strictEqual(Schema.normalize('position', 'center'), 'center');
    assert.strictEqual(Schema.normalize('position', 'left'), undefined);
    assert.strictEqual(Schema.normalize('maxResults', '7'), 7);
    assert.strictEqual(Schema.normalize('maxResults', 'abc'), undefined);
    assert.strictEqual(Schema.normalize('unknown', 'x'), undefined);
});
check('enum cycling and integer stepping', function() {
    assert.strictEqual(Schema.nextEnum('position', 'top', 1), 'center');
    assert.strictEqual(Schema.nextEnum('position', 'center', 1), 'top');
    assert.strictEqual(Schema.nextEnum('width', 'compact', -1), 'wide');
    assert.strictEqual(Schema.stepInteger('maxResults', 12, 1), 12);
    assert.strictEqual(Schema.stepInteger('maxResults', 4, -1), 4);
    assert.strictEqual(Schema.stepInteger('maxResults', 8, 1), 9);
    assert.strictEqual(Schema.stepInteger('cardOpacity', 96, 1), 97);
});

// ---------------------------------------------------------------- native Omarchy menu bridge
const NATIVE_MENU_SAMPLE = `{
    // Install section
    "install": {"label": "Install"},
    "install.browser": {"label": "Browser"},
    "install.browser.chrome": {"icon": "C", "label": "Chrome", "disabled": "is-installed", "action": "echo install-chrome"},
    "install.browser.firefox": {"icon": "F", "label": "Firefox", "when": "supported", "action": "echo install-firefox"},
    "remove": {"label": "Remove", "aliases": ["uninstall"]},
    "remove.package": {"icon": "R", "label": "Package", "action": "echo remove-pkg"},
    "setup.plugin": {"label": "Plugins"},
    "setup.plugin.enable": {"icon": "E", "label": "Enable", "action": "echo enable"},
    "update": {"label": "Update"},
    "update.kernel": {"label": "Kernel", "provider": "kernels"},
    "update.channel": {"label": "Channel"},
    "update.channel.stable": {"label": "Stable", "checked": "is-stable", "action": "echo stable"},
    "learn": {"label": "Learn"},
    "learn.manual": {"label": "Manual", "action": "echo manual"},
    "system": {"label": "System"},
    "system.reboot": {"label": "Reboot", "action": "echo reboot"},
    "system.lock": {"label": "Lock", "action": "echo lock"},
    "appearance": {"label": "Appearance"},
    "appearance.theme": {"label": "Theme", "action": "echo theme"},
}`;
const NATIVE_CATALOG_SAMPLE = JSON.stringify({
    install: { label: '安装' },
    'install.browser': { label: '浏览器' },
    remove: { label: '移除' },
    update: { label: '更新' },
    'update.channel.stable': { label: '稳定版' },
    'setup.plugin': { label: '插件' },
    system: { label: '系统' },
    learn: { label: '学习' }
});

check('stripJsonc keeps comment markers inside strings and drops trailing commas', function() {
    const parsed = JSON.parse(Native.stripJsonc(NATIVE_MENU_SAMPLE));
    assert.strictEqual(parsed['install.browser.chrome'].label, 'Chrome');
    const tricky = JSON.parse(Native.stripJsonc('{ // hi\n "url": "https://example.com/a//b", /* x */ "t": "/* not a comment */", }'));
    assert.strictEqual(tricky.url, 'https://example.com/a//b');
    assert.strictEqual(tricky.t, '/* not a comment */');
});
check('parseItems infers parents and action kinds', function() {
    const items = Native.parseItems(NATIVE_MENU_SAMPLE);
    const byId = Object.fromEntries(items.map(function(item) { return [item.id, item]; }));
    assert.strictEqual(byId['install.browser.chrome'].parent, 'install.browser');
    assert.strictEqual(byId['install.browser.chrome'].kind, 'action');
    assert.strictEqual(byId['install.browser'].kind, 'menu');
    assert.strictEqual(byId['remove'].aliases[0], 'uninstall');
    assert.strictEqual(Native.parseItems('{ broken'), null);
});
check('scan keeps only the selected native sections', function() {
    const scan = Native.scan(NATIVE_MENU_SAMPLE, '', NATIVE_CATALOG_SAMPLE, {});
    assert.ok(scan);
    assert.ok(!scan.commands.some(function(item) { return item.nativeId.indexOf('appearance') === 0; }));
    const ids = scan.commands.map(function(item) { return item.nativeId; });
    for (const id of ['install.browser.chrome', 'install.browser.firefox', 'remove.package', 'setup.plugin.enable', 'update.kernel', 'update.channel.stable', 'learn.manual', 'system.reboot', 'system.lock']) {
        assert.ok(ids.includes(id), 'missing ' + id);
    }
});
check('scan applies when, disabled and checked guards', function() {
    const guards = {
        'install.browser.chrome': { disabled: true },
        'install.browser.firefox': { when: false },
        'update.channel.stable': { checked: true }
    };
    const scan = Native.scan(NATIVE_MENU_SAMPLE, '', NATIVE_CATALOG_SAMPLE, guards);
    const byId = Object.fromEntries(scan.commands.map(function(item) { return [item.nativeId, item]; }));
    const installed = byId['install.browser.chrome'];
    assert.ok(installed, 'disabled install row should stay listed');
    assert.strictEqual(installed.title, 'Chrome ✓');
    assert.strictEqual(installed.nativeInstalled, true);
    assert.strictEqual(installed.actionLabelKey, 'native.installed');
    assert.strictEqual(installed.confirm, false);
    assert.strictEqual(byId['install.browser.firefox'], undefined, 'when=false row should be hidden');
    assert.strictEqual(byId['update.channel.stable'].title, '稳定版 ✓');
    assert.strictEqual(byId['remove.package'].confirm, true);
    assert.strictEqual(byId['system.reboot'].confirm, true);
    assert.strictEqual(byId['system.lock'].confirm, false);
    assert.strictEqual(byId['setup.plugin.enable'].confirm, false);
});
check('scan builds localized breadcrumbs and search text', function() {
    const scan = Native.scan(NATIVE_MENU_SAMPLE, '', NATIVE_CATALOG_SAMPLE, {});
    const byId = Object.fromEntries(scan.commands.map(function(item) { return [item.nativeId, item]; }));
    const chrome = byId['install.browser.chrome'];
    assert.strictEqual(chrome.subtitle, '安装 · 浏览器');
    assert.strictEqual(chrome.path, '安装 · 浏览器 · Chrome');
    assert.strictEqual(chrome.group, 'native:install');
    assert.strictEqual(chrome.groupTitle, '安装');
    assert.ok(chrome.searchText.includes('chrome'));
    assert.ok(chrome.matchTitle.startsWith('Install Browser'));
    assert.ok(byId['remove.package'].searchText.includes('uninstall'));
    assert.ok(byId['setup.plugin.enable'].searchText.includes('plugs'));
    assert.strictEqual(byId['setup.plugin.enable'].subtitle, '插件');
});
check('scan turns provider entries into Omarchy menu routes', function() {
    const scan = Native.scan(NATIVE_MENU_SAMPLE, '', NATIVE_CATALOG_SAMPLE, {});
    const kernel = scan.commands.find(function(item) { return item.nativeId === 'update.kernel'; });
    assert.ok(kernel.nativeProvider);
    assert.strictEqual(kernel.actionLabelKey, 'native.openInMenu');
    assert.ok(kernel.rawAction.startsWith('omarchy-shell shell summon omarchy.menu '));
    assert.ok(kernel.rawAction.includes('"menu":"update.kernel"'));
});
check('scan merges user menu extensions over defaults', function() {
    const user = '{"install.browser.chrome": {"label": "Google Chrome", "action": "echo custom-chrome"}}';
    const scan = Native.scan(NATIVE_MENU_SAMPLE, user, NATIVE_CATALOG_SAMPLE, {});
    const chrome = scan.commands.find(function(item) { return item.nativeId === 'install.browser.chrome'; });
    assert.strictEqual(chrome.title, 'Google Chrome');
    assert.strictEqual(chrome.rawAction, 'echo custom-chrome');
    assert.ok(chrome.searchText.includes('chrome'));
});
check('guardScript emits every guard and parseGuardOutput reads tags', function() {
    const guards = [
        { id: 'a.one', tag: 'w', expr: 'true' },
        { id: 'a.one', tag: 'd', expr: 'false' },
        { id: 'b.two', tag: 'c', expr: 'test -d /tmp' }
    ];
    const script = Native.guardScript(guards);
    assert.ok(script.includes('omarchy-pkg-present()'));
    assert.ok(script.includes('a.one:w:1'));
    assert.ok(script.includes('a.one:d:0'));
    assert.ok(script.includes('b.two:c:1'));
    const parsed = Native.parseGuardOutput('a.one:w:1\na.one:d:0\nb.two:c:1\n');
    assert.deepStrictEqual(parsed['a.one'], { when: true, disabled: false });
    assert.deepStrictEqual(parsed['b.two'], { checked: true });
    assert.strictEqual(Native.guardScript([]), '');
});
check('native menu actions are shell-quoted when routed', function() {
    assert.strictEqual(Native.nativeMenuRouteAction("a'b"), "omarchy-shell shell summon omarchy.menu '{\"menu\":\"a'\\''b\"}'");
});

// ---------------------------------------------------------------- settings pages
// Every setting belongs to exactly one settings page in LauncherSettings.qml,
// and every page key is a real setting.
const settingsQml = fs.readFileSync(path.join(root, 'LauncherSettings.qml'), 'utf8');
const pagesMatch = settingsQml.match(/property var pages:\s*\(\{([\s\S]*?)\}\)/);
check('every setting appears on a settings page', function() {
    assert.ok(pagesMatch, 'pages block not found');
    const listed = [];
    for (const match of pagesMatch[1].matchAll(/\[([^\]]*)\]/g)) {
        for (const item of match[1].matchAll(/"([^"]+)"/g)) listed.push(item[1]);
    }
    const buttons = ['resetUsage', 'resetAll'];
    for (const name of listed) {
        if (buttons.includes(name)) continue;
        assert.ok(Schema.has(name), 'page lists unknown setting ' + name);
    }
    for (const name of Object.keys(Schema.specs)) {
        assert.strictEqual(listed.filter(function(x) { return x === name; }).length, 1, name + ' should be listed once');
    }
    for (const button of buttons) {
        assert.ok(listed.includes(button), 'missing button ' + button);
    }
});

// ---------------------------------------------------------------- translations
const en = JSON.parse(fs.readFileSync(path.join(root, 'i18n/en.json'), 'utf8'));
const zh = JSON.parse(fs.readFileSync(path.join(root, 'i18n/zh-CN.json'), 'utf8'));
check('translation catalogs have the same keys', function() {
    assert.deepStrictEqual(Object.keys(en).sort(), Object.keys(zh).sort());
});
check('translation catalogs cover schema labels, descriptions and options', function() {
    for (const name of Object.keys(Schema.specs)) {
        for (const key of ['setting.' + name + '.label', 'setting.' + name + '.desc']) {
            assert.ok(en[key], 'en missing ' + key);
            assert.ok(zh[key], 'zh missing ' + key);
        }
        for (const option of Schema.options(name)) {
            const key = 'option.' + name + '.' + option;
            assert.ok(en[key], 'en missing ' + key);
            assert.ok(zh[key], 'zh missing ' + key);
        }
    }
});
check('translation catalogs cover every command', function() {
    for (const command of Model.COMMANDS) {
        for (const key of [command.titleKey, command.subtitleKey]) {
            assert.ok(en[key], 'en missing ' + key);
            assert.ok(zh[key], 'zh missing ' + key);
        }
    }
});
check('all literal tr() keys exist in both catalogs', function() {
    const sources = ['Launcher.qml', 'LauncherSettings.qml', 'LauncherModel.js', 'NativeMenu.js'].map(function(file) {
        return fs.readFileSync(path.join(root, file), 'utf8');
    }).join('\n');
    const keys = new Set();
    for (const match of sources.matchAll(/\btr\("([a-zA-Z0-9_.]+)"[,)]/g)) keys.add(match[1]);
    for (const match of sources.matchAll(/(?:titleKey|subtitleKey|descKey):\s*"([a-zA-Z0-9_.]+)"/g)) keys.add(match[1]);
    for (const key of keys) {
        assert.ok(en[key], 'en missing tr key ' + key);
        assert.ok(zh[key], 'zh missing tr key ' + key);
    }
});

// The user asked for no bold text anywhere in the launcher: bold CJK glyphs
// crowd together at the theme's small UI sizes. Guard against reintroducing it.
check('translation catalogs cover native menu labels', function() {
    for (const key of ['kind.native', 'native.source', 'native.action', 'native.installed', 'native.openInMenu', 'native.path', 'native.confirmAgain', 'native.providerDesc']) {
        assert.ok(en[key], 'en missing ' + key);
        assert.ok(zh[key], 'zh missing ' + key);
    }
});
check('launcher QML uses no bold text', function() {
    for (const file of ['Launcher.qml', 'LauncherSettings.qml', 'LauncherKeyHint.qml', 'LauncherIcon.qml']) {
        const source = fs.readFileSync(path.join(root, file), 'utf8');
        assert.ok(!/font\.bold\s*:/.test(source), file + ' sets font.bold');
    }
});

if (process.exitCode) {
    console.error('test-model: ' + checks + ' checks, failures above');
} else {
    console.log('test-model: ' + checks + ' checks passed');
}
