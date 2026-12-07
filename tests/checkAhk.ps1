param(
    [string] $ProjectDir = (Split-Path -Parent $PSScriptRoot),
    [string] $AutoHotkeyPath = (Join-Path $env:USERPROFILE "scoop\apps\autohotkey\current\v2\AutoHotkey64.exe")
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $AutoHotkeyPath -PathType Leaf)) {
    throw "找不到 AutoHotkey v2 解释器：$AutoHotkeyPath"
}

# 在唯一临时目录检查脚本副本，避免 #SingleInstance Force 影响正在运行的 keyon。
$tempDir = Join-Path ([IO.Path]::GetTempPath()) ("keyon-ahk-check-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tempDir | Out-Null
try {
    Copy-Item -LiteralPath (Join-Path $ProjectDir "keyon.ahk") -Destination $tempDir
    $libDir = Join-Path $tempDir "lib"
    $configDir = Join-Path $tempDir "config"
    New-Item -ItemType Directory -Path $libDir, $configDir | Out-Null
    Copy-Item -Path (Join-Path $ProjectDir "lib\*") -Destination $libDir -Recurse
    Copy-Item -Path (Join-Path $ProjectDir "config\*") -Destination $configDir -Recurse

    $checkScript = Join-Path $tempDir "keyon.ahk"
    $arguments = '/ErrorStdOut "' + $checkScript + '" --check'
    $stdoutPath = Join-Path $tempDir "stdout.txt"
    $stderrPath = Join-Path $tempDir "stderr.txt"
    $process = Start-Process -FilePath $AutoHotkeyPath -ArgumentList $arguments -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
    $details = ""
    if (Test-Path -LiteralPath $stdoutPath) {
        $details += [IO.File]::ReadAllText($stdoutPath)
    }
    if (Test-Path -LiteralPath $stderrPath) {
        $details += [IO.File]::ReadAllText($stderrPath)
    }
    if ($details.Length -gt 0) {
        Write-Output $details
    }
    if ($process.ExitCode -ne 0) {
        throw "AutoHotkey --check 失败，退出码：$($process.ExitCode)。$details"
    }
    Write-Output "PASS: AutoHotkey v2 脚本语法和当前配置加载（临时副本，无热键注册）。"
}
finally {
    Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
}
