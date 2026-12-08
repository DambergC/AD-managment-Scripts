function Get-OuTreeData {
    param([string]$DomainDn, [object[]]$OrganizationalUnits)

    $nodes = @{}
    $root = [pscustomobject]@{
        Name = $DomainDn; DistinguishedName = $DomainDn; IsOu = $false
        Children = New-Object 'System.Collections.Generic.List[object]'
    }
    $nodes[$DomainDn] = $root
    foreach ($ou in $OrganizationalUnits) {
        $dn = $ou.DistinguishedName
        if ([string]::IsNullOrWhiteSpace($dn) -or [string]::IsNullOrWhiteSpace($ou.Name)) {
            throw 'An organizational unit is missing its name or distinguished name.'
        }
        $current = $dn
        while ($current -ine $DomainDn) {
            if (-not $nodes.ContainsKey($current)) {
                $parent = ($current -split '^(?:\\.|[^\\,])+,', 2)[-1]
                if ($parent -eq $current -or [string]::IsNullOrWhiteSpace($parent)) {
                    throw "OU '$dn' is not under domain '$DomainDn'."
                }
                $nodes[$current] = [pscustomobject]@{
                    Name = $current.Substring(0, $current.Length - $parent.Length - 1)
                    DistinguishedName = $current; IsOu = $false
                    Children = New-Object 'System.Collections.Generic.List[object]'
                }
            }
            $current = ($current -split '^(?:\\.|[^\\,])+,', 2)[-1]
            if ($current -eq $dn) { throw "Invalid distinguished name '$dn'." }
        }
        $nodes[$dn].Name = $ou.Name
        $nodes[$dn].IsOu = $true
    }
    foreach ($node in $nodes.Values) {
        if ($node.DistinguishedName -ieq $DomainDn) { continue }
        $parent = ($node.DistinguishedName -split '^(?:\\.|[^\\,])+,', 2)[-1]
        $nodes[$parent].Children.Add($node)
    }
    return $root
}

function Add-OuTreeItems($ParentItem, $Node) {
    foreach ($child in @($Node.Children | Sort-Object Name)) {
        $item = New-Object System.Windows.Controls.TreeViewItem
        $item.Header = $child.Name
        $item.Tag = $child
        $item.ToolTip = $child.DistinguishedName
        $null = $ParentItem.Items.Add($item)
        Add-OuTreeItems $item $child
    }
}

function Get-DomainOuTree {
    Import-Module ActiveDirectory -ErrorAction Stop
    $domain = Get-ADDomain -ErrorAction Stop
    $ous = @(Get-ADOrganizationalUnit -SearchBase $domain.DistinguishedName -SearchScope Subtree `
        -Filter * -Server $domain.PDCEmulator -ErrorAction Stop)
    [pscustomobject]@{
        DomainName = $domain.DNSRoot
        Root = Get-OuTreeData -DomainDn $domain.DistinguishedName -OrganizationalUnits $ous
    }
}

function Select-OrganizationalUnit {
    param($Owner)

    $previousCursor = $Owner.Cursor
    try {
        $Owner.Cursor = [System.Windows.Input.Cursors]::Wait
        $domainTree = Get-DomainOuTree
    }
    finally { $Owner.Cursor = $previousCursor }

    [xml]$pickerXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        Title="Select an organizational unit" Width="650" Height="550" MinWidth="450" MinHeight="350"
        WindowStartupLocation="CenterOwner" ShowInTaskbar="False">
  <Grid Margin="12">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <TextBlock Text="Select an organizational unit. Domain and container nodes cannot be selected." TextWrapping="Wrap" Margin="0,0,0,8"/>
    <TreeView Name="OuTree" Grid.Row="1"/>
    <TextBox Name="SelectedDn" Grid.Row="2" Margin="0,8,0,8" IsReadOnly="True" TextWrapping="Wrap" Text="Select an OU"/>
    <StackPanel Grid.Row="3" Orientation="Horizontal" HorizontalAlignment="Right">
      <Button Name="SelectButton" Content="Select" IsEnabled="False" Padding="16,4" Margin="0,0,8,0" IsDefault="True"/>
      <Button Name="CancelButton" Content="Cancel" Padding="16,4" IsCancel="True"/>
    </StackPanel>
  </Grid>
</Window>
'@
    $reader = New-Object System.Xml.XmlNodeReader $pickerXaml
    try { $dialog = [Windows.Markup.XamlReader]::Load($reader) }
    finally { $reader.Dispose() }
    $dialog.Owner = $Owner
    $tree = $dialog.FindName('OuTree')
    $selectedDn = $dialog.FindName('SelectedDn')
    $selectButton = $dialog.FindName('SelectButton')
    $rootItem = New-Object System.Windows.Controls.TreeViewItem
    $rootItem.Header = $domainTree.DomainName
    $rootItem.Tag = $domainTree.Root
    $rootItem.IsExpanded = $true
    $null = $tree.Items.Add($rootItem)
    Add-OuTreeItems $rootItem $domainTree.Root
    $tree.Add_SelectedItemChanged({
        $selected = $tree.SelectedItem
        $selectButton.IsEnabled = [bool]($selected -and $selected.Tag.IsOu)
        $selectedDn.Text = if ($selected) { $selected.Tag.DistinguishedName } else { 'Select an OU' }
    })
    $selectButton.Add_Click({ $dialog.DialogResult = $true })
    if ($dialog.ShowDialog() -eq $true) { return $tree.SelectedItem.Tag.DistinguishedName }
}
