# 构建和任务脚本由 Windows PowerShell 5.1 执行；检查编码与语法，不触发系统变更。
$ErrorActionPreference = 'Stop'
$projectDir = Split-Path -Parent $PSScriptRoot
$scriptPaths = @(Get-ChildItem (Join-Path $projectDir 'scripts') -Filter '*.ps1' -File | Select-Object -ExpandProperty FullName)
$scriptPaths += @(Get-ChildItem $PSScriptRoot -Filter '*.ps1' -File | Select-Object -ExpandProperty FullName)

foreach ($scriptPath in $scriptPaths) {
    $scriptBytes = [IO.File]::ReadAllBytes($scriptPath)
    # UTF-8 BOM 可防止 Windows PowerShell 5.1 按系统 ANSI 编码误读中文注释。
    if ($scriptBytes.Length -lt 3) {
        throw "$scriptPath must use UTF-8 with BOM for Windows PowerShell 5.1."
    }
    $bom = [BitConverter]::ToString($scriptBytes[0..2])
    if ($bom -ne 'EF-BB-BF') {
        throw "$scriptPath must use UTF-8 with BOM for Windows PowerShell 5.1."
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) {
        throw ($parseErrors | Out-String)
    }
    Write-Output "PASS: $([IO.Path]::GetFileName($scriptPath)) encoding and syntax."
}

if (Test-Path -LiteralPath (Join-Path $projectDir 'scripts\keyonTask.xml')) {
    throw 'The machine-specific scheduled task XML template must not be committed.'
}

Write-Output "PASS: startup task XML is generated at runtime (PowerShell $($PSVersionTable.PSVersion))."
