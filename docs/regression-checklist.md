# keyon 回归验证清单

本清单把静态/无桌面检查与需要交互式 Windows 桌面的检查分开。每次验证记录 Windows 版本和内部版本、PowerShell 版本、AutoHotkey 文件版本、输入法/应用版本、测试日期及结果；没有实际运行过的组合标记为“未验证”。

## 目标环境与范围

- 目标系统：Windows 11（与 README 中的项目环境要求一致）。本仓库没有 CI 矩阵，也没有声明 Windows 10 或其他 Windows 版本兼容。
- 脚本要求：AutoHotkey v2.0；`keyon.ahk` 使用 `#Requires AutoHotkey v2.0`。仓库未锁定 v2 的具体补丁版本。
- PowerShell：自动检查脚本的目标基线是 Windows PowerShell 5.1；仓库没有声明 PowerShell 7 兼容性。构建入口依赖 Windows PowerShell 和 Windows COM/任务计划程序。
- 构建依赖：Scoop 目录下的 `AutoHotkey64.exe` 与 `Ahk2Exe.exe`，路径按 `scripts/compile.ps1` 中的 `current` 安装目录解析。
- 运行范围：4 个 INI 文件、AHK 入口及包含模块、应用热键和窗口恢复、输入法切换、编译/开始菜单快捷方式/登录启动任务。
- 不是兼容性认证。输入法 API、权限级别、窗口标题、应用启动参数和其他全局热键会受具体 Windows、输入法及应用版本影响。

本次改动的自动验证记录（2026-12-07）：Windows 11 Enterprise LTSC 10.0.26100.0、Windows PowerShell 5.1.26100.9818、AutoHotkey v2.0.22 x64。自动检查和编译冒烟已运行；桌面热键、输入法及登录启动流程未实测。

## 自动检查

在仓库根目录用 PowerShell 执行。配置检查不启动 keyon、不注册热键，也不修改系统设置。

|检查|命令|通过标准|
|---|---|---|
|PowerShell 构建脚本编码/语法|`powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\compileSyntax.ps1`|输出 `PASS`；检查 `scripts/compile.ps1` 的 UTF-8 BOM 和 PowerShell AST 语法，不执行编译。|
|INI 配置|`powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\validateConfig.ps1`|输出 `PASS` 且退出码为 0。检查四个 INI 的 section/key 格式、重复项、未知字段、布尔/数字/枚举值、启用规则的必填项，以及可识别的快捷键重复和前缀关系。|
|AHK 语法和配置加载|`powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\checkAhk.ps1`|输出 `PASS` 且退出码为 0。脚本把入口、模块和配置复制到唯一临时目录，再用安装的 AutoHotkey v2 执行 `--check`；不会替换正在运行的 keyon，也不会注册配置热键。|

`validateConfig.ps1` 的 INI 解析器是项目规则检查器，不是 Windows/AHK 的完整 INI 实现。错误会以非零退出码报告；警告（如小于程序最小轮询间隔的配置和可疑前缀键关系）不会阻止通过。修复错误后重跑以上检查。

### 配置检查负向样例

可用临时副本确认检查器会拦截错误配置，不要修改仓库中的真实配置来做负向验证：

```powershell
$tempRoot = Join-Path $env:TEMP ("keyon-config-negative-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path (Join-Path $tempRoot "config") -Force | Out-Null
Copy-Item .\config\* (Join-Path $tempRoot "config") -Recurse
Add-Content (Join-Path $tempRoot "config\apps.ini") -Value @("", "[regressionDuplicate]", "hotkey=#m", "winTitle=ahk_exe notepad.exe", "target=notepad.exe")
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\validateConfig.ps1 -ProjectDir $tempRoot
```

该命令应报告与现有 `chatgpt` 规则重复的 `#m` 并返回非零退出码。确认后删除临时目录：`Remove-Item -LiteralPath $tempRoot -Recurse -Force`。

### 编译冒烟检查（可选自动步骤）

此步骤直接调用编译器输出到临时目录，不运行 `scripts/compile.ps1`，因此不会停止现有进程、覆盖仓库的 `keyon.exe`、更新开始菜单或启动程序：

```powershell
$scoop = Join-Path $env:USERPROFILE "scoop\apps\autohotkey\current"
$compiler = Join-Path $scoop "Compiler\Ahk2Exe.exe"
$base = Join-Path $scoop "v2\AutoHotkey64.exe"
$outDir = Join-Path $env:TEMP ("keyon-build-smoke-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $outDir | Out-Null
$inputFile = Join-Path $PWD "keyon.ahk"
$outputFile = Join-Path $outDir "keyon.exe"
$arguments = '/in "' + $inputFile + '" /out "' + $outputFile + '" /base "' + $base + '"'
$stdoutPath = Join-Path $outDir "stdout.txt"
$stderrPath = Join-Path $outDir "stderr.txt"
$process = Start-Process -FilePath $compiler -ArgumentList $arguments -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
if (Test-Path $stdoutPath) { Get-Content $stdoutPath }
if (Test-Path $stderrPath) { Get-Content $stderrPath }
if ($process.ExitCode -ne 0) { throw "Ahk2Exe 编译失败：$($process.ExitCode)" }
Test-Path $outputFile
```

通过标准：编译器退出码为 0，且临时目录中生成 `keyon.exe`。结束后可删除 `$outDir`。这只验证编译产物生成，不等于验证运行时行为或安装流程。

## 手工桌面验证

### 1. 快捷键匹配与冲突

**前置条件：** Windows 交互式桌面、已安装 AutoHotkey v2；记事本可启动；先通过自动检查。确认本机没有其他软件占用计划测试的组合键。

**操作：**

1. 在 `config/apps.ini` 添加临时测试段：`[regressionNotepad]`，设置 `enabled=true`、`hotkey=#!n`、`winTitle=ahk_exe notepad.exe`、`matchMode=contains`、`target=notepad.exe`、`processName=notepad.exe`。
2. 运行配置检查，确认通过；先启动一个记事本，再启动 `keyon.ahk`。
3. 按 `Win+Alt+N`，确认 keyon 能找到/激活记事本；关闭记事本后再按一次，确认可以启动它。观察启动时是否出现 keyon 的快捷键注册错误。
4. 为负向冲突检查，在临时副本里把另一条启用规则也设为 `#!n`；配置检查应失败并指出两个来源。恢复原配置后再启动 keyon。
5. 若需验证标题匹配，在测试应用有稳定标题的前提下依次设置 `contains`、`startsWith`、`exact` 或 `regex`，每次只保留一条目标规则，并按预期命中/不命中窗口。记录实际窗口标题和匹配方式。

**通过标准：** 热键只触发预期动作；重复配置被自动检查拦截；无注册错误。Windows 保留键、第三方热键管理器、键盘布局映射和未枚举的 AHK 别名需要现场确认。

### 2. 窗口匹配、切换和恢复

**前置条件：** 两个可见记事本窗口，其中一个可最小化；若要验证隐藏窗口恢复，再选一个支持托盘隐藏并有已知唤醒键的应用。

**操作：**

1. 使用上节的测试规则，创建两个记事本窗口，重复按应用热键。
2. 最小化其中一个窗口，再按热键；如要覆盖隐藏窗口，把 `detectHidden=true`，并选择支持隐藏窗口的测试应用。
3. 检查 `config/wintools.ini` 中 `windowControl` 的 `switchMode`。当前配置为 `system`，按 `Win+J`/`Win+K` 循环并松开 Win 确认窗口；将其临时改为 `managed` 后，重复测试并观察候选预览。

**通过标准：** 可见窗口在目标规则范围内切换；最小化窗口可恢复并获得焦点；隐藏/托盘应用只在该应用本身支持对应唤醒方式时通过。`system` 模式下由 Windows 决定候选顺序，`managed` 模式下由 keyon 的窗口筛选规则决定。

### 3. 输入法切换

**前置条件：** 安装与 `config/ime.ini` 的 `profile` 匹配的输入法及其版本；确认配置的切换方式（`dll`、`lShift`、`rShift` 或 `ctrlSpace`）与该输入法设置一致。此项必须在实际桌面和目标应用中验证。

**操作：**

1. 记录输入法名称/版本、Windows 版本、`profile`、`switchMethod` 和目标应用进程名。
2. 将目标测试应用加入 `processNames`，启动 keyon 并在应用的可编辑文本框中分别切到中文、英文状态。
3. 按配置的热键（当前示例为 `Esc`，且 `passThrough=true`），检查切换结果和原按键是否仍传给应用。
4. 若启用了 `appDefaults`，依次切换到配置了英文/中文默认规则的应用，检查焦点稳定后是否切到预期状态。
5. 可按 `windowInfo` 热键（当前 `#x`）查看诊断窗口中的输入法状态、打开状态码、转换码和键盘布局；只把它作为观测，不作为兼容性保证。

**通过标准：** 在记录的这一组 Windows/输入法/应用版本上，状态读数和实际输入一致，原按键的通过/拦截符合配置。更换输入法版本、管理员权限或远程桌面后应重新执行本节。

### 4. 安装、构建入口与登录启动

**前置条件：** 完成编译冒烟检查；准备管理员账户；确认可以停止测试机上的旧 `keyon.exe`，并能恢复或删除测试计划任务。

**操作：**

1. 运行 `.\scripts\compile.bat`。它会请求提升权限、停止配置中列出的旧进程、覆盖仓库根目录的 `keyon.exe`、更新当前管理员账户的开始菜单快捷方式并启动新程序。
2. 确认 `keyon.exe` 存在且运行；使用已验证的快捷键确认配置从 exe 所在目录的 `config` 加载。
3. 运行 `.\scripts\enableAutoStartup.bat`，在提升的终端中确认计划任务 `\keyon\keyon` 创建成功；用 `schtasks /query /tn "\keyon\keyon" /v` 查看任务。
4. 注销并重新登录，确认任务启动 keyon 且快捷键可用。
5. 清理测试任务时运行 `.\scripts\disableAutoStartup.bat`，再用 `schtasks /query /tn "\keyon\keyon"` 确认已删除。

**通过标准：** 编译入口生成并启动程序；登录任务使用当前用户交互令牌启动程序；禁用脚本能移除该任务。该流程会改写本机程序/任务计划/开始菜单，不属于自动检查。

## 已知限制与结果记录

- 配置检查能发现格式、字段、枚举、数字、必填项和明显快捷键重复，但不会完整解析 AHK 热键/`Send` 语法，也无法发现与 Windows 保留键、外部程序、驱动或其他键盘工具的冲突。
- 快捷键归一化仅覆盖大小写、空格和常见修饰符顺序；左右修饰键、键名别名、前缀语义和 AHK 自定义组合键的全部边界需要桌面实测。前缀关系以警告报告。
- `--check` 在注册热键之前退出，因此它证明 AHK 能解析入口、模块并加载配置，不证明实际热键能成功注册或运行。
- 静态检查不启动目标应用、不验证本机 `target` 路径、不检查标题是否稳定，也不模拟输入法 API。
- 编译冒烟检查不覆盖提升权限、COM 快捷方式、旧进程清理、任务计划程序或登录时序；这些只能按手工步骤验证。
- 报告兼容性时写明精确的 Windows build、PowerShell、AutoHotkey v2 文件版本、输入法和目标应用版本及测试结果。未执行的组合写“未验证”，不要外推成支持承诺。
