function Convert-GuiResultMessage([string]$Message) {
    # Translate only the backend's fixed phrases; preserve names and external errors.
    $translations = @(
        ,@('GPO ''(.*)'' ar inte tom\. Granska den i GPMC\.', 'GPO ''$1'' is not empty. Review it in GPMC.')
        ,@('Ogiltig namnmall ''(.*)''\. Anvand \{ServerName\} och valfritt \{OUPath\}\.', 'Invalid name template ''$1''. Use {ServerName} and optionally {OUPath}.')
        ,@('LocalGroup far inte vara tomt\.', 'LocalGroup must not be empty.')
        ,@('Hittade inte exakt en server med namnet ''(.*)''\.', 'Did not find exactly one computer named ''$1''.')
        ,@('Datorn ''(.*)'' ligger inte direkt i ett OU under ''(.*)''\.', 'Computer ''$1'' is not directly in an OU under ''$2''.')
        ,@('OU ''(.*)'' kan inte anvandas i namnstandarden\.', 'OU ''$1'' cannot be used in the name template.')
        ,@('Namnkrock i (.*): (.*)\. Andra namnstandarden\.', 'Name collision in $1: $2. Change the name templates.')
        ,@('Datorer att kontrollera: (\d+)', 'Computers to check: $1')
        ,@('AD-gruppen ''(.*)'' och GPO:n ''(.*)'' finns redan\. Hoppar over\.', 'AD group ''$1'' and GPO ''$2'' already exist. Skipping.')
        ,@('Gruppnamnet ''(.*)'' ar langre an 64 tecken\. Anvand en kortare namnmall\.', 'Group name ''$1'' exceeds 64 characters. Use a shorter template.')
        ,@('Flera GPO:er heter ''(.*)''\.', 'Multiple GPOs are named ''$1''.')
        ,@('Reparation kraver att bade gruppen ''(.*)'' och GPO:n ''(.*)'' redan finns\.', 'Repair requires both group ''$1'' and GPO ''$2'' to exist.')
        ,@('''(.*)'' ar inte en global sakerhetsgrupp\.', '''$1'' is not a global security group.')
        ,@('GPO ''(.*)'' matchar inte den forvantade konfigurationen\.', 'GPO ''$1'' does not match the expected configuration.')
        ,@('GPO ''(.*)'' ar redan lankad\. Granska den i GPMC\.', 'GPO ''$1'' is already linked. Review it in GPMC.')
        ,@('(What if: Performing the operation ")Konfigurera ''(.*)'' i lokala gruppen ''(.*)'' via ''(.*)''(" on target ".*"\.)', '$1Configure ''$2'' in local group ''$3'' via ''$4''$5')
        ,@('Skapar ''(.*)''\.', 'Creating ''$1''.')
        ,@('Ovantad sakerhetsfiltrering for ''(.*)''\. GPO:n lankas inte\.', 'Unexpected security filtering for ''$1''. The GPO will not be linked.')
        ,@('Klart\. ''(.*)'' laggs till i ''(.*)'' via ''(.*)''\.', 'Completed. ''$1'' is added to ''$2'' via ''$3''.')
        ,@('(\d+) server/dator\(er\) kunde inte konfigureras\. Se varningarna ovan\.', '$1 computer(s) could not be configured. See the warnings above.')
    )
    foreach ($translation in $translations) {
        $pattern = '^(?<computer>[^:\r\n]+: )?(?:' + $translation[0] + ')$'
        if ($Message -match $pattern) {
            $prefix = $Matches['computer']
            $body = $Message.Substring($prefix.Length)
            return $prefix + [regex]::Replace($body, '^' + $translation[0] + '$', $translation[1])
        }
    }
    return $Message
}

function Convert-GuiResultRows {
    param([string]$Output, [string]$Errors)
    foreach ($stream in @(
        @{ Text = $Output; Type = 'Info' },
        @{ Text = $Errors; Type = 'Error' }
    )) {
        foreach ($line in ($stream.Text -split '\r?\n')) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $type = $stream.Type
            if ($type -eq 'Info' -and $line -match '^WARNING:\s*(.*)$') {
                $type = 'Warning'
                $line = $Matches[1]
            }
            elseif ($type -eq 'Info' -and $line -match '^What if:') { $type = 'Preview' }
            [pscustomobject]@{
                Type = $type
                Message = Convert-GuiResultMessage $line
            }
        }
    }
}
