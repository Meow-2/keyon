function Add-KeyonXmlElement {
    param(
        [Parameter(Mandatory = $true)][System.Xml.XmlDocument] $Document,
        [Parameter(Mandatory = $true)][System.Xml.XmlElement] $Parent,
        [Parameter(Mandatory = $true)][string] $Name,
        [AllowEmptyString()][string] $Value = '',
        [Parameter(Mandatory = $true)][string] $Namespace
    )

    $element = $Document.CreateElement($Name, $Namespace)
    if ($Value -ne '') {
        $element.InnerText = $Value
    }
    [void]$Parent.AppendChild($element)
    return $element
}

function New-KeyonTaskXml {
    param(
        [Parameter(Mandatory = $true)][string] $ExecutablePath,
        [Parameter(Mandatory = $true)][string] $WorkingDirectory,
        [Parameter(Mandatory = $true)][string] $UserName,
        [Parameter(Mandatory = $true)][string] $UserSid,
        [Parameter(Mandatory = $true)][string] $RegisteredTaskPath
    )

    $namespace = 'http://schemas.microsoft.com/windows/2004/02/mit/task'
    $document = New-Object System.Xml.XmlDocument
    $declaration = $document.CreateXmlDeclaration('1.0', 'UTF-16', $null)
    [void]$document.AppendChild($declaration)

    $task = $document.CreateElement('Task', $namespace)
    $task.SetAttribute('version', '1.4')
    [void]$document.AppendChild($task)

    $registrationInfo = Add-KeyonXmlElement -Document $document -Parent $task -Name 'RegistrationInfo' -Namespace $namespace
    [void](Add-KeyonXmlElement -Document $document -Parent $registrationInfo -Name 'Author' -Value $UserName -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $registrationInfo -Name 'URI' -Value $RegisteredTaskPath -Namespace $namespace)

    $triggers = Add-KeyonXmlElement -Document $document -Parent $task -Name 'Triggers' -Namespace $namespace
    $logonTrigger = Add-KeyonXmlElement -Document $document -Parent $triggers -Name 'LogonTrigger' -Namespace $namespace
    [void](Add-KeyonXmlElement -Document $document -Parent $logonTrigger -Name 'Enabled' -Value 'true' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $logonTrigger -Name 'UserId' -Value $UserSid -Namespace $namespace)

    $principals = Add-KeyonXmlElement -Document $document -Parent $task -Name 'Principals' -Namespace $namespace
    $principal = $document.CreateElement('Principal', $namespace)
    $principal.SetAttribute('id', 'Author')
    [void]$principals.AppendChild($principal)
    [void](Add-KeyonXmlElement -Document $document -Parent $principal -Name 'UserId' -Value $UserSid -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $principal -Name 'LogonType' -Value 'InteractiveToken' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $principal -Name 'RunLevel' -Value 'LeastPrivilege' -Namespace $namespace)

    $settings = Add-KeyonXmlElement -Document $document -Parent $task -Name 'Settings' -Namespace $namespace
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'MultipleInstancesPolicy' -Value 'IgnoreNew' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'DisallowStartIfOnBatteries' -Value 'false' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'StopIfGoingOnBatteries' -Value 'false' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'AllowHardTerminate' -Value 'true' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'StartWhenAvailable' -Value 'false' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'RunOnlyIfNetworkAvailable' -Value 'false' -Namespace $namespace)
    $idleSettings = Add-KeyonXmlElement -Document $document -Parent $settings -Name 'IdleSettings' -Namespace $namespace
    [void](Add-KeyonXmlElement -Document $document -Parent $idleSettings -Name 'StopOnIdleEnd' -Value 'false' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $idleSettings -Name 'RestartOnIdle' -Value 'false' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'AllowStartOnDemand' -Value 'true' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'Enabled' -Value 'true' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'Hidden' -Value 'false' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'RunOnlyIfIdle' -Value 'false' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'DisallowStartOnRemoteAppSession' -Value 'false' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'UseUnifiedSchedulingEngine' -Value 'true' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'WakeToRun' -Value 'false' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'ExecutionTimeLimit' -Value 'PT0S' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $settings -Name 'Priority' -Value '7' -Namespace $namespace)

    $restartOnFailure = Add-KeyonXmlElement -Document $document -Parent $settings -Name 'RestartOnFailure' -Namespace $namespace
    [void](Add-KeyonXmlElement -Document $document -Parent $restartOnFailure -Name 'Interval' -Value 'PT1M' -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $restartOnFailure -Name 'Count' -Value '3' -Namespace $namespace)

    $actions = $document.CreateElement('Actions', $namespace)
    $actions.SetAttribute('Context', 'Author')
    [void]$task.AppendChild($actions)
    $exec = Add-KeyonXmlElement -Document $document -Parent $actions -Name 'Exec' -Namespace $namespace
    [void](Add-KeyonXmlElement -Document $document -Parent $exec -Name 'Command' -Value $ExecutablePath -Namespace $namespace)
    [void](Add-KeyonXmlElement -Document $document -Parent $exec -Name 'WorkingDirectory' -Value $WorkingDirectory -Namespace $namespace)

    return $document
}

function Write-KeyonTaskXml {
    param(
        [Parameter(Mandatory = $true)][System.Xml.XmlDocument] $Document,
        [Parameter(Mandatory = $true)][string] $Path
    )

    $settings = New-Object System.Xml.XmlWriterSettings
    $settings.Encoding = [System.Text.Encoding]::Unicode
    $settings.Indent = $true
    $settings.IndentChars = '  '
    $settings.NewLineChars = "`r`n"
    $settings.CloseOutput = $true

    $writer = [System.Xml.XmlWriter]::Create($Path, $settings)
    try {
        $Document.Save($writer)
    }
    finally {
        $writer.Dispose()
    }
}

function Invoke-KeyonSchtasks {
    param([Parameter(Mandatory = $true)][string[]] $Arguments)

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = & schtasks.exe @Arguments 2>&1
        $exitCode = $LASTEXITCODE
        return [pscustomobject]@{
            ExitCode = $exitCode
            Output = @($output | ForEach-Object { $_.ToString() })
        }
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
}
