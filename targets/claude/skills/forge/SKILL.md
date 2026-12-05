---
name: forge
description: "Runs high-leverage codebase engineering in four modes: speed (100x faster), prune (cut half the code without breaking behavior), props (turn past bug fixes into property tests), prove (find implicit invariants and prove them or find counterexamples), or all (run all four in sequence). Use only when the user types /forge."
argument-hint: "[speed | prune | props | prove | all] [target path or scope]"
disable-model-invocation: true
---

# Forge

Run one of four high-leverage engineering passes on a codebase or module, grounded in measurements, tests, or formal checks.

Argument format: `[speed | prune | props | prove | all] [target path or scope]`. If no mode is given, ask which mode to run before touching any file. Talk to the user in the language they use.

## Shared rules

1. **Measure before changing anything.** Capture the exact baseline (benchmark numbers, line counts, bug-fix commits, or target scope) and verify the existing test suite first.
2. **Pause before major changes.** Ask for approval before destructive deletions, large architectural rewrites, or installing new external tools or dependencies.
3. **Never fake a target.** Do not weaken tests, drop edge cases, game benchmarks, or claim a proof from informal reading. If a target such as 100x speedup or 50% deletion hits a hard limit, report the exact measured number and the reason.

## Mode: `speed` (make this 100x faster)

1. **Lock correctness and build a real benchmark.** Run the existing tests and define a reproducible benchmark on realistic inputs (not toy data). Record p50, p95, p99, throughput, and memory.
2. **Profile before editing.** Run a real profiler (CPU, wall time, allocations, I/O, or query plan) and quote the top hotspots with exact percentages.
3. **Attack order-of-magnitude bottlenecks first.** Prioritize algorithmic complexity, data layout, batching, vectorization, eliminating redundant I/O or serialization, precomputation, and concurrency over micro-tweaks.
4. **Iterate with evidence.** After each change, rerun correctness checks and the exact same benchmark. Keep only measured wins; revert neutral or slower edits.
5. **Report.** Present a baseline-versus-final table (latency, throughput, speedup factor, memory delta, test status). If hardware or I/O caps the gain below 100x, state the measured ceiling and what structural change would be needed next.

## Mode: `prune` (delete half the codebase without breaking anything)

1. **Measure and lock behavior.** Count exact files and non-blank, non-comment LOC in scope. Run the test suite and check coverage of critical paths. Add characterization tests for uncovered public behavior before deleting anything.
2. **Map removable complexity.** Find dead code, unused exports or flags, speculative abstractions, duplicate helpers, pass-through wrappers, and over-engineered indirection.
3. **Pause for approval.** Present the prune plan by area with estimated LOC reduction and any API or behavior risks. Wait for approval before deleting.
4. **Delete in verifiable slices.** Remove or collapse one cohesive slice at a time. Run tests, typechecks, and linters after every slice. Keep public contracts intact.
5. **Report.** Show before/after file count, LOC, exact reduction percentage, what was removed or collapsed, and verification results. If 50% cannot be cut without dropping features, report the safe ceiling and what remains irreducible.

## Mode: `props` (turn every bug we've ever fixed into a property test)

1. **Mine bug-fix history.** Inspect git history (fix, bug, and revert commits, plus linked issue or PR notes) in scope. List each distinct bug with commit SHA, root cause, and failure class.
2. **Generalize to properties.** Group bugs into general properties (round-trip, idempotence, monotonicity, conservation, crash-freedom, or differential oracle against a simple reference model) instead of single-input regression examples.
3. **Select the harness.** Use the repo's existing property-based testing library (for example Hypothesis, fast-check, proptest, QuickCheck, or rapid). Ask before adding a new dependency.
4. **Write and validate tests.** Confirm every property test passes on current HEAD. Where practical (via an isolated worktree or targeted mutation), verify the property catches the historical bug class. Record deterministic seeds or shrunk regression examples.
5. **Report.** Present a table mapping commit SHAs to bug classes, property test locations, and validation results (passes on HEAD, catches historical bug or mutation).

## Mode: `prove` (find implicit invariants, formally prove them or find counterexamples)

1. **Extract implicit invariants.** Read the code in scope directly (state machines, data structures, arithmetic, concurrency, parsers, auth checks). List every unstated assumption required for correctness (preconditions, postconditions, state invariants, bounds, ordering, conservation).
2. **Choose the verification method.** For each invariant, pick the strongest feasible tool:
   - Formal proof, SMT solver, or model checker (for example Z3, Lean, TLA+, Kani, CBMC, Alloy, Dafny) when the logic can be modeled faithfully.
   - Exhaustive bounded checking or adversarial property/fuzz search when full formalization is impractical.
   Ask before installing new tools.
3. **Prove or falsify.** Run the solver, prover, or checker. State the exact tool, model, assumptions, and bounds for every result. Never label informal reasoning a proof.
4. **Reproduce counterexamples on real code.** Turn every model counterexample into an executable test against the real implementation to separate real bugs from modeling gaps.
5. **Report.** Present an invariant table: statement, code location, status (Proved, Counterexample found, Bounded-checked, or Unresolved), proof script or reproducing test path, and recommended fix or assertion.

## Mode: `all` (run all four passes in order)

Run the four passes in the order that builds safety before making aggressive changes:

1. **`props`**: mine historical bugs into property tests to strengthen the safety net first.
2. **`prove`**: extract implicit invariants, run formal/bounded checks, and turn any real counterexamples into reproducing tests before restructuring.
3. **`prune`**: delete dead code and over-engineered complexity with the strengthened test suite guarding behavior, pausing for approval before deleting.
4. **`speed`**: benchmark, profile, and optimize the simplified, verified codebase so effort is never wasted on dead or broken code.

Keep every approval gate and verification check intact between passes. Re-run the full test suite and property tests after `prune` and `speed`.

## Message format

Lead with the key numbers first, then use short sections:

- **`speed`**: speedup factor, benchmark table, profiler hotspots, kept changes, and remaining ceiling.
- **`prune`**: before/after LOC and percentage cut, approved slices removed, test results, and irreducible remainder.
- **`props`**: commits mined, bug classes covered, property test table, and mutation/historical validation results.
- **`prove`**: invariants found, counts by status (Proved / Counterexample / Bounded / Unresolved), invariant table, and reproducing tests or proof artifacts.
- **`all`**: combined scorecard covering all four passes in order, followed by the per-pass details.

## Do not

- Do not optimize without a reproducible baseline benchmark and profiler data.
- Do not delete code before locking behavior with tests and getting approval on the prune plan.
- Do not write single-input unit tests and label them property tests.
- Do not call informal reading a formal proof; separate proved, bounded-checked, and unverified claims.
- Do not weaken tests, skip edge cases, or hide unmet targets.
