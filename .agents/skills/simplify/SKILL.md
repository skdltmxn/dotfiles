---
name: simplify
description: >-
  Simplify, clean up, and refine recently modified local code for reuse,
  quality, and efficiency while strictly preserving existing functionality.
  Use when the user asks to simplify, clean up, polish, or refactor recent
  local changes before committing (e.g., "simplify", "clean up my diff",
  "polish recent changes", or with a focus like "simplify focus on efficiency").
---

# Local Code Simplifier

Clean up and refine recently modified local code using parallel analysis across
three lenses (**Reuse**, **Quality & Clarity**, and **Efficiency**), then apply
behavior-preserving improvements and verify them.

**Core Principles (applies to you and every subagent):**
- **Preserve functionality absolutely**: Never change *what* the code does—only
  *how* it is written. All behaviors, outputs, public contracts, and edge-case
  semantics must remain intact.
- **Clarity over brevity**: Prefer explicit, readable code over dense
  one-liners, nested ternaries, or "clever" code golf. Never over-simplify by
  merging unrelated concerns or removing genuinely useful abstractions.
- **Stay strictly in scope**: Only refine code touched in the target local
  changes unless the user explicitly asks for a broader scope.
- **Tool discipline**: Do not test tools or make exploratory calls; every tool
  call must have a clear purpose.

**Model tier guidance (platform-agnostic):**
When launching subagents, map the requested capability tier to the closest
equivalent supported by your host platform (if model tier selection is not
supported, inherit the default model):
- **Standard tier**: code reuse & duplication checks.
- **High-Reasoning tier**: structural quality/clarity analysis and efficiency
  analysis.

---

## Workflow

Follow these steps precisely:

### 1. Determine Scope, Focus & Project Guidelines

1. **Check for user modifiers**:
   - Optional **focus** (e.g., `focus on efficiency`, `reuse`, `error handling`,
     `memory`): prioritize that lens during analysis.
   - Optional **dry-run** (`--dry-run` or "suggestions only"): analyze and report
     without editing files.
2. **Determine local change scope**:
   - If the user specified a target (e.g., `--staged`, `main...HEAD`, specific
     file paths), use that scope.
   - Otherwise, inspect `git status --short` and check in this order:
     1. **Working tree changes** (staged/unstaged via `git diff HEAD`, plus
        newly created untracked source files).
     2. **Branch commits** (when working tree is clean): detect default base
        branch (`main` or `master` via `git merge-base`) and inspect
        `git diff <base>...HEAD`.
   - Exclude lockfiles and generated/minified artifacts by default
     (`package-lock.json`, `pnpm-lock.yaml`, `yarn.lock`, `Cargo.lock`,
     `go.sum`, `*.min.*`, build outputs).
   - If there are no local source changes to simplify, stop and inform the user.
3. **Collect project guidelines directly** (without spawning a subagent):
   - Note paths of any relevant `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, or
     `.agents/rules/*.md` files in the repo root or ancestor directories of
     modified files. Follow the repository's own conventions rather than
     assuming any specific language or framework style.

### 2. Run 3-Lens Parallel Analysis

Produce a brief summary of the local changes, then launch independent read-only
subagents in parallel using your host platform's subagent/task delegation
capability (if parallel subagents are unavailable, run each lens sequentially;
if the user specified a narrow focus, you may skip unrelated lenses).

Each subagent must return concrete, actionable refinement candidates with: file
path, line range, lens (`Reuse`, `Quality`, or `Efficiency`), why it improves
the code, and the exact proposed change.

- **Lens 1 — Code Reuse & Deduplication** (*Standard tier*):
  - Identify duplicated logic introduced in the diff that can be cleanly
    consolidated.
  - Search the surrounding codebase for existing helpers, utilities, constants,
    or types that the new code re-implemented unnecessarily.
  - Flag redundant pass-through wrappers or boilerplate that add no value.

- **Lens 2 — Code Quality & Clarity** (*High-Reasoning tier*):
  - Identify unnecessary nesting (prefer early returns/guard clauses), dead
    code, unused variables/imports, overly complex conditionals, or nested
    ternary operators (prefer `if/else` or `switch`/match).
  - **Aggressively remove unnecessary comments**: treat comments as unnecessary
    by default. Strip all narrative/step-by-step comments, comments restating
    what the code does, section dividers, commented-out code, and redundant
    docstrings on self-explanatory internal functions. Keep **only** truly
    essential comments:
    - Non-obvious *why* (external bug workarounds, subtle invariants, or
      concurrency/security traps that code alone cannot express).
    - Required tool/compiler/linter directives (e.g., lint suppressions,
      code-generation pragmas, license headers).
    - Public API docs explicitly required by project guidelines.
  - Ensure adherence to the collected project guideline files and local
    codebase idioms.
  - **Do NOT** flag stylistic nitpicks, shorten code at the expense of
    readability, or flatten distinct responsibilities into one function.

- **Lens 3 — Efficiency & Resource Hygiene** (*High-Reasoning tier*):
  - Identify concrete inefficiencies introduced by the diff: redundant
    iterations/recomputation, unnecessary allocations or copies, N+1 I/O or
    queries, missed straightforward concurrency, or unclosed handles/resources.
  - **Do NOT** suggest speculative micro-optimizations that add complexity or
    harm readability without clear benefit.

### 3. Aggregate & Filter Candidates

Review all findings from Step 2 and **discard** any suggestion that:
- Risks altering observable behavior, return values, error types, or public
  APIs.
- Touches unrelated pre-existing code outside the diff.
- Reduces clarity in pursuit of fewer lines, or introduces premature
  abstraction.
- Is subjective or unsupported by concrete benefit / project guidelines.

If no worthwhile refinements remain, stop and report:
> Local changes are already clean. Checked for reuse, clarity, and efficiency.

If `--dry-run` was requested, present the filtered refinement plan and stop
without modifying files.

### 4. Apply Refinements

Apply the accepted refinements cleanly to the target files:
- Keep edits focused, idiomatic to the surrounding codebase, and strictly
  behavior-preserving.
- **Never** weaken or alter existing test assertions to make a refactoring pass.

### 5. Verify & Summarize

1. **Deterministic verification**:
   - Run the fastest relevant checks already configured in the project (e.g.,
     typecheck/build or targeted tests covering the modified modules) to verify
     nothing broke.
   - If any check fails because of a refinement, immediately fix or revert that
     refinement and re-verify.
2. **Output concise summary**:
   - **Reviewed scope** (and focus modifier, if any).
   - **Refinements applied**, grouped by `Reuse`, `Quality`, and `Efficiency`,
     with file paths and line ranges (or clickable links if supported by the
     host UI).
   - **Verification status**: what checks were run and their result (or note if
     no automated check was available).
