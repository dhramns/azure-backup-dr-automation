# Azure Backup & DR Automation

[![ci](https://github.com/dhramns/azure-backup-dr-automation/actions/workflows/ci.yml/badge.svg)](https://github.com/dhramns/azure-backup-dr-automation/actions/workflows/ci.yml)

> **A backup you've never restored is a hope, not a backup.**

This repo does two jobs. It deploys Azure Backup as code, and it **proves the backups work** by restoring them on a schedule and checking coverage every week.

## What's inside

| Part | What it does |
|---|---|
| `infra/` (Terraform) | GRS Recovery Services vault with cross-region restore, soft delete and immutability. A nightly policy and an enhanced 4-hourly policy for critical servers, VM protection, diagnostics to Log Analytics, an isolated restore-test resource group, and an *audit* policy that reports any unprotected VM |
| `scripts/Test-VmRestore.ps1` | Finds the newest recovery point, checks it against the RPO, restores the disks into the isolated resource group, waits for the job, verifies the disks exist, writes a report and cleans up. Exits 1 on failure |
| `scripts/Get-BackupCoverageReport.ps1` | Lists every VM and whether it's protected, and calculates coverage %. `backup=exempt` tags are respected. Can fail the run if anything is unprotected |
| `src/BackupTools/` | Pure, unit-tested helper functions used by both scripts |
| `.github/workflows/` | CI (Terraform validate, PSScriptAnalyzer, Pester), a **monthly restore test** as a matrix across VMs, and a **weekly coverage check**, both authenticating with OIDC |

## Restore test flow

```mermaid
sequenceDiagram
  participant GH as GitHub Actions (monthly)
  participant RSV as Recovery Services vault
  participant RG as rg-restore-test
  GH->>RSV: Get newest recovery point
  GH->>GH: Within RPO? (default 36h)
  GH->>RSV: Restore managed disks
  RSV->>RG: Create disks
  GH->>RSV: Wait for job (timeout 2h)
  GH->>RG: Verify disks exist
  GH->>GH: Markdown report → job summary
  GH->>RG: Delete restored disks
```

A test **passes** only when all three are true: the recovery point is within the RPO, the restore job completed, and at least one disk came back.

## Running locally

```powershell
Connect-AzAccount
./scripts/Test-VmRestore.ps1 -VaultName rsv-platform-prod -VaultResourceGroup rg-platform-prod-backup `
    -VmName vm-web01 -TargetResourceGroup rg-platform-prod-restore-test `
    -StagingStorageAccountName <from terraform output> -WhatIf

./scripts/Get-BackupCoverageReport.ps1 -FailOnUnprotected
```

Run the tests with `Invoke-Pester ./tests`. They don't need Azure.

## Enabling the scheduled workflows

1. Create an Entra app registration with a **federated credential** for this repo's `dr-test` environment and `main` branch.
2. Grant it *Backup Operator* on the vault, *Contributor* on the restore-test resource group, and *Reader* on the subscription.
3. Add the secrets and variables listed at the top of [`restore-test.yml`](.github/workflows/restore-test.yml).

Until `VAULT_NAME` is set, the scheduled jobs skip instead of failing.

## Design notes

- **Immutability starts as `Unlocked`.** Switching to `Locked` is irreversible, so do it deliberately once the retention settings are agreed.
- **The restore-test resource group is isolated** and has no network attachments, so restored disks never collide with production.
- **The audit policy, not a deploy-if-not-exists policy**, reports gaps. Protection is set explicitly in Terraform, so drift shows up in a plan instead of happening silently.
