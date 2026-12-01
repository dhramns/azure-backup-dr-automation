Set-StrictMode -Version Latest

function Select-LatestRecoveryPoint {
    <#
    .SYNOPSIS
        Returns the newest recovery point and whether it is inside the RPO.
    .PARAMETER RecoveryPoint
        Recovery point objects (anything with a RecoveryPointTime property).
    .PARAMETER MaxAgeHours
        Recovery point objective in hours.
    .PARAMETER Now
        Reference time (UTC). Injectable so the function is testable.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $RecoveryPoint,

        [Parameter(Mandatory)]
        [int] $MaxAgeHours,

        [datetime] $Now = (Get-Date).ToUniversalTime()
    )

    if ($RecoveryPoint.Count -eq 0) {
        throw 'No recovery points found in the search window.'
    }

    $latest = $RecoveryPoint |
        Sort-Object -Property RecoveryPointTime -Descending |
        Select-Object -First 1

    $ageHours = [math]::Round(($Now - $latest.RecoveryPointTime.ToUniversalTime()).TotalHours, 1)

    [pscustomobject]@{
        RecoveryPoint = $latest
        AgeHours      = $ageHours
        WithinRpo     = ($ageHours -le $MaxAgeHours)
    }
}

function ConvertTo-RestoreTestResult {
    <#
    .SYNOPSIS
        Builds the result record for one restore test and decides pass/fail.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [string] $VmName,
        [Parameter(Mandatory)] [datetime] $RecoveryPointTime,
        [Parameter(Mandatory)] [double] $RecoveryPointAgeHours,
        [Parameter(Mandatory)] [bool] $WithinRpo,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $JobStatus,
        [Parameter(Mandatory)] [int] $RestoredDiskCount,
        [Parameter(Mandatory)] [double] $DurationMinutes
    )

    $passed = $WithinRpo -and ($JobStatus -eq 'Completed') -and ($RestoredDiskCount -gt 0)

    [pscustomobject]@{
        VmName                = $VmName
        RecoveryPointTime     = $RecoveryPointTime
        RecoveryPointAgeHours = $RecoveryPointAgeHours
        WithinRpo             = $WithinRpo
        JobStatus             = $JobStatus
        RestoredDiskCount     = $RestoredDiskCount
        DurationMinutes       = [math]::Round($DurationMinutes, 1)
        Passed                = $passed
    }
}

function Format-RestoreReport {
    <#
    .SYNOPSIS
        Renders restore test results as a Markdown report.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object[]] $Result
    )

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('# Backup restore test')
    $lines.Add('')
    $lines.Add(('Run at {0:yyyy-MM-dd HH:mm} UTC' -f (Get-Date).ToUniversalTime()))
    $lines.Add('')
    $lines.Add('| VM | Recovery point (UTC) | Age (h) | Within RPO | Job | Disks | Minutes | Result |')
    $lines.Add('|---|---|---|---|---|---|---|---|')

    foreach ($r in $Result) {
        $outcome = if ($r.Passed) { 'PASS' } else { 'FAIL' }
        $row = '| {0} | {1:yyyy-MM-dd HH:mm} | {2} | {3} | {4} | {5} | {6} | **{7}** |' -f `
            $r.VmName, $r.RecoveryPointTime, $r.RecoveryPointAgeHours, $r.WithinRpo,
            $r.JobStatus, $r.RestoredDiskCount, $r.DurationMinutes, $outcome
        $lines.Add($row)
    }

    $lines -join [Environment]::NewLine
}

function Get-CoverageSummary {
    <#
    .SYNOPSIS
        Summarises backup coverage rows produced by Get-BackupCoverageReport.ps1.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $Row
    )

    $inScope = @($Row | Where-Object { -not $_.Exempt })
    $protectedVms = @($inScope | Where-Object { $_.Protected })
    $unprotectedVms = @($inScope | Where-Object { -not $_.Protected } | ForEach-Object { $_.VmName })

    $percent = if ($inScope.Count -eq 0) { 100 } else { [math]::Round(100 * $protectedVms.Count / $inScope.Count, 1) }

    [pscustomobject]@{
        TotalVms        = $Row.Count
        Exempt          = $Row.Count - $inScope.Count
        InScope         = $inScope.Count
        Protected       = $protectedVms.Count
        Unprotected     = $unprotectedVms.Count
        CoveragePercent = $percent
        UnprotectedVms  = $unprotectedVms
    }
}

Export-ModuleMember -Function Select-LatestRecoveryPoint, ConvertTo-RestoreTestResult, Format-RestoreReport, Get-CoverageSummary
