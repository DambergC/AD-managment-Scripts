$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'ADGroupGpo.OuPicker.ps1')
$pickerSource = Get-Content -LiteralPath (Join-Path $root 'ADGroupGpo.OuPicker.ps1') -Raw
$xamlMatch = [regex]::Match($pickerSource, "(?s)\[xml\]\`$pickerXaml = @'\r?\n(.*?)\r?\n'@")
if (-not $xamlMatch.Success) { throw 'Picker XAML was not found.' }
[xml]$pickerXaml = $xamlMatch.Groups[1].Value
foreach ($name in @('OuTree', 'SelectedDn', 'SelectButton', 'CancelButton')) {
    if (-not $pickerXaml.SelectSingleNode("//*[@Name='$name']")) { throw "Missing picker control $name." }
}

$domain = 'DC=corp,DC=example,DC=com'
$ous = @(
    [pscustomobject]@{ Name = 'Child'; DistinguishedName = "OU=Child,OU=Parent,$domain" }
    [pscustomobject]@{ Name = 'Parent'; DistinguishedName = "OU=Parent,$domain" }
    [pscustomobject]@{ Name = 'Ops, East'; DistinguishedName = "OU=Ops\, East,CN=Locations,$domain" }
    [pscustomobject]@{ Name = 'Teams'; DistinguishedName = "OU=Teams,OU=Ops\, East,CN=Locations,$domain" }
)
$tree = Get-OuTreeData -DomainDn $domain -OrganizationalUnits $ous
if ($tree.IsOu -or $tree.Children.Count -ne 2) { throw 'Incorrect domain root.' }
$parent = @($tree.Children | Where-Object Name -eq 'Parent')[0]
if (-not $parent.IsOu -or $parent.Children.Count -ne 1 -or
    $parent.Children[0].DistinguishedName -ne "OU=Child,OU=Parent,$domain") {
    throw 'Nested OUs are not attached to their parent.'
}
$container = @($tree.Children | Where-Object Name -eq 'CN=Locations')[0]
$escaped = $container.Children[0]
if ($container.IsOu -or -not $escaped.IsOu -or $escaped.Name -ne 'Ops, East' -or
    $escaped.Children[0].DistinguishedName -ne "OU=Teams,OU=Ops\, East,CN=Locations,$domain") {
    throw 'Container or escaped DN hierarchy is incorrect.'
}
$empty = Get-OuTreeData -DomainDn $domain -OrganizationalUnits @()
if ($empty.Children.Count -ne 0) { throw 'An empty domain should contain no OU nodes.' }
function Import-Module { param($Name) }
function Get-ADDomain {
    [pscustomobject]@{ DistinguishedName = $script:domain; DNSRoot = 'corp.example.com'; PDCEmulator = 'pdc.corp.example.com' }
}
function Get-ADOrganizationalUnit {
    param($SearchBase, $SearchScope, $Filter, $Server)
    if ($SearchBase -ne $script:domain -or $SearchScope -ne 'Subtree' -or
        $Server -ne 'pdc.corp.example.com' -or $Filter -ne '*') {
        throw 'Incorrect AD OU search.'
    }
    return $script:ous
}
$domainTree = Get-DomainOuTree
if ($domainTree.DomainName -ne 'corp.example.com' -or $domainTree.Root.Children.Count -ne 2) {
    throw 'Domain OU query did not produce the expected tree.'
}
try {
    $null = Get-OuTreeData -DomainDn $domain -OrganizationalUnits @(
        [pscustomobject]@{ Name = 'Other'; DistinguishedName = 'OU=Other,DC=other,DC=com' })
    throw 'A foreign OU was accepted.'
}
catch { if ($_.Exception.Message -notmatch 'not under domain') { throw } }

$source = Get-Content -LiteralPath (Join-Path $root 'Create-ADgroupAndGPO-GUI.ps1') -Raw
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput($source, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw ($errors | Out-String) }
$definition = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Set-SelectedJobOu'
}, $true)
. ([scriptblock]::Create($definition.Extent.Text))
$runDefinition = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-RunArguments'
}, $true)
. ([scriptblock]::Create($runDefinition.Extent.Text))
if (-not ('System.Windows.Controls.DataGridEditingUnit' -as [type])) {
    Add-Type 'namespace System.Windows.Controls { public enum DataGridEditingUnit { Cell, Row } }'
}
$job = [pscustomobject]@{ ServerOU = 'original'; GroupOU = 'existing' }
$items = [pscustomobject]@{ Refreshed = $false }
$items | Add-Member ScriptMethod Refresh { $this.Refreshed = $true }
$grid = [pscustomobject]@{ SelectedItem = $job; Items = $items; AllowCommit = $true }
$grid | Add-Member ScriptMethod CommitEdit { param($unit, $exitEditMode) return $this.AllowCommit }
$controls = @{ JobsGrid = $grid }
$editor = @{ Dirty = $false }
$window = $null
$script:selection = "OU=Ops\, East,CN=Locations,$domain"
function Select-OrganizationalUnit { param($Owner) return $script:selection }
Set-SelectedJobOu 'ServerOU'
if ($job.ServerOU -ne $script:selection -or $job.GroupOU -ne 'existing' -or -not $editor.Dirty -or -not $items.Refreshed) {
    throw 'Selected computer OU was not applied to the job.'
}
$editor.Dirty = $false
$script:selection = $null
Set-SelectedJobOu 'GroupOU'
if ($job.GroupOU -ne 'existing' -or $editor.Dirty) { throw 'Cancel changed the selected job.' }
$script:selection = "OU=Parent,$domain"
Set-SelectedJobOu 'GroupOU'
if ($job.GroupOU -ne $script:selection -or -not $editor.Dirty) { throw 'Group OU was not applied.' }
. (Join-Path $root 'ADGroupGpo.Configuration.ps1')
$record = @(Get-GuiJobRecords @($job))[0]
if ($record.ServerOU -ne $job.ServerOU -or $record.GroupOU -ne $job.GroupOU) {
    throw 'Selected job OUs were not passed to configuration saving.'
}
$controls.Mode = [pscustomobject]@{ SelectedIndex = 0 }
$controls.ServerOU = [pscustomobject]@{ Text = $job.ServerOU }
$controls.GroupOU = [pscustomobject]@{ Text = $job.GroupOU }
$controls.LocalGroup = [pscustomobject]@{ Text = 'Administrators' }
$controls.GroupTemplate = [pscustomobject]@{ Text = 'SEC-{ServerName}' }
$controls.GpoTemplate = [pscustomobject]@{ Text = 'GPO-{ServerName}' }
$controls.RepairServer = [pscustomobject]@{ Text = '' }
$controls.LogFile = [pscustomobject]@{ Text = '' }
$arguments = Get-RunArguments $true
if ($arguments.ServerOU -ne $job.ServerOU -or $arguments.GroupOU -ne $job.GroupOU -or -not $arguments.WhatIf) {
    throw 'Selected OUs were not passed to the run arguments.'
}
$grid.SelectedItem = $null
try { Set-SelectedJobOu 'ServerOU'; throw 'Missing selection was accepted.' }
catch { if ($_.Exception.Message -notmatch 'Select a job row') { throw } }
$grid.SelectedItem = $job
$grid.AllowCommit = $false
try { Set-SelectedJobOu 'ServerOU'; throw 'Failed grid edit was accepted.' }
catch { if ($_.Exception.Message -notmatch 'Finish editing') { throw } }
'OU picker tests passed.'
