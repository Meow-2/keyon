function ConvertTo-KeyonFullPath {
    param([Parameter(Mandatory = $true)][string] $Path)

    return [System.IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($Path))
}

function Test-KeyonCommandLineScript {
    param(
        [AllowEmptyString()][string] $CommandLine,
        [Parameter(Mandatory = $true)][string] $ScriptPath
    )

    if ([string]::IsNullOrWhiteSpace($CommandLine)) {
        return $false
    }

    $normalizedPath = ConvertTo-KeyonFullPath $ScriptPath
    $escapedPath = [Regex]::Escape($normalizedPath)
    $pattern = '(?i)(?:^|\s)(?:"' + $escapedPath + '"|' + $escapedPath + ')(?=\s|$)'
    return [Regex]::IsMatch($CommandLine, $pattern)
}

function Test-KeyonProcessMatch {
    param(
        [Parameter(Mandatory = $true)][string] $ProcessName,
        [AllowEmptyString()][string] $ExecutablePath,
        [AllowEmptyString()][string] $CommandLine,
        [AllowEmptyString()][string] $OwnerSid,
        [Parameter(Mandatory = $true)][string] $CurrentUserSid,
        [string[]] $ExecutablePaths = @(),
        [string[]] $ScriptPaths = @()
    )

    if ([string]::IsNullOrWhiteSpace($OwnerSid) -or $OwnerSid -ne $CurrentUserSid) {
        return $false
    }

    if ($ExecutablePath) {
        $normalizedExecutable = ConvertTo-KeyonFullPath $ExecutablePath
        foreach ($candidatePath in $ExecutablePaths) {
            if ($candidatePath -and $normalizedExecutable -ieq (ConvertTo-KeyonFullPath $candidatePath)) {
                return $true
            }
        }
    }

    if ($ProcessName -notmatch '(?i)^AutoHotkey[^\\]*\.exe$') {
        return $false
    }

    foreach ($scriptPath in $ScriptPaths) {
        if ($scriptPath -and (Test-KeyonCommandLineScript -CommandLine $CommandLine -ScriptPath $scriptPath)) {
            return $true
        }
    }

    return $false
}

function Get-KeyonProcessOwnerSid {
    param([Parameter(Mandatory = $true)][Microsoft.Management.Infrastructure.CimInstance] $Process)

    try {
        $owner = Invoke-CimMethod -InputObject $Process -MethodName GetOwnerSid -ErrorAction Stop
        if ($owner.ReturnValue -eq 0) {
            return $owner.Sid
        }
    }
    catch {
        return $null
    }

    return $null
}

function Get-KeyonProcesses {
    param(
        [Parameter(Mandatory = $true)][string] $CurrentUserSid,
        [string[]] $ExecutablePaths = @(),
        [string[]] $ScriptPaths = @()
    )

    $candidateProcesses = Get-CimInstance -ClassName Win32_Process -ErrorAction Stop |
        Where-Object { $_.Name -ieq 'keyon.exe' -or $_.Name -match '(?i)^AutoHotkey[^\\]*\.exe$' }

    foreach ($candidate in $candidateProcesses) {
        # 先按完整路径/脚本参数筛选，再查询所有者，避免为其他 AutoHotkey 脚本做昂贵的账户查询。
        if (-not (Test-KeyonProcessMatch `
            -ProcessName $candidate.Name `
            -ExecutablePath $candidate.ExecutablePath `
            -CommandLine $candidate.CommandLine `
            -OwnerSid $CurrentUserSid `
            -CurrentUserSid $CurrentUserSid `
            -ExecutablePaths $ExecutablePaths `
            -ScriptPaths $ScriptPaths)) {
            continue
        }

        $ownerSid = Get-KeyonProcessOwnerSid -Process $candidate
        if ([string]::IsNullOrWhiteSpace($ownerSid)) {
            # 无法确认进程所属账户时，跳过未知进程。
            continue
        }

        if (Test-KeyonProcessMatch `
            -ProcessName $candidate.Name `
            -ExecutablePath $candidate.ExecutablePath `
            -CommandLine $candidate.CommandLine `
            -OwnerSid $ownerSid `
            -CurrentUserSid $CurrentUserSid `
            -ExecutablePaths $ExecutablePaths `
            -ScriptPaths $ScriptPaths) {
            $candidate
        }
    }
}

function Stop-KeyonProcesses {
    param(
        [Parameter(Mandatory = $true)][string] $CurrentUserSid,
        [string[]] $ExecutablePaths = @(),
        [string[]] $ScriptPaths = @()
    )

    $matches = @(Get-KeyonProcesses -CurrentUserSid $CurrentUserSid `
        -ExecutablePaths $ExecutablePaths -ScriptPaths $ScriptPaths)
    foreach ($process in $matches) {
        $liveProcess = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $($process.ProcessId)" -ErrorAction SilentlyContinue
        if (-not $liveProcess) {
            continue
        }

        $ownerSid = Get-KeyonProcessOwnerSid -Process $liveProcess
        if (-not (Test-KeyonProcessMatch `
            -ProcessName $liveProcess.Name `
            -ExecutablePath $liveProcess.ExecutablePath `
            -CommandLine $liveProcess.CommandLine `
            -OwnerSid $ownerSid `
            -CurrentUserSid $CurrentUserSid `
            -ExecutablePaths $ExecutablePaths `
            -ScriptPaths $ScriptPaths)) {
            continue
        }

        Write-Host "Stopping keyon process $($liveProcess.ProcessId) from '$($liveProcess.ExecutablePath)'..." -ForegroundColor Cyan
        try {
            Stop-Process -Id $liveProcess.ProcessId -Force -ErrorAction Stop
            Wait-Process -Id $liveProcess.ProcessId -Timeout 10 -ErrorAction SilentlyContinue
        }
        catch {
            $remaining = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $($liveProcess.ProcessId)" -ErrorAction SilentlyContinue
            if (-not $remaining -or -not (Test-KeyonProcessMatch `
                -ProcessName $remaining.Name `
                -ExecutablePath $remaining.ExecutablePath `
                -CommandLine $remaining.CommandLine `
                -OwnerSid (Get-KeyonProcessOwnerSid -Process $remaining) `
                -CurrentUserSid $CurrentUserSid `
                -ExecutablePaths $ExecutablePaths `
                -ScriptPaths $ScriptPaths)) {
                continue
            }
            throw "Could not stop the keyon process $($liveProcess.ProcessId). Close that keyon instance manually, then retry. Details: $_"
        }

        $remaining = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $($liveProcess.ProcessId)" -ErrorAction SilentlyContinue
        if ($remaining -and (Test-KeyonProcessMatch `
            -ProcessName $remaining.Name `
            -ExecutablePath $remaining.ExecutablePath `
            -CommandLine $remaining.CommandLine `
            -OwnerSid (Get-KeyonProcessOwnerSid -Process $remaining) `
            -CurrentUserSid $CurrentUserSid `
            -ExecutablePaths $ExecutablePaths `
            -ScriptPaths $ScriptPaths)) {
            throw "The keyon process $($liveProcess.ProcessId) is still running after the stop request. Close it manually, then retry."
        }
    }
}
