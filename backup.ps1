# One-way copy of global Antigravity settings from your home folder back into this repo.
# Copies only agents and skills that already exist in this repo, so unrelated global
# skills or agents are never pulled in or deleted.
# Usage: powershell -ExecutionPolicy Bypass -File .\backup.ps1
# (Kept ASCII-only so Windows PowerShell 5.1 parses it under any code page.)

$ErrorActionPreference = 'Stop'
$repo  = $PSScriptRoot
$home_ = $env:USERPROFILE
$copied = 0

# 1. Agents (~/.gemini/config/agents -> .\agents\)
$homeAgents = Join-Path $home_ '.gemini\config\agents'
$repoAgents = Join-Path $repo 'agents'
if (Test-Path $homeAgents) {
    foreach ($f in (Get-ChildItem $repoAgents -Filter '*.md' | Sort-Object Name)) {
        $src = Join-Path $homeAgents $f.Name
        if (-not (Test-Path $src)) { Write-Warning "Not found at home: $src (skipped)"; continue }
        if ((Get-FileHash $src).Hash -ne (Get-FileHash $f.FullName).Hash) {
            Copy-Item -LiteralPath $src -Destination $f.FullName -Force
            Write-Host "Updated agents/$($f.Name)"
            $copied++
        }
    }
} else {
    Write-Warning "Not found: $homeAgents (skipped)"
}

# 2. Skills (~/.agents/skills -> .\skills\, skipping Codex agents\openai.yaml and __pycache__)
$homeSkills = Join-Path $home_ '.agents\skills'
$repoSkills = Join-Path $repo 'skills'
if (Test-Path $homeSkills) {
    foreach ($d in (Get-ChildItem $repoSkills -Directory | Where-Object { $_.Name -ne 'synced' } | Sort-Object Name)) {
        $srcDir = Join-Path $homeSkills $d.Name
        if (-not (Test-Path $srcDir)) { Write-Warning "Not found at home: $srcDir (skipped)"; continue }
        Get-ChildItem $srcDir -Recurse -File | ForEach-Object {
            $rel = $_.FullName.Substring($srcDir.Length + 1)
            if ($rel -eq 'agents\openai.yaml' -or $rel -match '(^|\\)__pycache__(\\|$)') { return }
            $dst = Join-Path $d.FullName $rel
            if (-not (Test-Path $dst) -or ((Get-FileHash $_.FullName).Hash -ne (Get-FileHash $dst).Hash)) {
                $parent = Split-Path $dst -Parent
                if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Force $parent | Out-Null }
                Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
                Write-Host "Updated skills/$($d.Name)/$($rel.Replace('\', '/'))"
                $copied++
            }
        }
    }
} else {
    Write-Warning "Not found: $homeSkills (skipped)"
}

Write-Host "Backup complete ($copied files updated)."
$global:LASTEXITCODE = 0
