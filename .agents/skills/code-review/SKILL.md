---
name: code-review
description: >-
  Perform a high-signal, multi-agent code review on local git changes
  (unstaged, staged, untracked files, or local branch diff against a base
  branch). Use when the user asks to review local changes, run a code review,
  check their diff before committing or opening a PR, or audit local work for
  bugs, security issues, and project guideline compliance.
---

# Local Code Review

Provide a high-signal code review for the user's local changes using parallel
review subagents followed by an independent validation pass to eliminate false
positives.

**Agent assumptions (applies to you and every subagent you launch):**
- All tools are functional and will work without error. Do not test tools or
  make exploratory calls.
- Only call a tool if it is required to complete the task. Every tool call must
  have a clear purpose.
- Do **not** modify any repository files during the review unless the user
  explicitly asks to apply fixes afterward.

**Model tier guidance (platform-agnostic):**
When launching subagents, map the requested capability tier to the closest
equivalent supported by your host platform (if model tier selection is not
supported, inherit the default model):
- **Fast / Lightweight tier**: simple mechanical lookups or quick triage.
- **Standard tier**: project guideline compliance auditing and rule validation.
- **High-Reasoning tier**: bug detection, security/logic/caller-impact analysis,
  and bug/security validation.

---

## Workflow

Follow these steps precisely:

### 1. Determine Local Review Scope & Collect Project Guidelines

Identify what local changes to review:
- If the user specified a target (e.g., `--staged`, a branch/commit range such
  as `main...HEAD` or `HEAD~1..HEAD`, or specific file paths), use that scope.
- Otherwise, inspect `git status --short` and check in this order:
  1. **Working tree changes** (staged and/or unstaged changes, plus any newly
     created untracked source files): review `git diff HEAD` (or `git diff` +
     `git diff --cached` if there is no `HEAD` yet) together with untracked
     non-generated source files.
  2. **Branch commits** (when the working tree is clean): detect the default
     base branch (`main` or `master` via `git merge-base`) and review
     `git diff <base>...HEAD`.
- If there are no local changes to review, stop and inform the user.
- **Exclude noise by default**: unless the user explicitly asks to review them,
  exclude lockfiles and generated/minified artifacts from the diff (e.g.,
  `package-lock.json`, `pnpm-lock.yaml`, `yarn.lock`, `Cargo.lock`, `go.sum`,
  `*.min.*`, build output directories). If the diff contains only such files,
  stop and inform the user.

In the same step (directly, without spawning a subagent), collect the file paths
of relevant project guideline files:
- Root `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `REVIEW.md`, and
  `.agents/rules/*.md`, if they exist.
- Any `AGENTS.md`, `CLAUDE.md`, or `GEMINI.md` files in directories containing
  modified files or their ancestor directories.

### 2. Summarize the Changes

Inspect the filtered diff (`git diff --stat` and the diff contents) and produce
a concise summary of the local changes (modified files, apparent intent, and
recent local commit messages if reviewing a branch diff). Pass this summary and
the exact review scope/diff command to every review subagent for context.

### 3. Launch Parallel Review Subagents

Launch independent read-only review subagents in parallel using your host
platform's subagent/task delegation capability (following the model tier
guidance above; if parallel subagents are unavailable in the current
environment, execute each review lens sequentially).

Each reviewer must return a list of issues, where each issue includes: file
path, line range, category (`Bug`, `Security`, or `Guideline`), description, and
the exact reason it was flagged.

- **Reviewers 1 & 2 — Guideline Auditors** (2 parallel subagents, *Standard tier*):
  - *Skip both if Step 1 found no project guideline files.*
  - Audit the local changes for compliance with the collected guideline files.
  - When evaluating a modified file, only apply guideline files that share its
    directory path or ancestor directories (or repo-wide rule files).
  - Quote the exact rule being broken for every flagged issue.

- **Reviewer 3 — Diff Bug Hunter** (*High-Reasoning tier*):
  - Scan for obvious bugs focusing **strictly on the diff itself** without
    reading unnecessary outside context.
  - Flag only significant bugs; ignore nitpicks and likely false positives. Do
    not flag issues that cannot be validated without guessing external context.

- **Reviewer 4 — Deep Logic, Security & Caller-Impact Reviewer** (*High-Reasoning tier*):
  - Look for real problems introduced by the changed code: incorrect logic,
    broken invariants, unhandled null/bounds crashes, resource leaks, or
    security vulnerabilities (injection, auth bypass, secret exposure, etc.).
  - **Caller / contract impact check**: whenever the diff changes a function
    signature, return type, export name, data schema, or public contract, search
    the repository for existing callers/usages to verify none were broken and
    left un-updated outside the diff.

#### HIGH SIGNAL Criteria (Include in Every Reviewer Prompt)

**CRITICAL: Only flag HIGH SIGNAL issues.** Flag issues where:
- The code will fail to compile, parse, or execute (syntax errors, type errors,
  missing imports, unresolved references, broken callers).
- The code will definitely produce wrong results or crash (clear logic errors,
  off-by-one/bounds errors, broken contracts).
- The change introduces a clear security vulnerability.
- The change clearly and unambiguously violates a project guideline where the
  exact rule can be quoted.

**False-Positive Exclusion List (Do NOT flag):**
- Pre-existing issues not introduced by the local changes.
- Code that appears to be a bug at first glance but is actually correct.
- Pedantic nitpicks or stylistic preferences a senior engineer would not flag.
- Issues that a linter or formatter will catch (do not run linters to verify).
- General code quality concerns (e.g., lack of test coverage, refactoring
  ideas, subjective improvements) unless explicitly required in a project
  guideline file.
- Potential issues that depend on speculative inputs or unverified external
  state.
- Issues mentioned in guidelines but explicitly silenced in code (e.g., via a
  lint ignore / suppression comment).

If you are not certain an issue is real, do not flag it.

### 4. Independent Parallel Validation Pass

1. Deduplicate candidate issues returned by Step 3.
2. If no issues were found, skip to Step 5.
3. Launch independent read-only validation subagents in parallel to
   adversarially verify that each candidate issue is genuinely real with high
   confidence:
   - If there are **5 or fewer** unique candidate issues, validate each issue in
     its own subagent (1:1).
   - If there are **more than 5** unique candidate issues, group them by file
     path and launch one validation subagent per file to avoid excessive
     subagent fan-out.
   - Pass the change summary, the candidate issue(s), and the False-Positive
     Exclusion List.
   - For **Bug / Security** issues (*High-Reasoning tier*): inspect the actual
     surrounding code, definitions, types, and callers to verify the defect is
     real and not already handled elsewhere.
   - For **Guideline** issues (*Standard tier*; use *High-Reasoning tier* if a
     per-file batch mixes Bug/Security and Guideline issues): verify that the
     cited guideline file is scoped to the modified file, the quoted rule
     actually exists as stated, and the change genuinely violates it without an
     explicit exception.
4. Filter out any issue that is not confirmed with high confidence.

### 5. Output the Review Summary

Present the validated findings concisely:
- State the **reviewed scope** (e.g., working tree diff, staged diff, or
  `<base>...HEAD` commit range, and number of files reviewed).
- **If validated issues were found**, list each numbered issue with:
  - Category (`Bug`, `Security`, or `Guideline`) and a short title.
  - File path and line range (e.g., `path/to/file.ts:10-15`, or clickable file
    links if supported by the host UI).
  - Brief explanation of the defect (quoting the exact rule and citing the
    guideline file for `Guideline` issues).
  - Concrete suggested fix: a short code/diff snippet for small, self-contained
    fixes (<6 lines), or a concise fix description for larger/multi-file
    changes.
- **If no issues passed validation**, state:
  > No high-signal issues found. Checked local changes for bugs, security issues,
  > and project guideline compliance.
- If issues were found, briefly ask if the user would like you to apply any of
  the suggested fixes.
