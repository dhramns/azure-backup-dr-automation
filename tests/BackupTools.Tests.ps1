BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../src/BackupTools/BackupTools.psm1') -Force
    $now = [datetime]::new(2026, 11, 30, 12, 0, 0, [DateTimeKind]::Utc)
}

Describe 'Select-LatestRecoveryPoint' {
    It 'picks the newest recovery point' {
        $points = @(
            [pscustomobject]@{ RecoveryPointId = 'old'; RecoveryPointTime = $now.AddHours(-30) }
            [pscustomobject]@{ RecoveryPointId = 'new'; RecoveryPointTime = $now.AddHours(-6) }
        )

        $r = Select-LatestRecoveryPoint -RecoveryPoint $points -MaxAgeHours 24 -Now $now

        $r.RecoveryPoint.RecoveryPointId | Should -Be 'new'
        $r.AgeHours | Should -Be 6
        $r.WithinRpo | Should -BeTrue
    }

    It 'flags an RPO breach when the newest point is too old' {
        $points = @([pscustomobject]@{ RecoveryPointId = 'stale'; RecoveryPointTime = $now.AddHours(-40) })

        $r = Select-LatestRecoveryPoint -RecoveryPoint $points -MaxAgeHours 36 -Now $now

        $r.WithinRpo | Should -BeFalse
    }

    It 'throws when there are no recovery points' {
        { Select-LatestRecoveryPoint -RecoveryPoint @() -MaxAgeHours 24 -Now $now } |
            Should -Throw '*No recovery points*'
    }
}

Describe 'ConvertTo-RestoreTestResult' {
    It 'passes when the job completed, disks exist and RPO is met' {
        $r = ConvertTo-RestoreTestResult -VmName vm1 -RecoveryPointTime $now -RecoveryPointAgeHours 2 `
            -WithinRpo $true -JobStatus Completed -RestoredDiskCount 2 -DurationMinutes 31.27

        $r.Passed | Should -BeTrue
        $r.DurationMinutes | Should -Be 31.3
    }

    It 'fails when <Case>' -ForEach @(
        @{ Case = 'the job failed';      Status = 'Failed';    Disks = 2; Rpo = $true }
        @{ Case = 'no disks came back';  Status = 'Completed'; Disks = 0; Rpo = $true }
        @{ Case = 'the RPO was breached'; Status = 'Completed'; Disks = 2; Rpo = $false }
    ) {
        $r = ConvertTo-RestoreTestResult -VmName vm1 -RecoveryPointTime $now -RecoveryPointAgeHours 2 `
            -WithinRpo $Rpo -JobStatus $Status -RestoredDiskCount $Disks -DurationMinutes 10

        $r.Passed | Should -BeFalse
    }
}

Describe 'Format-RestoreReport' {
    It 'renders a PASS row' {
        $result = ConvertTo-RestoreTestResult -VmName vm-web01 -RecoveryPointTime $now -RecoveryPointAgeHours 2 `
            -WithinRpo $true -JobStatus Completed -RestoredDiskCount 1 -DurationMinutes 12

        $md = Format-RestoreReport -Result $result

        $md | Should -Match '\| vm-web01 \|'
        $md | Should -Match '\*\*PASS\*\*'
    }
}

Describe 'Get-CoverageSummary' {
    It 'excludes exempt VMs from the coverage percentage' {
        $rows = @(
            [pscustomobject]@{ VmName = 'a'; Protected = $true;  Exempt = $false }
            [pscustomobject]@{ VmName = 'b'; Protected = $false; Exempt = $false }
            [pscustomobject]@{ VmName = 'c'; Protected = $false; Exempt = $true }
        )

        $s = Get-CoverageSummary -Row $rows

        $s.TotalVms | Should -Be 3
        $s.InScope | Should -Be 2
        $s.CoveragePercent | Should -Be 50
        ($s.UnprotectedVms -join ',') | Should -Be 'b'
    }

    It 'reports 100% when nothing is in scope' {
        (Get-CoverageSummary -Row @()).CoveragePercent | Should -Be 100
    }
}
