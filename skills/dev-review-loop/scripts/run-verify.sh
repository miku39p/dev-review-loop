#!/usr/bin/env bash
set -euo pipefail

# Auto-detect and run the repository's unified verification gate.
# Usage: bash run-verify.sh [repo_dir]

REPO_DIR="${1:-.}"
cd "${REPO_DIR}"

run_cmd() {
  echo "+ $*"
  "$@"
}

# 1. Explicit unified verify entry points (highest priority)
if [[ -f "Makefile" ]] && grep -qE '^verify:' Makefile; then
  run_cmd make verify
  exit 0
fi

if [[ -f "justfile" ]] && grep -qE '^verify:' justfile && command -v just >/dev/null 2>&1; then
  run_cmd just verify
  exit 0
fi

if [[ -f "package.json" ]] && command -v node >/dev/null 2>&1; then
  HAS_VERIFY_SCRIPT=$(node -e 'const p=require("./package.json"); console.log(Boolean(p.scripts && p.scripts.verify))')
  if [[ "${HAS_VERIFY_SCRIPT}" == "true" ]]; then
    if [[ -f "pnpm-lock.yaml" ]] && command -v pnpm >/dev/null 2>&1; then
      run_cmd pnpm run verify
    elif [[ -f "yarn.lock" ]] && command -v yarn >/dev/null 2>&1; then
      run_cmd yarn verify
    else
      run_cmd npm run verify
    fi
    exit 0
  fi
fi

# 2. Language-specific fallbacks
RAN_ANY=false

if [[ -f "pyproject.toml" || -f "requirements.txt" || -f "setup.py" ]]; then
  if command -v ruff >/dev/null 2>&1; then
    run_cmd ruff format --check .
    run_cmd ruff check .
    RAN_ANY=true
  fi
  if command -v pyright >/dev/null 2>&1; then
    run_cmd pyright
    RAN_ANY=true
  elif command -v mypy >/dev/null 2>&1; then
    run_cmd mypy .
    RAN_ANY=true
  fi
  if command -v pytest >/dev/null 2>&1; then
    run_cmd pytest -q
    RAN_ANY=true
  fi
fi

if [[ -f "go.mod" ]] && command -v go >/dev/null 2>&1; then
  run_cmd go vet ./...
  if command -v golangci-lint >/dev/null 2>&1; then
    run_cmd golangci-lint run
  fi
  run_cmd go test -race ./...
  RAN_ANY=true
fi

if [[ -f "Cargo.toml" ]] && command -v cargo >/dev/null 2>&1; then
  run_cmd cargo fmt --check
  run_cmd cargo clippy --all-targets -- -D warnings
  run_cmd cargo test
  RAN_ANY=true
fi

if [[ -f "package.json" ]] && command -v node >/dev/null 2>&1; then
  HAS_TEST_SCRIPT=$(node -e 'const p=require("./package.json"); console.log(Boolean(p.scripts && p.scripts.test))')
  if [[ "${HAS_TEST_SCRIPT}" == "true" ]]; then
    run_cmd npm test
    RAN_ANY=true
  fi
fi

if [[ "${RAN_ANY}" == "false" ]]; then
  echo "[error] No unified verify command or recognized project toolchain found in $(pwd)." >&2
  echo "        Define a 'verify' target in Makefile or package.json first." >&2
  exit 2
fi
