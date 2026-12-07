# 输入法与按键映射兼容性

本文区分当前配置、代码实现和本轮桌面实测。只有带有可复现运行证据的组合标为“已验证”；仅因规则写在 INI 中，不代表目标应用兼容。

## 当前配置与切换路径

`config/ime.ini` 当前启用：

| 项目 | 当前值 |
| --- | --- |
| 输入法档 | `doubaoInput` |
| 默认切换方式 | `lShift` |
| 状态读取超时 | 500 ms |
| 自动切换 | 开启；轮询间隔 100 ms，焦点等待 80 ms |
| 默认英文进程 | `WindowsTerminal.exe`、`Zed.exe`、`zen.exe`、`Obsidian.exe` |
| 默认中文进程 | `Weixin.exe`、`WXWork.exe`、`Codex.exe`、`zditor.exe`、`claude.exe`、`ChatGPT.exe` |
| Esc | 仅 `WindowsTerminal.exe`、`Code.exe`、`Obsidian.exe`；先尝试切到 EN，再发送 `{Esc}` |
| RAlt | `RAlt Up` 全局 TOGGLE，`passThrough=false`，使用默认左 Shift 方式 |

IME 状态访问先取活动顶层窗口的输入焦点子窗口，再通过 IMM 查询。`dll` 会设置 IME 打开状态和转换码；`lShift`、`rShift`、`ctrlSpace` 则在状态不同于目标时模拟对应按键。`doubaoInput` 档通过转换码奇偶判断中英文；请求 `dll` 时会改走左 Shift。

本轮配置的输入法档是 `doubaoInput`，但没有单独从 Windows 输入法列表确认实际提供候选的产品名称。下表把输入法写作“当前活动输入法（Doubao 配置档）”，不把配置档名当成运行时身份的证明。

热键 `processNames` 读取前台顶层窗口进程名，大小写不敏感、精确匹配；空列表表示全局。现在有进程范围的输入法热键通过 AHK 上下文条件注册，范围外由系统正常传递原键。热键回调仍会复核进程名，处理焦点在按键与回调之间变化的情况。

IME 操作针对焦点子窗口，但规则范围仍是整个顶层进程：没有窗口标题或控件级输入法规则。自动默认状态轮询只在前台进程名变化时执行；同一进程内切窗口或控件不会触发新规则。自动规则当前只有 EN、CN 两组，重复进程名同时出现在两组时 EN 优先。若 IMM 读取不可用，自动切换会跳过；由于进程名已记为最近状态，需离开该进程再进入才会再次检查。

### Esc 与失败回退

之前的 Esc 规则为 `passThrough=true`：Notepad 中有中文预编辑时，原始 Esc 先到输入法，之后继续输入仍进入中文候选。现配置改为 `passThrough=false`、`sendAfterSwitch={Esc}`，让切换先发生，再把 Esc 发给应用/输入法。按键、进程列表和目标状态未变。

对于 `passThrough=false` 且没有 `sendAfterSwitch` 的规则，如果状态不可读或切换失败，程序会回放原热键。若切换尝试已经模拟的 Shift 或 Ctrl+Space 正是原热键，则不再重复回放，以免二次切换抵消第一次结果。配置了 `sendAfterSwitch` 时仍按该字段发送；它会在切换成功或失败后都发送，因此应写成需要保留的原动作或有意替代动作。

## `keymap.ini` 格式与限制

`keyMapManager` 加载 section 名称以 `keyMap.` 开头的规则。每条规则需要非空 `hotkey` 和 `sendKeys`；`enabled` 省略时默认为 `true`，设为 `false` 才跳过。没有全局启用开关。当前 `config/keymap.ini` 的规则都被分号注释，没有启用映射。

`hotkey` 使用 AHK 热键语法，`sendKeys` 使用 AHK `SendInput` 语法。映射命中后原触发键会被替代。当前没有 `processNames`、窗口标题、控件范围或原键透传选项，因此启用规则会影响所有应用。`Esc & 1` 这类自定义组合还会把 Esc 变成前缀键；单独 Esc 的原作用可能被占用。

以下实用示例已在 Windows 11 Notepad 文本框中运行验证：光标位于 `ABCDEFG` 末尾，按 `Ctrl+Alt+H` 后输入 `x`，文本成为 `ABCDEFxG`。

```ini
[keyMap.controlAltLeft]
enabled=true
hotkey=^!h
sendKeys={Left}
```

这是全局映射示例。用户若不希望 `Ctrl+Alt+H` 在所有程序都变成左移键，不应启用它。

## 运行兼容矩阵

验证环境：Windows 11、AutoHotkey v2.0.22。输入法操作使用当前 `doubaoInput` 配置档和实际可见候选栏；提供候选的产品名称未独立确认。方法验证使用临时 F 键触发器，避免更改项目默认快捷键；Notepad 使用临时测试文件。

| 目标 / 触发方式 | 实测结果 | 状态 |
| --- | --- | --- |
| `notepad.exe` 标准编辑框；左 Shift，EN → CN | F9 后输入 `nihao` 出现中文候选 | 已验证 |
| `notepad.exe` 标准编辑框；右 Shift，CN → EN | F10 后输入字母为英文原文 | 已验证 |
| `notepad.exe` 标准编辑框；`dll`，Doubao 配置档 | CN → EN 后状态切换成功；代码路径自动改用左 Shift | 已验证 |
| `notepad.exe` 标准编辑框；Ctrl+Space，EN → CN | F11 后输入 `nihao` 仍为英文原文，未进入候选 | 本机该组合失败；不能据此推断其他输入法或应用 |
| `notepad.exe` 标准编辑框；旧 Esc 透传顺序 | 中文预编辑中 Esc 后再按 `x`，`x` 仍进入中文候选 | 已复现失败，现已改顺序 |
| `notepad.exe` 标准编辑框；Esc 先切换再补发 | 中文预编辑中 Esc 后再按 `x`，`x` 作为英文原文输入 | 已验证 |
| `notepad.exe`；`^!h` → `{Left}` | 输入 `x` 插在末尾前一位，结果 `ABCDEFxG` | 已验证 |
| `AutoHotkey64.exe` 隔离编辑框；配置进程不匹配 | 作用域外 Ctrl+A 仍由编辑框选中全文 | 已验证 |
| `AutoHotkey64.exe` 隔离编辑框；故障注入强制 `canManageInputState=false` | 较早版本中 Ctrl+A 回放后，输入 `z` 替换全文；此后增加同键防重复保护，最终版本尚未重跑回放用例 | 待最终回放复验；旧结果不是当前版本通过证据 |
| 临时 keymap F13 → `{Text}KEYMAP_OK` | 编辑框出现 `KEYMAP_OK` | 已验证格式与加载路径；规则未加入默认配置 |
| `RAlt Up` 全局切换、默认自动切换进程 | 本轮未触发真实用户全局热键或在这些目标进程切换输入法 | 待验证 |

当前 `ime.ini` 中的以下目标均未做应用级运行验证，保持待验证：`WindowsTerminal.exe`、`Code.exe`、`Obsidian.exe`、`Zed.exe`、`zen.exe`、`Weixin.exe`、`WXWork.exe`、`Codex.exe`、`zditor.exe`、`claude.exe`、`ChatGPT.exe`。Notepad 结果只证明本轮该输入法状态和 Notepad 编辑框组合，不代表这些应用已兼容。

## 窗口标题 / 控件细分：必要性与成本

现有证据没有证明需要立即按标题或控件分组；当前已确认的问题可由进程作用域和失败回退解决。细分能力只有在同一应用进程中的不同窗口或输入框确实需要不同默认状态/映射时才有价值，例如同一浏览器里的网页编辑器与地址栏。

| 范围 | 预计实现成本 | 限制 |
| --- | --- | --- |
| `processNames` | 低；IME 已有上下文匹配，可复用到 keymap | 覆盖进程的所有窗口和控件 |
| 窗口标题 + 现有 `matchMode` | 中；热键条件需同时核对进程和标题；自动默认轮询还要追踪同进程的窗口切换 | 标题可能动态变化、重复或本地化；标题匹配不能分辨同窗内的控件 |
| 焦点控件类名 | 中到高；需从焦点子窗口读取并匹配类名，定义类名缺失时回退语义 | WebView/Electron 内多个输入框常共享宿主控件类，类名不等于文本框语义；可能无法区分地址栏、搜索框与编辑区 |

若用户出现常用的“同一应用不同窗口需要不同输入法状态”需求，建议新增可选 `winTitle` + `matchMode`，并保持未配置时沿用进程规则。若出现“同窗口不同输入框要不同状态/映射”需求，再评估 `controlClass` 或 UI Automation 角色/名称匹配；后者成本更高，且需要逐应用验证。

keymap 的具体需求建议按以下顺序：先加可选 `processNames`（未配置仍全局），并保证范围外按键原样通过；有明确案例后再加 `winTitle` / `matchMode`；控件级过滤单独立项。增加这些字段前还需确定重叠规则的优先级，以及范围不匹配或无法读取窗口信息时必须透传原键。
