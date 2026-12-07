param(
    [string] $TaskName = 'keyon'
)

$ErrorActionPreference = 'Stop'
if ($TaskName -notmatch '^[^\\/:*?"<>|]+$') {
    throw "Invalid scheduled task name '$TaskName'. Use a name without path separators or reserved filename characters."
}

$tasksToRemove = @(
    @{ Name = $TaskName; Path = '\' }
)
if ($TaskName -ieq 'keyon') {
    $tasksToRemove += @{ Name = 'keyon'; Path = '\keyon\' }
}
$removed = 0
$failures = @()

foreach ($taskInfo in $tasksToRemove) {
    $task = Get-ScheduledTask -TaskName $taskInfo.Name -TaskPath $taskInfo.Path -ErrorAction SilentlyContinue
    if (-not $task) {
        continue
    }

    try {
        Unregister-ScheduledTask -InputObject $task -Confirm:$false -ErrorAction Stop
        $removed += 1
        Write-Host "Removed scheduled task '$($taskInfo.Path)$($taskInfo.Name)'." -ForegroundColor Green
    }
    catch {
        $failures += "Could not remove '$($taskInfo.Path)$($taskInfo.Name)': $($_.Exception.Message)"
    }
}

if ($failures.Count -gt 0) {
    throw ($failures -join ' ')
}

if ($removed -eq 0) {
    Write-Host "No startup task '$TaskName' was installed for this account." -ForegroundColor Yellow
}
