**English** | [繁體中文](README.zh-TW.md)

# Agent settings for Claude Code, Codex and Antigravity CLI

This repo holds my custom subagents and skills for Claude Code. `build.ps1` also generates versions for Codex and Antigravity CLI (`agy`), so you can hand some jobs to those tools.

## Quick start

On Windows, install for all three tools:

```powershell
git clone https://github.com/YuMingCorn/agent_setting.git
cd agent_setting
powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -All
```

On macOS or Linux, copy the files yourself. This example installs for Codex:

```sh
git clone https://github.com/YuMingCorn/agent_setting.git
cd agent_setting
mkdir -p ~/.agents/skills ~/.codex/agents
cp -R portable/skills/* ~/.agents/skills/
cp portable/codex/agents/* ~/.codex/agents/
```

To install for one tool only, copy these folders:

| Tool | Copy | To |
|---|---|---|
| Claude Code | `agents/*`, `skills/*`, `tools/*` | `~/.claude/agents/`, `~/.claude/skills/`, `~/.claude/tools/` |
| Codex | `portable/skills/*`, `portable/codex/agents/*` | `~/.agents/skills/`, `~/.codex/agents/` |
| Antigravity CLI | `portable/skills/*`, `portable/antigravity/agents/*` | `~/.agents/skills/` (or `~/.gemini/config/skills/`), `~/.gemini/config/agents/` |

Restart the tool after you install. To try it in Claude Code, type `/reframe <your request>`.

## Contents

| Path | What it holds |
|---|---|
| `agents/` | 8 subagents in Claude Code format. **Source of truth.** |
| `skills/` | 7 skills in Claude Code format. **Source of truth.** |
| `tools/` | Scripts that agents call, such as `agy_run.py`. Deployed to `~/.claude/tools/`. |
| `portable/` | Files that `build.ps1` generates: the Codex and Antigravity CLI agents (all except `agy-runner`), and 5 skills in the [Agent Skills](https://agentskills.io/specification) format. Do not edit them by hand. |
| `build.ps1` | Generates `portable/` from `agents/` and `skills/`. |
| `deploy.ps1` | Copies the files into your home folder. |
| `check.ps1` | Checks the repo before a commit. |
| `backup.ps1` | Copies direct edits in `~/.claude` back into the repo. |

## Agents

The main agent starts a subagent that fits the type of job. Haiku agents do mechanical work. Sonnet agents do searches and checks that need judgment. The Opus agent builds.

| Agent | Model | Tools | Use it for |
|---|---|---|---|
| `haiku-explore` | Haiku | Read, Grep, Glob | Local search with a known target. Returns `path:line`. |
| `sonnet-search` | Sonnet | Read, Grep, Glob | Local search that needs judgment, such as tracing links across files. |
| `sonnet-web` | Sonnet | WebSearch, WebFetch | Web lookups of docs, APIs and versions. Each claim comes with its URL and date. |
| `haiku-audit` | Haiku | Read, Grep, Glob | Checks many files against an explicit checklist and reports violations only. |
| `haiku-worker` | Haiku | All | Repetitive work whose results are easy to check. Not for code. |
| `opus-builder` | Opus | All | Builds from a clear brief after the plan is decided. Reports changes file by file. |
| `sonnet-checker` | Sonnet | Read, Grep, Glob, Bash | Checks finished work against its brief. Ends with `PASS` or `FAIL`. |
| `agy-runner` | Haiku | Read, Bash | Claude Code only. Hands a written task to Antigravity CLI (`agy`) and reports what agy changed. Runs only when you ask for agy. |

The Codex and Antigravity CLI agents differ from the Claude Code agents in these ways:

- They set no model, so each agent uses the model of the main session.
- `build.ps1` translates the tool names for Antigravity CLI, for example `Read` to `read_file`.
- Antigravity CLI gives custom agents no search tools. `Grep` and `Glob` become `run_command`, so the agent searches with shell commands. `WebFetch` becomes `search_web`.
- An agent without a `tools` line gets an explicit full tool list in Antigravity CLI. Without that list, Antigravity CLI gives the agent only a small set of read-only tools.
- Codex cannot limit tools. Only the agent instructions keep an agent read-only, or limited to local files or to the web.
- In Antigravity CLI, only the instructions keep the search agents read-only, because they need `run_command`.

### `agy-runner` (Claude Code only)

The main agent writes the task to a file. Then `agy-runner` runs `tools/agy_run.py`, which does these things:

- It picks a model from the task type in `--task` (`read`, `rewrite` or `simple`).
- It skips the quota groups that you list in `--exhausted`.
- It runs agy in ACP mode (`agy acp`), so the script answers each permission request itself.
- It allows file writes only in the `--write` folders. With no `--write`, the task is read-only.
- It allows a shell command only when the command starts with an `--allow-cmd` prefix. The command must not contain quotes, pipes or `..`.
- At the end, it lists the changed files inside and outside the write folders.

Some actions the script cannot block. I tested these with agy 1.5.18 on 2026-11-26:

- agy reads any file without a permission request, `.env` files too.
- agy approves writes into the system temp folder by itself. For this reason, the script refuses a project in the temp folder.

The script does not use plain `agy -p`, because in that mode agy writes files anywhere without a permission request.

## Skills

| Skill | Tools | What it does |
|---|---|---|
| `/reframe` | Claude Code, Codex, Antigravity CLI | Defines the problem before work starts, and rewrites the request. |
| `/sharpen` | Claude Code, Codex, Antigravity CLI | Raises the method and the checks to expert level, and rewrites the prompt. |
| `/restate` | Claude Code, Codex, Antigravity CLI | Restates your goal in its own words and asks questions. |
| `/first-principle` | Claude Code, Codex, Antigravity CLI | Reduces a problem to axioms and rebuilds the solution from them. |
| `/wrap-up` | Claude Code, Codex, Antigravity CLI | Ends a session: checks, commits and gives a recap. |
| `/session-review` | Claude Code only | Reviews recent sessions and proposes skills, scripts or rules. |
| `/brain` | Claude Code only | Plans a big job with Fable and hands the parts to the agents. |

To call a skill, type `/name` in Claude Code and Antigravity CLI, or `$name` in Codex. A skill runs only when you call it by name. Claude Code enforces this with `disable-model-invocation: true`, and Codex with the generated `agents/openai.yaml`. Antigravity CLI has no such setting. There, the skill description only asks the model not to start the skill by itself.

### `/reframe`

```
/reframe [the request to clarify]
```

Defines the problem, and states it correctly, before any work starts. It reads the source material and picks one reading of the request. It collects 8 to 12 key terms, each with a checked source. It also lists ideas from nearby fields and the constraints that the request leaves out. It ends with the request rewritten for an agent. It builds nothing.

### `/sharpen`

```
/sharpen [the request to deepen, usually the output of /reframe]
```

Raises the method to the level of the best people in the field. Before it recommends a technical choice, it tests the choice with a small experiment. It leaves product trade-offs to you. It accepts only external evidence, such as test results or benchmarks. It ends with a prompt that an agent can run. Use the skills in this order: `/reframe`, then `/sharpen`, then build.

### `/restate`

```
/restate [the task to restate; default: your latest request]
```

Before any work starts, it restates your goal, your problem and its own assumptions in its own words. Then it lists questions with default answers and waits for your reply. In that turn, it reads files and changes nothing.

### `/first-principle`

```
/first-principle [the problem to think through; default: your latest request]
```

Sorts the assumptions behind the usual solution into axioms, conventions and unverified beliefs. Then it rebuilds the solution from the axioms alone. For each change from the usual solution, it states the risk. It checks facts by reading code or by measuring, not from memory.

### `/wrap-up`

```
/wrap-up [push | pr] [notes for the recap]
```

Ends a session. First it sends unchecked changes to `sonnet-checker`. Then it commits the files of this session one by one. Last, it gives a recap that lists unfinished work. It pushes or opens a pull request only when you write `push` or `pr`. It never force-pushes, merges or deletes a branch.

### `/session-review` (Claude Code only)

```
/session-review [days, default 30] [project name filter]
```

Reads the transcripts in `~/.claude/projects/` to find these things:

- What you want to be told.
- Which questions you did not need to be asked.
- What in the current project could become a skill, a script or a rule.

First it reads earlier reviews and your existing rules. Thus it does not propose again what you declined or what a rule already covers. It lists numbered proposals and builds nothing until you pick. Run its script with `uv run --no-project python`.

### `/brain` (Claude Code only)

```
/brain <the job and what done means>
```

Fable at high effort plans a big job and splits it into parts. It gives a part to one of the agents above only when that costs less than doing the part itself. Before it calls the job done, it has `sonnet-checker` check the result. The skill needs models and features that only Claude Code has, so it is not in `portable/`.

## Change this repo

1. Edit `agents/` or `skills/`. Then run `build.ps1` to regenerate `portable/`.
2. Update `README.md` and `README.zh-TW.md` so that they say the same things.
3. Run `check.ps1`. It ends with `PASS` or `FAIL`. It checks these things:
   - The name of each agent matches its file name.
   - The name of each skill matches its folder name, and each skill has `disable-model-invocation: true`.
   - Both READMEs list every agent and every skill, with the right counts.
   - After a build, `portable/` has no uncommitted changes.
   - The `.ps1` files contain only ASCII characters.
4. Preview, then deploy. To deploy to Claude Code only, leave out `-All`.
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -All -DryRun
   powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -All
   ```
   `deploy.ps1` first saves the current copies to `%TEMP%\claude-deploy-backup\`. It never touches `~/.claude/skills/synced/`. Before it copies, it compares your home folder with the repo:
   - If a file is newer at home, it stops, so that you do not lose a direct edit. Run `backup.ps1` first, or add `-Force` to overwrite.
   - It lists old files. An old file was in the repo once (git history has it), is gone from the repo now, and still exists at home. It deletes old files only with `-Prune`. It never touches files that the repo never had.
5. Commit and push.

`backup.ps1` mirrors `~/.claude` into the repo with `robocopy /MIR`. A file that you deleted in `~/.claude` is also deleted in the repo. If you changed files directly in `~/.claude` (`agents`, `skills` or `tools`), run `backup.ps1`, then `build.ps1`.

## Notes

- The Claude Code files are tested. The Antigravity CLI agent format and tool names were checked against `agy` on 2026-11-26. The Codex files follow the official docs, but nobody has run them yet.
- The scripts run on Windows only, because they need PowerShell 5.1 and `robocopy`. They contain only ASCII characters, so PowerShell 5.1 reads them correctly in any code page.
- For Antigravity CLI, `build.ps1` changes agent names to lowercase. It stops with an error on any character other than lowercase letters, digits, `-` and `_`.
- `.gitattributes` keeps LF line endings.
