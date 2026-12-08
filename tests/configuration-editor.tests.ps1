$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'ADGroupGpo.Configuration.ps1')

$backendPath = Join-Path $root 'Create-ADgroupAndGPO.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($backendPath, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
$reader = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Read-JobConfiguration'
}, $true)
. ([scriptblock]::Create($reader.Extent.Text))

function Assert-Fails([scriptblock]$Action, [string]$Pattern) {
    try { & $Action | Out-Null }
    catch {
        if ($_.Exception.Message -notmatch $Pattern) { throw }
        return
    }
    throw "Expected error matching '$Pattern'."
}

$temp = Join-Path ([System.IO.Path]::GetTempPath()) ("ad-gpo-editor-tests-" + [guid]::NewGuid())
$null = New-Item -ItemType Directory -Path $temp
try {
    foreach ($extension in @('json', 'xml')) {
        $jobs = @(Read-GuiJobConfiguration (Join-Path $root "examples/jobs.$extension"))
        if ($jobs.Count -ne 2 -or $jobs[0].LocalGroup -ne '' -or $jobs[1].LocalGroup -ne 'Remote Desktop Users') {
            throw "Incorrect $extension input."
        }
        $summary = Get-GuiJobSummary $jobs
        if ($summary -notmatch 'Administrators \(default\)' -or $summary -notmatch 'Remote Desktop Users' -or
            $summary -notmatch 'OU=Workstations') { throw 'Incorrect job summary.' }
    }

    $job1 = New-GuiJob
    $job1.ServerOU = "OU=Servers & $([char]0x00e4),DC=example,DC=com"
    $job1.GroupOU = 'OU=Groups,DC=example,DC=com'
    $job1.LocalGroup = 'Operators'
    $job1.RepairServer = 'SRV01'
    $job2 = New-GuiJob
    $job2.ServerOU = 'OU=Workstations,DC=example,DC=com'
    $job2.GroupOU = 'OU=OtherGroups,DC=example,DC=com'
    $job2.GroupNameTemplate = 'SEC-{ServerName}-RDP'
    $job2.GpoNameTemplate = 'GPO-{ServerName}-RDP'
    $jobs = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
    $jobs.Add($job1)
    $jobs.Add($job2)

    foreach ($extension in @('json', 'xml')) {
        $file = Join-Path $temp "jobs.$extension"
        Save-GuiJobConfiguration $file $jobs
        $loaded = @(Read-GuiJobConfiguration $file)
        $backendJobs = @(Read-JobConfiguration $file)
        if ($loaded.Count -ne 2 -or $backendJobs.Count -ne 2 -or
            $loaded[0].ServerOU -ne $job1.ServerOU -or $loaded[0].RepairServer -ne 'SRV01' -or
            $backendJobs[0].LocalGroup -ne 'Operators' -or $backendJobs[1].GroupNameTemplate -ne $job2.GroupNameTemplate) {
            throw "$extension round trip or backend compatibility failed."
        }
        $loaded[0].LocalGroup = 'Users'
        Save-GuiJobConfiguration $file $loaded
        if (@(Read-JobConfiguration $file)[0].LocalGroup -ne 'Users') { throw "$extension overwrite failed." }

        $original = [System.IO.File]::ReadAllBytes($file)
        $loaded[0].ServerOU = ''
        Assert-Fails { Save-GuiJobConfiguration $file $loaded } 'ServerOU is required'
        if ([Convert]::ToBase64String($original) -ne [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($file))) {
            throw 'Invalid save changed the existing file.'
        }
    }

    $file = Join-Path $temp 'single.json'
    Save-GuiJobConfiguration $file @($job1)
    if (@(Read-JobConfiguration $file).Count -ne 1) { throw 'Single job was not saved as an array.' }
    $job1.GroupNameTemplate = 'invalid'
    Assert-Fails { Save-GuiJobConfiguration $file @($job1) } 'must contain'
    Assert-Fails { Save-GuiJobConfiguration $file @() } 'at least one'
    '{"Jobs":[{"ServerOU":"OU=Servers","GroupOU":"OU=Groups","Unknown":"x"}]}' |
        Set-Content -LiteralPath $file
    Assert-Fails { Read-GuiJobConfiguration $file } 'Invalid job field'
    $file = Join-Path $temp 'invalid.xml'
    '<!DOCTYPE Configuration [<!ENTITY x "test">]><Configuration><Job><ServerOU>&x;</ServerOU><GroupOU>OU=Groups</GroupOU></Job></Configuration>' |
        Set-Content -LiteralPath $file
    Assert-Fails { Read-GuiJobConfiguration $file } 'DTD'
    '<Configuration><Job><ServerOU>OU=One</ServerOU><ServerOU>OU=Two</ServerOU><GroupOU>OU=Groups</GroupOU></Job></Configuration>' |
        Set-Content -LiteralPath $file
    Assert-Fails { Read-GuiJobConfiguration $file } 'duplicate'
    '<Configuration><Job>unexpected<ServerOU>OU=One</ServerOU><GroupOU>OU=Groups</GroupOU></Job></Configuration>' |
        Set-Content -LiteralPath $file
    Assert-Fails { Read-GuiJobConfiguration $file } 'Unexpected text'
    'Configuration editor tests passed.'
}
finally {
    Remove-Item -LiteralPath $temp -Recurse -Force
}
