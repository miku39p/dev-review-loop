---
name: dev-review-loop
description: >-
  Run a structured Plan -> Implement -> Verify -> Adversarial Code & Test Review -> Fix
  workflow to keep codebase quality consistent across different AI agents and sessions.
  Use when implementing non-trivial features, bug fixes, or refactors where preventing
  architectural drift, fake tests, and regressions matters, or when initializing a repo
  with AGENTS.md, verify commands, and review checklists.
---

# Dev Review Loop

A cross-agent engineering workflow that prevents codebases from degrading when different
AI agents or sessions work on the same repository.

## Core Principles

1. **Machine-enforced gates over prose**: Rely on `verify` commands (formatter, linter,
   type-checker, tests) rather than memory.
2. **Independent adversarial review**: Never let the same implementation context grade its
   own work. Always review the full change set (tracked diff + untracked new files) from a
   fresh, read-only perspective.
3. **Audit tests as strictly as code**: Catch fake tests (over-mocked core logic, weakened
   assertions, missing edge cases).
4. **Circuit breaker**: Fix **Blocker** issues only, and cap review cycles at **2 rounds**.
5. **Verify third-party APIs & libraries—never code from memory**: Before calling external
   APIs, model IDs, SDKs, or CLI flags, inspect the installed source/type definitions,
   run `<cmd> --help`, or look up current official docs.

---

## Mode A: Bootstrap a Repository (One-Time Setup)

If the repository lacks `AGENTS.md`, a unified verify target, or `.ai/review-checklist.md`,
run the initializer from this skill's directory (`<skill-dir>` = the directory containing
this `SKILL.md`) or create them from [references/templates.md](./references/templates.md):

```bash
bash "<skill-dir>/scripts/init-repo.sh" --with-pr-review /path/to/repo
```

(`--with-pr-review` also installs `.github/workflows/ai-pr-review.yml` and `.ai/run-review.sh`
so every Pull Request automatically gets a second independent cross-model review.)

Then tailor `AGENTS.md` to record:
- Actual directory ownership and boundaries
- 1–2 **Golden Example** file paths for new features to mimic
- Explicit **Do NOT** anti-patterns
- The single verification command (`make verify`, `npm run verify`, etc.)

---

## Mode B: Feature / Fix Execution Loop

Follow these 5 steps in order. Do not skip verification or independent review.

### Step 1: Read Rules & Align on a Short Plan
1. Read `AGENTS.md` (and `ARCHITECTURE.md` if present) and inspect the referenced Golden
   Example files.
2. Output a concise plan (under 15 lines) before editing code:
   - Files to add or modify
   - Data contract / API / schema changes
   - Concrete test cases (happy path + key edge cases)
   - Verification command to run
3. If the task modifies more than 3 files, changes public APIs/schemas, or has ambiguous
   requirements, wait for user approval before editing. For small, unambiguous tasks,
   proceed directly.

### Step 2: Implement + Inner Verification Loop
1. **Verify third-party usage first**: Before writing calls to any third-party library,
   SDK, external HTTP API, model ID, or unfamiliar CLI flag, read the installed library's
   source code / type definitions (`node_modules`, `.venv`, vendor), run `--help`, or check
   current official documentation—never rely on memory.
2. Implement the smallest clean change matching the Golden Examples. Do not refactor
   unrelated files.
3. Add or update unit/integration tests covering the new behavior and edge cases.
   - For bug fixes, add a test that fails before the fix and passes after.
   - Never delete assertions, weaken assertions, or mock out the core logic under test.
4. Run the repository's unified verification command (or fallback auto-detector
   `bash "<skill-dir>/scripts/run-verify.sh" /path/to/repo`):
   - Loop `fix -> verify` until formatter, linter, type-checker, and tests all pass with
     zero errors.

### Step 3: Local Outer Adversarial Review (Code + Tests)
Inspect the **entire change set**—including unstaged changes (`git diff`), staged changes
(`git diff --cached`), and **untracked new files** (`git ls-files --others --exclude-standard`)—
against `<repo>/.ai/review-checklist.md` if present, otherwise
[references/review-checklist.md](./references/review-checklist.md).

**How to isolate the local reviewer (pick the strongest option available):**
1. **Cross-model CLI / API runner (strongest isolation)**: Run
   `bash "<skill-dir>/scripts/run-review.sh" --repo /path/to/repo --fail-on-blocker`
   (uses `REVIEW_API_KEY`, or another installed local CLI like `codex` / `claude` / `gemini`).
   If it exits with code `3` (no external backend configured), fall back to option 2.
2. **Subagent-capable hosts** (Antigravity, Claude Code, Codex, OpenCode, etc.): Invoke a
   **fresh read-only subagent** and pass only:
   1. `<repo>/AGENTS.md` (if present)
   2. `<repo>/.ai/review-checklist.md` (if present) or `<skill-dir>/references/review-checklist.md`
   3. The task goal and instructions to inspect `git status`, `git diff`, `git diff --cached`,
      and every untracked file listed by `git ls-files --others --exclude-standard`
   Do **not** pass your implementation reasoning or ask it to confirm your work.
3. **Single-session hosts without subagents**: Explicitly switch into a strict, skeptical
   reviewer pass that reads only `AGENTS.md`, the active checklist (`.ai/review-checklist.md`
   or `references/review-checklist.md`), the raw `git diff` / `git diff --cached`, and any
   untracked new files from disk, applying the mutation sanity check ("If I invert a key
   condition in the diff, will the new tests fail?").

The reviewer must classify every finding strictly as:
- **Blocker**: Logic bugs, security/concurrency/data-loss risks, `AGENTS.md` or architecture
  boundary violations, scope creep into unrelated files, or **fake/weak tests**.
- **Nit**: Pure style or personal preference.

If there are zero Blockers, the reviewer outputs `LGTM`.

### Step 4: Targeted Fix & Circuit Breaker
- If `LGTM`: Proceed to Step 5.
- If Blockers exist:
  1. Fix **only** the Blocker items (ignore Nits unless trivial and zero-risk).
  2. Re-run the full Step 2 verification command until green.
  3. Re-run Step 3 review on the updated change set.
- **Circuit Breaker (Max 2 Local Review Rounds)**: If Blockers remain after 2 review-fix
  cycles, **stop looping**. Summarize the unresolved tension and ask the user for a design
  decision.

### Step 5: Pull Request Second-Pass Review & Handoff
1. Present a concise handoff report to the user:
   - **Changed files**: bullet list with brief purpose
   - **Verification**: exact command run and result
   - **Local review outcome**: round count, Blockers fixed (if any), final `LGTM` status
2. When opening a Pull Request on a repo with `.github/workflows/ai-pr-review.yml`:
   - GitHub Actions runs an independent second-pass cross-model review (using `REVIEW_API_KEY`
     or `GEMINI_API_KEY` from repo Secrets), updates a single PR comment, and blocks merge on
     Blockers until fixed and pushed.
   - If the PR review reports new Blockers, fix them locally, re-run `verify`, and push to
     the PR branch so both `Verify` and `AI PR Review` turn green before merging.
