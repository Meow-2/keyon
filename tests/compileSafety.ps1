$ErrorActionPreference = 'Stop'
$projectDir = Split-Path -Parent $PSScriptRoot
. (Join-Path $projectDir 'scripts\keyonProcess.ps1')

$currentSid = 'CURRENT-USER-SID'
$installDir = 'C:\Apps\keyon'
$executable = Join-Path $installDir 'keyon.exe'
$script = Join-Path $installDir 'keyon.ahk'
$passed = 0

function Assert-KeyonMatch {
    param([string] $Name, [bool] $Actual, [bool] $Expected)
    if ($Actual -ne $Expected) {
        throw "FAIL: $Name expected $Expected but got $Actual."
    }
    $script:passed += 1
    Write-Output "PASS: $Name"
}

Assert-KeyonMatch 'same-user compiled keyon at exact install path' (
    Test-KeyonProcessMatch -ProcessName 'keyon.exe' -ExecutablePath $executable -CommandLine '"C:\Apps\keyon\keyon.exe"' `
        -OwnerSid $currentSid -CurrentUserSid $currentSid -ExecutablePaths @($executable)) $true

Assert-KeyonMatch 'same-name executable from another directory' (
    Test-KeyonProcessMatch -ProcessName 'keyon.exe' -ExecutablePath 'C:\Other\keyon.exe' -CommandLine 'C:\Other\keyon.exe' `
        -OwnerSid $currentSid -CurrentUserSid $currentSid -ExecutablePaths @($executable)) $false

Assert-KeyonMatch 'AutoHotkey process whose argument is the exact keyon script' (
    Test-KeyonProcessMatch -ProcessName 'AutoHotkey64.exe' -ExecutablePath 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe' `
        -CommandLine '"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe" "C:\Apps\keyon\keyon.ahk"' `
        -OwnerSid $currentSid -CurrentUserSid $currentSid -ScriptPaths @($script)) $true

Assert-KeyonMatch 'script path with a suffix is not an exact match' (
    Test-KeyonProcessMatch -ProcessName 'AutoHotkey64.exe' -ExecutablePath 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe' `
        -CommandLine '"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe" "C:\Apps\keyon\keyon.ahk.bak"' `
        -OwnerSid $currentSid -CurrentUserSid $currentSid -ScriptPaths @($script)) $false

Assert-KeyonMatch 'same install path owned by another account' (
    Test-KeyonProcessMatch -ProcessName 'keyon.exe' -ExecutablePath $executable -CommandLine 'keyon.exe' `
        -OwnerSid 'OTHER-USER-SID' -CurrentUserSid $currentSid -ExecutablePaths @($executable)) $false

Assert-KeyonMatch 'legacy process name is not treated as keyon identity' (
    Test-KeyonProcessMatch -ProcessName 'MuxKey.exe' -ExecutablePath 'C:\Old\MuxKey.exe' -CommandLine 'MuxKey.exe' `
        -OwnerSid $currentSid -CurrentUserSid $currentSid -ExecutablePaths @($executable) -ScriptPaths @($script)) $false

$ahkBase = $env:KEYON_AHK_BASE
if ([string]::IsNullOrWhiteSpace($ahkBase)) {
    $ahkBase = Join-Path $env:USERPROFILE 'scoop\apps\autohotkey\current\v2\AutoHotkey64.exe'
}
if (-not (Test-Path -LiteralPath $ahkBase -PathType Leaf)) {
    throw "Runtime process check requires AutoHotkey v2. Set KEYON_AHK_BASE or install it at '$ahkBase'."
}

$testDirectory = Join-Path $env:TEMP ('keyon-process-check-' + [Guid]::NewGuid().ToString('N'))
$testScriptPath = Join-Path $testDirectory 'keyon.ahk'
$ahkProcess = $null
$runtimeSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
try {
    New-Item -ItemType Directory -Path $testDirectory -Force | Out-Null
    [IO.File]::WriteAllText($testScriptPath, "#Requires AutoHotkey v2.0`r`nPersistent(true)`r`nSleep(60000)`r`n", (New-Object System.Text.UTF8Encoding($false)))
    $ahkProcess = Start-Process -FilePath $ahkBase -ArgumentList ('"' + $testScriptPath + '"') -PassThru
    Start-Sleep -Milliseconds 800
    $runningKeyon = @(Get-KeyonProcesses -CurrentUserSid $runtimeSid `
        -ExecutablePaths @((Join-Path $testDirectory 'keyon.exe')) -ScriptPaths @($testScriptPath))
    if (-not ($runningKeyon | Where-Object { $_.ProcessId -eq $ahkProcess.Id })) {
        throw 'The exact current-user AutoHotkey script process was not detected.'
    }

    Stop-KeyonProcesses -CurrentUserSid $runtimeSid -ScriptPaths @($testScriptPath)
    $remainingKeyon = @(Get-KeyonProcesses -CurrentUserSid $runtimeSid -ScriptPaths @($testScriptPath))
    if ($remainingKeyon.Count -gt 0) {
        throw 'The exact test keyon process remained after the stop request.'
    }
    $passed += 1
    Write-Output 'PASS: live exact-path AutoHotkey process detected and stopped.'
}
finally {
    if ($ahkProcess) {
        Stop-KeyonProcesses -CurrentUserSid $runtimeSid -ScriptPaths @($testScriptPath)
        $child = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $($ahkProcess.Id)" -ErrorAction SilentlyContinue
        if ($child -and $child.Name -match '(?i)^AutoHotkey[^\\]*\.exe$' -and
            (Test-KeyonCommandLineScript -CommandLine $child.CommandLine -ScriptPath $testScriptPath)) {
            Stop-Process -Id $ahkProcess.Id -Force -ErrorAction SilentlyContinue
        }
    }
    if (Test-Path -LiteralPath $testDirectory) {
        [IO.Directory]::Delete($testDirectory, $true)
    }
}

Write-Output "PASS: $passed process identity and cleanup checks."
