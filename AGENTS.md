# AGENTS.md

## Architecture & Directory Ownership
- `skills/dev-review-loop/SKILL.md` — Cross-agent skill entry point and workflow steps.
- `skills/dev-review-loop/references/` — Reusable checklists and repository templates.
- `skills/dev-review-loop/templates/` — Reusable GitHub Actions workflows (e.g. `ai-pr-review.yml`).
- `skills/dev-review-loop/scripts/` — Self-contained portable Bash helpers (`init-repo.sh`, `run-verify.sh`, `run-review.sh`).
- `install.sh` — Zero-dependency cross-tool installer (supports local clone and `curl | bash`).
- `tests/test_scripts.sh` — Isolated end-to-end and edge-case tests for every script.

## Golden Examples (Follow These Exact Patterns)
- Portable Bash script style & strict CLI parsing: `skills/dev-review-loop/scripts/init-repo.sh`
- Isolated fixture testing & failure-path assertions: `tests/test_scripts.sh`

## Do NOT
- Do not write external API, model ID, library, or CLI flag usage from memory; inspect installed source/types, run `--help`, or check current official docs first.
- Do not skip `--` option terminators on `mkdir`, `rm`, `cp`, `mv`, `cd`, `grep`, or `git clone`.
- Do not use `rm -rf` on an existing install target before staging a verified replacement.
- Do not swallow real errors with `|| true` or ignore missing test runners (no false-green passes).
- Do not rely on GNU-only flags (`readlink -f`, GNU `sed -i`); keep scripts portable across Linux and macOS.
- Do not delete or weaken assertions in `tests/test_scripts.sh`.

## Verification Command
Run this single command after every change and before handoff:
```bash
make verify
```
