# Lazy Launcher for Omarchy

A search-first command palette / application launcher for Omarchy Shell: apps, quick commands, open windows, a calculator, web fallback and a detailed settings panel — all in one `Super + Space` overlay.

Omarchy 的搜索优先启动器（命令面板）：应用、快捷命令、窗口切换、计算器、网页回退和完整的设置面板，通过 `Super + Space` 唤起。

![Lazy Launcher preview](preview.png)

## 功能

- **搜索优先**：打开即输入，一个列表混合应用、快捷命令、打开的窗口、计算结果和网页回退。
- **应用**：读取 Omarchy 的应用库（含隐藏规则、图标和终端应用启动方式）；搜索为空时在快捷命令下方列出全部已安装应用，可滚动或用方向键浏览；经常使用的应用会靠前。
- **快捷命令**：启动器设置、Omarchy 菜单、剪贴板历史、更换主题/壁纸、电源菜单、系统设置、截图、表情选择器、快捷键、手册、锁屏。
- **原生 Omarchy 菜单命令**：动态读取 `omarchy-menu.jsonc`（含用户扩展和当前语言目录），把原生菜单里的 **安装（Install）**、**移除/卸载（Remove）**、**插件（Plugins）**、**更新（Update）**、**学习（Learn）**、**系统（System）** 拆成可搜索条目，支持 `install chrome`、`uninstall chrome`、`plugs`、`update shell`、`system` 等中英文查询。`when` / `checked` / `disabled` 条件通过一次批量 shell 检查求值：已安装的安装项显示 `✓` 且不可重复执行；卸载、系统电源和重置配置等危险操作需要再按一次回车确认；内核、快照等原生动态列表会转到 Omarchy 菜单打开。
- **打开的窗口**：搜索所有工作区里的窗口，回车直接切换并聚焦（`hyprctl clients`）。
- **计算器**：输入 `2+3*4`、`sqrt(144)+5`、`15% * 200`、`2^10` 等即时求值，回车复制结果到剪贴板。支持 `+ - * / ^ %`、括号、`pi`/`e`，以及 `sqrt cbrt abs round floor ceil ln log sin cos tan asin acos atan exp min max`。
- **网页回退**：没有本地结果（或关闭“仅在无本地结果时”）时，提供网页搜索；输入 `example.com` 这类地址时直接提供“在浏览器中打开”。搜索引擎可选 Google、DuckDuckGo、Brave。
- **详情面板**：显示所选结果的图标、类型、来源、说明和主要操作，可关闭。
- **使用记录**：在 `~/.local/state/omarchy/lazy-launcher/usage.json` 记录常用应用/命令，用于空搜索时的建议和搜索排序；可一键清除。
- **主题与语言**：颜色来自主题 `shell.toml` 的 `[launcher]` 段（跟随主题切换）；无粗体排版；文案提供 `en` 与 `zh-CN`，随 Omarchy 语言切换。
- **运行环境**：在 Omarchy `4.0.0.alpha`（Quickshell `0.3.2`）上测试。不引入额外软件包、服务或守护进程。

## 安装

要求：带 Quickshell 插件系统的 Omarchy（插件类型 `menu`，`keepLoaded`）。

```bash
omarchy plugin add https://github.com/lazyfury/omarchy-lazy-launcher.git --enable
```

或者手动安装：

```bash
git clone https://github.com/lazyfury/omarchy-lazy-launcher.git \
  ~/.config/omarchy/plugins/lazyfury.launcher
omarchy-shell shell rescanPlugins
omarchy plugin enable lazyfury.launcher
```

### 绑定 `Super + Space`

在 `~/.config/hypr/bindings.lua` 中添加：

```lua
-- 用 Lazy Launcher 替换默认的 Omarchy 菜单
o.rebind("SUPER + SPACE", "Lazy Launcher", "omarchy-shell lazyfury.launcher toggle")
```

然后执行：

```bash
hyprctl reload && hyprctl configerrors
```

原来的 Omarchy 菜单仍可通过启动器里的「Omarchy 菜单」命令（搜索 `menu`）打开。

## 快捷键

| 按键 | 作用 |
| --- | --- |
| 任意字符 | 搜索或计算 |
| `↑` `↓` / `PageUp` `PageDown` / `Home` `End` | 选择结果 |
| `Enter` | 运行所选结果；计算器会复制结果并显示 OSD |
| `Esc` | 有搜索词时先清空；再按一次关闭；设置页中返回搜索 |
| `Ctrl + ,` | 打开/切换设置面板 |
| 设置页：`Tab` / `Shift+Tab` | 切换「通用 / 外观 / 搜索 / 行为」页面 |
| 设置页：`↑` `↓` | 移动控件焦点 |
| 设置页：`←` `→` | 调整选项、开关或滑块 |
| 设置页：`Space` / `Enter` | 切换开关、切换选项、执行按钮 |

鼠标同样可用：悬停选中、单击打开；设置面板里可点击选项、开关、按钮，也可拖动滑块。

## 设置面板

按 `Ctrl + ,`、点击搜索框右侧齿轮，或搜索并运行「启动器设置」。所有更改立即生效并自动写入 `~/.config/omarchy/shell.json` 的 `lazyfury.launcher` 条目。

| 页面 | 选项 |
| --- | --- |
| 通用 | 打开位置（顶部/居中）、窗口宽度（紧凑/舒适/宽屏）、详情面板、底部快捷键 |
| 外观 | 行密度、显示图标、显示副标题、卡片不透明度（70–100%）、背景压暗（0–85%） |
| 搜索 | 应用程序、打开的窗口、快捷命令、Omarchy 菜单命令（Install / Remove / Plugins / Update / Learn / System）、计算器、网页回退、仅在无本地结果时、最大结果数（4–12）、搜索引擎 |
| 行为 | 从使用中学习、清除使用记录、重置全部设置（二次确认） |

## IPC

```bash
omarchy-shell lazyfury.launcher open                 # 打开启动器
omarchy-shell lazyfury.launcher close                # 关闭
omarchy-shell lazyfury.launcher toggle               # 切换（供 Super+Space 绑定使用）
omarchy-shell lazyfury.launcher settings general     # 打开设置：general | appearance | search | behaviour，或 ""
omarchy-shell lazyfury.launcher query "2+2"          # 打开并填入查询
omarchy-shell lazyfury.launcher setting maxResults 10
omarchy-shell lazyfury.launcher setting showPreview false
omarchy-shell lazyfury.launcher ping                 # 返回 ok
```

`setting` 只接受 `LauncherSchema.js` 中列出的键和合法值，并返回 `ok` 或错误说明。

## 文件

| 文件 | 作用 |
| --- | --- |
| `manifest.json` | 插件清单（id `lazyfury.launcher`，kind `menu`，`keepLoaded`） |
| `Launcher.qml` | 主启动器、搜索逻辑、Overlay、快捷键与 IPC |
| `LauncherSettings.qml` | 设置面板（键盘 + 鼠标交互） |
| `LauncherSettingsStore.qml` | 读取并确认 `shell.json` 中的插件设置 |
| `LauncherSchema.js` | 设置默认值、校验与枚举/步进工具 |
| `LauncherModel.js` | 内置命令、模糊匹配、分组排序、计算器、URL 与搜索引擎 |
| `NativeMenu.js` | 解析原生 `omarchy-menu.jsonc` 与语言目录，扁平化六大分区并生成/解析批量条件检查脚本 |
| `LauncherKeyHint.qml` / `LauncherIcon.qml` | 底部按键提示、结果图标块 |
| `i18n/en.json`, `i18n/zh-CN.json` | 界面文案 |
| `tests/test-model.js` | 纯逻辑测试：`node tests/test-model.js` |

## 测试

```bash
node tests/test-model.js
omarchy plugin validate .
```

## 卸载与恢复

```bash
omarchy plugin remove lazyfury.launcher --yes
```

- 插件设置：在设置面板「行为 → 重置全部设置」，或从 `~/.config/omarchy/shell.json` 删除 `lazyfury.launcher` 条目。
- 使用记录：删除 `~/.local/state/omarchy/lazy-launcher/usage.json`。
- 快捷键：从 `~/.config/hypr/bindings.lua` 删除对应的 `o.rebind("SUPER + SPACE", ...)` 行并执行 `hyprctl reload`。

## License

[MIT](LICENSE)
