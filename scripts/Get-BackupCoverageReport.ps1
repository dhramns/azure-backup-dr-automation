<#
.SYNOPSIS
    Lists every VM in the current subscription and whether it is backed up.

.DESCRIPTION
    VMs tagged backup=exempt are reported but excluded from the coverage figure.
    Writes a CSV and a Markdown summary. With -FailOnUnprotected the script exits 1
    when any in-scope VM is unprotected, so it can run as a scheduled compliance check.
#>
[CmdletBinding()]
param(
    [string] $CsvPath = './backup-coverage.csv',
    [string] $SummaryPath = './backup-coverage.md',
    [switch] $FailOnUnprotected
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '../src/BackupTools/BackupTools.psm1') -Force

$rows = foreach ($vm in Get-AzVM) {
    $status = Get-AzRecoveryServicesBackupStatus -Name $vm.Name -ResourceGroupName $vm.ResourceGroupName -Type AzureVM
    $exempt = ($null -ne $vm.Tags) -and $vm.Tags.ContainsKey('backup') -and ($vm.Tags['backup'] -eq 'exempt')

    [pscustomobject]@{
        VmName        = $vm.Name
        ResourceGroup = $vm.ResourceGroupName
        Location      = $vm.Location
        Protected     = [bool]$status.BackedUp
        VaultId       = $status.VaultId
        Exempt        = $exempt
    }
}

$rows = @($rows)
$rows | Export-Csv -Path $CsvPath -NoTypeInformation
$summary = Get-CoverageSummary -Row $rows

$md = @(
    '# Backup coverage'
    ''
    "| VMs | Exempt | In scope | Protected | Unprotected | Coverage |"
    '|---|---|---|---|---|---|'
    "| $($summary.TotalVms) | $($summary.Exempt) | $($summary.InScope) | $($summary.Protected) | $($summary.Unprotected) | $($summary.CoveragePercent)% |"
    ''
)
if ($summary.Unprotected -gt 0) {
    $md += '## Unprotected VMs'
    $md += ($summary.UnprotectedVms | ForEach-Object { "- $_" })
}
$md -join [Environment]::NewLine | Set-Content -Path $SummaryPath -Encoding utf8

$summary

if ($FailOnUnprotected -and $summary.Unprotected -gt 0) {
    Write-Error "$($summary.Unprotected) VM(s) are not backed up: $($summary.UnprotectedVms -join ', ')" -ErrorAction Continue
    exit 1
}
