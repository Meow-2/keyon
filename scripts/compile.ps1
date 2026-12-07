# 编译 keyon.ahk：仅停止当前用户从本安装目录启动的 keyon，再替换并重启。
param(
    [switch] $BuildOnly
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'keyonProcess.ps1')

function Resolve-KeyonTool {
    param(
        [string] $OverridePath,
        [string[]] $CandidatePaths,
        [Parameter(Mandatory = $true)][string] $ToolName,
        [Parameter(Mandatory = $true)][string] $EnvironmentVariable
    )

    if (-not [string]::IsNullOrWhiteSpace($OverridePath)) {
        $resolvedOverride = ConvertTo-KeyonFullPath $OverridePath
        if (Test-Path -LiteralPath $resolvedOverride -PathType Leaf) {
            return $resolvedOverride
        }
        throw "$EnvironmentVariable points to a missing $ToolName file: $resolvedOverride"
    }

    foreach ($candidatePath in $CandidatePaths) {
        if ($candidatePath -and (Test-Path -LiteralPath $candidatePath -PathType Leaf)) {
            return (ConvertTo-KeyonFullPath $candidatePath)
        }
    }

    throw "$ToolName was not found. Set the current user's $EnvironmentVariable environment variable to its full path, then reopen PowerShell."
}

function Get-KeyonToolPaths {
    $scoopRoots = @()
    if (-not [string]::IsNullOrWhiteSpace($env:SCOOP)) {
        $scoopRoots += $env:SCOOP
    }
    if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) {
        $scoopRoots += (Join-Path $env:USERPROFILE 'scoop')
    }
    $scoopRoots = @($scoopRoots | Select-Object -Unique)

    $compilerCandidates = @(
        foreach ($root in $scoopRoots) {
            Join-Path $root 'apps\autohotkey\current\Compiler\Ahk2Exe.exe'
        }
    )
    $baseCandidates = @(
        foreach ($root in $scoopRoots) {
            Join-Path $root 'apps\autohotkey\current\v2\AutoHotkey64.exe'
        }
    )

    return @{
        Compiler = Resolve-KeyonTool -OverridePath $env:KEYON_AHK_COMPILER `
            -CandidatePaths $compilerCandidates -ToolName 'AutoHotkey compiler' -EnvironmentVariable 'KEYON_AHK_COMPILER'
        Base = Resolve-KeyonTool -OverridePath $env:KEYON_AHK_BASE `
            -CandidatePaths $baseCandidates -ToolName 'AutoHotkey v2 base executable' -EnvironmentVariable 'KEYON_AHK_BASE'
    }
}

function Replace-KeyonExecutable {
    param([Parameter(Mandatory = $true)][string] $BuildFile, [Parameter(Mandatory = $true)][string] $OutputFile)

    try {
        Move-Item -LiteralPath $BuildFile -Destination $OutputFile -Force -ErrorAction Stop
    }
    catch {
        throw ('Could not replace "{0}". If it is installed in a protected directory, run this script from an account that can write there; if another account is running this exact installation, close that keyon instance first. Details: {1}' -f $OutputFile, $_.Exception.Message)
    }
}

function Update-KeyonShortcut {
    param([Parameter(Mandatory = $true)][string] $ExecutablePath, [Parameter(Mandatory = $true)][string] $WorkingDirectory)

    try {
        $programsDir = [Environment]::GetFolderPath([Environment+SpecialFolder]::Programs)
        if ([string]::IsNullOrWhiteSpace($programsDir)) {
            throw 'Cannot resolve the current user Start Menu Programs folder.'
        }
        New-Item -ItemType Directory -Path $programsDir -Force | Out-Null
        $shortcutPath = Join-Path $programsDir 'Keyon.lnk'
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($shortcutPath)
        $shortcut.TargetPath = $ExecutablePath
        $shortcut.WorkingDirectory = $WorkingDirectory
        $shortcut.Arguments = ''
        $shortcut.IconLocation = "$ExecutablePath,0"
        $shortcut.Description = 'Keyon'
        $shortcut.Save()
        Write-Host "Start Menu shortcut updated: $shortcutPath" -ForegroundColor Green
    }
    catch {
        Write-Warning "Failed to update the current user's Start Menu shortcut: $_"
    }
}

function Start-KeyonExecutable {
    param([Parameter(Mandatory = $true)][string] $ExecutablePath, [Parameter(Mandatory = $true)][string] $WorkingDirectory)

    try {
        Start-Process -FilePath $ExecutablePath -WorkingDirectory $WorkingDirectory -ErrorAction Stop
        Write-Host 'keyon started.' -ForegroundColor Green
    }
    catch {
        throw ('The executable was built, but keyon could not start. Run "{0}" manually. Details: {1}' -f $ExecutablePath, $_.Exception.Message)
    }
}

$projectDir = ConvertTo-KeyonFullPath (Split-Path -Parent $PSScriptRoot)
$sourceFile = Join-Path $projectDir 'keyon.ahk'
$outputFile = Join-Path $projectDir 'keyon.exe'
$buildFile = Join-Path $projectDir ('.keyon-build-' + [Guid]::NewGuid().ToString('N') + '.exe')

if (-not (Test-Path -LiteralPath $sourceFile -PathType Leaf)) {
    throw "Source file not found: $sourceFile"
}

$tools = Get-KeyonToolPaths
Write-Host "Compiler: $($tools.Compiler)" -ForegroundColor Green
Write-Host "Base file: $($tools.Base)" -ForegroundColor Green
Write-Host "Source file: $sourceFile" -ForegroundColor Green
Write-Host "Output file: $outputFile" -ForegroundColor Green

$previousExecutables = @($outputFile)
$previousScripts = @($sourceFile)
if (-not [string]::IsNullOrWhiteSpace($env:KEYON_PREVIOUS_INSTALL_DIR)) {
    $previousInstallDir = ConvertTo-KeyonFullPath $env:KEYON_PREVIOUS_INSTALL_DIR
    $previousExecutables += Join-Path $previousInstallDir 'keyon.exe'
    $previousScripts += Join-Path $previousInstallDir 'keyon.ahk'
    Write-Host "Also checking the explicitly configured previous install directory: $previousInstallDir" -ForegroundColor Yellow
}

try {
    Write-Host 'Compiling keyon.ahk...' -ForegroundColor Cyan
    $arguments = '/in "' + $sourceFile + '" /out "' + $buildFile + '" /base "' + $tools.Base + '"'
    $compiler = Start-Process -FilePath $tools.Compiler -ArgumentList $arguments -Wait -PassThru -NoNewWindow
    if ($compiler.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $buildFile -PathType Leaf)) {
        throw "Compilation failed (exit code $($compiler.ExitCode)). Check the AutoHotkey compiler output and the configured base executable."
    }
    Write-Host 'Compilation succeeded.' -ForegroundColor Green

    $currentUserSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    Stop-KeyonProcesses -CurrentUserSid $currentUserSid `
        -ExecutablePaths $previousExecutables -ScriptPaths $previousScripts

    Replace-KeyonExecutable -BuildFile $buildFile -OutputFile $outputFile

    if ($BuildOnly) {
        Write-Host 'BuildOnly requested; shortcut update and automatic launch were skipped.' -ForegroundColor Yellow
    }
    else {
        # 开始菜单快捷方式写入当前账户，失败时保留可执行文件并显示警告。
        Update-KeyonShortcut -ExecutablePath $outputFile -WorkingDirectory $projectDir

        Write-Host 'Starting keyon.exe...' -ForegroundColor Cyan
        Start-KeyonExecutable -ExecutablePath $outputFile -WorkingDirectory $projectDir

        Write-Host 'Done.' -ForegroundColor Green
    }
}
catch {
    if (Test-Path -LiteralPath $buildFile) {
        Remove-Item -LiteralPath $buildFile -Force -ErrorAction SilentlyContinue
    }
    throw
}
