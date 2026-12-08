$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'ADGroupGpo.Configuration.ps1')
. (Join-Path $root 'ADGroupGpo.Results.ps1')
$path = Join-Path $root 'Create-ADgroupAndGPO-GUI.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }

$source = Get-Content -LiteralPath $path -Raw
$xamlMatch = [regex]::Match($source, "(?s)\[xml\]\`$xaml = @'\r?\n(.*?)\r?\n'@")
if (-not $xamlMatch.Success) { throw 'XAML was not found.' }
[xml]$xaml = $xamlMatch.Groups[1].Value
foreach ($name in @('Mode', 'ServerOU', 'GroupOU', 'BrowseServerOU', 'BrowseGroupOU', 'EditorBrowseServerOU',
        'EditorBrowseGroupOU', 'LocalGroup', 'GroupTemplate', 'GpoTemplate',
        'RepairServer', 'ConfigFile', 'Browse', 'ConfigSummary', 'EditSelected', 'JobsGrid', 'EditorPath',
        'EditorNew', 'EditorOpen', 'EditorSave', 'EditorSaveAs', 'AddJob', 'RemoveJob', 'LogFile', 'Output', 'Preview', 'Apply', 'Status')) {
    if (-not $xaml.SelectSingleNode("//*[@Name='$name']")) { throw "Missing XAML control $name." }
}
$ns = New-Object System.Xml.XmlNamespaceManager($xaml.NameTable)
$ns.AddNamespace('w', 'http://schemas.microsoft.com/winfx/2006/xaml/presentation')
$directCombo = $xaml.SelectSingleNode("//w:ComboBox[@Name='LocalGroup']", $ns)
$editorCombo = $xaml.SelectSingleNode("//w:DataGridTemplateColumn[@Header='Local group']//w:ComboBox", $ns)
if (-not $directCombo -or -not $editorCombo -or $directCombo.IsEditable -ne 'True' -or
    $editorCombo.IsEditable -ne 'True' -or $directCombo.ItemsSource -ne '{DynamicResource LocalGroupChoices}' -or
    $editorCombo.ItemsSource -ne $directCombo.ItemsSource -or
    $editorCombo.Text -notmatch 'Binding LocalGroup.*Mode=TwoWay' -or $directCombo.Text -ne 'Administrators') {
    throw 'Local group fields must use editable dropdowns with the shared choices and two-way editor binding.'
}
foreach ($group in @('Administrators', 'Remote Desktop Users', 'Users', 'Backup Operators', 'Event Log Readers', 'Remote Management Users')) {
    if (-not $source.Contains("'$group'")) { throw "Missing local group choice '$group'." }
}

foreach ($name in @('Get-RunArguments', 'New-BackendCommand')) {
    $definition = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true)
    if (-not $definition) { throw "Missing function $name." }
    . ([scriptblock]::Create($definition.Extent.Text))
}

$temp = Join-Path ([System.IO.Path]::GetTempPath()) ("ad-gpo-gui-tests-" + [guid]::NewGuid())
$null = New-Item -ItemType Directory -Path $temp
try {
    $backend = Join-Path $temp 'mock backend.ps1'
    @'
[CmdletBinding(SupportsShouldProcess)]
param($ServerOU, $GroupOU, $LocalGroup, $GroupNameTemplate, $GpoNameTemplate, $RepairServer, $ConfigFile, $LogFile)
if ($ServerOU -eq 'STREAMS') {
    Write-Progress -Activity 'Loading mock module' -PercentComplete 50
    Write-Host 'Mock host message'
    Write-Warning 'Mock warning'
    $PSCmdlet.ShouldProcess('Mock server', 'Mock operation') | Out-Null
    return
}
if ($ServerOU -eq 'SWEDISH') {
    Write-Host 'Datorer att kontrollera: 2'
    Write-Warning "SRV1: Flera GPO:er heter 'Policy'."
    $PSCmdlet.ShouldProcess('SRV1 (OU=Servers)', "Konfigurera 'Group' i lokala gruppen 'Users' via 'Policy'") | Out-Null
    throw '1 server/dator(er) kunde inte konfigureras. Se varningarna ovan.'
}
if ($ServerOU -eq 'FAIL') {
    Write-Warning 'Mock failure detail'
    throw 'Mock backend failure'
}
[pscustomobject]@{
    ServerOU = $ServerOU
    GroupOU = $GroupOU
    LocalGroup = $LocalGroup
    GroupNameTemplate = $GroupNameTemplate
    GpoNameTemplate = $GpoNameTemplate
    RepairServer = $RepairServer
    ConfigFile = $ConfigFile
    LogFile = $LogFile
    WhatIf = [bool]$WhatIfPreference
} | ConvertTo-Json -Compress
'@ | Set-Content -LiteralPath $backend -Encoding UTF8

    $controls = @{
        Mode = [pscustomobject]@{ SelectedIndex = 0 }
        ServerOU = [pscustomobject]@{ Text = "OU=O'Brien,DC=example,DC=com" }
        GroupOU = [pscustomobject]@{ Text = 'OU=Groups,DC=example,DC=com' }
        LocalGroup = [pscustomobject]@{ Text = 'Remote Desktop Users' }
        GroupTemplate = [pscustomobject]@{ Text = 'RDP-{ServerName}' }
        GpoTemplate = [pscustomobject]@{ Text = 'RDP-{OUPath}{ServerName}' }
        RepairServer = [pscustomobject]@{ Text = 'SRV01' }
        ConfigFile = [pscustomobject]@{ Text = '' }
        LogFile = [pscustomobject]@{ Text = '' }
    }
    $executable = (Get-Process -Id $PID).Path
    $arguments = Get-RunArguments $true
    $encoded = New-BackendCommand $arguments
    $output = & $executable -NoProfile -NonInteractive -EncodedCommand $encoded
    if ($LASTEXITCODE -ne 0) { throw 'Mock preview failed.' }
    $result = $output | ConvertFrom-Json
    if ($result.ServerOU -ne $controls.ServerOU.Text -or $result.LocalGroup -ne 'Remote Desktop Users' -or
        $result.RepairServer -ne 'SRV01' -or -not $result.WhatIf -or $result.LogFile -ne '') {
        throw 'Direct preview arguments were not passed correctly.'
    }
    foreach ($group in @('Backup Operators', 'Custom Operators')) {
        $controls.LocalGroup.Text = $group
        $output = & $executable -NoProfile -NonInteractive -EncodedCommand (New-BackendCommand (Get-RunArguments $true))
        if ($LASTEXITCODE -ne 0 -or ($output | ConvertFrom-Json).LocalGroup -ne $group) {
            throw "Local group '$group' was not passed to the backend."
        }
    }

    foreach ($extension in @('json', 'xml')) {
        foreach ($group in @('Event Log Readers', 'Custom Operators', '')) {
            $job = New-GuiJob
            $job.ServerOU = 'OU=Servers,DC=example,DC=com'
            $job.GroupOU = 'OU=Groups,DC=example,DC=com'
            $job.LocalGroup = $group
            $file = Join-Path $temp "group.$extension"
            Save-GuiJobConfiguration $file @($job)
            $loaded = @(Read-GuiJobConfiguration $file)
            if ($loaded.Count -ne 1 -or $loaded[0].LocalGroup -ne $group) {
                throw "Local group '$group' was not preserved in $extension."
            }
        }
    }

    $controls.Mode.SelectedIndex = 1
    $controls.ConfigFile.Text = Join-Path $root 'examples/jobs.xml'
    $arguments = Get-RunArguments $false
    $output = & $executable -NoProfile -NonInteractive -EncodedCommand (New-BackendCommand $arguments)
    $result = $output | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0 -or $result.ConfigFile -ne $controls.ConfigFile.Text -or $result.WhatIf) {
        throw 'Configuration apply arguments were not passed correctly.'
    }

    $controls.ConfigFile.Text = Join-Path $temp 'missing.json'
    try { $null = Get-RunArguments $false; throw 'Missing config was accepted.' }
    catch { if ($_.Exception.Message -notmatch 'existing JSON or XML') { throw } }
    $controls.Mode.SelectedIndex = 2
    try { $null = Get-RunArguments $false; throw 'Editor tab was accepted as a run target.' }
    catch { if ($_.Exception.Message -notmatch 'Select the Single OU') { throw } }
    $controls.Mode.SelectedIndex = 0
    $controls.ServerOU.Text = ''
    try { $null = Get-RunArguments $false; throw 'Empty OU was accepted.' }
    catch { if ($_.Exception.Message -notmatch 'ServerOU is required') { throw } }

    $controls.ServerOU.Text = 'FAIL'
    $encoded = New-BackendCommand (Get-RunArguments $false)
    $errorFile = Join-Path $temp 'error.txt'
    $outputFile = Join-Path $temp 'output.txt'
    $process = Start-Process -FilePath $executable -Wait -PassThru `
        -ArgumentList @('-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded) `
        -RedirectStandardOutput $outputFile -RedirectStandardError $errorFile
    if ($process.ExitCode -eq 0 -or (Get-Content -LiteralPath $errorFile -Raw) -notmatch 'Mock backend failure' -or
        (Get-Content -LiteralPath $outputFile -Raw) -notmatch 'Mock failure detail') {
        throw 'Backend failure was not reported.'
    }

    $controls.ServerOU.Text = 'STREAMS'
    $encoded = New-BackendCommand (Get-RunArguments $true)
    $process = Start-Process -FilePath $executable -Wait -PassThru `
        -ArgumentList @('-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded) `
        -RedirectStandardOutput $outputFile -RedirectStandardError $errorFile
    $output = Get-Content -LiteralPath $outputFile -Raw
    $errors = Get-Content -LiteralPath $errorFile -Raw
    if ($process.ExitCode -ne 0 -or $errors -or $output -notmatch 'Mock host message' -or
        $output -notmatch 'Mock warning' -or $output -notmatch 'Mock operation' -or
        $output -notmatch 'Mock server') {
        throw "Backend streams were not reported correctly. Output: $output Errors: $errors"
    }
    $controls.ServerOU.Text = 'SWEDISH'
    $encoded = New-BackendCommand (Get-RunArguments $true)
    $process = Start-Process -FilePath $executable -Wait -PassThru `
        -ArgumentList @('-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded) `
        -RedirectStandardOutput $outputFile -RedirectStandardError $errorFile
    $rows = @(Convert-GuiResultRows -Output (Get-Content -LiteralPath $outputFile -Raw) `
        -Errors (Get-Content -LiteralPath $errorFile -Raw))
    if ($process.ExitCode -eq 0 -or @($rows | Where-Object Message -eq 'Computers to check: 2').Count -ne 1 -or
        @($rows | Where-Object { $_.Type -eq 'Warning' -and $_.Message -eq "SRV1: Multiple GPOs are named 'Policy'." }).Count -ne 1 -or
        @($rows | Where-Object { $_.Type -eq 'Preview' -and $_.Message -match 'Configure.*local group' }).Count -ne 1 -or
        @($rows | Where-Object { $_.Type -eq 'Error' -and $_.Message -match '1 computer\(s\) could not be configured' }).Count -ne 1) {
        throw "Swedish backend streams were not converted to English rows: $($rows | Out-String)"
    }
    'GUI argument and backend tests passed.'
}
finally {
    Remove-Item -LiteralPath $temp -Recurse -Force
}
