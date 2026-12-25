# Repository Setup Templates

Use these minimal templates when bootstrapping a repository so any AI agent shares the
same guardrails.

---

## 1. `AGENTS.md` Template

````markdown
# AGENTS.md

## Architecture & Directory Ownership
- `src/api/` — HTTP/RPC handlers only (validation + response mapping; no DB queries).
- `src/services/` — Core business logic (pure functions / typed interfaces).
- `src/repos/` — Data persistence and external client adapters.
- `tests/` — Mirrors `src/` structure.

## Golden Examples (Follow These Exact Patterns)
- New API endpoint: `<path/to/example_route>`
- New business service: `<path/to/example_service>`
- New unit test: `<path/to/example_test>`

## Do NOT
- Do not write third-party library, SDK, CLI, or external API calls from memory; read
  installed source/type definitions, run `--help`, or check current official docs first.
- Do not pass untyped `any` / raw `dict` across service boundaries; define explicit schemas.
- Do not suppress lint/type errors (`@ts-ignore`, `# type: ignore`, `eslint-disable`) without
  an inline justification.
- Do not delete or weaken existing test assertions, or mock out the core logic under test.
- Do not refactor unrelated files outside the requested task scope.

## Verification Command
Run this single command after every change and before handoff:
```bash
make verify
```
````

---

## 2. Unified `verify` Command Examples

### Python (`Makefile`)
```makefile
.PHONY: verify
verify:
	ruff format --check .
	ruff check .
	pyright
	pytest -q
```

### TypeScript / Node.js (`package.json`)
```json
{
  "scripts": {
    "verify": "biome check . && tsc --noEmit && vitest run"
  }
}
```

### Go (`Makefile`)
```makefile
.PHONY: verify
verify:
	out="$$(gofmt -l .)" && test -z "$$out"
	go vet ./...
	golangci-lint run
	go test -race ./...
```

### Rust (`Makefile`)
```makefile
.PHONY: verify
verify:
	cargo fmt --check
	cargo clippy --all-targets -- -D warnings
	cargo test
```

---

## 3. Minimal GitHub Actions CI (`.github/workflows/verify.yml`)

```yaml
name: Verify

on:
  pull_request:
  push:
    branches: [main]

jobs:
  verify:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      # Add language setup (actions/setup-python, actions/setup-node, actions/setup-go, etc.)
      - name: Run unified verify gate
        run: make verify
```
