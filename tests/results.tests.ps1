$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'ADGroupGpo.Results.ps1')

$cases = @(
    ,@("GPO 'Policy' ar inte tom. Granska den i GPMC.", "GPO 'Policy' is not empty. Review it in GPMC.")
    ,@("Ogiltig namnmall 'abc'. Anvand {ServerName} och valfritt {OUPath}.", "Invalid name template 'abc'. Use {ServerName} and optionally {OUPath}.")
    ,@('LocalGroup far inte vara tomt.', 'LocalGroup must not be empty.')
    ,@("Hittade inte exakt en server med namnet 'SRV1'.", "Did not find exactly one computer named 'SRV1'.")
    ,@("Datorn 'SRV1' ligger inte direkt i ett OU under 'OU=Servers'.", "Computer 'SRV1' is not directly in an OU under 'OU=Servers'.")
    ,@("OU 'Department' kan inte anvandas i namnstandarden.", "OU 'Department' cannot be used in the name template.")
    ,@('Namnkrock i GroupName: one, two. Andra namnstandarden.', 'Name collision in GroupName: one, two. Change the name templates.')
    ,@('Datorer att kontrollera: 2', 'Computers to check: 2')
    ,@("SRV1: AD-gruppen 'Group' och GPO:n 'Policy' finns redan. Hoppar over.", "SRV1: AD group 'Group' and GPO 'Policy' already exist. Skipping.")
    ,@("SRV1: Gruppnamnet 'Group' ar langre an 64 tecken. Anvand en kortare namnmall.", "SRV1: Group name 'Group' exceeds 64 characters. Use a shorter template.")
    ,@("Flera GPO:er heter 'Policy'.", "Multiple GPOs are named 'Policy'.")
    ,@("Reparation kraver att bade gruppen 'Group' och GPO:n 'Policy' redan finns.", "Repair requires both group 'Group' and GPO 'Policy' to exist.")
    ,@("'Group' ar inte en global sakerhetsgrupp.", "'Group' is not a global security group.")
    ,@("GPO 'Policy' matchar inte den forvantade konfigurationen.", "GPO 'Policy' does not match the expected configuration.")
    ,@("GPO 'Policy' ar redan lankad. Granska den i GPMC.", "GPO 'Policy' is already linked. Review it in GPMC.")
    ,@('What if: Performing the operation "Konfigurera ''Group'' i lokala gruppen ''Users'' via ''Policy''" on target "SRV1 (OU=Servers,DC=corp)".', 'What if: Performing the operation "Configure ''Group'' in local group ''Users'' via ''Policy''" on target "SRV1 (OU=Servers,DC=corp)".')
    ,@("SRV1: Skapar 'Group'.", "SRV1: Creating 'Group'.")
    ,@("Ovantad sakerhetsfiltrering for 'Policy'. GPO:n lankas inte.", "Unexpected security filtering for 'Policy'. The GPO will not be linked.")
    ,@("SRV1: Klart. 'Group' laggs till i 'Users' via 'Policy'.", "SRV1: Completed. 'Group' is added to 'Users' via 'Policy'.")
    ,@('2 server/dator(er) kunde inte konfigureras. Se varningarna ovan.', '2 computer(s) could not be configured. See the warnings above.')
)
foreach ($case in $cases) {
    $actual = Convert-GuiResultMessage $case[0]
    if ($actual -cne $case[1]) { throw "Expected '$($case[1])', got '$actual'." }
}
$special = "SRV1: Skapar 'Datorer att kontrollera: 1'."
if ((Convert-GuiResultMessage $special) -cne "SRV1: Creating 'Datorer att kontrollera: 1'.") {
    throw 'A name was changed while translating a message.'
}
$external = 'External error: Skapar unexpected text.'
if ((Convert-GuiResultMessage $external) -cne $external) { throw 'An external error was changed.' }

$rows = @(Convert-GuiResultRows -Output "Datorer att kontrollera: 2`nWARNING: SRV1: Flera GPO:er heter 'Policy'.`nWhat if: Performing the operation `"Other`" on target `"SRV1`"." -Errors "2 server/dator(er) kunde inte konfigureras. Se varningarna ovan.`nExternal error")
if ($rows.Count -ne 5 -or $rows[0].Type -ne 'Info' -or $rows[1].Type -ne 'Warning' -or
    $rows[1].Message -ne "SRV1: Multiple GPOs are named 'Policy'." -or
    $rows[2].Type -ne 'Preview' -or $rows[3].Type -ne 'Error' -or $rows[4].Message -ne 'External error') {
    throw 'Result rows did not preserve their stream types and messages.'
}
if (@(Convert-GuiResultRows -Output '' -Errors '').Count -ne 0) { throw 'Empty output should not produce rows.' }

$source = Get-Content -LiteralPath (Join-Path $root 'Create-ADgroupAndGPO-GUI.ps1') -Raw
$xamlMatch = [regex]::Match($source, "(?s)\[xml\]\`$xaml = @'\r?\n(.*?)\r?\n'@")
[xml]$xaml = $xamlMatch.Groups[1].Value
$ns = New-Object System.Xml.XmlNamespaceManager($xaml.NameTable)
$ns.AddNamespace('w', 'http://schemas.microsoft.com/winfx/2006/xaml/presentation')
$grid = $xaml.SelectSingleNode("//w:DataGrid[@Name='Output']", $ns)
$message = $grid.SelectSingleNode(".//w:TextBlock[@Text='{Binding Message}']", $ns)
$column = $grid.SelectSingleNode(".//w:DataGridTemplateColumn[@Header='Result']", $ns)
if ($grid.HorizontalScrollBarVisibility -ne 'Disabled' -or $message.TextWrapping -ne 'Wrap' -or
    $column.Width -ne '*' -or $grid.VerticalScrollBarVisibility -ne 'Auto') {
    throw 'The result table must wrap to fit horizontally and allow vertical scrolling.'
}
'Result table tests passed.'
