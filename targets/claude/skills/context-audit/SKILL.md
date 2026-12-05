---
name: context-audit
description: "Audits unstructured agent-facing text (AGENTS.md, skills, cursor rules, architecture/spec docs), replaces enforceable rules with code, types, lints, and tests, and runs a blinded ablation eval to prove what prose earns its context window. Use only when the user types /context-audit."
argument-hint: "[scope path or 'inventory-only'; default: whole repo]"
disable-model-invocation: true
---

# Context audit

Audit all unstructured agent-facing text in the repository, replace as much of it as possible with executable code, types, lints, and tests, and prove empirically what remaining prose earns its context window.

The optional argument sets the scope (for example a subfolder, specific doc set, or `inventory-only`). Without an argument, audit the whole repository. Talk to the user in the language they use.

## Phase 1: Inventory

1. **Discover all agent-facing text.** Find every doc, rule, and skill file in scope: `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, skill files, `.cursorrules`, `.cursor/rules/*`, Copilot/Codex rules, and architecture or spec markdown docs.
2. **Measure byte sizes.** Record the exact byte size of each file and the combined total. Read every file directly; do not estimate from filenames.
3. **Classify every claim.** Break each file into distinct claims or rules and sort each one into one of three kinds:
   - **Restates code or types**: describes what the code, schema, or types already say. Action: delete.
   - **Mechanically enforceable**: a rule that a linter, compiler check, typed API, CI step, or test can enforce. Action: convert into an executable check, then delete the prose.
   - **Irreducible judgment call**: taste, trade-offs, or domain context that automated checks cannot catch. Action: candidate to keep, only if concise and validated in Phase 3.

**Pause for approval.** Present the inventory table (file, byte size, claim counts by kind), the proposed executable checks, and the list of prose to delete. Wait for the user to approve before editing or deleting any files.

## Phase 2: Prune and enforce

1. **Enforce first.** Implement the approved linters, compiler checks, typed APIs, CI rules, or tests before removing the corresponding prose. Verify each new check fails on a violation and passes on the clean repo.
2. **Delete dead prose.** Remove every claim that restates code or types, and every claim now enforced mechanically.
3. **Shrink root instructions.** Trim root instruction files down to only the irreducible judgment calls that automated checks cannot catch.

Done when all new checks pass and the remaining prose contains only irreducible judgment-call candidates.

## Phase 3: Blinded ablation eval

Before keeping any remaining instructions or skills, prove empirically that they improve outcomes.

1. **Design the eval.**
   - Pick 1 to 2 representative real tasks from this repository, each with an objective scoring rubric and automated stress/probe tests.
   - Pre-register a prune rule before running (for example: drop the larger text set unless its median score beats the smaller set by at least 2 points).
   - Define three clean commits (or isolated git worktrees) that differ **only** in the agent-facing text under test:
     - **A**: full current instructions and skills
     - **B**: domain-only instructions
     - **C**: minimal root instructions only (0 skills and 0 extra docs)
   - Plan 3 fresh, isolated replicates per condition (9 runs per task).

**Pause for approval.** Present the chosen tasks, rubric, probe tests, exact A/B/C commit diffs, pre-registered prune rule, and expected run count/cost. Wait for the user to approve before launching the ablation runs.

2. **Run isolated replicates.** Execute 3 fresh replicates per condition in clean worktrees or sandboxes so runs cannot share state or cache edits.
3. **Audit transcripts for leaks.** Inspect every run transcript to verify which docs and skills were actually opened versus merely sitting in the system prompt or context, and flag any condition leak.
4. **Grade blinded outputs.** Strip branch names, commit SHAs, condition labels, and identifying notes from diffs and built artifacts. Grade the blinded outputs using a separate judge model against the objective rubric, combined with the automated probe tests.

## Phase 4: Report and prune

1. **Report the scorecard.** Show per-condition scores, medians, probe test pass rates, which docs or skills were never opened, and specific cases where extra text helped or hurt.
2. **Apply the pre-registered prune rule.** List every file or section that fails the prune rule. Ask for final confirmation, then delete everything that fails.
3. **Encode recurring failures.** Turn any recurring failure modes observed during the eval into tests, types, or lints, never into new prose.

## Message format

At each approval gate and in the final report, lead with the key numbers first, then use short sections:

- **Inventory gate**: total files and bytes, inventory table, proposed executable checks, proposed deletions, and what awaits approval.
- **Ablation gate**: tasks, rubric and probe tests, A/B/C text sizes, pre-registered prune rule, estimated runs, and what awaits approval.
- **Final report**: scorecard table, unopened docs/skills, where extra text helped or hurt, items failing the prune rule to delete, and new tests or lints for recurring failures.

## Do not

- Do not delete prose or modify repository files before the user approves the Phase 1 plan.
- Do not launch ablation runs before the user approves the Phase 3 design, prune rule, and cost.
- Do not change the pre-registered prune rule after seeing eval results.
- Do not grade unblinded diffs or let the same run judge its own output.
- Do not add new prose to fix recurring failure modes; add tests, types, or lints instead.
