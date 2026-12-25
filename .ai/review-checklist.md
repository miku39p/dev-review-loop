# Adversarial Code & Test Review Checklist

Act as a strict, independent senior engineer reviewing the complete current change set—
`git diff`, `git diff --cached`, and any untracked new files (`git ls-files --others
--exclude-standard`)—against `AGENTS.md` and the task requirements. Do not praise the
author or soften findings.

## 1. Code Review Checks

- **Correctness & Edge Cases**:
  - Null/empty inputs, boundary values, off-by-one errors, timezone/encoding issues.
  - Error handling: are errors swallowed (`except: pass`, empty `catch`, `|| true`) or
    logged without proper propagation?
  - State & concurrency: race conditions, partial writes, missing transactions/idempotency.
- **Architecture & Consistency**:
  - Does the change follow `AGENTS.md` rules and Golden Examples?
  - Any layer violations (e.g., API route querying DB directly, UI containing business rules)?
  - Any weak typing (`any`, untyped `dict`/`map[string]any`, type-check suppressions like
    `# type: ignore` or `@ts-ignore`) without strong justification?
- **Third-Party APIs & Libraries (No Guessing From Memory)**:
  - Are third-party SDK calls, external endpoints, model IDs, parameters, and CLI flags
    verified against the installed source/types, `--help`, or current official docs?
  - Flag deprecated, retired, or invented APIs, model strings, flags, or parameters (e.g.,
    passing deprecated sampling parameters or calling sunset endpoints).
- **Security & Resource Safety**:
  - Injection risks (SQL, shell/option injection, XSS), missing auth/permission checks,
    hardcoded secrets.
  - Unbounded loops, unclosed handles, missing timeouts on network/external calls.
- **Scope Discipline**:
  - Did the change set modify unrelated files or perform unrequested formatting/refactoring?
  - Are there hacky workarounds or flag-driven patches instead of root-cause fixes?

## 2. Test Review Checks (Anti-Fake-Test Audit)

- **Mutation Sanity Check**: If a key conditional, calculation, or guard in the production
  change set were inverted or deleted, would at least one test fail?
- **No Over-Mocking**: Are the core business functions actually executed, or were they mocked
  away so the test only asserts that a mock returned its own stubbed value?
- **Meaningful Assertions**: Do tests assert concrete outputs/state changes (not just
  "did not throw" or "status is truthy")?
- **Edge & Failure Paths**: Are error cases, invalid inputs, and boundary conditions tested,
  not just the happy path?
- **Regression Proof**: For bug fixes, does a test reproduce the original bug?
- **Integrity**: Did the change set delete, skip, or weaken any pre-existing test assertions?

## 3. Required Output Format

Group findings strictly into two sections. Cite exact `file:line` and concrete failure
scenarios for every Blocker.

### Blockers (Must Fix)
- `[file:line]` **Issue**: `<concise description>` -> **Why it matters / failure case**: `<impact>` -> **Required fix**: `<specific fix>`

*(If none, omit findings and write `LGTM` at the top.)*

### Nits (Optional — Do Not Loop On These)
- `[file:line]` `<brief optional suggestion>`
