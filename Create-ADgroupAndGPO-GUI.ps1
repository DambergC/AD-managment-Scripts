#requires -Version 5.1

<#
.SYNOPSIS
WPF launcher for Create-ADgroupAndGPO.ps1.
.DESCRIPTION
Runs the existing script with direct parameters or a JSON/XML job file.
Preview uses WhatIf; applying changes requires confirmation.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    throw 'The GUI requires an STA PowerShell session. Start it with powershell.exe -STA -File .\Create-ADgroupAndGPO-GUI.ps1.'
}
$backend = Join-Path $PSScriptRoot 'Create-ADgroupAndGPO.ps1'
if (-not (Test-Path -LiteralPath $backend -PathType Leaf)) {
    throw "The backend script was not found: $backend"
}
$configurationHelpers = Join-Path $PSScriptRoot 'ADGroupGpo.Configuration.ps1'
if (-not (Test-Path -LiteralPath $configurationHelpers -PathType Leaf)) {
    throw "The configuration helper was not found: $configurationHelpers"
}
. $configurationHelpers
$ouPicker = Join-Path $PSScriptRoot 'ADGroupGpo.OuPicker.ps1'
if (-not (Test-Path -LiteralPath $ouPicker -PathType Leaf)) {
    throw "The OU picker was not found: $ouPicker"
}
. $ouPicker
$resultHelpers = Join-Path $PSScriptRoot 'ADGroupGpo.Results.ps1'
if (-not (Test-Path -LiteralPath $resultHelpers -PathType Leaf)) {
    throw "The result helper was not found: $resultHelpers"
}
. $resultHelpers

Add-Type -AssemblyName PresentationFramework

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        Title="AD groups and GPOs" Height="750" Width="900" MinHeight="650" MinWidth="720"
        WindowStartupLocation="CenterScreen">
  <Grid Margin="14">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <TextBlock Text="Create AD groups and local group membership GPOs" FontSize="18" FontWeight="SemiBold" Margin="0,0,0,10"/>
    <TabControl Name="Mode" Grid.Row="1" Margin="0,0,0,10">
      <TabItem Header="Single OU">
        <Grid Margin="10">
          <Grid.ColumnDefinitions><ColumnDefinition Width="160"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <TextBlock Grid.Row="0" Text="Computer OU *" VerticalAlignment="Center"/>
          <DockPanel Grid.Row="0" Grid.Column="1" Margin="0,3">
            <Button Name="BrowseServerOU" DockPanel.Dock="Right" Content="Browse OUs..." Padding="8,2" Margin="8,0,0,0"/>
            <TextBox Name="ServerOU" ToolTip="OU DN or GUID"/>
          </DockPanel>
          <TextBlock Grid.Row="1" Text="Group OU *" VerticalAlignment="Center"/>
          <DockPanel Grid.Row="1" Grid.Column="1" Margin="0,3">
            <Button Name="BrowseGroupOU" DockPanel.Dock="Right" Content="Browse OUs..." Padding="8,2" Margin="8,0,0,0"/>
            <TextBox Name="GroupOU" ToolTip="OU DN or GUID"/>
          </DockPanel>
          <TextBlock Grid.Row="2" Text="Local group" VerticalAlignment="Center"/>
          <StackPanel Grid.Row="2" Grid.Column="1" Margin="0,3">
            <ComboBox Name="LocalGroup" IsEditable="True" IsTextSearchEnabled="False" Text="Administrators"
                      ItemsSource="{DynamicResource LocalGroupChoices}"
                      ToolTip="Choose or type a name. Only Administrators, Remote Desktop Users and Users are targeted by SID."/>
            <TextBlock Text="Only Administrators, Remote Desktop Users and Users use SIDs; other names are matched literally and created if missing." TextWrapping="Wrap" FontSize="11"/>
          </StackPanel>
          <TextBlock Grid.Row="3" Text="Group name template" VerticalAlignment="Center"/>
          <TextBox Name="GroupTemplate" Grid.Row="3" Grid.Column="1" Margin="0,3" Text="SEC-{OUPath}{ServerName}-Admin"/>
          <TextBlock Grid.Row="4" Text="GPO name template" VerticalAlignment="Center"/>
          <TextBox Name="GpoTemplate" Grid.Row="4" Grid.Column="1" Margin="0,3" Text="LocalAdmin-{OUPath}{ServerName}"/>
          <TextBlock Grid.Row="5" Text="Repair computer" VerticalAlignment="Center"/>
          <TextBox Name="RepairServer" Grid.Row="5" Grid.Column="1" Margin="0,3" ToolTip="Optional; requires an existing group and an empty, unlinked managed GPO"/>
        </Grid>
      </TabItem>
      <TabItem Header="JSON / XML jobs">
        <StackPanel Margin="10">
          <TextBlock Text="Choose a configuration file to see its jobs. Run Preview or Apply using the saved file." TextWrapping="Wrap" Margin="0,0,0,6"/>
          <DockPanel>
            <Button Name="Browse" DockPanel.Dock="Right" Content="Browse..." Padding="12,3" Margin="8,0,0,0"/>
            <Button Name="EditSelected" DockPanel.Dock="Right" Content="Edit selected" Padding="12,3" Margin="8,0,0,0"/>
            <TextBox Name="ConfigFile" VerticalContentAlignment="Center"/>
          </DockPanel>
          <TextBox Name="ConfigSummary" Margin="0,8,0,0" Height="140" IsReadOnly="True" AcceptsReturn="True"
                   TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" Text="No file selected."/>
        </StackPanel>
      </TabItem>
      <TabItem Header="Create / edit jobs">
        <StackPanel Margin="10">
          <TextBlock Text="Add one row per job. Computer OU and Group OU are required; blank optional fields use the defaults." TextWrapping="Wrap" Margin="0,0,0,5"/>
          <TextBlock Text="Other than Administrators, Remote Desktop Users and Users, local groups are matched by name and created if missing; check localized names." TextWrapping="Wrap" FontSize="11" Margin="0,0,0,5"/>
          <StackPanel Orientation="Horizontal" Margin="0,0,0,5">
            <Button Name="EditorNew" Content="New" Padding="10,3" Margin="0,0,5,0"/>
            <Button Name="EditorOpen" Content="Open..." Padding="10,3" Margin="0,0,5,0"/>
            <Button Name="EditorSave" Content="Save" Padding="10,3" Margin="0,0,5,0"/>
            <Button Name="EditorSaveAs" Content="Save as..." Padding="10,3" Margin="0,0,15,0"/>
            <Button Name="AddJob" Content="Add job" Padding="10,3" Margin="0,0,5,0"/>
            <Button Name="RemoveJob" Content="Remove selected" Padding="10,3"/>
          </StackPanel>
          <TextBlock Name="EditorPath" Text="New configuration" TextTrimming="CharacterEllipsis" Margin="0,0,0,5"/>
          <StackPanel Orientation="Horizontal" Margin="0,0,0,5">
            <TextBlock Text="Selected job:" VerticalAlignment="Center" Margin="0,0,8,0"/>
            <Button Name="EditorBrowseServerOU" Content="Choose computer OU..." Padding="8,2" Margin="0,0,5,0"/>
            <Button Name="EditorBrowseGroupOU" Content="Choose group OU..." Padding="8,2"/>
          </StackPanel>
          <DataGrid Name="JobsGrid" Height="135" AutoGenerateColumns="False" CanUserAddRows="False"
                    CanUserDeleteRows="False" SelectionMode="Single" HorizontalScrollBarVisibility="Auto">
            <DataGrid.Columns>
              <DataGridTextColumn Header="Computer OU *" Binding="{Binding ServerOU, UpdateSourceTrigger=PropertyChanged}" Width="200"/>
              <DataGridTextColumn Header="Group OU *" Binding="{Binding GroupOU, UpdateSourceTrigger=PropertyChanged}" Width="200"/>
              <DataGridTemplateColumn Header="Local group" Width="180">
                <DataGridTemplateColumn.CellTemplate>
                  <DataTemplate><TextBlock Text="{Binding LocalGroup}"/></DataTemplate>
                </DataGridTemplateColumn.CellTemplate>
                <DataGridTemplateColumn.CellEditingTemplate>
                  <DataTemplate>
                    <ComboBox IsEditable="True" IsTextSearchEnabled="False"
                              ItemsSource="{DynamicResource LocalGroupChoices}"
                              Text="{Binding LocalGroup, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}"
                              ToolTip="Choose or type a name. Only Administrators, Remote Desktop Users and Users are targeted by SID; other names are matched by name and created if absent."/>
                  </DataTemplate>
                </DataGridTemplateColumn.CellEditingTemplate>
              </DataGridTemplateColumn>
              <DataGridTextColumn Header="Group template" Binding="{Binding GroupNameTemplate, UpdateSourceTrigger=PropertyChanged}" Width="200"/>
              <DataGridTextColumn Header="GPO template" Binding="{Binding GpoNameTemplate, UpdateSourceTrigger=PropertyChanged}" Width="200"/>
              <DataGridTextColumn Header="Repair computer" Binding="{Binding RepairServer, UpdateSourceTrigger=PropertyChanged}" Width="140"/>
            </DataGrid.Columns>
          </DataGrid>
        </StackPanel>
      </TabItem>
    </TabControl>
    <Grid Grid.Row="2" Margin="0,0,0,10">
      <Grid.ColumnDefinitions><ColumnDefinition Width="160"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
      <TextBlock Text="Transcript path" VerticalAlignment="Center"/>
      <TextBox Name="LogFile" Grid.Column="1" ToolTip="Leave empty to disable the transcript. Preview never writes a transcript."/>
    </Grid>
    <GroupBox Grid.Row="3" Header="Result">
      <DataGrid Name="Output" IsReadOnly="True" AutoGenerateColumns="False" CanUserAddRows="False"
                CanUserDeleteRows="False" CanUserResizeColumns="False"
                CanUserSortColumns="False" HeadersVisibility="Column" HorizontalScrollBarVisibility="Disabled"
                VerticalScrollBarVisibility="Auto">
        <DataGrid.Columns>
          <DataGridTextColumn Header="Type" Binding="{Binding Type}" Width="75"/>
          <DataGridTemplateColumn Header="Result" Width="*">
            <DataGridTemplateColumn.CellTemplate>
              <DataTemplate><TextBlock Text="{Binding Message}" TextWrapping="Wrap" Margin="4,2"/></DataTemplate>
            </DataGridTemplateColumn.CellTemplate>
          </DataGridTemplateColumn>
        </DataGrid.Columns>
      </DataGrid>
    </GroupBox>
    <DockPanel Grid.Row="4" Margin="0,10,0,0">
      <StackPanel Orientation="Horizontal" DockPanel.Dock="Right">
        <Button Name="Preview" Content="Preview (WhatIf)" Padding="14,5" Margin="0,0,8,0"/>
        <Button Name="Apply" Content="Apply changes" Padding="14,5"/>
      </StackPanel>
      <TextBlock Name="Status" Text="Ready" VerticalAlignment="Center" TextWrapping="Wrap"/>
    </DockPanel>
  </Grid>
</Window>
'@

$reader = New-Object System.Xml.XmlNodeReader $xaml
try { $window = [Windows.Markup.XamlReader]::Load($reader) }
finally { $reader.Dispose() }
$window.Resources['LocalGroupChoices'] = [string[]]@(
    'Administrators'
    'Remote Desktop Users'
    'Users'
    'Backup Operators'
    'Event Log Readers'
    'Remote Management Users'
    'Performance Monitor Users'
    'Performance Log Users'
    'Distributed COM Users'
    'Hyper-V Administrators'
)
$controls = @{}
foreach ($name in @('Mode', 'ServerOU', 'GroupOU', 'BrowseServerOU', 'BrowseGroupOU',
        'EditorBrowseServerOU', 'EditorBrowseGroupOU', 'LocalGroup', 'GroupTemplate', 'GpoTemplate',
        'RepairServer', 'ConfigFile', 'Browse', 'ConfigSummary', 'EditSelected', 'JobsGrid',
        'EditorPath', 'EditorNew', 'EditorOpen', 'EditorSave', 'EditorSaveAs', 'AddJob', 'RemoveJob',
        'LogFile', 'Output', 'Preview', 'Apply', 'Status')) {
    $controls[$name] = $window.FindName($name)
}
$controls.LogFile.Text = Join-Path $PSScriptRoot 'Create-ServerAdminGpo.log'
$state = @{ Process = $null; Directory = $null }
$editor = @{
    Jobs = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
    Path = $null
    Hash = $null
    Dirty = $false
}
$controls.JobsGrid.ItemsSource = $editor.Jobs

function Show-ErrorMessage([string]$Message) {
    [System.Windows.MessageBox]::Show($window, $Message, 'AD groups and GPOs',
        [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error) | Out-Null
}

function Set-SelectedJobOu([string]$Field) {
    $job = $controls.JobsGrid.SelectedItem
    if (-not $job) { throw 'Select a job row before choosing an OU.' }
    if (-not $controls.JobsGrid.CommitEdit([System.Windows.Controls.DataGridEditingUnit]::Cell, $true) -or
        -not $controls.JobsGrid.CommitEdit([System.Windows.Controls.DataGridEditingUnit]::Row, $true)) {
        throw 'Finish editing the job row before choosing an OU.'
    }
    $dn = Select-OrganizationalUnit $window
    if ($dn) {
        $job.$Field = $dn
        $controls.JobsGrid.Items.Refresh()
        $editor.Dirty = $true
    }
}

function Update-ConfigSummary {
    $path = $controls.ConfigFile.Text.Trim()
    if (-not $path) {
        $controls.ConfigSummary.Text = 'No file selected.'
        return
    }
    try {
        $jobs = @(Read-GuiJobConfiguration $path)
        $controls.ConfigSummary.Text = Get-GuiJobSummary $jobs
    }
    catch { $controls.ConfigSummary.Text = "Cannot read configuration: $($_.Exception.Message)" }
}

function Confirm-DiscardEditorChanges {
    if (-not $editor.Dirty) { return $true }
    $answer = [System.Windows.MessageBox]::Show($window, 'Discard unsaved editor changes?',
        'Unsaved changes', [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
    return ($answer -eq [System.Windows.MessageBoxResult]::Yes)
}

function Open-EditorFile([string]$Path) {
    $resolvedPath = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
    $initialHash = (Get-FileHash -LiteralPath $resolvedPath -Algorithm SHA256).Hash
    $jobs = @(Read-GuiJobConfiguration $resolvedPath)
    $hash = (Get-FileHash -LiteralPath $resolvedPath -Algorithm SHA256).Hash
    if ($initialHash -ne $hash) { throw 'The file changed while it was being read. Open it again.' }
    if (-not (Confirm-DiscardEditorChanges)) { return }
    $editor.Jobs.Clear()
    foreach ($job in $jobs) { $editor.Jobs.Add($job) }
    $editor.Path = $resolvedPath
    $editor.Hash = $hash
    $editor.Dirty = $false
    $controls.EditorPath.Text = $resolvedPath
    $controls.Mode.SelectedIndex = 2
}

function Save-EditorFile([bool]$SaveAs) {
    $null = $controls.JobsGrid.CommitEdit([System.Windows.Controls.DataGridEditingUnit]::Cell, $true)
    $null = $controls.JobsGrid.CommitEdit([System.Windows.Controls.DataGridEditingUnit]::Row, $true)
    $path = $editor.Path
    if ($SaveAs -or -not $path) {
        $dialog = New-Object Microsoft.Win32.SaveFileDialog
        $dialog.Filter = 'JSON files (*.json)|*.json|XML files (*.xml)|*.xml'
        $dialog.DefaultExt = '.json'
        $dialog.AddExtension = $true
        $dialog.OverwritePrompt = $true
        if ($path) {
            $dialog.FileName = $path
            if ([System.IO.Path]::GetExtension($path) -ieq '.xml') { $dialog.FilterIndex = 2 }
        }
        if (-not $dialog.ShowDialog($window)) { return }
        $path = $dialog.FileName
    }
    $path = [System.IO.Path]::GetFullPath($path)
    if ($editor.Path -and $path -ieq $editor.Path) {
        $currentHash = if (Test-Path -LiteralPath $path -PathType Leaf) {
            (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
        } else { $null }
        if ($currentHash -ne $editor.Hash) {
            $answer = [System.Windows.MessageBox]::Show($window,
                'This file changed or was removed since it was opened. Overwrite it?',
                'File changed', [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
            if ($answer -ne [System.Windows.MessageBoxResult]::Yes) { return }
        }
    }
    Save-GuiJobConfiguration $path $editor.Jobs
    $editor.Path = $path
    $editor.Hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    $editor.Dirty = $false
    $controls.EditorPath.Text = $path
    $controls.ConfigFile.Text = $path
    Update-ConfigSummary
}

function Get-RunArguments([bool]$Preview) {
    $arguments = @{ LogFile = $controls.LogFile.Text.Trim(); Confirm = $false }
    if ($controls.Mode.SelectedIndex -eq 0) {
        foreach ($item in @(
            @('ServerOU', 'ServerOU'), @('GroupOU', 'GroupOU'), @('LocalGroup', 'LocalGroup'),
            @('GroupNameTemplate', 'GroupTemplate'), @('GpoNameTemplate', 'GpoTemplate')
        )) {
            $value = $controls[$item[1]].Text.Trim()
            if (-not $value) { throw "$($item[0]) is required." }
            $arguments[$item[0]] = $value
        }
        $repair = $controls.RepairServer.Text.Trim()
        if ($repair) { $arguments.RepairServer = $repair }
    }
    elseif ($controls.Mode.SelectedIndex -eq 1) {
        $config = $controls.ConfigFile.Text.Trim()
        if (-not $config -or -not (Test-Path -LiteralPath $config -PathType Leaf)) {
            throw 'Select an existing JSON or XML configuration file.'
        }
        $extension = [System.IO.Path]::GetExtension($config)
        if ($extension -notin @('.json', '.xml')) { throw 'The configuration file must end in .json or .xml.' }
        $null = @(Read-GuiJobConfiguration $config)
        $arguments.ConfigFile = (Resolve-Path -LiteralPath $config).ProviderPath
    }
    else { throw 'Select the Single OU or JSON / XML jobs tab to run the script.' }
    if ($Preview) { $arguments.WhatIf = $true }
    return $arguments
}

function New-BackendCommand($Arguments) {
    $payload = @{ ScriptPath = $backend; Arguments = $Arguments } | ConvertTo-Json -Compress -Depth 4
    $data = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($payload))
    $command = @'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
try {
    $payload = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__PAYLOAD__')) | ConvertFrom-Json
    $parameters = @{}
    foreach ($property in $payload.Arguments.PSObject.Properties) { $parameters[$property.Name] = $property.Value }
    & $payload.ScriptPath @parameters 3>&1 6>&1 | ForEach-Object {
        if ($_ -is [System.Management.Automation.WarningRecord]) { "WARNING: $($_.Message)" }
        elseif ($_ -is [System.Management.Automation.InformationRecord]) { $_.ToString() }
        else { $_ }
    }
    exit 0
}
catch {
    [Console]::Error.WriteLine($_.ToString())
    exit 1
}
'@
    $command = $command.Replace('__PAYLOAD__', $data)
    [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
}

function Start-Run([bool]$Preview) {
    try {
        if ($controls.Mode.SelectedIndex -eq 1) { Update-ConfigSummary }
        $arguments = Get-RunArguments $Preview
        if (-not $Preview) {
            $answer = [System.Windows.MessageBox]::Show($window,
                'Apply changes to Active Directory and Group Policy? Preview the same inputs first.',
                'Confirm changes', [System.Windows.MessageBoxButton]::YesNo,
                [System.Windows.MessageBoxImage]::Warning)
            if ($answer -ne [System.Windows.MessageBoxResult]::Yes) { return }
        }
        $encodedCommand = New-BackendCommand $arguments
        $state.Directory = Join-Path ([System.IO.Path]::GetTempPath()) ("ad-gpo-gui-" + [guid]::NewGuid())
        $null = New-Item -ItemType Directory -Path $state.Directory
        $stdout = Join-Path $state.Directory 'stdout.txt'
        $stderr = Join-Path $state.Directory 'stderr.txt'
        $executable = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        $state.Process = Start-Process -FilePath $executable -PassThru -WindowStyle Hidden `
            -ArgumentList @('-NoProfile', '-NonInteractive', '-EncodedCommand', $encodedCommand) `
            -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        $controls.Output.ItemsSource = $null
        $controls.Status.Text = if ($Preview) { 'Preview running...' } else { 'Applying changes...' }
        $controls.Preview.IsEnabled = $false
        $controls.Apply.IsEnabled = $false
        $controls.Mode.IsEnabled = $false
        $controls.LogFile.IsEnabled = $false
        $timer.Start()
    }
    catch {
        $message = $_.Exception.Message
        try {
            if ($state.Directory -and (Test-Path -LiteralPath $state.Directory)) {
                Remove-Item -LiteralPath $state.Directory -Recurse -Force
            }
            $state.Directory = $null
        }
        catch { $message += "`nCould not remove temporary output at '$($state.Directory)': $($_.Exception.Message)" }
        Show-ErrorMessage $message
    }
}

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(500)
$timer.Add_Tick({
    if (-not $state.Process.HasExited) { return }
    $timer.Stop()
    $resultRead = $false
    try {
        $exitCode = $state.Process.ExitCode
        $output = Get-Content -LiteralPath (Join-Path $state.Directory 'stdout.txt') -Raw -Encoding UTF8
        $errors = Get-Content -LiteralPath (Join-Path $state.Directory 'stderr.txt') -Raw -Encoding UTF8
        $controls.Output.ItemsSource = @(Convert-GuiResultRows -Output $output -Errors $errors)
        $controls.Status.Text = if ($exitCode -eq 0) { 'Completed.' } else { "Failed (exit code $exitCode). See result." }
        $resultRead = $true
    }
    catch {
        $controls.Status.Text = 'Could not read the result.'
        Show-ErrorMessage "Could not read the result in '$($state.Directory)': $($_.Exception.Message)"
    }
    finally {
        $state.Process.Dispose()
        $state.Process = $null
        if ($resultRead) {
            try {
                Remove-Item -LiteralPath $state.Directory -Recurse -Force
                $state.Directory = $null
            }
            catch { Show-ErrorMessage "Could not remove temporary output at '$($state.Directory)': $($_.Exception.Message)" }
        }
        $controls.Preview.IsEnabled = $true
        $controls.Apply.IsEnabled = $true
        $controls.Mode.IsEnabled = $true
        $controls.LogFile.IsEnabled = $true
    }
})
$controls.Browse.Add_Click({
    $dialog = New-Object Microsoft.Win32.OpenFileDialog
    $dialog.Filter = 'Configuration files (*.json;*.xml)|*.json;*.xml|JSON files (*.json)|*.json|XML files (*.xml)|*.xml'
    if ($dialog.ShowDialog($window)) { $controls.ConfigFile.Text = $dialog.FileName }
})
$controls.BrowseServerOU.Add_Click({
    try {
        $dn = Select-OrganizationalUnit $window
        if ($dn) { $controls.ServerOU.Text = $dn }
    }
    catch { Show-ErrorMessage "Could not browse organizational units: $($_.Exception.Message)" }
})
$controls.BrowseGroupOU.Add_Click({
    try {
        $dn = Select-OrganizationalUnit $window
        if ($dn) { $controls.GroupOU.Text = $dn }
    }
    catch { Show-ErrorMessage "Could not browse organizational units: $($_.Exception.Message)" }
})
$controls.EditorBrowseServerOU.Add_Click({
    try { Set-SelectedJobOu 'ServerOU' }
    catch { Show-ErrorMessage "Could not select the computer OU: $($_.Exception.Message)" }
})
$controls.EditorBrowseGroupOU.Add_Click({
    try { Set-SelectedJobOu 'GroupOU' }
    catch { Show-ErrorMessage "Could not select the group OU: $($_.Exception.Message)" }
})
$controls.ConfigFile.Add_TextChanged({ Update-ConfigSummary })
$controls.EditSelected.Add_Click({
    try { Open-EditorFile $controls.ConfigFile.Text.Trim() }
    catch { Show-ErrorMessage $_.Exception.Message }
})
$controls.EditorNew.Add_Click({
    if (-not (Confirm-DiscardEditorChanges)) { return }
    $editor.Jobs.Clear()
    $editor.Jobs.Add((New-GuiJob))
    $editor.Path = $null
    $editor.Hash = $null
    $editor.Dirty = $false
    $controls.EditorPath.Text = 'New configuration'
})
$controls.EditorOpen.Add_Click({
    $dialog = New-Object Microsoft.Win32.OpenFileDialog
    $dialog.Filter = 'Configuration files (*.json;*.xml)|*.json;*.xml|JSON files (*.json)|*.json|XML files (*.xml)|*.xml'
    if ($dialog.ShowDialog($window)) {
        try { Open-EditorFile $dialog.FileName }
        catch { Show-ErrorMessage $_.Exception.Message }
    }
})
$controls.EditorSave.Add_Click({
    try { Save-EditorFile $false }
    catch { Show-ErrorMessage $_.Exception.Message }
})
$controls.EditorSaveAs.Add_Click({
    try { Save-EditorFile $true }
    catch { Show-ErrorMessage $_.Exception.Message }
})
$controls.AddJob.Add_Click({
    $editor.Jobs.Add((New-GuiJob))
    $editor.Dirty = $true
})
$controls.RemoveJob.Add_Click({
    if ($controls.JobsGrid.SelectedItem) {
        $null = $editor.Jobs.Remove($controls.JobsGrid.SelectedItem)
        $editor.Dirty = $true
    }
})
$controls.JobsGrid.Add_BeginningEdit({ $editor.Dirty = $true })
$editor.Jobs.Add((New-GuiJob))
$controls.Preview.Add_Click({ Start-Run $true })
$controls.Apply.Add_Click({ Start-Run $false })
$window.Add_Closing({
    param($sender, $eventArgs)
    if ($state.Process) {
        $eventArgs.Cancel = $true
        Show-ErrorMessage 'Wait for the current operation to finish before closing the window.'
    }
    elseif (-not (Confirm-DiscardEditorChanges)) { $eventArgs.Cancel = $true }
})
[void]$window.ShowDialog()
