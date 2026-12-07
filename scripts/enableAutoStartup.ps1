param(
    [string] $TaskName = 'keyon'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'keyonTaskXml.ps1')

if ($TaskName -notmatch '^[^\\/:*?"<>|]+$') {
    throw "Invalid scheduled task name '$TaskName'. Use a name without path separators or reserved filename characters."
}

$projectDir = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$executablePath = Join-Path $projectDir 'keyon.exe'
if (-not (Test-Path -LiteralPath $executablePath -PathType Leaf)) {
    throw "keyon.exe was not found at '$executablePath'. Run scripts\compile.bat first."
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$taskPath = "\$TaskName"
$tempXml = Join-Path ([System.IO.Path]::GetTempPath()) ("keyon-task-" + [Guid]::NewGuid().ToString('N') + '.xml')

try {
    $document = New-KeyonTaskXml `
        -ExecutablePath ([System.IO.Path]::GetFullPath($executablePath)) `
        -WorkingDirectory $projectDir `
        -UserName $identity.Name `
        -UserSid $identity.User.Value `
        -RegisteredTaskPath $taskPath
    Write-KeyonTaskXml -Document $document -Path $tempXml

    # XML 使用当前账户 SID、交互令牌和最低权限；导入不请求管理员权限或保存密码。
    $createResult = Invoke-KeyonSchtasks -Arguments @('/Create', '/TN', $taskPath, '/XML', $tempXml, '/F')
    if ($createResult.ExitCode -ne 0) {
        throw "Task Scheduler rejected '$taskPath' (schtasks exit code $($createResult.ExitCode)): $($createResult.Output -join ' '). Check that the current account can register its own interactive task."
    }
    Write-Host "Installed logon task '$taskPath' for $($identity.Name) with least privilege." -ForegroundColor Green

    if ($TaskName -ieq 'keyon') {
        $legacyTask = Get-ScheduledTask -TaskName 'keyon' -TaskPath '\keyon\' -ErrorAction SilentlyContinue
        if ($legacyTask) {
            try {
                Unregister-ScheduledTask -InputObject $legacyTask -Confirm:$false -ErrorAction Stop
                Write-Host "Removed legacy task '\keyon\keyon'." -ForegroundColor Green
            }
            catch {
                Write-Warning "The new task is installed, but the legacy task '\keyon\keyon' could not be removed: $($_.Exception.Message). Run scripts\disableAutoStartup.bat once with an account that can delete that old task, then enable startup again."
            }
        }
    }
}
finally {
    if (Test-Path -LiteralPath $tempXml) {
        Remove-Item -LiteralPath $tempXml -Force -ErrorAction SilentlyContinue
    }
}
