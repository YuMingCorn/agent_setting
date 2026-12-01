# Check that the repo is consistent before a commit.
# Checks:
#   1. Each agent in agents\: lowercase name equals file name, description is set,
#      subagent is true, mainAgent is false, and tools use valid Antigravity tool names.
#   2. Each skill in skills\: name equals folder name, description is set (<= 1024 chars),
#      and asks for manual invocation.
#   3. Each Claude-only agent and skill has matching name and description.
#   4. Both READMEs list every agent as `name` and every skill as `/name`, and
#      the agent and skill counts in them are right.
#   5. Running build.ps1 produces no diff in targets\ (so targets\ is up to date).
#   6. The .ps1 files contain ASCII characters only.
# Usage: powershell -ExecutionPolicy Bypass -File .\check.ps1
# Exit code 0 when all checks pass, 1 otherwise.
# (Kept ASCII-only so Windows PowerShell 5.1 parses it under any code page.)

$ErrorActionPreference = 'Stop'
$repo = $PSScriptRoot
$utf8 = New-Object Text.UTF8Encoding($false)
$problems = New-Object System.Collections.Generic.List[string]
$validAgyTools = @('read_file', 'edit_file', 'write_file', 'run_command', 'manage_task', 'search_web')

function Read-Text([string]$path) { return [IO.File]::ReadAllText($path, $utf8).Replace("`r`n", "`n") }

function Unquote-Yaml([string]$v) {
    $v = $v.Trim()
    if ($v.Length -ge 2 -and $v[0] -eq '"' -and $v[-1] -eq '"') {
        return $v.Substring(1, $v.Length - 2).Replace('\"', '"').Replace('\\', '\')
    }
    if ($v.Length -ge 2 -and $v[0] -eq "'" -and $v[-1] -eq "'") {
        return $v.Substring(1, $v.Length - 2).Replace("''", "'")
    }
    return $v
}

function Read-Frontmatter([string]$path) {
    $t = Read-Text $path
    $fm = @{}
    if (-not $t.StartsWith("---`n")) { return $fm }
    $end = $t.IndexOf("`n---`n", 4)
    if ($end -lt 0) { return $fm }
    $listKey = $null
    foreach ($line in $t.Substring(4, $end - 4).Split("`n")) {
        if ($line -match '^\s*-\s+(.*)$' -and $listKey) {
            $fm[$listKey] += @(Unquote-Yaml $Matches[1])
        } elseif ($line -match '^([A-Za-z][\w-]*):\s*(.*)$') {
            $k = $Matches[1]; $v = $Matches[2].Trim()
            if ($v -eq '') { $fm[$k] = @(); $listKey = $k }
            else { $fm[$k] = Unquote-Yaml $v; $listKey = $null }
        }
    }
    return $fm
}

function Get-TreeSnapshot([string]$dir) {
    $map = @{}
    if (-not (Test-Path $dir)) { return $map }
    $full = (Resolve-Path $dir).Path.TrimEnd('\')
    foreach ($f in (Get-ChildItem $full -Recurse -File | Sort-Object FullName)) {
        $rel = $f.FullName.Substring($full.Length + 1)
        $map[$rel] = (Get-FileHash $f.FullName).Hash
    }
    return $map
}

# 1. Shared Antigravity Agents
$agents = @()
foreach ($f in (Get-ChildItem (Join-Path $repo 'agents') -Filter '*.md' | Sort-Object Name)) {
    $fm = Read-Frontmatter $f.FullName
    if (-not $fm['name'] -or -not $fm['description']) { $problems.Add("agents/$($f.Name): needs name and description"); continue }
    if ($fm['name'] -cne $f.BaseName) { $problems.Add("agents/$($f.Name): name '$($fm['name'])' differs from the file name") }
    if ($fm['name'] -cnotmatch '^[a-z0-9_-]+$') { $problems.Add("agents/$($f.Name): name must be lowercase letters, digits, - or _") }
    if ($fm['subagent'] -ne 'true') { $problems.Add("agents/$($f.Name): subagent must be true") }
    if ($fm['mainAgent'] -ne 'false') { $problems.Add("agents/$($f.Name): mainAgent must be false") }
    if (-not $fm['tools'] -or $fm['tools'].Count -eq 0) {
        $problems.Add("agents/$($f.Name): tools list is missing or empty")
    } else {
        foreach ($tool in $fm['tools']) {
            if ($validAgyTools -notcontains $tool) { $problems.Add("agents/$($f.Name): unknown Antigravity tool '$tool'") }
        }
    }
    $agents += $fm['name']
}

# 2. Shared Skills
$skills = @()
foreach ($d in (Get-ChildItem (Join-Path $repo 'skills') -Directory | Where-Object { $_.Name -ne 'synced' } | Sort-Object Name)) {
    $file = Join-Path $d.FullName 'SKILL.md'
    if (-not (Test-Path $file)) { $problems.Add("skills/$($d.Name): no SKILL.md"); continue }
    $fm = Read-Frontmatter $file
    if ($fm['name'] -cne $d.Name) { $problems.Add("skills/$($d.Name)/SKILL.md: name '$($fm['name'])' differs from the folder name") }
    if (-not $fm['description']) { $problems.Add("skills/$($d.Name)/SKILL.md: no description") }
    elseif ($fm['description'].Length -gt 1024) { $problems.Add("skills/$($d.Name)/SKILL.md: description exceeds 1024 chars") }
    elseif ($fm['description'] -notmatch 'Use only when') { $problems.Add("skills/$($d.Name)/SKILL.md: description should say 'Use only when ...'") }
    $skills += $d.Name
}

# 3. Claude-only Agents & Skills
$claudeOnlyAgents = @()
$coAgentDir = Join-Path $repo 'claude-only\agents'
if (Test-Path $coAgentDir) {
    foreach ($f in (Get-ChildItem $coAgentDir -Filter '*.md' | Sort-Object Name)) {
        $fm = Read-Frontmatter $f.FullName
        if (-not $fm['name'] -or -not $fm['description']) { $problems.Add("claude-only/agents/$($f.Name): needs name and description"); continue }
        if ($fm['name'] -cne $f.BaseName) { $problems.Add("claude-only/agents/$($f.Name): name '$($fm['name'])' differs from the file name") }
        $claudeOnlyAgents += $fm['name']
    }
}
$claudeOnlySkills = @()
$coSkillDir = Join-Path $repo 'claude-only\skills'
if (Test-Path $coSkillDir) {
    foreach ($d in (Get-ChildItem $coSkillDir -Directory | Sort-Object Name)) {
        $file = Join-Path $d.FullName 'SKILL.md'
        if (-not (Test-Path $file)) { $problems.Add("claude-only/skills/$($d.Name): no SKILL.md"); continue }
        $fm = Read-Frontmatter $file
        if ($fm['name'] -cne $d.Name) { $problems.Add("claude-only/skills/$($d.Name)/SKILL.md: name '$($fm['name'])' differs from the folder name") }
        if (-not $fm['description']) { $problems.Add("claude-only/skills/$($d.Name)/SKILL.md: no description") }
        $claudeOnlySkills += $d.Name
    }
}

# 4. READMEs. CJK regex escapes keep this script ASCII-only.
$cjkCounter = '\' + 'u500B'; $fullComma = '\' + 'uFF0C'
$allAgents = @($agents + $claudeOnlyAgents)
$allSkills = @($skills + $claudeOnlySkills)
$readmes = @(
    @('README.md', '(\d+) subagents', '(\d+) skills in Agent Skills'),
    @('README.zh-TW.md', "(\d+) $cjkCounter subagent", "(\d+) $cjkCounter skill${fullComma}Agent Skills")
)
foreach ($r in $readmes) {
    $path = Join-Path $repo $r[0]
    if (-not (Test-Path $path)) { $problems.Add("$($r[0]): missing"); continue }
    $t = Read-Text $path
    foreach ($a in $allAgents) { if (-not $t.Contains("``$a``")) { $problems.Add("$($r[0]): agent $a is not listed") } }
    foreach ($s in $allSkills) { if (-not $t.Contains("``/$s``")) { $problems.Add("$($r[0]): skill /$s is not listed") } }
    foreach ($pair in @(@($r[1], $agents.Count, 'shared agent'), @($r[2], $skills.Count, 'shared skill'))) {
        $m = [regex]::Match($t, $pair[0])
        if (-not $m.Success) { $problems.Add("$($r[0]): no $($pair[2]) count found") }
        elseif ([int]$m.Groups[1].Value -ne $pair[1]) { $problems.Add("$($r[0]): says $($m.Groups[1].Value) $($pair[2])s, the repo has $($pair[1])") }
    }
}

# 5. targets\ is up to date with build.ps1
$targetsDir = Join-Path $repo 'targets'
$before = Get-TreeSnapshot $targetsDir
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'build.ps1') | Out-Null
if ($LASTEXITCODE -ne 0) {
    $problems.Add("build.ps1 failed (exit code $LASTEXITCODE)")
} else {
    $after = Get-TreeSnapshot $targetsDir
    $diffFiles = @()
    foreach ($k in $after.Keys) {
        if (-not $before.ContainsKey($k) -or $before[$k] -ne $after[$k]) { $diffFiles += $k }
    }
    foreach ($k in $before.Keys) {
        if (-not $after.ContainsKey($k)) { $diffFiles += $k }
    }
    if ($diffFiles.Count -gt 0) {
        $problems.Add("targets\ was out of date and regenerated by build.ps1 ($($diffFiles.Count) files changed). Rerun check.ps1 after reviewing.")
    }
}

# 6. ASCII-only PowerShell scripts
foreach ($f in (Get-ChildItem $repo -Filter '*.ps1')) {
    $bytes = [IO.File]::ReadAllBytes($f.FullName)
    $bad = @($bytes | Where-Object { $_ -gt 127 }).Count
    if ($bad -gt 0) { $problems.Add("$($f.Name): $bad non-ASCII bytes") }
}

Write-Host "Checked $($agents.Count) shared agents, $($skills.Count) shared skills, $($claudeOnlyAgents.Count) claude-only agents, $($claudeOnlySkills.Count) claude-only skills."
if ($problems.Count -eq 0) { Write-Host 'PASS'; exit 0 }
$problems | ForEach-Object { Write-Host "  $_" }
Write-Host "FAIL ($($problems.Count) problems)"
exit 1
