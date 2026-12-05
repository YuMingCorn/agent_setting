# Generate the Claude Code and Codex versions of the agents and skills into .\targets\.
# Source of truth: .\agents\*.md (Antigravity format), .\skills\<name>\ (Agent Skills format),
# and .\claude-only\ (Claude Code only items).
# Never edit files under .\targets\ by hand; rerun this script instead.
# Usage: powershell -ExecutionPolicy Bypass -File .\build.ps1
# (Kept ASCII-only so Windows PowerShell 5.1 parses it under any code page.)

$ErrorActionPreference = 'Stop'
$repo = $PSScriptRoot
$out  = Join-Path $repo 'targets'

# Claude Code per-agent metadata (model, effort, tools, disallowedTools).
$claudeAgentConfig = @{
    'audit'        = @{ model = 'haiku';  effort = 'medium'; tools = 'Read, Grep, Glob' }
    'builder'      = @{ model = 'opus';   effort = 'medium' }
    'checker'      = @{ model = 'sonnet'; effort = 'medium'; tools = 'Read, Grep, Glob, Bash'; disallowedTools = 'Write, Edit, NotebookEdit' }
    'explore'      = @{ model = 'haiku';  effort = 'medium'; tools = 'Read, Grep, Glob' }
    'search'       = @{ model = 'sonnet'; effort = 'medium'; tools = 'Read, Grep, Glob' }
    'web-research' = @{ model = 'sonnet'; effort = 'medium'; tools = 'WebSearch, WebFetch' }
    'worker'       = @{ model = 'haiku';  effort = 'medium' }
}

# Claude Code per-skill argument hints.
$claudeSkillHints = @{
    'context-audit'   = "[scope path or 'inventory-only'; default: whole repo]"
    'first-principle' = "[the problem to think through; default: the user's latest request]"
    'forge'           = "[speed | prune | props | prove | all] [target path or scope]"
    'reframe'         = "[the request to clarify; default: the user's latest request]"
    'restate'         = "[the task to restate; default: the user's latest request]"
    'session-review'  = "[days, default 30] [project name filter]"
    'sharpen'         = "[the request to deepen; default: the latest /reframe output or the user's latest request]"
    'wrap-up'         = "[push | pr] [notes for the recap]"
}

# Fallback tool mapping from Antigravity tool names to Claude Code tool names.
$agyToClaudeTools = @{
    'read_file'   = @('Read')
    'edit_file'   = @('Edit')
    'write_file'  = @('Write')
    'run_command' = @('Bash')
    'manage_task' = @()
    'search_web'  = @('WebSearch', 'WebFetch')
}

$utf8 = New-Object Text.UTF8Encoding($false)

function Read-Text([string]$path) {
    return [IO.File]::ReadAllText($path, $utf8).Replace("`r`n", "`n")
}

function Write-Text([string]$path, [string]$text) {
    $dir = Split-Path $path -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    $text = $text.Replace("`r`n", "`n").TrimEnd("`n") + "`n"
    [IO.File]::WriteAllText($path, $text, $utf8)
}

function Unquote-Yaml([string]$v) {
    $v = $v.Trim()
    if ($v.Length -ge 2 -and $v[0] -eq '"' -and $v[-1] -eq '"') {
        $v = $v.Substring(1, $v.Length - 2)
        return $v.Replace('\"', '"').Replace('\\', '\')
    }
    if ($v.Length -ge 2 -and $v[0] -eq "'" -and $v[-1] -eq "'") {
        return $v.Substring(1, $v.Length - 2).Replace("''", "'")
    }
    return $v
}

# Parse Markdown YAML frontmatter with simple key: value and key: [list items].
function Read-Doc([string]$path) {
    $t = Read-Text $path
    if (-not $t.StartsWith("---`n")) { throw "$path does not start with frontmatter" }
    $end = $t.IndexOf("`n---`n", 4)
    if ($end -lt 0) { throw "$path has no closing frontmatter line" }
    $fm = [ordered]@{}
    $listKey = $null
    foreach ($line in $t.Substring(4, $end - 4).Split("`n")) {
        if ($line -match '^\s*-\s+(.*)$' -and $listKey) {
            $fm[$listKey] += @(Unquote-Yaml $Matches[1])
        } elseif ($line -match '^([A-Za-z][\w-]*):\s*(.*)$') {
            $k = $Matches[1]
            $v = $Matches[2].Trim()
            if ($v -eq '') {
                $fm[$k] = @()
                $listKey = $k
            } else {
                $fm[$k] = Unquote-Yaml $v
                $listKey = $null
            }
        } elseif ($line.Trim()) {
            throw "$path has frontmatter this script cannot parse: $line"
        }
    }
    return @{ fm = $fm; body = $t.Substring($end + 5).Trim("`n") }
}

# A double-quoted string that is valid in both YAML and TOML.
function Format-Quoted([string]$s) {
    return '"' + $s.Replace('\', '\\').Replace('"', '\"') + '"'
}

if (Test-Path $out) { Remove-Item -Recurse -Force $out }

# ---- Shared Agents (Antigravity source -> Claude Code & Codex) ----
$agentFiles = Get-ChildItem (Join-Path $repo 'agents') -Filter '*.md' | Sort-Object Name
foreach ($f in $agentFiles) {
    $doc  = Read-Doc $f.FullName
    $name = $doc.fm['name']; $desc = $doc.fm['description']
    if (-not $name -or -not $desc) { throw "$($f.Name) needs name and description" }
    if ($doc.body.Contains("'''")) { throw "$($f.Name) body contains ''' and cannot go into a TOML literal string" }

    # Claude Code: Markdown + YAML.
    $cl = @('---', "name: $name", "description: $(Format-Quoted $desc)")
    if ($claudeAgentConfig.ContainsKey($name)) {
        $cfg = $claudeAgentConfig[$name]
        if ($cfg['tools']) { $cl += "tools: $($cfg['tools'])" }
        if ($cfg['disallowedTools']) { $cl += "disallowedTools: $($cfg['disallowedTools'])" }
        if ($cfg['model']) { $cl += "model: $($cfg['model'])" }
        if ($cfg['effort']) { $cl += "effort: $($cfg['effort'])" }
    } elseif ($doc.fm['tools']) {
        $mapped = @()
        foreach ($tool in $doc.fm['tools']) {
            if ($agyToClaudeTools.ContainsKey($tool)) { $mapped += $agyToClaudeTools[$tool] }
        }
        $mapped = @($mapped | Select-Object -Unique)
        if ($mapped.Count -gt 0) { $cl += "tools: $($mapped -join ', ')" }
    }
    $cl += '---'
    Write-Text (Join-Path $out "claude\agents\$name.md") (($cl -join "`n") + "`n" + $doc.body)

    # Codex: TOML. No model = inherit. Tool limits are enforced by instructions.
    $cx = @(
        "# Generated by build.ps1 from agents/$($f.Name). Do not edit by hand.",
        "name = $(Format-Quoted $name)",
        "description = $(Format-Quoted $desc)",
        "developer_instructions = '''",
        $doc.body,
        "'''"
    )
    Write-Text (Join-Path $out "codex\agents\$name.toml") ($cx -join "`n")
    Write-Host "Built agent $name"
}

# ---- Shared Skills (Agent Skills source -> Claude Code & Codex) ----
$skillDirs = Get-ChildItem (Join-Path $repo 'skills') -Directory | Where-Object { $_.Name -ne 'synced' } | Sort-Object Name
foreach ($d in $skillDirs) {
    $s = $d.Name
    $srcDir = $d.FullName
    $doc = Read-Doc (Join-Path $srcDir 'SKILL.md')
    if ($doc.fm['name'] -ne $s) { throw "skills/$s/SKILL.md: name must equal the folder name" }
    if ($doc.fm['description'].Length -gt 1024) { throw "skills/$s/SKILL.md: description is over 1024 characters" }

    # Claude Code skill copy (adds disable-model-invocation and optional argument-hint).
    $clDst = Join-Path $out "claude\skills\$s"
    $clFm = @('---', "name: $s", "description: $(Format-Quoted $doc.fm['description'])")
    if ($claudeSkillHints.ContainsKey($s)) {
        $clFm += "argument-hint: $(Format-Quoted $claudeSkillHints[$s])"
    }
    $clFm += 'disable-model-invocation: true'
    $clFm += '---'
    Write-Text (Join-Path $clDst 'SKILL.md') (($clFm -join "`n") + "`n`n" + $doc.body)

    # Codex skill copy (Agent Skills frontmatter + agents/openai.yaml).
    $cxDst = Join-Path $out "codex\skills\$s"
    $cxFm = @('---', "name: $s", "description: $(Format-Quoted $doc.fm['description'])", '---')
    Write-Text (Join-Path $cxDst 'SKILL.md') (($cxFm -join "`n") + "`n`n" + $doc.body)
    Write-Text (Join-Path $cxDst 'agents\openai.yaml') "policy:`n  allow_implicit_invocation: false"

    # Copy any companion files (scripts, references, etc.) into both targets.
    Get-ChildItem $srcDir -Recurse -File | Where-Object { $_.Name -ne 'SKILL.md' -and $_.FullName -notmatch '\\__pycache__\\' } | ForEach-Object {
        $rel = $_.FullName.Substring($srcDir.Length + 1)
        $content = Read-Text $_.FullName
        Write-Text (Join-Path $clDst $rel) $content
        Write-Text (Join-Path $cxDst $rel) $content
    }
    Write-Host "Built skill $s"
}

# ---- Claude-only items (merged into targets\claude\) ----
$claudeOnly = Join-Path $repo 'claude-only'
if (Test-Path $claudeOnly) {
    foreach ($sub in @('agents', 'skills', 'tools')) {
        $src = Join-Path $claudeOnly $sub
        if (-not (Test-Path $src)) { continue }
        Get-ChildItem $src -Recurse -File | Where-Object { $_.FullName -notmatch '\\__pycache__\\' } | ForEach-Object {
            $rel = $_.FullName.Substring($src.Length + 1)
            $dst = Join-Path $out "claude\$sub\$rel"
            Write-Text $dst (Read-Text $_.FullName)
        }
        Write-Host "Copied claude-only/$sub"
    }
}
