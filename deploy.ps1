# Copy settings from this repo into your home folder.
# - Default (no target switch): Antigravity only:
#     agents               -> ~/.gemini/config/agents
#     skills               -> ~/.agents/skills
# - -Claude: also deploy Claude Code copies from .\targets\claude\.
# - -Codex:  also deploy Codex copies from .\targets\codex\.
# - -All:    deploy Antigravity, Claude Code, and Codex.
# - Before copying, it compares the home copies with the repo:
#     * A file that differs and is newer at home stops the deploy, so that a
#       direct edit in the home folder is not overwritten. Run backup.ps1
#       first, or pass -Force to overwrite.
#     * An old file is one that was in the repo at some point (git history)
#       and is gone now, but still exists at home. It is listed, and deleted
#       only with -Prune. Files the repo never had are never touched.
# - Before copying, saves the current copies to %TEMP%\agent-deploy-backup\<timestamp>.
# Usage:
#   powershell -ExecutionPolicy Bypass -File .\deploy.ps1 [-All|-Claude|-Codex] -DryRun
#   powershell -ExecutionPolicy Bypass -File .\deploy.ps1 [-All|-Claude|-Codex]
#   powershell -ExecutionPolicy Bypass -File .\deploy.ps1 [-All|-Claude|-Codex] -Prune
# (Kept ASCII-only so Windows PowerShell 5.1 parses it under any code page.)
param([switch]$Claude, [switch]$Codex, [switch]$All, [switch]$DryRun, [switch]$Prune, [switch]$Force)

$ErrorActionPreference = 'Stop'
$repo = $PSScriptRoot
$home_ = $env:USERPROFILE
$exclude = @('synced', '__pycache__')

$doAgy    = $All -or (-not $Claude -and -not $Codex)
$doClaude = $All -or $Claude
$doCodex  = $All -or $Codex

# Each entry: @{ label; src; dst; hist = @(git source prefixes for -Prune) }
$targets = @()
if ($doAgy) {
    $targets += @{
        label = 'antigravity-agents'
        src   = 'agents'
        dst   = '.gemini\config\agents'
        hist  = @('agents', 'portable/antigravity/agents')
    }
}
if ($doCodex) {
    # targets\codex\skills has the exact same skills as .\skills\ plus agents\openai.yaml.
    # Both Antigravity and Codex read ~/.agents/skills.
    $targets += @{
        label = 'agents-skills'
        src   = 'targets\codex\skills'
        dst   = '.agents\skills'
        hist  = @('targets/codex/skills', 'skills', 'portable/skills')
    }
    $targets += @{
        label = 'codex-agents'
        src   = 'targets\codex\agents'
        dst   = '.codex\agents'
        hist  = @('targets/codex/agents', 'portable/codex/agents')
    }
} elseif ($doAgy) {
    $targets += @{
        label = 'agents-skills'
        src   = 'skills'
        dst   = '.agents\skills'
        hist  = @('skills', 'targets/codex/skills', 'portable/skills')
    }
}
if ($doClaude) {
    $targets += @{
        label = 'claude-agents'
        src   = 'targets\claude\agents'
        dst   = '.claude\agents'
        hist  = @('targets/claude/agents', 'agents', 'claude-only/agents')
    }
    $targets += @{
        label = 'claude-skills'
        src   = 'targets\claude\skills'
        dst   = '.claude\skills'
        hist  = @('targets/claude/skills', 'skills', 'claude-only/skills')
    }
    $targets += @{
        label = 'claude-tools'
        src   = 'targets\claude\tools'
        dst   = '.claude\tools'
        hist  = @('targets/claude/tools', 'tools', 'claude-only/tools')
    }
}

function Invoke-Robocopy([string[]]$rcArgs, [string]$what) {
    robocopy @rcArgs
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for $what (exit code $LASTEXITCODE)" }
}

function Test-Excluded([string]$rel) {
    foreach ($part in $rel.Split('\')) { if ($exclude -contains $part) { return $true } }
    return $false
}

function Get-RelFiles([string]$root) {
    if (-not (Test-Path $root)) { return @() }
    $full = (Resolve-Path $root).Path.TrimEnd('\')
    return @(Get-ChildItem $full -Recurse -File -Force |
        ForEach-Object { $_.FullName.Substring($full.Length + 1) } |
        Where-Object { -not (Test-Excluded $_) })
}

foreach ($t in $targets) {
    if (-not (Test-Path (Join-Path $repo $t.src))) { throw "Missing $($t.src) in the repo. Run build.ps1 first." }
}

# ---- Compare the home copies with the repo ----
$homeNewer = @(); $repoNewer = @(); $old = @()
foreach ($t in $targets) {
    $src = Join-Path $repo $t.src; $dst = Join-Path $home_ $t.dst
    $now = Get-RelFiles $src
    foreach ($rel in $now) {
        $a = Join-Path $src $rel; $b = Join-Path $dst $rel
        if (-not (Test-Path $b)) { continue }
        if ((Get-FileHash $a).Hash -eq (Get-FileHash $b).Hash) { continue }
        if ((Get-Item $b).LastWriteTimeUtc -gt (Get-Item $a).LastWriteTimeUtc) { $homeNewer += $b } else { $repoNewer += $b }
    }
    foreach ($hp in $t.hist) {
        $prefix = $hp.TrimEnd('/') + '/'
        $ever = @(git -C $repo -c core.quotePath=false log --all --format= --name-only -- $hp)
        if ($LASTEXITCODE -ne 0) { throw "git log failed in $repo" }
        foreach ($p in ($ever | Where-Object { $_ -and $_.StartsWith($prefix) } | Sort-Object -Unique)) {
            $rel = $p.Substring($prefix.Length).Replace('/', '\')
            if ((Test-Excluded $rel) -or ($now -contains $rel)) { continue }
            $b = Join-Path $dst $rel
            if ((Test-Path $b -PathType Leaf) -and ($old -notcontains $b)) { $old += $b }
        }
    }
}

if ($repoNewer.Count -gt 0) {
    Write-Host "== Changed in the repo, will be overwritten at home ($($repoNewer.Count)):"
    $repoNewer | ForEach-Object { Write-Host "  $_" }
}
if ($homeNewer.Count -gt 0) {
    Write-Host "== NEWER AT HOME than in the repo ($($homeNewer.Count)):"
    $homeNewer | ForEach-Object { Write-Host "  $_" }
}
if ($old.Count -gt 0) {
    $what = if (-not $Prune) { 'deleted only with -Prune' } elseif ($DryRun) { 'would be deleted with -Prune' } else { 'will be deleted' }
    Write-Host "== Old files no longer in the repo, $what ($($old.Count)):"
    $old | ForEach-Object { Write-Host "  $_" }
}

if ($DryRun) {
    foreach ($t in $targets) {
        Write-Host "== $($t.label) -> ~\$($t.dst) (dry run: files that would be added or overwritten)"
        Invoke-Robocopy (@((Join-Path $repo $t.src), (Join-Path $home_ $t.dst), '/E', '/L', '/NJH', '/NJS', '/NDL', '/NP', '/XD') + $exclude) $t.label
    }
    $global:LASTEXITCODE = 0
    exit 0
}

if ($homeNewer.Count -gt 0 -and -not $Force) {
    throw "Stopped: the files listed above are newer at home. Run backup.ps1 to keep them, or rerun with -Force to overwrite them."
}

$stamp  = Get-Date -Format 'yyyyMMdd-HHmmss'
$backup = Join-Path $env:TEMP "agent-deploy-backup\$stamp"
foreach ($t in $targets) {
    $from = Join-Path $home_ $t.dst
    if (Test-Path $from) {
        Invoke-Robocopy (@($from, (Join-Path $backup $t.label), '/E', '/NFL', '/NDL', '/NJH', '/NJS', '/NP', '/XD') + $exclude) "backup of $($t.label)" | Out-Null
    }
}
Write-Host "Saved current copies to $backup"

foreach ($t in $targets) {
    Invoke-Robocopy (@((Join-Path $repo $t.src), (Join-Path $home_ $t.dst), '/E', '/NFL', '/NDL', '/NJH', '/NJS', '/NP', '/XD') + $exclude) $t.label | Out-Null
    Write-Host "Deployed $($t.label) -> ~\$($t.dst)"
}

if ($Prune -and $old.Count -gt 0) {
    $roots = @($targets | ForEach-Object { (Join-Path $home_ $_.dst).TrimEnd('\') })
    foreach ($b in $old) {
        Remove-Item -LiteralPath $b -Force
        $dir = Split-Path $b -Parent
        while (($roots -notcontains $dir) -and (Test-Path $dir) -and -not (Get-ChildItem $dir -Force)) {
            Remove-Item -LiteralPath $dir -Force
            $dir = Split-Path $dir -Parent
        }
    }
    Write-Host "Deleted $($old.Count) old files (copies are in the backup above)"
}
$global:LASTEXITCODE = 0
