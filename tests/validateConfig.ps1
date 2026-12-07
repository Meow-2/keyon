param(
    [string] $ProjectDir = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = "Stop"
$script:Errors = New-Object System.Collections.ArrayList
$script:Warnings = New-Object System.Collections.ArrayList
$script:Hotkeys = New-Object System.Collections.ArrayList

function Add-Error {
    param([string] $Message)
    [void] $script:Errors.Add($Message)
}

function Add-Warning {
    param([string] $Message)
    [void] $script:Warnings.Add($Message)
}

function Read-IniDocument {
    param([string] $Path)

    $sections = @{}
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Add-Error "找不到配置文件：$Path"
        return $sections
    }

    $currentSection = $null
    $lineNumber = 0
    foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
        $lineNumber++
        $trimmed = $line.Trim()
        if ($trimmed.Length -eq 0 -or $trimmed.StartsWith(";")) {
            continue
        }

        if ($trimmed -match '^\[(?<name>[^\[\]]+)\]$') {
            $sectionName = $Matches.name.Trim()
            if ($sectionName.Length -eq 0) {
                Add-Error "$([IO.Path]::GetFileName($Path)):$lineNumber 空的 section 名称"
                $currentSection = $null
                continue
            }
            if ($sections.ContainsKey($sectionName)) {
                Add-Error "$([IO.Path]::GetFileName($Path)):$lineNumber 重复 section [$sectionName]"
                $currentSection = $sectionName
                continue
            }

            $sections[$sectionName] = @{}
            $currentSection = $sectionName
            continue
        }

        if ($trimmed.StartsWith("[")) {
            Add-Error "$([IO.Path]::GetFileName($Path)):$lineNumber section 格式错误：$trimmed"
            continue
        }

        if ($trimmed -notmatch '^(?<key>[^=]+)=(?<value>.*)$') {
            Add-Error "$([IO.Path]::GetFileName($Path)):$lineNumber 不是注释、section 或 key=value：$trimmed"
            continue
        }

        $key = $Matches.key.Trim()
        $value = $Matches.value.Trim()
        if ($currentSection -eq $null) {
            Add-Error "$([IO.Path]::GetFileName($Path)):$lineNumber key 出现在任何 section 之前：$key"
            continue
        }
        if ($key.Length -eq 0) {
            Add-Error "$([IO.Path]::GetFileName($Path)):$lineNumber key 不能为空"
            continue
        }
        if ($sections[$currentSection].ContainsKey($key)) {
            Add-Error "$([IO.Path]::GetFileName($Path)):$lineNumber [$currentSection] 重复 key：$key"
            continue
        }

        $sections[$currentSection][$key] = $value
    }

    return $sections
}

function Get-Value {
    param($Section, [string] $Key, [string] $Default = "")
    if ($null -ne $Section -and $Section.ContainsKey($Key)) {
        return [string] $Section[$Key]
    }
    return $Default
}

function Get-Boolean {
    param($Section, [string] $Key, [bool] $Default)
    $value = Get-Value $Section $Key
    if ($value.Length -eq 0) {
        return $Default
    }
    return $value -match '^(?i:true|1|yes|on)$'
}

function Validate-Boolean {
    param($Section, [string] $Key, [string] $Location)
    if ($null -ne $Section -and $Section.ContainsKey($Key) -and
        $Section[$Key] -notmatch '^(?i:true|false|1|0|yes|no|on|off)$') {
        Add-Error "$Location.$Key 必须是 true/false、1/0、yes/no 或 on/off"
    }
}

function Validate-Number {
    param(
        $Section,
        [string] $Key,
        [string] $Location,
        [double] $Minimum = 0,
        [switch] $ExclusiveMinimum,
        [switch] $Integer
    )

    if ($null -eq $Section -or -not $Section.ContainsKey($Key) -or $Section[$Key].Length -eq 0) {
        return
    }

    $parsed = 0.0
    $valid = [double]::TryParse(
        [string] $Section[$Key],
        [Globalization.NumberStyles]::Float,
        [Globalization.CultureInfo]::InvariantCulture,
        [ref] $parsed
    )
    if (-not $valid -or [double]::IsNaN($parsed) -or [double]::IsInfinity($parsed)) {
        Add-Error "$Location.$Key 必须是有效数字：$($Section[$Key])"
        return
    }
    if ($ExclusiveMinimum -and $parsed -le $Minimum) {
        Add-Error "$Location.$Key 必须大于 $Minimum"
    }
    elseif (-not $ExclusiveMinimum -and $parsed -lt $Minimum) {
        Add-Error "$Location.$Key 不能小于 $Minimum"
    }
    if ($Integer -and [Math]::Truncate($parsed) -ne $parsed) {
        Add-Error "$Location.$Key 必须是整数：$($Section[$Key])"
    }
}

function Validate-AllowedKeys {
    param($Section, [string[]] $Allowed, [string] $Location)
    if ($null -eq $Section) {
        return
    }
    foreach ($key in $Section.Keys) {
        if ($Allowed -notcontains [string] $key) {
            Add-Error "$Location 存在未知字段 '$key'（可能是拼写错误）"
        }
    }
}

function Normalize-HotkeyPart {
    param([string] $Part)

    $part = ([regex]::Replace($Part.Trim(), '\s+', ' ')).ToLowerInvariant()
    if ($part -match '^(?<prefix>[*~$<>#!^+]*)(?<key>.*)$') {
        $prefix = $Matches.prefix
        $key = $Matches.key
        $sortedPrefix = -join ($prefix.ToCharArray() | Sort-Object)
        $corePrefix = -join (($prefix.ToCharArray() | Where-Object { $_ -notin @('*', '~', '$') }) | Sort-Object)
        return [pscustomobject]@{
            Full = $sortedPrefix + $key
            Core = $corePrefix + $key
        }
    }
    return [pscustomobject]@{ Full = $part; Core = $part }
}

function Get-HotkeyFingerprint {
    param([string] $Hotkey, [string] $Location)

    if ([string]::IsNullOrWhiteSpace($Hotkey)) {
        return $null
    }

    $separator = [string] [char] 38
    $parts = $Hotkey.Split([char] 38)
    if ($parts.Count -gt 2 -or @($parts | Where-Object { [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
        Add-Error "$Location 的自定义组合键格式异常：$Hotkey"
        return $null
    }
    if ($Hotkey -match '^[*~$<>#!^+]+$') {
        Add-Error "$Location 只有修饰符，没有按键：$Hotkey"
        return $null
    }

    $normalized = @()
    $core = @()
    foreach ($part in $parts) {
        $fingerprint = Normalize-HotkeyPart $part
        $normalized += $fingerprint.Full
        $core += $fingerprint.Core
    }

    return [pscustomobject]@{
        Full = ($normalized -join $separator)
        Core = ($core -join $separator)
        Parts = $normalized
        Location = $Location
        Hotkey = $Hotkey
    }
}

function Add-Hotkey {
    param([string] $Hotkey, [string] $Location)
    $fingerprint = Get-HotkeyFingerprint $Hotkey $Location
    if ($null -ne $fingerprint) {
        [void] $script:Hotkeys.Add($fingerprint)
    }
}

function Validate-ProcessNames {
    param($Section, [string] $Key, [string] $Location)
    $value = Get-Value $Section $Key
    if ($value.Length -gt 0 -and $value -match '(^\||\|$|\|\|)') {
        Add-Error "$Location.$Key 的进程名列表不能包含空项：$value"
    }
}

function Validate-AppsConfig {
    param($Sections)

    $allowed = @("enabled", "hotkey", "winTitle", "matchMode", "target", "args", "workingDir", "processName", "wakeHotkey", "detectHidden", "waitSeconds", "runAsAdmin")
    foreach ($name in $Sections.Keys) {
        $section = $Sections[$name]
        $location = "apps.ini [$name]"
        Validate-AllowedKeys $section $allowed $location
        foreach ($key in @("enabled", "detectHidden", "runAsAdmin")) {
            Validate-Boolean $section $key $location
        }
        Validate-Number $section "waitSeconds" $location
        if ((Get-Value $section "processName").Contains("|")) {
            Add-Error "$location.processName 只能是单个进程名；多进程列表仅用于 ime.ini 的 processNames"
        }

        $matchMode = (Get-Value $section "matchMode" "contains").ToLowerInvariant()
        if (@("contains", "contain", "2", "", "exact", "3", "startswith", "prefix", "1", "regex", "regexp", "regular") -notcontains $matchMode) {
            Add-Error "$location.matchMode 无效：$matchMode"
        }

        if (Get-Boolean $section "enabled" $true) {
            $hotkey = Get-Value $section "hotkey"
            $winTitle = Get-Value $section "winTitle"
            $target = Get-Value $section "target"
            if ($hotkey.Length -eq 0) {
                Add-Error "$location 启用时必须配置 hotkey"
            }
            if ($winTitle.Length -eq 0 -and $target.Length -eq 0) {
                Add-Error "$location 启用时至少需要 winTitle 或 target"
            }
            Add-Hotkey $hotkey "$location.hotkey"
        }
    }
}

function Validate-ImeConfig {
    param($Sections)

    $generalAllowed = @("enabled", "profile", "switchMethod", "checkTimeout", "cnConversionMode")
    $appDefaultsAllowed = @("enabled", "interval", "focusDelay")
    $imeHotkeyAllowed = @("enabled", "hotkey", "targetState", "processNames", "passThrough", "switchMethod", "sendAfterSwitch")
    $appDefaultAllowed = @("enabled", "processNames", "switchMethod")
    $general = $Sections["general"]
    $appDefaults = $Sections["appDefaults"]
    $imeEnabled = Get-Boolean $general "enabled" $true

    foreach ($name in $Sections.Keys) {
        $section = $Sections[$name]
        $location = "ime.ini [$name]"
        if ($name -ieq "general") {
            Validate-AllowedKeys $section $generalAllowed $location
            Validate-Boolean $section "enabled" $location
            $profile = (Get-Value $section "profile" "microsoftPinyin").ToLowerInvariant()
            if (@("microsoftpinyin", "ms-pinyin", "ms_pinyin", "wechatinput", "wechat", "weixin", "doubaoinput", "doubao") -notcontains $profile) {
                Add-Error "$location.profile 不受支持：$profile"
            }
            $method = (Get-Value $section "switchMethod").ToLowerInvariant()
            if ($method.Length -gt 0 -and @("dll", "lshift", "leftshift", "rshift", "rightshift", "ctrlspace", "ctrl+space", "controlspace") -notcontains $method) {
                Add-Error "$location.switchMethod 无效：$method"
            }
            Validate-Number $section "checkTimeout" $location 0 -ExclusiveMinimum -Integer
            Validate-Number $section "cnConversionMode" $location 0 -Integer
            continue
        }

        if ($name -ieq "appDefaults") {
            Validate-AllowedKeys $section $appDefaultsAllowed $location
            Validate-Boolean $section "enabled" $location
            Validate-Number $section "interval" $location 0 -Integer
            Validate-Number $section "focusDelay" $location 0 -Integer
            $interval = Get-Value $section "interval"
            if ((Get-Boolean $section "enabled" $false) -and $interval.Length -gt 0) {
                $parsedInterval = 0
                if ([int]::TryParse($interval, [ref] $parsedInterval) -and $parsedInterval -lt 50) {
                    Add-Warning "$location.interval=$interval 会被程序提升到 50 毫秒"
                }
            }
            continue
        }

        if ($name -ieq "appDefault.toEnglish" -or $name -ieq "appDefault.toChinese") {
            Validate-AllowedKeys $section $appDefaultAllowed $location
            Validate-Boolean $section "enabled" $location
            Validate-ProcessNames $section "processNames" $location
            $method = (Get-Value $section "switchMethod").ToLowerInvariant()
            if ($method.Length -gt 0 -and @("dll", "lshift", "leftshift", "rshift", "rightshift", "ctrlspace", "ctrl+space", "controlspace") -notcontains $method) {
                Add-Error "$location.switchMethod 无效：$method"
            }
            continue
        }

        if ($name.StartsWith("hotkey.", [StringComparison]::OrdinalIgnoreCase)) {
            Validate-AllowedKeys $section $imeHotkeyAllowed $location
            foreach ($key in @("enabled", "passThrough")) {
                Validate-Boolean $section $key $location
            }
            Validate-ProcessNames $section "processNames" $location
            $method = (Get-Value $section "switchMethod").ToLowerInvariant()
            if ($method.Length -gt 0 -and @("dll", "lshift", "leftshift", "rshift", "rightshift", "ctrlspace", "ctrl+space", "controlspace") -notcontains $method) {
                Add-Error "$location.switchMethod 无效：$method"
            }
            $state = (Get-Value $section "targetState").ToLowerInvariant()
            if ($state.Length -gt 0 -and @("cn", "chinese", "zh", "中文", "en", "english", "英文", "toggle", "switch", "切换") -notcontains $state) {
                Add-Error "$location.targetState 无效：$state"
            }
            if ($imeEnabled -and (Get-Boolean $section "enabled" $true)) {
                $hotkey = Get-Value $section "hotkey"
                if ($hotkey.Length -eq 0) {
                    Add-Error "$location 启用时必须配置 hotkey"
                }
                if ($state.Length -eq 0) {
                    Add-Error "$location 启用时必须配置 targetState"
                }
                Add-Hotkey $hotkey "$location.hotkey"
            }
            continue
        }

        Add-Error "$location 是未知 section；当前仅支持 general、appDefaults、appDefault.toEnglish、appDefault.toChinese 和 hotkey.*"
    }
}

function Validate-KeymapConfig {
    param($Sections)

    $allowed = @("enabled", "hotkey", "sendKeys")
    foreach ($name in $Sections.Keys) {
        $section = $Sections[$name]
        $location = "keymap.ini [$name]"
        if (-not $name.StartsWith("keyMap.", [StringComparison]::OrdinalIgnoreCase)) {
            Add-Error "$location section 名必须以 keyMap. 开头"
        }
        Validate-AllowedKeys $section $allowed $location
        Validate-Boolean $section "enabled" $location
        if (Get-Boolean $section "enabled" $true) {
            $hotkey = Get-Value $section "hotkey"
            if ($hotkey.Length -eq 0) {
                Add-Error "$location 启用时必须配置 hotkey"
            }
            if ((Get-Value $section "sendKeys").Length -eq 0) {
                Add-Error "$location 启用时必须配置 sendKeys"
            }
            Add-Hotkey $hotkey "$location.hotkey"
        }
    }
}

function Validate-WinToolsConfig {
    param($Sections)

    $infoAllowed = @("enabled", "hotkey", "copyToClipboard")
    $controlAllowed = @("enabled", "closeHotkey", "nextHotkey", "previousHotkey", "switchMode", "waitSeconds", "previewSeconds", "previewMaxItems", "previewFontSize", "previewWidth")
    foreach ($name in $Sections.Keys) {
        $section = $Sections[$name]
        $location = "wintools.ini [$name]"
        if ($name -ieq "windowInfo") {
            Validate-AllowedKeys $section $infoAllowed $location
            foreach ($key in @("enabled", "copyToClipboard")) {
                Validate-Boolean $section $key $location
            }
            if (Get-Boolean $section "enabled" $false) {
                $hotkey = Get-Value $section "hotkey"
                if ($hotkey.Length -eq 0) {
                    Add-Error "$location 启用时必须配置 hotkey"
                }
                Add-Hotkey $hotkey "$location.hotkey"
            }
            continue
        }

        if ($name -ieq "windowControl") {
            Validate-AllowedKeys $section $controlAllowed $location
            Validate-Boolean $section "enabled" $location
            $mode = (Get-Value $section "switchMode" "managed").ToLowerInvariant()
            if (@("managed", "system", "alttab", "windows") -notcontains $mode) {
                Add-Error "$location.switchMode 无效：$mode"
            }
            Validate-Number $section "waitSeconds" $location
            Validate-Number $section "previewSeconds" $location
            foreach ($key in @("previewMaxItems", "previewFontSize", "previewWidth")) {
                Validate-Number $section $key $location 0 -ExclusiveMinimum -Integer
            }
            if (Get-Boolean $section "enabled" $false) {
                $configuredCount = 0
                foreach ($key in @("closeHotkey", "nextHotkey", "previousHotkey")) {
                    $hotkey = Get-Value $section $key
                    if ($hotkey.Length -gt 0) {
                        $configuredCount++
                        Add-Hotkey $hotkey "$location.$key"
                    }
                }
                if ($configuredCount -eq 0) {
                    Add-Warning "$location 已启用但没有配置任何快捷键"
                }
            }
            continue
        }

        Add-Error "$location 是未知 section；当前仅支持 windowInfo 和 windowControl"
    }
}

function Report-HotkeyConflicts {
    $seen = @{}
    foreach ($item in $script:Hotkeys) {
        if ($seen.ContainsKey($item.Full)) {
            Add-Error "快捷键重复：'$($item.Hotkey)' ($($item.Location)) 与 $($seen[$item.Full])"
        }
        else {
            $seen[$item.Full] = "$($item.Hotkey) ($($item.Location))"
        }
    }

    for ($i = 0; $i -lt $script:Hotkeys.Count; $i++) {
        for ($j = $i + 1; $j -lt $script:Hotkeys.Count; $j++) {
            $first = $script:Hotkeys[$i]
            $second = $script:Hotkeys[$j]
            if ($first.Full -ne $second.Full -and $first.Core -eq $second.Core) {
                Add-Warning "快捷键可能重叠（通配/透传选项不同）：'$($first.Hotkey)' ($($first.Location)) 与 '$($second.Hotkey)' ($($second.Location))"
            }
            if ($first.Parts.Count -eq 1 -and $second.Parts.Count -gt 1 -and $first.Full -eq $second.Parts[0]) {
                Add-Warning "快捷键存在前缀键关系，需手工确认单键行为：'$($first.Hotkey)' ($($first.Location)) 与 '$($second.Hotkey)' ($($second.Location))"
            }
            elseif ($second.Parts.Count -eq 1 -and $first.Parts.Count -gt 1 -and $second.Full -eq $first.Parts[0]) {
                Add-Warning "快捷键存在前缀键关系，需手工确认单键行为：'$($second.Hotkey)' ($($second.Location)) 与 '$($first.Hotkey)' ($($first.Location))"
            }
        }
    }
}

$configDir = Join-Path $ProjectDir "config"
$apps = Read-IniDocument (Join-Path $configDir "apps.ini")
$ime = Read-IniDocument (Join-Path $configDir "ime.ini")
$keymap = Read-IniDocument (Join-Path $configDir "keymap.ini")
$winTools = Read-IniDocument (Join-Path $configDir "wintools.ini")

Validate-AppsConfig $apps
Validate-ImeConfig $ime
Validate-KeymapConfig $keymap
Validate-WinToolsConfig $winTools
Report-HotkeyConflicts

foreach ($warning in $script:Warnings) {
    Write-Warning $warning
}
foreach ($errorMessage in $script:Errors) {
    Write-Error $errorMessage -ErrorAction Continue
}

if ($script:Errors.Count -gt 0) {
    Write-Output "FAIL: 配置检查发现 $($script:Errors.Count) 个错误和 $($script:Warnings.Count) 个警告。"
    exit 1
}

Write-Output "PASS: 4 个 INI 文件结构、字段、取值、必填项和快捷键冲突检查通过（$($script:Warnings.Count) 个警告）。"
