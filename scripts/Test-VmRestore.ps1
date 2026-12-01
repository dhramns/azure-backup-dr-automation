<#
.SYNOPSIS
    Proves that a VM backup can actually be restored.

.DESCRIPTION
    1. Finds the newest recovery point for the VM and checks it against the RPO.
    2. Restores the VM's managed disks into an isolated resource group.
    3. Waits for the restore job and confirms the disks were created.
    4. Writes a Markdown report and deletes the restored disks (unless -KeepRestoredDisks).

    Exits with code 1 if the test fails, so it can gate a pipeline.

.EXAMPLE
    ./Test-VmRestore.ps1 -VaultName rsv-platform-prod -VaultResourceGroup rg-platform-prod-backup `
        -VmName vm-web01 -TargetResourceGroup rg-platform-prod-restore-test `
        -StagingStorageAccountName strestoreab12cd34 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string] $VaultName,
    [Parameter(Mandatory)] [string] $VaultResourceGroup,
    [Parameter(Mandatory)] [string] $VmName,
    [Parameter(Mandatory)] [string] $TargetResourceGroup,
    [Parameter(Mandatory)] [string] $StagingStorageAccountName,
    [string] $StagingStorageAccountResourceGroup = $TargetResourceGroup,
    [int] $MaxRecoveryPointAgeHours = 36,
    [int] $TimeoutMinutes = 120,
    [string] $ReportPath = './restore-test-report.md',
    [switch] $KeepRestoredDisks
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '../src/BackupTools/BackupTools.psm1') -Force

$started = (Get-Date).ToUniversalTime()
$vault = Get-AzRecoveryServicesVault -Name $VaultName -ResourceGroupName $VaultResourceGroup

$container = Get-AzRecoveryServicesBackupContainer -ContainerType AzureVM -FriendlyName $VmName -VaultId $vault.ID
if ($null -eq $container) {
    throw "VM '$VmName' is not protected in vault '$VaultName'."
}

$item = Get-AzRecoveryServicesBackupItem -Container $container -WorkloadType AzureVM -VaultId $vault.ID
$points = Get-AzRecoveryServicesBackupRecoveryPoint -Item $item -VaultId $vault.ID `
    -StartDate $started.AddDays(-7) -EndDate $started

$selection = Select-LatestRecoveryPoint -RecoveryPoint @($points) -MaxAgeHours $MaxRecoveryPointAgeHours -Now $started
$point = $selection.RecoveryPoint
Write-Information "Latest recovery point: $($point.RecoveryPointTime) UTC ($($selection.AgeHours)h old, within RPO: $($selection.WithinRpo))" -InformationAction Continue

$jobStatus = 'NotRun'
$restoredDisks = @()

if ($PSCmdlet.ShouldProcess($VmName, "Restore disks from recovery point $($point.RecoveryPointId) into $TargetResourceGroup")) {
    $job = Restore-AzRecoveryServicesBackupItem -RecoveryPoint $point -VaultId $vault.ID -VaultLocation $vault.Location `
        -StorageAccountName $StagingStorageAccountName -StorageAccountResourceGroupName $StagingStorageAccountResourceGroup `
        -TargetResourceGroupName $TargetResourceGroup

    Write-Information "Restore job $($job.JobId) started. Waiting up to $TimeoutMinutes minutes..." -InformationAction Continue
    $job = Wait-AzRecoveryServicesBackupJob -Job $job -VaultId $vault.ID -Timeout ($TimeoutMinutes * 60)
    $jobStatus = [string]$job.Status

    $restoredDisks = @(Get-AzDisk -ResourceGroupName $TargetResourceGroup |
        Where-Object { $_.TimeCreated -ge $started.AddMinutes(-5) })
}

$result = ConvertTo-RestoreTestResult -VmName $VmName `
    -RecoveryPointTime $point.RecoveryPointTime `
    -RecoveryPointAgeHours $selection.AgeHours `
    -WithinRpo $selection.WithinRpo `
    -JobStatus $jobStatus `
    -RestoredDiskCount $restoredDisks.Count `
    -DurationMinutes ((Get-Date).ToUniversalTime() - $started).TotalMinutes

Format-RestoreReport -Result $result | Set-Content -Path $ReportPath -Encoding utf8
Write-Information "Report written to $ReportPath" -InformationAction Continue

if (-not $KeepRestoredDisks) {
    foreach ($disk in $restoredDisks) {
        if ($PSCmdlet.ShouldProcess($disk.Name, 'Delete restored test disk')) {
            Remove-AzDisk -ResourceGroupName $TargetResourceGroup -DiskName $disk.Name -Force | Out-Null
        }
    }
}

$result

if (-not $result.Passed -and -not $WhatIfPreference) {
    exit 1
}
