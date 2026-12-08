$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$source = Get-Content -LiteralPath (Join-Path $root 'Create-ADgroupAndGPO.ps1') -Raw
# Mock AD on non-domain machines; SID-to-account translation requires Windows.
$source = $source -replace '(?m)^#requires -Modules .*\r?\n', ''
$source = $source -replace '(?s)\$authenticatedUsers = \(\s*\[System\.Security\.Principal\.SecurityIdentifier\].*?\)\.Translate\(\[System\.Security\.Principal\.NTAccount\]\)\.Value', "`$authenticatedUsers = 'Authenticated Users'"
$source = $source.Replace('    Write-Host "Datorer att kontrollera:', '    $plan | ForEach-Object { Write-Output "$($_.GroupName)|$($_.GpoName)|$($_.LocalGroup)" }' + "`n" + '    Write-Host "Datorer att kontrollera:')
$script = [scriptblock]::Create($source)

function Get-ADDomain {
    [pscustomobject]@{ PDCEmulator = 'dc.example.com'; DNSRoot = 'example.com'; NetBIOSName = 'EXAMPLE'; DistinguishedName = 'DC=example,DC=com' }
}
function Get-ADOrganizationalUnit {
    param($Identity, $Server, $SearchBase, $SearchScope, $Filter)
    if ($Identity) { return [pscustomobject]@{ DistinguishedName = $Identity } }
    [pscustomobject]@{ DistinguishedName = "OU=Nested,$SearchBase"; Name = 'Nested' }
}
function Get-ADGroup { param($SearchBase, $SearchScope, $Filter, $Server) }
function Get-GPO { param([switch]$All, $Domain, $Server) }
function Get-ADComputer {
    param($SearchBase, $SearchScope, $Server, $LDAPFilter)
    if ($LDAPFilter -notmatch 'primaryGroupID=516' -or $LDAPFilter -notmatch 'primaryGroupID=521') {
        throw 'Domain controller exclusions are missing.'
    }
    $name = if ($SearchBase -like 'OU=Servers,*') { 'SRV01' } else { 'PC01' }
    [pscustomobject]@{ Name = $name; DistinguishedName = "CN=$name,OU=Nested,$SearchBase"; ObjectGUID = [guid]::NewGuid(); SamAccountName = "$name`$" }
}
function New-ADGroup {
    param($Name, $DisplayName, $SamAccountName, $Description, $GroupCategory, $GroupScope, $Path, $Server, [switch]$PassThru)
    $script:createdGroups.Add([pscustomobject]@{ Name = $Name; Path = $Path }) | Out-Null
    [pscustomobject]@{ SamAccountName = $SamAccountName; SID = [pscustomobject]@{ Value = 'S-1-5-21-1' } }
}
function New-GPO {
    param($Name, $Comment, $Domain, $Server)
    $gpo = [pscustomobject]@{ Id = [guid]::NewGuid(); DisplayName = $Name }
    $script:createdGpos.Add($gpo) | Out-Null
    $gpo
}
function Set-GPPermission { param($Guid, $TargetName, $TargetType, $PermissionLevel, [switch]$Replace, $Domain, $Server) }
function Get-GPPermission {
    param($Guid, $TargetName, $TargetType, [switch]$All, $Domain, $Server)
    [pscustomobject]@{ Permission = 'GpoApply' }
}
function Set-ADObject { param($Identity, $Server, $Replace) }
function New-GPLink {
    param($Guid, $Target, $LinkEnabled, $Domain, $Server)
    $script:links.Add([pscustomobject]@{ Id = $Guid; Target = $Target }) | Out-Null
}

function Assert-Matches($Output, $Pattern) {
    if ($Output -notmatch $Pattern) { throw "Expected '$Pattern' in output: $Output" }
}
function Assert-Fails($Arguments, $Pattern) {
    try { & $script @Arguments *> $null }
    catch {
        if ($_.Exception.Message -notmatch $Pattern) { throw }
        return
    }
    throw "Expected failure matching '$Pattern'."
}

$temp = Join-Path ([System.IO.Path]::GetTempPath()) ("ad-gpo-tests-" + [guid]::NewGuid())
$null = New-Item -ItemType Directory -Path $temp
try {
    foreach ($extension in @('json', 'xml')) {
        $output = & $script -ConfigFile (Join-Path $root "examples/jobs.$extension") -WhatIf *>&1 | Out-String
        Assert-Matches $output 'Datorer att kontrollera: 2'
        Assert-Matches $output 'SEC-Nested-SRV01-Admin'
        Assert-Matches $output 'LocalRDP-Nested-PC01'
        Assert-Matches $output 'Remote Desktop Users'
    }

    $output = & $script -ServerOU 'OU=Servers,DC=example,DC=com' -GroupOU 'OU=Groups,DC=example,DC=com' -WhatIf *>&1 | Out-String
    Assert-Matches $output 'SEC-Nested-SRV01-Admin'
    Assert-Matches $output 'LocalAdmin-Nested-SRV01'

    $script:createdGroups = [System.Collections.ArrayList]::new()
    $script:createdGpos = [System.Collections.ArrayList]::new()
    $script:links = [System.Collections.ArrayList]::new()
    $script:testDir = $temp
    $mockFiles = @'
function Get-EmptyPolicyFiles($Gpo) {
    $path = Join-Path $script:testDir $Gpo.Id.ToString()
    $null = New-Item -ItemType Directory -Path $path
    $ini = Join-Path $path 'GPT.INI'
    Set-Content -LiteralPath $ini -Value 'Version=0' -NoNewline
    [pscustomobject]@{ Dn = $Gpo.Id; GptIni = $ini; Ini = 'Version=0'; GroupsDir = $path; GroupsXml = (Join-Path $path 'Groups.xml') }
}
'@
    $applyScript = [scriptblock]::Create($source.Replace("if (`$PSCmdlet.ParameterSetName -eq 'Config') {", "$mockFiles`nif (`$PSCmdlet.ParameterSetName -eq 'Config') {"))
    & $applyScript -ConfigFile (Join-Path $root 'examples/jobs.json') -LogFile '' -Confirm:$false *> $null
    if ($script:createdGroups.Count -ne 2 -or $script:createdGpos.Count -ne 2 -or $script:links.Count -ne 2) {
        throw 'Expected two groups, GPOs and links.'
    }
    foreach ($gpo in $script:createdGpos) {
        $xmlPath = Join-Path (Join-Path $temp $gpo.Id.ToString()) 'Groups.xml'
        [xml]$xml = Get-Content -LiteralPath $xmlPath -Raw
        $expectedSid = if ($gpo.DisplayName -like 'LocalRDP-*') { 'S-1-5-32-555' } else { 'S-1-5-32-544' }
        if ($xml.Groups.Group.Properties.groupSid -ne $expectedSid -or
            $xml.Groups.Group.Properties.Members.Member.action -ne 'ADD') {
            throw "Incorrect local group preference for $($gpo.DisplayName)."
        }
    }
    if (@($script:links | Where-Object Target -like 'OU=Nested,OU=Servers,*').Count -ne 1 -or
        @($script:links | Where-Object Target -like 'OU=Nested,OU=Workstations,*').Count -ne 1) {
        throw 'GPOs were not linked to the expected OUs.'
    }

    $file = Join-Path $temp 'jobs.json'
    '{"Jobs":[{"ServerOU":"OU=Servers,DC=example,DC=com","GroupOU":"OU=Groups,DC=example,DC=com"},{"ServerOU":"OU=Servers,DC=example,DC=com","GroupOU":"OU=OtherGroups,DC=example,DC=com","LocalGroup":"Operators","GroupNameTemplate":"Operators-{ServerName}","GpoNameTemplate":"Operators-{ServerName}"}]}' |
        Set-Content -LiteralPath $file
    $script:createdGroups.Clear()
    $script:createdGpos.Clear()
    $script:links.Clear()
    & $applyScript -ConfigFile $file -LogFile '' -Confirm:$false *> $null
    if ($script:createdGroups.Count -ne 2 -or $script:links.Count -ne 2 -or
        $script:createdGroups[1].Path -ne 'OU=OtherGroups,DC=example,DC=com') {
        throw 'Overlapping jobs did not create separate groups and links.'
    }
    $customGpo = $script:createdGpos | Where-Object DisplayName -eq 'Operators-SRV01'
    [xml]$customXml = Get-Content -LiteralPath (Join-Path (Join-Path $temp $customGpo.Id.ToString()) 'Groups.xml') -Raw
    if ($customXml.Groups.Group.Properties.groupName -ne 'Operators' -or
        $customXml.Groups.Group.Properties.HasAttribute('groupSid')) {
        throw 'Incorrect custom local group preference.'
    }

    '{"Jobs":[{"ServerOU":"OU=Servers,DC=example,DC=com","GroupOU":"OU=Groups,DC=example,DC=com"},{"ServerOU":"OU=Servers,DC=example,DC=com","GroupOU":"OU=Groups,DC=example,DC=com","LocalGroup":"Users"}]}' |
        Set-Content -LiteralPath $file
    Assert-Fails @{ ConfigFile = $file; WhatIf = $true } 'Namnkrock'

    '{"Jobs":[{"ServerOU":"OU=Servers,DC=example,DC=com","GroupOU":"OU=Groups,DC=example,DC=com","RepairServer":"MISSING"}]}' |
        Set-Content -LiteralPath $file
    Assert-Fails @{ ConfigFile = $file; WhatIf = $true } 'Hittade inte exakt en server'
    '{"Jobs":[{"ServerOU":"OU=Servers,DC=example,DC=com","GroupOU":"OU=Groups,DC=example,DC=com","LocalGrop":"Users"}]}' |
        Set-Content -LiteralPath $file
    Assert-Fails @{ ConfigFile = $file; WhatIf = $true } 'Invalid job field'
    '{"Jobs":{"ServerOU":"OU=Servers","GroupOU":"OU=Groups"}}' | Set-Content -LiteralPath $file
    Assert-Fails @{ ConfigFile = $file; WhatIf = $true } 'Jobs array'

    $file = Join-Path $temp 'jobs.xml'
    '<Configuration><Job><ServerOU>OU=Servers</ServerOU><ServerOU>OU=Other</ServerOU><GroupOU>OU=Groups</GroupOU></Job></Configuration>' |
        Set-Content -LiteralPath $file
    Assert-Fails @{ ConfigFile = $file; WhatIf = $true } 'duplicate XML job field'
    '<!DOCTYPE Configuration [<!ENTITY x "test">]><Configuration><Job><ServerOU>&x;</ServerOU><GroupOU>OU=Groups</GroupOU></Job></Configuration>' |
        Set-Content -LiteralPath $file
    Assert-Fails @{ ConfigFile = $file; WhatIf = $true } 'DTD'
    'Configuration tests passed.'
}
finally {
    Remove-Item -LiteralPath $temp -Recurse -Force
}
