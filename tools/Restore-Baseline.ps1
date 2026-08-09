<#
.SYNOPSIS
    Puts the live Nucleus install back to the state four instances were validated on.

.DESCRIPTION
    The fifth-pad work touches three things that live outside git -- the installed
    handler, Nucleus' Settings.ini and the saved game profiles -- so reverting the
    repo alone does not undo it. This restores all three from a backup folder taken
    before the work started, and tells you the one git command that returns the repo.

    Restores by default from the newest folder under
    Documents\hmw-nucleus-handler-backups. Verifies every copy by hash, the same way
    install.ps1 does, because a restore that silently half-applied would be worse
    than no restore at all.

.PARAMETER BackupDir
    Which backup to restore from. Defaults to the most recent one.

.PARAMETER WhatIf
    Report what would be restored without writing anything.

.EXAMPLE
    powershell -File tools\Restore-Baseline.ps1 -WhatIf
    powershell -File tools\Restore-Baseline.ps1
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$BackupRoot  = (Join-Path $env:USERPROFILE 'Documents\hmw-nucleus-handler-backups'),
    [string]$BackupDir,
    [string]$NucleusRoot = 'C:\NucleusCoop'
)

$ErrorActionPreference = 'Stop'

# The baseline commit recorded by the fifth-pad work. Kept here rather than in a
# doc so the script and the sha cannot drift apart.
$BASELINE_SHA = '68fe32c499a837fa78de606086bd6d28b2aca901'

if (-not $BackupDir) {
    if (-not (Test-Path -LiteralPath $BackupRoot)) { Write-Error "no backups at $BackupRoot"; exit 1 }
    $newest = Get-ChildItem -LiteralPath $BackupRoot -Directory | Sort-Object Name -Descending | Select-Object -First 1
    if (-not $newest) { Write-Error "no backup folders under $BackupRoot"; exit 1 }
    $BackupDir = $newest.FullName
}
if (-not (Test-Path -LiteralPath $BackupDir)) { Write-Error "no such backup: $BackupDir"; exit 1 }

"restoring from : $BackupDir"
"into           : $NucleusRoot"
""

# Nucleus parses handlers at startup and rewrites Settings.ini on exit, so a
# running instance would both ignore the restored handler and clobber the
# restored settings.
if (@(Get-Process NucleusCoop -ErrorAction SilentlyContinue).Count -gt 0) {
    Write-Error 'NucleusCoop is running. Close it first: it rewrites Settings.ini on exit.'
    exit 1
}

$plan = @(
    [pscustomobject]@{ From = Join-Path $BackupDir 'HorizonMW.js'; To = Join-Path $NucleusRoot 'handlers\HorizonMW.js' }
    [pscustomobject]@{ From = Join-Path $BackupDir 'Settings.ini'; To = Join-Path $NucleusRoot 'Settings.ini' }
)

$assetSrc = Join-Path $BackupDir 'HorizonMW'
if (Test-Path -LiteralPath $assetSrc) {
    foreach ($f in Get-ChildItem -LiteralPath $assetSrc -Recurse -File) {
        $rel = $f.FullName.Substring($assetSrc.Length).TrimStart('\')
        $plan += [pscustomobject]@{ From = $f.FullName; To = Join-Path $NucleusRoot "handlers\HorizonMW\$rel" }
    }
}

$profSrc = Join-Path $BackupDir 'game profiles-HorizonMW'
if (Test-Path -LiteralPath $profSrc) {
    foreach ($f in Get-ChildItem -LiteralPath $profSrc -File) {
        $plan += [pscustomobject]@{ From = $f.FullName; To = Join-Path $NucleusRoot "game profiles\HorizonMW\$($f.Name)" }
    }
}

$failed = 0
foreach ($item in $plan) {
    $rel = $item.To.Substring($NucleusRoot.Length).TrimStart('\')
    if (-not $PSCmdlet.ShouldProcess($rel, 'restore')) { "  would restore  $rel"; continue }

    $dir = Split-Path -Parent $item.To
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Copy-Item -LiteralPath $item.From -Destination $item.To -Force

    if ((Get-FileHash -LiteralPath $item.From).Hash -eq (Get-FileHash -LiteralPath $item.To).Hash) {
        "  ok        $rel"
    } else {
        "  MISMATCH  $rel"
        $failed++
    }
}

""
if ($failed -gt 0) { "$failed file(s) failed to verify"; exit 1 }

# Profiles added after the backup are not removed, because deleting a profile the
# user made since is not this script's call. They are listed so the state is not
# a surprise.
$liveProfiles = Join-Path $NucleusRoot 'game profiles\HorizonMW'
if ((Test-Path -LiteralPath $profSrc) -and (Test-Path -LiteralPath $liveProfiles)) {
    $backedUp = (Get-ChildItem -LiteralPath $profSrc -File).Name
    $extra    = Get-ChildItem -LiteralPath $liveProfiles -File | Where-Object { $backedUp -notcontains $_.Name }
    if ($extra) {
        "profiles created since the backup, left in place:"
        $extra | ForEach-Object { "  $($_.Name)" }
        ""
    }
}

"live install restored."
""
"to return the repo as well:"
"  git checkout $($BASELINE_SHA.Substring(0,7))     # detached, or:"
"  git reset --hard $($BASELINE_SHA.Substring(0,7)) # on branch five-controllers"
exit 0
