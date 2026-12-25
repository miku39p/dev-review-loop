#!/usr/bin/env bash
set -euo pipefail

# Auto-detect and run the repository's unified verification gate.
# Usage: bash run-verify.sh [repo_dir]

usage() {
  cat <<'EOF'
Usage: run-verify.sh [OPTIONS] [repo_dir]

Auto-detects and runs the repository's unified verify command (Makefile, justfile,
or package.json scripts.verify), or falls back to language-specific lint/type/test
checks without allowing false-green passes when tests are skipped.

Options:
  -h, --help    Show this help message
EOF
}

die() {
  echo "[error] $*" >&2
  exit 1
}

REPO_DIR="."
REPO_SET=false
END_OF_OPTS=false

while [[ $# -gt 0 ]]; do
  if [[ "${END_OF_OPTS}" == "false" ]]; then
    case "$1" in
      -h|--help)
        usage
        exit 0
        ;;
      --)
        END_OF_OPTS=true
        shift
        continue
        ;;
      -*)
        echo "[error] Unknown option: $1" >&2
        usage >&2
        exit 1
        ;;
    esac
  fi

  if [[ -z "$1" ]]; then
    die "repo_dir must not be empty"
  fi
  if [[ "${REPO_SET}" == "true" ]]; then
    die "Unexpected extra argument: '$1' (only one repo_dir is allowed)"
  fi
  REPO_DIR="$1"
  REPO_SET=true
  shift
done

if [[ ! -d "${REPO_DIR}" ]]; then
  die "Repository directory does not exist: '${REPO_DIR}'"
fi

cd -- "${REPO_DIR}"

run_cmd() {
  echo "+ $*"
  "$@"
}

# Check whether package.json defines a non-empty string for scripts.<name>.
# Returns: 0 = present and valid, 1 = absent/empty, 2 = invalid JSON or no parser.
check_package_script() {
  local script_name="$1"
  if command -v node >/dev/null 2>&1; then
    local status
    status="$(node -e '
      const fs = require("fs");
      try {
        const p = JSON.parse(fs.readFileSync("./package.json", "utf8"));
        if (!p || typeof p !== "object" || Array.isArray(p)) {
          console.log("invalid");
        } else {
          const s = p.scripts && typeof p.scripts === "object" ? p.scripts[process.argv[1]] : null;
          console.log(typeof s === "string" && s.trim().length > 0 ? "found" : "missing");
        }
      } catch {
        console.log("invalid");
      }
    ' "${script_name}")"
    case "${status}" in
      found)   return 0 ;;
      missing) return 1 ;;
      *)       return 2 ;;
    esac
  elif command -v python3 >/dev/null 2>&1; then
    local status
    status="$(python3 -c '
import json, sys
try:
    with open("./package.json", "r", encoding="utf-8") as f:
        p = json.load(f)
    if not isinstance(p, dict):
        print("invalid")
    else:
        scripts = p.get("scripts")
        s = scripts.get(sys.argv[1]) if isinstance(scripts, dict) else None
        print("found" if isinstance(s, str) and s.strip() else "missing")
except Exception:
    print("invalid")
' "${script_name}")"
    case "${status}" in
      found)   return 0 ;;
      missing) return 1 ;;
      *)       return 2 ;;
    esac
  elif command -v jq >/dev/null 2>&1; then
    if ! jq -e 'type == "object"' ./package.json >/dev/null 2>&1; then
      return 2
    fi
    if jq -e --arg k "${script_name}" '(.scripts | type == "object") and (.scripts[$k] | type == "string") and ((.scripts[$k] | gsub("^\\s+|\\s+$"; "") | length) > 0)' ./package.json >/dev/null 2>&1; then
      return 0
    fi
    return 1
  else
    die "package.json found, but none of node, python3, or jq is available to parse it."
  fi
}

run_js_script() {
  local script_name="$1"
  if [[ -f "pnpm-lock.yaml" ]]; then
    command -v pnpm >/dev/null 2>&1 || die "pnpm-lock.yaml found, but 'pnpm' is not installed."
    run_cmd pnpm run "${script_name}"
  elif [[ -f "yarn.lock" ]]; then
    command -v yarn >/dev/null 2>&1 || die "yarn.lock found, but 'yarn' is not installed."
    run_cmd yarn run "${script_name}"
  elif [[ -f "bun.lock" || -f "bun.lockb" ]]; then
    command -v bun >/dev/null 2>&1 || die "bun lockfile found, but 'bun' is not installed."
    run_cmd bun run "${script_name}"
  else
    command -v npm >/dev/null 2>&1 || die "package.json found, but 'npm' is not installed."
    run_cmd npm run "${script_name}"
  fi
}

resolve_py_tool() {
  local tool="$1"
  if [[ -x ".venv/bin/${tool}" ]]; then
    echo ".venv/bin/${tool}"
    return 0
  fi
  if [[ -x "venv/bin/${tool}" ]]; then
    echo "venv/bin/${tool}"
    return 0
  fi
  if command -v "${tool}" >/dev/null 2>&1; then
    command -v "${tool}"
    return 0
  fi
  return 1
}

has_python_tests() {
  local match=""
  if [[ -d "tests" ]] && IFS= read -r match < <(find tests -maxdepth 4 -type f -name '*.py' -print); then
    [[ -n "${match}" ]] && return 0
  fi
  if IFS= read -r match < <(
    find . -maxdepth 4 \
      \( -path './.git' -o -path './.venv' -o -path './venv' -o -path './node_modules' \) -prune \
      -o -type f \( -name 'test_*.py' -o -name '*_test.py' \) -print
  ); then
    [[ -n "${match}" ]] && return 0
  fi
  return 1
}

# 1. Explicit unified verify entry points (highest priority)
for mf in GNUmakefile Makefile makefile; do
  if [[ -f "${mf}" ]] && grep -qE '^verify[[:space:]]*:([^=]|$)' -- "${mf}"; then
    command -v make >/dev/null 2>&1 || die "${mf} defines 'verify:', but 'make' is not installed."
    run_cmd make -f "${mf}" verify
    exit 0
  fi
done

for jf in justfile Justfile .justfile; do
  if [[ -f "${jf}" ]] && grep -qE '^verify([[:space:]][^:=]*)?[[:space:]]*:([^=]|$)' -- "${jf}"; then
    command -v just >/dev/null 2>&1 || die "${jf} defines 'verify', but 'just' is not installed."
    run_cmd just --justfile "${jf}" --working-directory . verify
    exit 0
  fi
done

if [[ -f "package.json" ]]; then
  pkg_rc=0
  check_package_script "verify" || pkg_rc=$?
  if [[ "${pkg_rc}" -eq 2 ]]; then
    die "Malformed package.json in $(pwd)"
  elif [[ "${pkg_rc}" -eq 0 ]]; then
    run_js_script "verify"
    exit 0
  fi
fi

# 2. Language-specific fallbacks
RAN_ANY=false

if [[ -f "pyproject.toml" || -f "requirements.txt" || -f "setup.py" || -f "setup.cfg" ]]; then
  RUFF_BIN=""
  if RUFF_BIN="$(resolve_py_tool ruff)"; then
    run_cmd "${RUFF_BIN}" format --check .
    run_cmd "${RUFF_BIN}" check .
    RAN_ANY=true
  else
    echo "[warn] Python linter 'ruff' not found in .venv/bin, venv/bin, or PATH" >&2
  fi

  TYPE_BIN=""
  if TYPE_BIN="$(resolve_py_tool pyright)"; then
    run_cmd "${TYPE_BIN}"
    RAN_ANY=true
  elif TYPE_BIN="$(resolve_py_tool mypy)"; then
    run_cmd "${TYPE_BIN}" .
    RAN_ANY=true
  else
    echo "[warn] Python type-checker ('pyright' or 'mypy') not found in .venv/bin, venv/bin, or PATH" >&2
  fi

  PYTEST_BIN=""
  if PYTEST_BIN="$(resolve_py_tool pytest)"; then
    run_cmd "${PYTEST_BIN}" -q
    RAN_ANY=true
  elif has_python_tests; then
    die "Python test files detected, but 'pytest' was not found in .venv/bin, venv/bin, or PATH. Refusing false-green verification."
  else
    echo "[warn] 'pytest' not found and no Python test files detected." >&2
  fi
fi

if [[ -f "go.mod" ]]; then
  command -v go >/dev/null 2>&1 || die "go.mod found, but 'go' is not installed."
  command -v gofmt >/dev/null 2>&1 || die "go.mod found, but 'gofmt' is not installed."
  echo "+ gofmt -l ."
  GOFMT_OUT="$(gofmt -l .)"
  if [[ -n "${GOFMT_OUT}" ]]; then
    echo "[error] Unformatted Go files:" >&2
    echo "${GOFMT_OUT}" >&2
    exit 1
  fi
  run_cmd go vet ./...
  if command -v golangci-lint >/dev/null 2>&1; then
    run_cmd golangci-lint run
  else
    echo "[warn] 'golangci-lint' not installed; skipping extra Go lint rules" >&2
  fi
  run_cmd go test -race ./...
  RAN_ANY=true
fi

if [[ -f "Cargo.toml" ]]; then
  command -v cargo >/dev/null 2>&1 || die "Cargo.toml found, but 'cargo' is not installed."
  run_cmd cargo fmt --check
  run_cmd cargo clippy --all-targets -- -D warnings
  run_cmd cargo test
  RAN_ANY=true
fi

if [[ -f "package.json" ]]; then
  pkg_test_rc=0
  check_package_script "test" || pkg_test_rc=$?
  if [[ "${pkg_test_rc}" -eq 2 ]]; then
    die "Malformed package.json in $(pwd)"
  elif [[ "${pkg_test_rc}" -eq 0 ]]; then
    run_js_script "test"
    RAN_ANY=true
  fi
fi

if [[ "${RAN_ANY}" == "false" ]]; then
  echo "[error] No unified verify command or recognized project toolchain found in $(pwd)." >&2
  echo "        Define a 'verify' target in Makefile, justfile, or package.json first." >&2
  exit 2
fi
