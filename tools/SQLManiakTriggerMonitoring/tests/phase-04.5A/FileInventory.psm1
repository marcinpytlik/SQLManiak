function ConvertFrom-LabXelName {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $name = ($Path -split '[/\\]')[-1]
    $m = [regex]::Match($name,'^TriggerMonitoringLabXE_([0-9]+)_([0-9]+)\.xel$',[System.Text.RegularExpressions.RegexOptions]::CultureInvariant)
    $index = 0L
    $ticks = 0L
    $utc = $null
    if ($m.Success -and [long]::TryParse($m.Groups[1].Value,[ref]$index) -and [long]::TryParse($m.Groups[2].Value,[ref]$ticks)) {
        try { $utc = [datetime]::FromFileTimeUtc($ticks) } catch { $utc = $null }
    }
    [pscustomobject]@{
        Path = $Path
        Recognized = ($null -ne $utc)
        NameIndex = if ($null -ne $utc) { $index } else { $null }
        NameFileTime = if ($null -ne $utc) { $ticks } else { $null }
        CandidateUTC = $utc
    }
}
Export-ModuleMember -Function ConvertFrom-LabXelName
