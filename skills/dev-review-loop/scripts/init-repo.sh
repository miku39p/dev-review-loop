#!/usr/bin/env bash
set -euo pipefail

# Bootstrap a repository with AGENTS.md and .ai/review-checklist.md
# Usage: bash init-repo.sh [--force] [target_dir]

resolve_script_dir() {
  local src="$1"
  local dir=""
  while [[ -L "${src}" ]]; do
    dir="$(cd -P -- "$(dirname -- "${src}")" && pwd -P)"
    src="$(readlink -- "${src}")"
    [[ "${src}" != /* ]] && src="${dir}/${src}"
  done
  cd -P -- "$(dirname -- "${src}")" && pwd -P
}

usage() {
  cat <<'EOF'
Usage: init-repo.sh [OPTIONS] [target_dir]

Scaffolds AGENTS.md and .ai/review-checklist.md into an existing target directory
(default: current directory).

Options:
  -f, --force           Overwrite existing generated files
      --with-pr-review  Also install .github/workflows/ai-pr-review.yml and .ai/run-review.sh
                        for automated second-pass GitHub Actions PR reviews
  -h, --help            Show this help message
EOF
}

die() {
  echo "[error] $*" >&2
  exit 1
}

SCRIPT_DIR="$(resolve_script_dir "${BASH_SOURCE[0]}")"
SKILL_DIR="$(cd -P -- "${SCRIPT_DIR}/.." && pwd -P)"
TARGET_DIR="."
TARGET_SET=false
FORCE=false
WITH_PR_REVIEW=false
END_OF_OPTS=false

while [[ $# -gt 0 ]]; do
  if [[ "${END_OF_OPTS}" == "false" ]]; then
    case "$1" in
      -f|--force)
        FORCE=true
        shift
        continue
        ;;
      --with-pr-review)
        WITH_PR_REVIEW=true
        shift
        continue
        ;;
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
    die "target_dir must not be empty"
  fi
  if [[ "${TARGET_SET}" == "true" ]]; then
    die "Unexpected extra argument: '$1' (only one target_dir is allowed)"
  fi
  TARGET_DIR="$1"
  TARGET_SET=true
  shift
done

if [[ -z "${TARGET_DIR}" || ! -d "${TARGET_DIR}" ]]; then
  die "Target directory does not exist: '${TARGET_DIR}'"
fi

# Detect whether a unified verify target already exists and suggest the matching command
detect_verify_cmd() {
  local dir="$1"
  local mf=""
  for mf in GNUmakefile Makefile makefile; do
    if [[ -f "${dir}/${mf}" ]] && grep -qE '^verify[[:space:]]*:([^=]|$)' -- "${dir}/${mf}"; then
      echo "make verify"
      return 0
    fi
  done

  local jf=""
  for jf in justfile Justfile .justfile; do
    if [[ -f "${dir}/${jf}" ]] && grep -qE '^verify([[:space:]][^:=]*)?[[:space:]]*:([^=]|$)' -- "${dir}/${jf}"; then
      echo "just verify"
      return 0
    fi
  done

  if [[ -f "${dir}/package.json" ]]; then
    local has_pkg_verify="false"
    if command -v node >/dev/null 2>&1; then
      has_pkg_verify="$(node -e '
        const fs = require("fs");
        try {
          const p = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
          const s = p && typeof p === "object" && p.scripts && typeof p.scripts === "object" ? p.scripts.verify : null;
          console.log(typeof s === "string" && s.trim().length > 0 ? "true" : "false");
        } catch {
          console.log("false");
        }
      ' -- "${dir}/package.json")"
    elif command -v python3 >/dev/null 2>&1; then
      has_pkg_verify="$(python3 -c '
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        p = json.load(f)
    s = p.get("scripts", {}).get("verify") if isinstance(p, dict) and isinstance(p.get("scripts"), dict) else None
    print("true" if isinstance(s, str) and s.strip() else "false")
except Exception:
    print("false")
' "${dir}/package.json")"
    elif command -v jq >/dev/null 2>&1; then
      if jq -e '(.scripts | type == "object") and (.scripts.verify | type == "string") and ((.scripts.verify | gsub("^\\s+|\\s+$"; "") | length) > 0)' -- "${dir}/package.json" >/dev/null 2>&1; then
        has_pkg_verify="true"
      fi
    fi

    if [[ "${has_pkg_verify}" == "true" ]]; then
      if [[ -f "${dir}/pnpm-lock.yaml" ]]; then
        echo "pnpm run verify"
      elif [[ -f "${dir}/yarn.lock" ]]; then
        echo "yarn verify"
      elif [[ -f "${dir}/bun.lock" || -f "${dir}/bun.lockb" ]]; then
        echo "bun run verify"
      else
        echo "npm run verify"
      fi
      return 0
    fi
  fi

  return 1
}

HAS_VERIFY=false
VERIFY_CMD="make verify"
if DETECTED_CMD="$(detect_verify_cmd "${TARGET_DIR}")"; then
  HAS_VERIFY=true
  VERIFY_CMD="${DETECTED_CMD}"
elif [[ -f "${TARGET_DIR}/package.json" ]]; then
  VERIFY_CMD="npm run verify"
elif [[ -f "${TARGET_DIR}/justfile" || -f "${TARGET_DIR}/Justfile" || -f "${TARGET_DIR}/.justfile" ]]; then
  VERIFY_CMD="just verify"
fi

mkdir -p -- "${TARGET_DIR}/.ai"

AGENTS_FILE="${TARGET_DIR}/AGENTS.md"
CHECKLIST_FILE="${TARGET_DIR}/.ai/review-checklist.md"

if [[ -f "${AGENTS_FILE}" && "${FORCE}" != "true" ]]; then
  echo "[skip] ${AGENTS_FILE} already exists (use --force to overwrite)"
else
  cat > "${AGENTS_FILE}" <<EOF
# AGENTS.md

## Architecture & Directory Ownership
- Keep modules small (prefer < 300 lines per file) with clear single responsibilities.
- Document exact folder boundaries here (e.g., \`src/api/\`, \`src/services/\`, \`src/repos/\`).

## Golden Examples (Follow These Exact Patterns)
- New feature/handler: \`<replace-with-example-file>\`
- New unit test: \`<replace-with-example-test>\`

## Do NOT
- Do not write third-party library, SDK, CLI, or external API calls from memory; read installed source/type definitions, run \`--help\`, or check current official docs first.
- Do not pass untyped \`any\` / raw \`dict\` across service boundaries; define explicit schemas.
- Do not suppress lint or type errors (\`@ts-ignore\`, \`# type: ignore\`, \`eslint-disable\`) without an inline justification.
- Do not delete or weaken existing test assertions, or mock out the core logic under test.
- Do not modify or refactor files unrelated to the requested task scope.

## Verification Command
Run this single command after every change and before handoff:
\`\`\`bash
${VERIFY_CMD}
\`\`\`
EOF
  echo "[ok] Created ${AGENTS_FILE}"
fi

if [[ -f "${CHECKLIST_FILE}" && "${FORCE}" != "true" ]]; then
  echo "[skip] ${CHECKLIST_FILE} already exists (use --force to overwrite)"
else
  cp -- "${SKILL_DIR}/references/review-checklist.md" "${CHECKLIST_FILE}"
  echo "[ok] Created ${CHECKLIST_FILE}"
fi

if [[ "${WITH_PR_REVIEW}" == "true" ]]; then
  WORKFLOW_DIR="${TARGET_DIR}/.github/workflows"
  WORKFLOW_FILE="${WORKFLOW_DIR}/ai-pr-review.yml"
  RUNNER_FILE="${TARGET_DIR}/.ai/run-review.sh"

  mkdir -p -- "${WORKFLOW_DIR}"

  if [[ -f "${RUNNER_FILE}" && "${FORCE}" != "true" ]]; then
    echo "[skip] ${RUNNER_FILE} already exists (use --force to overwrite)"
  else
    cp -- "${SKILL_DIR}/scripts/run-review.sh" "${RUNNER_FILE}"
    chmod -- +x "${RUNNER_FILE}"
    echo "[ok] Created ${RUNNER_FILE}"
  fi

  if [[ -f "${WORKFLOW_FILE}" && "${FORCE}" != "true" ]]; then
    echo "[skip] ${WORKFLOW_FILE} already exists (use --force to overwrite)"
  else
    cp -- "${SKILL_DIR}/templates/ai-pr-review.yml" "${WORKFLOW_FILE}"
    echo "[ok] Created ${WORKFLOW_FILE}"
  fi
fi

if [[ "${HAS_VERIFY}" == "false" ]]; then
  echo "[note] No unified 'verify' target found in Makefile / justfile / package.json."
  echo "       Add one combining formatter, linter, type-checker, and tests."
  echo "       See: ${SKILL_DIR}/references/templates.md"
fi
