$ErrorActionPreference = "Stop"

$projectDir = Split-Path -Parent $PSScriptRoot
$ahkPath = Join-Path $env:USERPROFILE "scoop\apps\autohotkey\current\v2\AutoHotkey64.exe"
$validatorScript = Join-Path $projectDir "scripts\validateConfig.ahk"
if (-not (Test-Path -LiteralPath $ahkPath)) {
    throw "AutoHotkey v2 was not found at the configured Scoop path."
}

$tempRoot = [IO.Path]::GetFullPath((Join-Path ([IO.Path]::GetTempPath()) ("keyon-config-validation-" + [Guid]::NewGuid().ToString("N"))))
$allowedTempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
if (-not $tempRoot.StartsWith($allowedTempRoot, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to create a fixture outside the system temporary directory."
}

New-Item -ItemType Directory -Path $tempRoot | Out-Null
$entryTestRoot = Join-Path $tempRoot "entry"
New-Item -ItemType Directory -Path $entryTestRoot | Out-Null
Copy-Item -LiteralPath (Join-Path $projectDir "keyon.ahk") -Destination $entryTestRoot
Copy-Item -LiteralPath (Join-Path $projectDir "lib") -Destination $entryTestRoot -Recurse
Copy-Item -LiteralPath (Join-Path $projectDir "config") -Destination $entryTestRoot -Recurse
$configRoot = Join-Path $entryTestRoot "config"
$entryTestScript = Join-Path $entryTestRoot "keyon.ahk"

function Set-FixtureConfig {
    param(
        [string] $Apps = "",
        [string] $Ime = "",
        [string] $WinTools = "",
        [string] $KeyMap = ""
    )

    [IO.File]::WriteAllText((Join-Path $configRoot "apps.ini"), $Apps, [Text.Encoding]::UTF8)
    [IO.File]::WriteAllText((Join-Path $configRoot "ime.ini"), $Ime, [Text.Encoding]::UTF8)
    [IO.File]::WriteAllText((Join-Path $configRoot "wintools.ini"), $WinTools, [Text.Encoding]::UTF8)
    [IO.File]::WriteAllText((Join-Path $configRoot "keymap.ini"), $KeyMap, [Text.Encoding]::UTF8)
}

function Invoke-Validator {
    param([string] $ConfigDirectory)

    $stdoutPath = Join-Path $tempRoot ("stdout-" + [Guid]::NewGuid().ToString("N") + ".txt")
    $stderrPath = Join-Path $tempRoot ("stderr-" + [Guid]::NewGuid().ToString("N") + ".txt")
    $process = Start-Process -FilePath $ahkPath -ArgumentList @("/ErrorStdOut", "`"$validatorScript`"", "`"$ConfigDirectory`"") -PassThru -Wait -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
    $text = ""
    if (Test-Path -LiteralPath $stdoutPath) { $text += Get-Content -LiteralPath $stdoutPath -Raw -Encoding UTF8 }
    if (Test-Path -LiteralPath $stderrPath) { $text += Get-Content -LiteralPath $stderrPath -Raw -Encoding UTF8 }
    return [pscustomobject]@{ ExitCode = $process.ExitCode; Text = $text }
}

function Invoke-EntryCheck {
    $stdoutPath = Join-Path $tempRoot ("entry-stdout-" + [Guid]::NewGuid().ToString("N") + ".txt")
    $stderrPath = Join-Path $tempRoot ("entry-stderr-" + [Guid]::NewGuid().ToString("N") + ".txt")
    $process = Start-Process -FilePath $ahkPath -ArgumentList @("/ErrorStdOut", "`"$entryTestScript`"", "--check") -PassThru -Wait -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
    $text = ""
    if (Test-Path -LiteralPath $stdoutPath) { $text += Get-Content -LiteralPath $stdoutPath -Raw -Encoding UTF8 }
    if (Test-Path -LiteralPath $stderrPath) { $text += Get-Content -LiteralPath $stderrPath -Raw -Encoding UTF8 }
    return [pscustomobject]@{ ExitCode = $process.ExitCode; Text = $text }
}

function Assert-Contains {
    param([string] $Text, [string] $Expected, [string] $Scenario)
    if ($Text.IndexOf($Expected, [StringComparison]::OrdinalIgnoreCase) -lt 0) {
        throw "$Scenario did not report expected location '$Expected'. Output: $Text"
    }
}

function Assert-NoEnvironmentPath {
    param([string] $Text, [string] $Scenario)
    if ($env:USERPROFILE -and $Text.IndexOf($env:USERPROFILE, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
        throw "$Scenario included an unrelated expanded environment path."
    }
}

try {
    $validCurrent = Invoke-EntryCheck
    if ($validCurrent.ExitCode -ne 0) {
        throw "The checked-in configuration failed --check. Output: $($validCurrent.Text)"
    }
    Assert-Contains $validCurrent.Text "PASS:" "Current configuration"
    Assert-NoEnvironmentPath $validCurrent.Text "Current configuration"
    $currentValidation = Invoke-Validator (Join-Path $projectDir "config")
    if ($currentValidation.ExitCode -ne 0) { throw "The checked-in configuration failed direct validation. Output: $($currentValidation.Text)" }
    Assert-Contains $currentValidation.Text "config\apps.ini:108 [datagrip] target:" "Missing target fallback"
    Assert-Contains $currentValidation.Text "本地启动目标不存在" "Missing target fallback"
    Write-Output "PASS: checked-in INI files validate (including safe target-path fallback)."

    Set-FixtureConfig -Apps @"
[invalidAtStartup]
enabled=invalid
hotkey=#z
winTitle=Editor
"@
    $entryBlocked = Invoke-EntryCheck
    if ($entryBlocked.ExitCode -eq 0) { throw "The application entry point did not block invalid configuration. Output: $($entryBlocked.Text)" }
    Assert-Contains $entryBlocked.Text "config\apps.ini:2 [invalidAtStartup] enabled:" "Startup blocking"
    Assert-NoEnvironmentPath $entryBlocked.Text "Startup blocking"
    Write-Output "PASS: entry-point --check returns nonzero and rejects invalid configuration before manager startup."

    Set-FixtureConfig -Apps @"
[editor]
enabled=true
hotkey=#z
winTitle=Editor
matchMode=regex
target=notepad.exe
"@
    $validFixture = Invoke-Validator $configRoot
    if ($validFixture.ExitCode -ne 0) { throw "Valid cross-file fixture failed. Output: $($validFixture.Text)" }
    Assert-Contains $validFixture.Text "PASS:" "Valid fixture"
    Write-Output "PASS: valid regex and supported fields are accepted."

    Set-FixtureConfig -Apps @"
[relativeExisting]
hotkey=#r
winTitle=Example
target=.\local.exe
"@
    [IO.File]::WriteAllText((Join-Path $entryTestRoot "local.exe"), "", [Text.Encoding]::UTF8)
    $relativeExisting = Invoke-Validator $configRoot
    if ($relativeExisting.ExitCode -ne 0) { throw "Relative target was resolved against the wrong script directory. Output: $($relativeExisting.Text)" }
    if ($relativeExisting.Text.IndexOf("[relativeExisting] target:", [StringComparison]::OrdinalIgnoreCase) -ge 0) {
        throw "Existing relative target was incorrectly reported missing. Output: $($relativeExisting.Text)"
    }
    Write-Output "PASS: relative paths resolve against the project directory for both startup and build checks."

    Set-FixtureConfig -Apps @"
[relativeTarget]
hotkey=#r
winTitle=Example
target=.\missing.exe
"@
    $relativeTarget = Invoke-Validator $configRoot
    if ($relativeTarget.ExitCode -ne 0) { throw "A missing relative target did not degrade safely. Output: $($relativeTarget.Text)" }
    Assert-Contains $relativeTarget.Text "config\apps.ini:4 [relativeTarget] target:" "Relative target fallback"
    Assert-Contains $relativeTarget.Text "本地启动目标不存在" "Relative target fallback"
    Assert-NoEnvironmentPath $relativeTarget.Text "Relative target fallback"
    Write-Output "PASS: missing relative paths degrade without echoing expanded paths."

    Set-FixtureConfig -Apps @"
[broken]
enabled=maybe
hotkey=#z
winTitle=Editor
"@
    $invalidValue = Invoke-Validator $configRoot
    if ($invalidValue.ExitCode -eq 0) { throw "Invalid boolean was accepted. Output: $($invalidValue.Text)" }
    Assert-Contains $invalidValue.Text "config\apps.ini:2 [broken] enabled:" "Invalid field value"
    Assert-Contains $invalidValue.Text "布尔值无效" "Chinese diagnostic rendering"
    Assert-NoEnvironmentPath $invalidValue.Text "Invalid field value"
    Write-Output "PASS: invalid field values identify file, line, section, and key."

    Set-FixtureConfig -Apps @"
[badRange]
hotkey=#z
winTitle=Editor
waitSeconds=121
"@
    $invalidRange = Invoke-Validator $configRoot
    if ($invalidRange.ExitCode -eq 0) { throw "Out-of-range numeric value was accepted. Output: $($invalidRange.Text)" }
    Assert-Contains $invalidRange.Text "config\apps.ini:4 [badRange] waitSeconds:" "Out-of-range number"
    Write-Output "PASS: numeric ranges are enforced without falling back to defaults."

    Set-FixtureConfig -Apps @"
[editor]
hotkey=#z
winTitle=Editor
hotkeyy=#x
"@
    $unknownField = Invoke-Validator $configRoot
    if ($unknownField.ExitCode -eq 0) { throw "Unknown field was accepted. Output: $($unknownField.Text)" }
    Assert-Contains $unknownField.Text "config\apps.ini:4 [editor] hotkeyy:" "Unknown field"
    Write-Output "PASS: unknown fields are rejected at their exact INI line."

    Set-FixtureConfig -Apps @"
[badRegex]
hotkey=#z
winTitle=[
matchMode=regex
"@
    $invalidRegex = Invoke-Validator $configRoot
    if ($invalidRegex.ExitCode -eq 0) { throw "Invalid regex was accepted. Output: $($invalidRegex.Text)" }
    Assert-Contains $invalidRegex.Text "config\apps.ini:3 [badRegex] winTitle:" "Invalid regex"
    Write-Output "PASS: invalid regex identifies the winTitle field."

    Set-FixtureConfig -Apps @"
[badHotkey]
hotkey=DefinitelyNotAKey
winTitle=Example
"@
    $invalidHotkey = Invoke-Validator $configRoot
    if ($invalidHotkey.ExitCode -eq 0) { throw "Invalid hotkey syntax was accepted. Output: $($invalidHotkey.Text)" }
    Assert-Contains $invalidHotkey.Text "config\apps.ini:2 [badHotkey] hotkey:" "Invalid hotkey syntax"
    Write-Output "PASS: invalid AHK hotkey syntax is rejected before startup."

    Set-FixtureConfig -Apps @"
[editor]
hotkey=#!x
winTitle=Editor
"@ -WinTools @"
[windowInfo]
enabled=true
hotkey=!#X
"@
    $conflict = Invoke-Validator $configRoot
    if ($conflict.ExitCode -eq 0) { throw "Overlapping hotkeys were accepted. Output: $($conflict.Text)" }
    Assert-Contains $conflict.Text "config\apps.ini:2 [editor] hotkey:" "Hotkey conflict"
    Assert-Contains $conflict.Text "config\wintools.ini:3 [windowInfo] hotkey:" "Hotkey conflict"
    Assert-NoEnvironmentPath $conflict.Text "Hotkey conflict"
    Write-Output "PASS: modifier order and key case do not bypass cross-file conflict detection."

    Set-FixtureConfig -Apps @"
[editor]
hotkey=*^x
winTitle=Editor
"@ -WinTools @"
[windowInfo]
enabled=true
hotkey=*!x
"@
    $wildcardConflict = Invoke-Validator $configRoot
    if ($wildcardConflict.ExitCode -eq 0) { throw "Overlapping wildcard hotkeys were accepted. Output: $($wildcardConflict.Text)" }
    Assert-Contains $wildcardConflict.Text "config\apps.ini:2 [editor] hotkey:" "Wildcard hotkey overlap"
    Assert-Contains $wildcardConflict.Text "config\wintools.ini:3 [windowInfo] hotkey:" "Wildcard hotkey overlap"
    Write-Output "PASS: wildcard hotkeys with a shared modifier combination are detected."

    Set-FixtureConfig -Apps @"
[editor]
hotkey=Esc & a
winTitle=Editor
"@ -Ime @"
[hotkey.other]
hotkey=^a
targetState=EN
"@
    $comboConflict = Invoke-Validator $configRoot
    if ($comboConflict.ExitCode -eq 0) { throw "A custom-combo overlap was accepted. Output: $($comboConflict.Text)" }
    Assert-Contains $comboConflict.Text "config\apps.ini:2 [editor] hotkey:" "Custom combo overlap"
    Assert-Contains $comboConflict.Text "config\ime.ini:2 [hotkey.other] hotkey:" "Custom combo overlap"
    Write-Output "PASS: custom-combo prefix/trigger overlaps are reported across files."

    Set-FixtureConfig -Apps @"
[editor]
hotkey=#x
winTitle=Editor
"@ -Ime @"
[general]
enabled=false
[hotkey.disabled]
hotkey=#x
targetState=EN
"@
    $disabledIme = Invoke-Validator $configRoot
    if ($disabledIme.ExitCode -ne 0) { throw "Disabled IME hotkeys were treated as active conflicts. Output: $($disabledIme.Text)" }
    Write-Output "PASS: disabled IME module hotkeys are excluded from active collision checks."
}
finally {
    $resolvedTempRoot = [IO.Path]::GetFullPath($tempRoot)
    if ($resolvedTempRoot.StartsWith($allowedTempRoot, [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $resolvedTempRoot)) {
        Remove-Item -LiteralPath $resolvedTempRoot -Recurse -Force
    }
}
