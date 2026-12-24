#!/usr/bin/env bash
set -euo pipefail

# Bootstrap a repository with AGENTS.md and .ai/review-checklist.md
# Usage: bash init-repo.sh [target_dir] [--force]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
TARGET_DIR="."
FORCE=false

for arg in "$@"; do
  case "$arg" in
    --force|-f)
      FORCE=true
      ;;
    -h|--help)
      echo "Usage: $0 [target_dir] [--force]"
      echo "Scaffolds AGENTS.md and .ai/review-checklist.md into target_dir (default: current dir)."
      exit 0
      ;;
    *)
      TARGET_DIR="$arg"
      ;;
  esac
done

mkdir -p "${TARGET_DIR}/.ai"

AGENTS_FILE="${TARGET_DIR}/AGENTS.md"
CHECKLIST_FILE="${TARGET_DIR}/.ai/review-checklist.md"

if [[ -f "${AGENTS_FILE}" && "${FORCE}" != "true" ]]; then
  echo "[skip] ${AGENTS_FILE} already exists (use --force to overwrite)"
else
  cat > "${AGENTS_FILE}" <<'EOF'
# AGENTS.md

## Architecture & Directory Ownership
- Keep modules small (prefer < 300 lines per file) with clear single responsibilities.
- Document exact folder boundaries here (e.g., `src/api/`, `src/services/`, `src/repos/`).

## Golden Examples (Mimic These Patterns)
- New feature/handler: `<replace-with-example-file>`
- New unit test: `<replace-with-example-test>`

## Do NOT
- Do not pass untyped `any` / raw `dict` across module boundaries; use explicit types/schemas.
- Do not suppress lint or type errors without an inline reason.
- Do not delete or weaken assertions, or mock away the core logic under test.
- Do not modify or refactor files unrelated to the requested task.

## Verification Command
Run before every review and handoff:
```bash
make verify
```
EOF
  echo "[ok] Created ${AGENTS_FILE}"
fi

if [[ -f "${CHECKLIST_FILE}" && "${FORCE}" != "true" ]]; then
  echo "[skip] ${CHECKLIST_FILE} already exists (use --force to overwrite)"
else
  cp "${SKILL_DIR}/references/review-checklist.md" "${CHECKLIST_FILE}"
  echo "[ok] Created ${CHECKLIST_FILE}"
fi

# Detect whether a unified verify target already exists
HAS_VERIFY=false
if [[ -f "${TARGET_DIR}/Makefile" ]] && grep -qE '^verify:' "${TARGET_DIR}/Makefile"; then
  HAS_VERIFY=true
elif [[ -f "${TARGET_DIR}/justfile" ]] && grep -qE '^verify:' "${TARGET_DIR}/justfile"; then
  HAS_VERIFY=true
elif [[ -f "${TARGET_DIR}/package.json" ]] && grep -qE '"verify"[[:space:]]*:' "${TARGET_DIR}/package.json"; then
  HAS_VERIFY=true
fi

if [[ "${HAS_VERIFY}" == "false" ]]; then
  echo "[note] No unified 'verify' target found in Makefile / justfile / package.json."
  echo "       Add one combining formatter, linter, type-checker, and tests."
  echo "       See: ${SKILL_DIR}/references/templates.md"
fi
