# keyon

`keyon` 是一个基于 AutoHotkey v2 的 Windows 快捷键工具。当前已实现应用窗口管理、输入法状态切换、窗口控制和按键映射能力。

当前启用的快捷键以 `config/apps.ini`、`config/ime.ini`、`config/wintools.ini` 和 `config/keymap.ini` 为准。修改配置后重新运行或重载 `keyon.ahk`。

## 环境要求

- Windows 11
- PowerShell
- AutoHotkey v2

脚本默认发现 Scoop 下的 AutoHotkey v2；如果工具安装在其他位置，可通过 `KEYON_AHK_COMPILER` 和 `KEYON_AHK_BASE` 指定编译器与 v2 基础可执行文件。运行 `.ahk` 源码时，请使用本机 AutoHotkey v2 的实际路径：

```ps1
& "$env:USERPROFILE\scoop\apps\autohotkey\current\v2\AutoHotkey64.exe"
```

## 快速开始

1. 打开应用快捷键配置：

```ps1
notepad .\config\apps.ini
```

2. 添加一个应用配置。下面示例用于测试记事本：

```ini
[notepad]
enabled=true
hotkey=#!n
winTitle=ahk_exe notepad.exe
matchMode=contains
target=notepad.exe
args=
workingDir=
processName=notepad.exe
wakeHotkey=
detectHidden=false
waitSeconds=3
runAsAdmin=false
```

3. 运行脚本：

```ps1
& "$env:USERPROFILE\scoop\apps\autohotkey\current\v2\AutoHotkey64.exe" .\keyon.ahk
```

4. 按下示例快捷键 `Win + Alt + N`：

- 记事本未启动时：启动记事本并尝试获取焦点。
- 记事本已有窗口显示时：在记事本窗口之间切换。
- 记事本窗口最小化时：恢复窗口并获取焦点。

## 应用快捷键配置

应用配置位于 `config/apps.ini`。每个应用使用一个独立 section。

普通应用通常只需要最小配置：

```ini
[notepad]
hotkey=#!n
winTitle=ahk_exe notepad.exe
target=notepad.exe
```

完整配置格式如下：

```ini
[appName]
enabled=true
hotkey=#!n
winTitle=ahk_exe app.exe
matchMode=contains
target=app.exe
args=
workingDir=
processName=app.exe
wakeHotkey=
detectHidden=false
waitSeconds=3
runAsAdmin=false
```

字段含义：

- `[appName]`：配置块名称，只用于区分不同应用。可以写成 `notepad`、`vscode`、`browser` 等便于理解的名称。
- `enabled`：是否启用该配置。可选，省略时默认启用。可用值为 `true` 或 `false`。
- `hotkey`：触发该应用动作的快捷键。必填。AHK 热键语法中，`#` 表示 Win，`!` 表示 Alt，`^` 表示 Ctrl，`+` 表示 Shift，例如 `#!n` 表示 `Win + Alt + N`。
- `winTitle`：用来查找已有窗口的 AHK WinTitle 表达式。强烈建议填写，否则程序无法判断窗口是否已经存在，也无法进行窗口切换。常用写法有 `ahk_exe notepad.exe`、`ahk_class CabinetWClass`、窗口标题的一部分。
- `matchMode`：`winTitle` 的匹配方式。可选，省略时默认 `contains`。可用值为 `contains`、`exact`、`startsWith`、`regex`。
- `target`：应用不存在时要运行的启动命令。强烈建议填写，否则只能激活已有窗口，不能启动应用。可以是 exe、快捷方式、目录、URL、`shell:` 链接或 `ms-settings:` 链接，并支持 `%USERPROFILE%`、`%LOCALAPPDATA%` 等 Windows 环境变量。
- `args`：启动参数。可选，多数应用可以留空。适合给编辑器传入目录或文件路径，支持 Windows 环境变量。
- `workingDir`：启动应用时使用的工作目录。可选，多数应用可以留空，支持 Windows 环境变量。
- `processName`：后台进程名。可选，主要用于托盘应用或后台应用。当应用没有普通窗口但进程仍存在时，可配合 `wakeHotkey` 呼出窗口。
- `wakeHotkey`：应用自己的呼出快捷键。可选，主要用于微信、QQ 等托盘应用。例如 `^!w` 表示 `Ctrl + Alt + W`。
- `detectHidden`：是否额外查找隐藏窗口。可选，省略时默认 `false`。普通应用不建议开启，只有窗口被隐藏且普通查找找不到时再设为 `true`。
- `waitSeconds`：启动或呼出应用后等待窗口出现的秒数。可选，省略时默认 `3`。应用启动较慢时可以调大，例如 `5` 或 `8`。
- `runAsAdmin`：是否以管理员权限启动该应用。可选，省略时默认 `false`。正常情况下 keyon 以当前用户权限运行；如果用户手动以管理员权限启动 keyon，`false` 会通过普通权限 Explorer 代理启动，只有确实需要管理权限的目标才设为 `true`。

Microsoft Store / MSIX 应用不要使用带版本号的 `C:\Program Files\WindowsApps\...` 路径，因为应用更新后该目录会变化。应从 `Get-StartApps` 查询稳定的 AppID，并使用 `shell:AppsFolder\AppID`，例如 ChatGPT 可配置为：

```ini
[chatgpt]
hotkey=#m
winTitle=ahk_exe ChatGPT.exe
target=shell:AppsFolder\OpenAI.Codex_2p2nqsd0c76g0!App
processName=ChatGPT.exe
runAsAdmin=false
```

本机路径建议用 Windows 环境变量避免硬编码用户名；Scoop 应用同时建议使用稳定的 `current` 目录，例如：

```ini
target=%USERPROFILE%\scoop\apps\obsidian\current\Obsidian.exe
target=%LOCALAPPDATA%\Programs\Microsoft VS Code\Code.exe
```

Scoop 安装在自定义根目录时，可将 `target` 改为 `%SCOOP%\apps\...\current\...`（前提是当前用户环境中设置了 `SCOOP`），或使用自定义环境变量指向实际 exe。

JetBrains 的安装目录通常含有版本号。默认配置使用 `%PROGRAMFILES%\JetBrains\DataGrip*\...` 和 `%PROGRAMFILES%\JetBrains\IntelliJ IDEA*\...`；keyon 会在该目录下选择版本号最高的匹配安装。如果安装在其他根目录，或需要指定 IntelliJ 的某个版本/版本类型，可把 `target` 改成环境变量，例如：

```ini
target=%KEYON_DATAGRIP_EXE%
```

然后在当前用户环境中设置可执行文件的完整路径，并重新启动 keyon：

```powershell
$path = 'D:\Apps\DataGrip\bin\datagrip64.exe'
[Environment]::SetEnvironmentVariable('KEYON_DATAGRIP_EXE', $path, 'User')
$env:KEYON_DATAGRIP_EXE = $path
```

然后从设置了该变量的 PowerShell 启动 keyon，或注销并重新登录后再重启 keyon。版本发现支持一个带 `*` 或 `?` 的路径目录段；需要自定义位置时优先使用上述环境变量，避免依赖安装器布局。

如果本地绝对路径不存在，keyon 会显示非模态通知并结束本次启动，不会用错误对话框阻塞其他快捷键。

`matchMode` 详细说明：

|值 |含义 |
|---|---|
|`contains` |包含匹配，默认值。`winTitle=Code` 可以匹配标题中包含 `Code` 的窗口。 |
|`exact` |精确匹配。窗口标题必须和 `winTitle` 完全一致。 |
|`startsWith` |开头匹配。窗口标题必须以 `winTitle` 开头。 |
|`regex` |正则匹配。适合复杂标题，但需要自己保证表达式正确。 |

## 输入法状态切换配置

输入法配置位于 `config/ime.ini`。每个状态切换快捷键使用一个 `hotkey.` 开头的 section。

下面示例把 `CapsLock` 配置为切换到英文状态，并拦截 CapsLock 原本的大写锁定作用：

```ini
[general]
enabled=true
profile=microsoftPinyin
switchMethod=dll
checkTimeout=500

[hotkey.toEnglish]
enabled=true
hotkey=CapsLock
targetState=EN
processNames=Code.exe|WeChat.exe
passThrough=false
switchMethod=dll
```

下面示例把 `Esc` 配置为“先切到英文，再发送 Esc”，用于保留 Esc 原本关闭弹窗、退出输入框等作用，同时避免透传 Esc 抢先改变焦点：

```ini
[hotkey.toEnglish]
enabled=true
hotkey=Esc
targetState=EN
processNames=WeChat.exe
passThrough=false
switchMethod=dll
sendAfterSwitch={Esc}
```

下面示例把右 Shift 配置为切换到中文状态，并保留右 Shift 原本作用：

```ini
[general]
enabled=true
profile=wechatInput
switchMethod=dll
checkTimeout=500

[hotkey.toChinese]
enabled=true
hotkey=RShift
targetState=CN
passThrough=true
switchMethod=dll
```

下面示例启用“按应用默认输入法状态自动切换”：进入 Windows Terminal 时切到英文，进入微信或企业微信时切到中文：

```ini
[appDefaults]
enabled=true
interval=100
focusDelay=80

[appDefault.toEnglish]
enabled=true
processNames=WindowsTerminal.exe
switchMethod=dll

[appDefault.toChinese]
enabled=true
processNames=WeChat.exe|WXWork.exe
switchMethod=dll
```

字段含义：

- `profile`：输入法配置档，当前支持 `microsoftPinyin`、`wechatInput` 和 `doubaoInput`。豆包输入法通过转换码识别中英文，但直接写入转换码不会改变实际输入状态，因此默认模拟左 Shift 完成切换。
- `[general]` 下的 `switchMethod`：默认切换方式，支持 `dll`、`lShift`、`rShift`、`ctrlSpace`。
- `[hotkey.*]` 下的 `switchMethod`：可选；覆盖单个热键的切换方式，省略时使用 `[general]` 的默认值。
- `checkTimeout`：读取输入法状态的超时时间，单位毫秒。
- `cnConversionMode`：可选；覆盖当前配置档切换到中文时使用的转换码。
- `hotkey`：触发切换的 AHK 热键。
- `targetState`：目标状态，支持 `CN`、`EN`、`TOGGLE`。
- `processNames`：可选；限制该热键只在多个指定活动窗口进程中生效。用 `|` 分隔多个进程名，例如 `Code.exe|WeChat.exe|Zed.exe`。留空时表示全局生效。
- `passThrough`：是否保留按键原本作用。`true` 会让按键继续传递给系统或当前应用，`false` 会拦截该按键。
- `sendAfterSwitch`：切换逻辑执行后主动发送的按键。可选，使用 AHK `Send` 语法，例如 `{Esc}`。需要先切输入法再保留原按键作用时，优先使用 `passThrough=false` 加 `sendAfterSwitch`。
- `[appDefaults] enabled`：是否启用按活动窗口自动切换输入法状态。`[appDefault.toEnglish]` 和 `[appDefault.toChinese]` 都没有配置 `processNames` 时不会启动轮询。
- `[appDefaults] interval`：检查活动窗口变化的间隔，单位毫秒。可选，省略时默认 `100`。
- `[appDefaults] focusDelay`：检测到窗口变化后等待焦点稳定的延迟，单位毫秒。可选，省略时默认 `80`。
- `[appDefault.toEnglish] enabled` / `[appDefault.toChinese] enabled`：是否启用英文或中文默认状态规则。可选，省略时默认启用。
- `[appDefault.toEnglish] processNames`：进入这些活动窗口进程时自动切到英文状态。
- `[appDefault.toChinese] processNames`：进入这些活动窗口进程时自动切到中文状态。
- `[appDefault.toEnglish] switchMethod` / `[appDefault.toChinese] switchMethod`：可选；覆盖该组自动切换规则使用的切换方式，省略时使用 `[general] switchMethod`。

`Esc + 字母` 这类组合键使用 AHK 自定义组合键写法，例如：

```ini
[hotkey.escA]
enabled=true
hotkey=Esc & a
targetState=EN
passThrough=false
switchMethod=dll
```

注意：`Esc & a` 会把 `Esc` 变成前缀键。若仍需要单独按 `Esc` 生效，应另配一条 `hotkey=Esc` 规则，或把 `passThrough` 设置为符合当前需求的值。

切换逻辑会先检测当前输入法状态。如果当前已经是目标状态，不会重复切换。

如果 `passThrough=true` 且触发键本身就是 `lShift`、`rShift` 或 `ctrlSpace` 对应的切换键，程序会先等待原按键生效，避免额外模拟同一个键造成二次切换。

## 工具类快捷键配置

工具类快捷键配置位于 `config/wintools.ini`。当前支持“查看当前窗口信息和输入法状态”以及通用窗口管理。

启用示例：

```ini
[windowInfo]
enabled=true
hotkey=#!i
copyToClipboard=true
```

字段含义：

- `enabled`：是否启用该工具快捷键。可选，建议显式写出。
- `hotkey`：触发信息查看的 AHK 热键，例如 `#!i` 表示 `Win + Alt + I`。
- `copyToClipboard`：是否把 `winTitle`、`target`、`processName` 三行推荐配置复制到剪贴板。可选，省略时默认 `true`。

触发后会显示：

- 当前活动窗口标题、进程名、进程 ID、窗口类名、窗口句柄。
- 可直接参考的推荐配置：`winTitle=ahk_exe ...`、`target=...`、`processName=...`；用户目录下的目标路径会优先写成 `%LOCALAPPDATA%` 或 `%USERPROFILE%` 形式。
- 可手动复制的备用 `winTitle` 写法：`winTitle=ahk_class ...` 和 `winTitle=ahk_id ...`。
- 启用 `copyToClipboard` 时，会自动复制 `winTitle=...`、`target=...`、`processName=...` 三行，方便直接粘贴到 `apps.ini`。
- 当前窗口位置、尺寸和最大化/最小化状态。
- 下方测试输入框的输入法状态：`CN` 或 `EN`。
- 下方测试输入框的输入焦点句柄、打开状态码、转换码和键盘布局；切换输入法时会实时刷新。

这个功能主要用于配置 `apps.ini` 和排查输入法状态识别问题。

信息窗口上方使用只读文本框展示，支持鼠标选择局部文本并复制；下方输入框默认获得焦点，用于测试和观察输入法状态变化。

窗口管理配置示例：

```ini
[windowControl]
enabled=true
closeHotkey=#q
nextHotkey=#j
previousHotkey=#k
switchMode=managed
waitSeconds=1
previewSeconds=0.6
previewMaxItems=8
previewFontSize=16
previewWidth=760
```

字段含义：

- `closeHotkey`：关闭当前活动窗口，默认配置为 `#q`，即 `Win + Q`。
- `nextHotkey`：切换到下一个可管理窗口，默认配置为 `#j`，即 `Win + J`。
- `previousHotkey`：切换到上一个可管理窗口，默认配置为 `#k`，即 `Win + K`。
- `switchMode`：窗口切换方式，支持 `managed` 和 `system`。`managed` 使用项目自己的窗口列表和居中预览；`system` 使用 Windows 原生 `Alt+Tab` / `Alt+Shift+Tab`。
- `waitSeconds`：切换后等待目标窗口激活的秒数，省略时默认 `1`。
- `previewSeconds`：窗口候选列表提示显示的秒数，省略时默认 `0.6`。仅非 Win 组合键触发的 `managed` 切换使用该超时；设为 `0` 可关闭提示。
- `previewMaxItems`：候选列表最多显示的窗口数量，省略时默认 `8`。
- `previewFontSize`：候选列表字体大小，省略时默认 `16`。
- `previewWidth`：候选列表窗口宽度，省略时默认 `760`。

`switchMode=managed` 时，窗口切换会跳过桌面、任务栏、空标题窗口、隐藏窗口、工具窗口和 `crashpad` 后台辅助窗口，并在当前屏幕中央显示候选窗口列表。如果 `nextHotkey` / `previousHotkey` 使用 Win 组合键，例如 `#j` / `#k`，则按住 Win 期间预览会持续显示，松开 Win 后立即消失，中间可以继续按 `J` / `K` 循环切换。`switchMode=system` 时，窗口顺序和候选界面完全交给 Windows 系统处理，预览相关配置不生效；如果 `nextHotkey` / `previousHotkey` 使用 Win 组合键，例如 `#j` / `#k`，可以按住 Win 不放，连续按 `J` / `K` 在系统切换候选中循环，松开 Win 后确认目标窗口。

## 按键映射配置

按键映射配置位于 `config/keymap.ini`。

示例：

```ini
[keyMap.esc1]
enabled=true
hotkey=Esc & 1
sendKeys=#1
```

字段含义：

- `hotkey`：触发映射的 AHK 热键，支持 `Esc & 1` 这类前缀键组合。
- `sendKeys`：触发后发送的目标按键串，使用 AHK `Send` 语法，例如 `#1`、`#0`、`#Enter`。

## 语法检查

修改脚本后，可以先运行静态检查：

```ps1
& "$env:USERPROFILE\scoop\apps\autohotkey\current\v2\AutoHotkey64.exe" /ErrorStdOut .\keyon.ahk --check
```

该命令只加载脚本并立即退出，用于确认入口文件和依赖模块可被 AutoHotkey v2 正常解析。

## 构建与开机启动

构建脚本来自 `AutoKeyMap` 的同类脚本，并已适配为 `keyon`：

```ps1
.\scripts\compile.bat
```

`scripts\compile.bat` 以当前账户运行，不请求管理员权限，然后调用 `scripts\compile.ps1`。编译流程：

1. 默认从 `%SCOOP%` 或 `%USERPROFILE%\scoop` 查找 Scoop 的 AutoHotkey v2 编译器和基础程序。
2. 先编译到项目目录中的临时文件；只有编译成功后才替换 `keyon.exe`。
3. 更新当前用户开始菜单中的 `Keyon.lnk`，然后启动新程序。

安装目录由 `scripts\compile.ps1` 的所在目录自动确定；把项目放到当前账户可写的位置即可，不需要改脚本中的固定目录。移动安装目录后重新编译并启用启动任务，两个入口都会更新到新路径。若安装在受保护目录，普通权限编译会明确报写入失败；建议放到用户目录，或由有写入权限的账户执行。

如只需生成并替换 `keyon.exe`，可运行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\compile.ps1 -BuildOnly`；它仍会按精确身份停止本目录的 keyon，但跳过开始菜单更新和自动重启。

如果工具安装路径不同，可在当前用户环境变量中设置编译器和 v2 基础程序的完整路径：

```powershell
[Environment]::SetEnvironmentVariable('KEYON_AHK_COMPILER', 'D:\Tools\AutoHotkey\Compiler\Ahk2Exe.exe', 'User')
[Environment]::SetEnvironmentVariable('KEYON_AHK_BASE', 'D:\Tools\AutoHotkey\v2\AutoHotkey64.exe', 'User')
```

设置后重新打开 PowerShell。编译器只会结束当前用户从本安装目录运行的 `keyon.exe`，或命令行明确指向本目录 `keyon.ahk` 的 AutoHotkey 进程；同名的其他程序和其他账户进程会被跳过。迁移目录时，先在新目录编译；如需在升级时同时结束旧目录中的 keyon，可在本次 PowerShell 会话中临时设置 `KEYON_PREVIOUS_INSTALL_DIR`：

```powershell
$env:KEYON_PREVIOUS_INSTALL_DIR = 'D:\OldTools\keyon'
.\scripts\compile.bat
Remove-Item Env:\KEYON_PREVIOUS_INSTALL_DIR
```

`KEYON_PREVIOUS_INSTALL_DIR` 只用于一次迁移检查，不会写入用户环境。脚本通过进程可执行文件/脚本完整路径和当前账户 SID 确认身份，不会再按 `MuxKey`、`mine-key` 等进程名批量结束程序。若旧版安装不在当前目录且未配置旧目录，升级前请从旧安装目录关闭旧实例。

快捷方式供 uTools 的应用搜索识别，输入 `keyon` 即可搜索启动。若暂未出现，可重启 uTools 后重试。项目移动后需重新编译，以更新快捷方式中的路径；快捷方式写入实际运行编译脚本的账户开始菜单。删除项目时可手动移除该快捷方式。

编译成功后，可以添加开机启动任务：

```ps1
.\scripts\enableAutoStartup.bat
```

该脚本以当前账户创建计划任务 `\keyon`，在该账户登录时用交互令牌以最低权限运行 `keyon.exe`。XML 在运行时生成到临时目录，使用当前用户 SID、当前项目路径和 UTF-16 编码，不在仓库保存个人 SID 或绝对路径，也不保存账户密码。任务工作目录和程序路径都从脚本所在目录计算，因此项目移动后重新运行启用脚本即可更新任务。

移除开机启动任务：

```ps1
.\scripts\disableAutoStartup.bat
```

`disableAutoStartup.bat` 删除新任务 `\keyon` 和旧版任务 `\keyon\keyon`，重复运行安全。两脚本都不主动提权；如果系统策略不允许当前账户注册或删除任务，会显示任务路径及 Task Scheduler 错误。启用前需要先运行 `scripts\compile.bat`。启用脚本会在新任务导入成功后清理旧版任务；若旧任务权限不允许删除，按提示运行禁用脚本清理后再启用。

禁用启动任务只移除计划任务，不会删除 `keyon.exe` 或开始菜单快捷方式；删除整个安装目录前，先运行禁用脚本并手动移除 `Keyon.lnk`。

可用以下命令验证 PowerShell 编码/语法、精确进程匹配，以及临时计划任务的 XML 导入、重复导入升级和卸载流程：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\compileSyntax.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\compileSafety.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\taskStartup.ps1
& "$env:USERPROFILE\scoop\apps\autohotkey\current\v2\AutoHotkey64.exe" /ErrorStdOut .\tests\appPathDiscovery.ahk
```

`taskStartup.ps1` 会创建并删除一个随机命名的当前用户任务，不触碰正式的 `\keyon` 任务。`appPathDiscovery.ahk` 会在临时目录创建模拟版本路径，验证数字版本选择和缺失路径错误，结束后清理临时文件。

## 注册表片段

`registry/` 目录保存可选的注册表配置文件，程序运行时不会自动导入。

- `registry/exchangeEscCapsLock.reg`：系统级交换 `Esc` 和 `CapsLock`。该文件写入 `HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Keyboard Layout`，导入需要管理员权限，通常需要注销或重启后生效。
- `registry/xiaoHe.reg`：为当前用户配置微软拼音小鹤双拼。该文件写入 `HKEY_CURRENT_USER\Software\Microsoft\InputMethod\Settings\CHS`。

导入前建议先确认文件内容，并备份相关注册表项。需要回滚时，应删除或恢复对应注册表值，而不是重新运行 `keyon`。

## 当前已启用配置

当前仓库包含一组本机可用配置，实际以 `config/` 下 INI 文件为准：

| 类型 | 当前启用内容 |
| --- | --- |
| 应用快捷键 | `Win + M` 打开 Codex；`Win + P` 打开 zditor；`Win + O` 打开 Zed；`Win + Enter` 打开 Windows Terminal；`Win + Ctrl + Enter` 打开管理员 Windows Terminal；`Win + Shift + Enter` 打开 WSL；`Win + N` 打开 Zen Browser；`Win + U` 打开 DataGrip。 |
| 输入法热键 | `Esc` 在 Windows Terminal 中切到英文；`RAlt` 全局切换中英文。 |
| 应用默认输入法状态 | Windows Terminal 默认英文；`Weixin.exe`、`WXWork.exe`、`Codex.exe` 默认中文。 |
| 窗口工具 | `Win + X` 查看当前窗口和输入法信息；`Win + Q` 关闭当前窗口；`Win + J` / `Win + K` 使用系统窗口切换。 |
| 按键映射 | `config/keymap.ini` 当前没有启用未注释的映射规则。 |

## 待确认内容

以下内容仍需按后续真实需求补充：

- 是否还有需要特殊呼出热键的后台或托盘应用。
- 当前本机路径迁移到其他机器时的等价安装路径。

## 当前限制

- `config/apps.ini` 中的部分 `target` 是当前用户本机路径，迁移到其他机器时需要按实际安装位置调整。
- 托盘应用、虚拟桌面窗口和特殊 UWP 窗口可能需要额外的 `processName`、`wakeHotkey` 或匹配规则。
- 按活动窗口自动切换输入法状态依赖当前窗口可被读取进程名和输入法状态；部分游戏、沙盒窗口或特殊权限窗口可能无法稳定切换。
- 不同输入法对状态码和切换码的支持存在差异。如果 `dll` 不稳定，可尝试 `lShift`、`rShift` 或 `ctrlSpace`。
- 工具类快捷键已按当前配置启用；如果和系统或其他软件快捷键冲突，需要在 `config/wintools.ini` 中调整。

## 参考项目

本项目参考了以下开源项目的设计思路，并按 `keyon` 的结构、命名和中文注释规范重新实现：

- [MyKeymap](https://github.com/xianyukang/MyKeymap)：参考应用启动、窗口激活和同应用窗口切换思路。
- [InputTip](https://github.com/abgox/InputTip)：参考输入法状态检测、状态切换和输入法兼容思路。

## 规格文档

功能规格和后续计划记录在 `prompt/keyon.md`。修改功能前先更新该文档，再同步修改代码，确保行为可复现。
