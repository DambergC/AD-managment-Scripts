# Configuration-file helpers for the WPF launcher. The backend remains independent.
$guiJobFields = @('ServerOU', 'GroupOU', 'LocalGroup', 'GroupNameTemplate', 'GpoNameTemplate', 'RepairServer')

function New-GuiJob {
    [pscustomobject][ordered]@{
        ServerOU = ''; GroupOU = ''; LocalGroup = ''
        GroupNameTemplate = ''; GpoNameTemplate = ''; RepairServer = ''
    }
}

function Read-GuiJobConfiguration([string]$Path) {
    $resolvedPath = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
    switch ([System.IO.Path]::GetExtension($resolvedPath).ToLowerInvariant()) {
        '.json' {
            $config = Get-Content -LiteralPath $resolvedPath -Raw | ConvertFrom-Json
            if ($null -eq $config -or $config -is [array] -or
                @($config.PSObject.Properties.Name).Count -ne 1 -or
                $config.PSObject.Properties.Name -ne 'Jobs' -or $config.Jobs -isnot [array]) {
                throw 'JSON must contain only a Jobs array.'
            }
            $inputJobs = @($config.Jobs)
        }
        '.xml' {
            $settings = New-Object System.Xml.XmlReaderSettings
            $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
            $settings.XmlResolver = $null
            $reader = [System.Xml.XmlReader]::Create($resolvedPath, $settings)
            try {
                $xml = New-Object System.Xml.XmlDocument
                $xml.XmlResolver = $null
                $xml.Load($reader)
            }
            finally { $reader.Dispose() }
            $root = $xml.DocumentElement
            if ($null -eq $root -or $root.Name -ne 'Configuration' -or $root.Attributes.Count -or
                @($root.ChildNodes | Where-Object {
                    ($_.NodeType -eq 'Element' -and $_.Name -ne 'Job') -or $_.NodeType -in @('Text', 'CDATA')
                }).Count) {
                throw 'XML must contain a Configuration root with Job elements.'
            }
            $inputJobs = @(
                foreach ($node in $root.SelectNodes('Job')) {
                    if ($node.Attributes.Count) { throw 'Job attributes are not supported.' }
                    $values = @{}
                    foreach ($field in $node.ChildNodes) {
                        if ($field.NodeType -in @('Text', 'CDATA')) { throw 'Unexpected text in Job.' }
                        if ($field.NodeType -ne 'Element') { continue }
                        if ($field.Attributes.Count -or $field.SelectSingleNode('*') -or $values.ContainsKey($field.Name)) {
                            throw "Invalid or duplicate XML job field '$($field.Name)'."
                        }
                        $values[$field.Name] = $field.InnerText
                    }
                    [pscustomobject]$values
                }
            )
        }
        default { throw 'Configuration file must end in .json or .xml.' }
    }
    if (-not $inputJobs.Count) { throw 'Configuration must contain at least one job.' }
    foreach ($inputJob in $inputJobs) {
        if ($null -eq $inputJob -or $inputJob -isnot [pscustomobject]) { throw 'Each job must be an object.' }
        $job = New-GuiJob
        foreach ($property in $inputJob.PSObject.Properties) {
            if ($property.Name -notin $guiJobFields -or $property.Value -isnot [string] -or
                [string]::IsNullOrWhiteSpace($property.Value)) {
                throw "Invalid job field '$($property.Name)'; fields must be recognized, non-empty strings."
            }
            $job.($property.Name) = $property.Value
        }
        foreach ($required in @('ServerOU', 'GroupOU')) {
            if ([string]::IsNullOrWhiteSpace($job.$required)) { throw "Job is missing '$required'." }
        }
        $job
    }
}

function Get-GuiJobRecords($Jobs) {
    if (@($Jobs).Count -eq 0) { throw 'Add at least one job before saving.' }
    $number = 0
    foreach ($job in $Jobs) {
        $number++
        $record = [ordered]@{}
        foreach ($field in $guiJobFields) {
            $value = [string]$job.$field
            if ([string]::IsNullOrWhiteSpace($value)) {
                if ($field -in @('ServerOU', 'GroupOU')) { throw "Job ${number}: $field is required." }
                continue
            }
            if ($field -in @('GroupNameTemplate', 'GpoNameTemplate') -and
                (-not $value.Contains('{ServerName}') -or
                    $value.Replace('{ServerName}', '').Replace('{OUPath}', '') -match '[{}]')) {
                throw "Job ${number}: $field must contain {ServerName} and may contain {OUPath}."
            }
            $record[$field] = $value
        }
        [pscustomobject]$record
    }
}

function Save-GuiJobConfiguration([string]$Path, $Jobs) {
    $records = @(Get-GuiJobRecords $Jobs)
    $destination = [System.IO.Path]::GetFullPath($Path)
    $extension = [System.IO.Path]::GetExtension($destination).ToLowerInvariant()
    if ($extension -notin @('.json', '.xml')) { throw 'Configuration file must end in .json or .xml.' }
    $directory = [System.IO.Path]::GetDirectoryName($destination)
    if (-not [System.IO.Directory]::Exists($directory)) { throw "Directory does not exist: $directory" }
    $temporary = Join-Path $directory ('.ad-gpo-' + [guid]::NewGuid().ToString() + '.tmp')
    try {
        if ($extension -eq '.json') {
            $json = [ordered]@{ Jobs = $records } | ConvertTo-Json -Depth 4
            [System.IO.File]::WriteAllText($temporary, $json, (New-Object System.Text.UTF8Encoding $true))
        }
        else {
            $settings = New-Object System.Xml.XmlWriterSettings
            $settings.Indent = $true
            $settings.Encoding = New-Object System.Text.UTF8Encoding $true
            $writer = [System.Xml.XmlWriter]::Create($temporary, $settings)
            try {
                $writer.WriteStartDocument()
                $writer.WriteStartElement('Configuration')
                foreach ($record in $records) {
                    $writer.WriteStartElement('Job')
                    foreach ($property in $record.PSObject.Properties) {
                        $writer.WriteElementString($property.Name, $property.Value)
                    }
                    $writer.WriteEndElement()
                }
                $writer.WriteEndElement()
                $writer.WriteEndDocument()
            }
            finally { $writer.Dispose() }
        }
        if ([System.IO.File]::Exists($destination)) {
            $backup = Join-Path $directory ('.ad-gpo-' + [guid]::NewGuid().ToString() + '.bak')
            [System.IO.File]::Replace($temporary, $destination, $backup)
            try { [System.IO.File]::Delete($backup) }
            catch { throw "File saved, but its backup could not be removed at '$backup': $($_.Exception.Message)" }
        }
        else { [System.IO.File]::Move($temporary, $destination) }
    }
    finally {
        if ([System.IO.File]::Exists($temporary)) { [System.IO.File]::Delete($temporary) }
    }
}

function Get-GuiJobSummary($Jobs) {
    $number = 0
    $lines = foreach ($job in $Jobs) {
        $number++
        $localGroup = if ($job.LocalGroup) { $job.LocalGroup } else { 'Administrators (default)' }
        $groupTemplate = if ($job.GroupNameTemplate) { $job.GroupNameTemplate } else { 'SEC-{OUPath}{ServerName}-Admin (default)' }
        $gpoTemplate = if ($job.GpoNameTemplate) { $job.GpoNameTemplate } else { 'LocalAdmin-{OUPath}{ServerName} (default)' }
        "Job ${number}:`r`n  Computers: $($job.ServerOU)`r`n  Groups: $($job.GroupOU)`r`n  Local group: $localGroup`r`n  Group name: $groupTemplate`r`n  GPO name: $gpoTemplate"
        if ($job.RepairServer) { "  Repair computer: $($job.RepairServer)" }
    }
    $lines -join "`r`n"
}
