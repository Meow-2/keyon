$ErrorActionPreference = 'Stop'
$projectDir = Split-Path -Parent $PSScriptRoot
$enableScript = Join-Path $projectDir 'scripts\enableAutoStartup.ps1'
$disableScript = Join-Path $projectDir 'scripts\disableAutoStartup.ps1'
$executablePath = [System.IO.Path]::GetFullPath((Join-Path $projectDir 'keyon.exe'))
$taskName = 'keyon-quality7-' + [Guid]::NewGuid().ToString('N')
$taskPath = "\$taskName"
$xmlFixture = Join-Path ([System.IO.Path]::GetTempPath()) ("keyon-xml-test-" + [Guid]::NewGuid().ToString('N') + '.xml')
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$powerShell = Join-Path $PSHOME 'powershell.exe'
. (Join-Path $projectDir 'scripts\keyonTaskXml.ps1')

if (-not (Test-Path -LiteralPath $executablePath -PathType Leaf)) {
    throw "Validation requires the built executable: $executablePath"
}

try {
    $fixtureExecutable = 'C:\QA\Key & on.exe'
    $fixtureDirectory = 'C:\QA\Key & on'
    $fixtureDocument = New-KeyonTaskXml -ExecutablePath $fixtureExecutable -WorkingDirectory $fixtureDirectory `
        -UserName 'QA & User' -UserSid $identity.User.Value -RegisteredTaskPath $taskPath
    Write-KeyonTaskXml -Document $fixtureDocument -Path $xmlFixture
    $fixtureBytes = [IO.File]::ReadAllBytes($xmlFixture)
    if ($fixtureBytes.Length -lt 2 -or $fixtureBytes[0] -ne 0xFF -or $fixtureBytes[1] -ne 0xFE) {
        throw 'Generated task XML is not UTF-16 little-endian with a BOM.'
    }
    $fixtureXml = New-Object System.Xml.XmlDocument
    $fixtureXml.Load($xmlFixture)
    $fixtureNamespace = New-Object System.Xml.XmlNamespaceManager($fixtureXml.NameTable)
    $fixtureNamespace.AddNamespace('task', 'http://schemas.microsoft.com/windows/2004/02/mit/task')
    if ($fixtureXml.SelectSingleNode('/task:Task/task:Actions/task:Exec/task:Command', $fixtureNamespace).InnerText -cne $fixtureExecutable) {
        throw 'Task XML did not preserve and escape the executable path.'
    }
    if ($fixtureXml.SelectSingleNode('/task:Task/task:RegistrationInfo/task:Author', $fixtureNamespace).InnerText -cne 'QA & User') {
        throw 'Task XML did not preserve and escape the author name.'
    }
    Write-Output 'PASS: generated task XML is UTF-16 LE and correctly escapes XML values.'

    & $powerShell -NoProfile -ExecutionPolicy Bypass -File $enableScript -TaskName $taskName
    if ($LASTEXITCODE -ne 0) {
        throw "Temporary task import failed with exit code $LASTEXITCODE."
    }

    $xmlLines = & schtasks.exe /Query /TN $taskPath /XML 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Could not query the imported task '$taskPath' (exit code $LASTEXITCODE)."
    }
    [xml]$taskXml = [string]::Join("`n", [string[]]$xmlLines)
    $namespace = New-Object System.Xml.XmlNamespaceManager($taskXml.NameTable)
    $namespace.AddNamespace('task', 'http://schemas.microsoft.com/windows/2004/02/mit/task')

    $userId = $taskXml.SelectSingleNode('/task:Task/task:Principals/task:Principal/task:UserId', $namespace).InnerText
    $runLevelNode = $taskXml.SelectSingleNode('/task:Task/task:Principals/task:Principal/task:RunLevel', $namespace)
    $logonType = $taskXml.SelectSingleNode('/task:Task/task:Principals/task:Principal/task:LogonType', $namespace).InnerText
    $command = $taskXml.SelectSingleNode('/task:Task/task:Actions/task:Exec/task:Command', $namespace).InnerText
    $workingDirectory = $taskXml.SelectSingleNode('/task:Task/task:Actions/task:Exec/task:WorkingDirectory', $namespace).InnerText
    $triggerUserId = $taskXml.SelectSingleNode('/task:Task/task:Triggers/task:LogonTrigger/task:UserId', $namespace).InnerText

    if ($userId -ne $identity.User.Value -or ($triggerUserId -ne $identity.User.Value -and $triggerUserId -ine $identity.Name)) {
        throw "Imported task is not bound to the current account SID. Principal=$userId; trigger=$triggerUserId"
    }
    $scheduledTask = Get-ScheduledTask -TaskName $taskName -TaskPath '\'
    $runLevel = $scheduledTask.Principal.RunLevel.ToString()
    $effectiveLogonType = $scheduledTask.Principal.LogonType.ToString()
    if (($runLevel -ne 'Limited' -and $runLevel -ne 'LeastPrivilege') -or
        ($effectiveLogonType -ne 'Interactive' -and $effectiveLogonType -ne 'InteractiveToken')) {
        throw "Imported task has an unexpected security context. RunLevel=$runLevel; LogonType=$effectiveLogonType"
    }
    if ($runLevelNode -and $runLevelNode.InnerText -ne 'LeastPrivilege') {
        throw "Imported XML set an unexpected RunLevel: $($runLevelNode.InnerText)"
    }
    if ([System.IO.Path]::GetFullPath($command) -ine $executablePath) {
        throw "Imported action points to '$command', expected '$executablePath'."
    }
    if ([System.IO.Path]::GetFullPath($workingDirectory) -ine $projectDir) {
        throw "Imported working directory is '$workingDirectory', expected '$projectDir'."
    }

    Write-Output "PASS: imported $taskPath for current SID $userId at least privilege."
    Write-Output "PASS: action=$command; working directory=$workingDirectory"

    & $powerShell -NoProfile -ExecutionPolicy Bypass -File $enableScript -TaskName $taskName
    if ($LASTEXITCODE -ne 0) {
        throw "Re-importing the same task for upgrade failed with exit code $LASTEXITCODE."
    }
    $upgradeQuery = Get-ScheduledTask -TaskName $taskName -TaskPath '\' -ErrorAction SilentlyContinue
    if (-not $upgradeQuery) {
        throw "The task '$taskPath' was missing after the upgrade re-import."
    }
    Write-Output 'PASS: re-import updates the same task path for upgrades.'

    & $powerShell -NoProfile -ExecutionPolicy Bypass -File $disableScript -TaskName $taskName
    if ($LASTEXITCODE -ne 0) {
        throw "Removing the temporary task failed with exit code $LASTEXITCODE."
    }
    $uninstallQuery = Get-ScheduledTask -TaskName $taskName -TaskPath '\' -ErrorAction SilentlyContinue
    if ($uninstallQuery) {
        throw "The task '$taskPath' still exists after uninstall."
    }
    Write-Output 'PASS: uninstall removes the installed task.'

    & $powerShell -NoProfile -ExecutionPolicy Bypass -File $disableScript -TaskName $taskName
    if ($LASTEXITCODE -ne 0) {
        throw "Repeating uninstall failed with exit code $LASTEXITCODE."
    }
    Write-Output 'PASS: uninstall is safe to repeat.'
}
finally {
    $finalTask = Get-ScheduledTask -TaskName $taskName -TaskPath '\' -ErrorAction SilentlyContinue
    if ($finalTask) {
        Unregister-ScheduledTask -InputObject $finalTask -Confirm:$false -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $xmlFixture) {
        Remove-Item -LiteralPath $xmlFixture -Force -ErrorAction SilentlyContinue
    }
}
