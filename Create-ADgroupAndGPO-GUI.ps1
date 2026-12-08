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
          <TextBox Name="ServerOU" Grid.Row="0" Grid.Column="1" Margin="0,3" ToolTip="OU DN or GUID"/>
          <TextBlock Grid.Row="1" Text="Group OU *" VerticalAlignment="Center"/>
          <TextBox Name="GroupOU" Grid.Row="1" Grid.Column="1" Margin="0,3" ToolTip="OU DN or GUID"/>
          <TextBlock Grid.Row="2" Text="Local group" VerticalAlignment="Center"/>
          <TextBox Name="LocalGroup" Grid.Row="2" Grid.Column="1" Margin="0,3" Text="Administrators"/>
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
          <TextBlock Text="Choose a configuration file containing one or more jobs. Edit the file separately; see README.md for the format." TextWrapping="Wrap" Margin="0,0,0,10"/>
          <DockPanel>
            <Button Name="Browse" DockPanel.Dock="Right" Content="Browse..." Padding="12,3" Margin="8,0,0,0"/>
            <TextBox Name="ConfigFile" VerticalContentAlignment="Center"/>
          </DockPanel>
        </StackPanel>
      </TabItem>
    </TabControl>
    <Grid Grid.Row="2" Margin="0,0,0,10">
      <Grid.ColumnDefinitions><ColumnDefinition Width="160"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
      <TextBlock Text="Transcript path" VerticalAlignment="Center"/>
      <TextBox Name="LogFile" Grid.Column="1" ToolTip="Leave empty to disable the transcript. Preview never writes a transcript."/>
    </Grid>
    <GroupBox Grid.Row="3" Header="Result">
      <TextBox Name="Output" IsReadOnly="True" AcceptsReturn="True" TextWrapping="NoWrap"
               VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" FontFamily="Consolas"/>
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
$controls = @{}
foreach ($name in @('Mode', 'ServerOU', 'GroupOU', 'LocalGroup', 'GroupTemplate', 'GpoTemplate',
        'RepairServer', 'ConfigFile', 'Browse', 'LogFile', 'Output', 'Preview', 'Apply', 'Status')) {
    $controls[$name] = $window.FindName($name)
}
$controls.LogFile.Text = Join-Path $PSScriptRoot 'Create-ServerAdminGpo.log'
$state = @{ Process = $null; Directory = $null }

function Show-ErrorMessage([string]$Message) {
    [System.Windows.MessageBox]::Show($window, $Message, 'AD groups and GPOs',
        [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error) | Out-Null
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
    else {
        $config = $controls.ConfigFile.Text.Trim()
        if (-not $config -or -not (Test-Path -LiteralPath $config -PathType Leaf)) {
            throw 'Select an existing JSON or XML configuration file.'
        }
        $extension = [System.IO.Path]::GetExtension($config)
        if ($extension -notin @('.json', '.xml')) { throw 'The configuration file must end in .json or .xml.' }
        $arguments.ConfigFile = (Resolve-Path -LiteralPath $config).ProviderPath
    }
    if ($Preview) { $arguments.WhatIf = $true }
    return $arguments
}

function New-BackendCommand($Arguments) {
    $payload = @{ ScriptPath = $backend; Arguments = $Arguments } | ConvertTo-Json -Compress -Depth 4
    $data = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($payload))
    $command = @'
$ErrorActionPreference = 'Stop'
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
try {
    $payload = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__PAYLOAD__')) | ConvertFrom-Json
    $parameters = @{}
    foreach ($property in $payload.Arguments.PSObject.Properties) { $parameters[$property.Name] = $property.Value }
    & $payload.ScriptPath @parameters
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
        $controls.Output.Clear()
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
        $controls.Output.Text = "$output"
        if ($errors) { $controls.Output.AppendText("`r`nErrors:`r`n$errors") }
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
$controls.Preview.Add_Click({ Start-Run $true })
$controls.Apply.Add_Click({ Start-Run $false })
$window.Add_Closing({
    param($sender, $eventArgs)
    if ($state.Process) {
        $eventArgs.Cancel = $true
        Show-ErrorMessage 'Wait for the current operation to finish before closing the window.'
    }
})
[void]$window.ShowDialog()
