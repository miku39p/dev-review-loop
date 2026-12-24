#!/usr/bin/env bash
set -euo pipefail

# One-command installer for the dev-review-loop skill across AI coding tools.
# Works both from a local clone and via:
#   curl -fsSL https://raw.githubusercontent.com/miku39p/dev-review-loop/main/install.sh | bash -s -- --tool all
#
# Options:
#   --tool <name>    antigravity | claude | cursor | codex | opencode | gemini | agents | all (default: all)
#   --scope <scope>  global | project (default: global)
#   --dir <path>     Target project directory when --scope project (default: current directory)
#   --repo <url>     Override git repo URL when run via curl|bash

SKILL_NAME="dev-review-loop"
REPO_URL="${DEV_REVIEW_LOOP_REPO:-https://github.com/miku39p/dev-review-loop.git}"
TOOL="all"
SCOPE="global"
PROJECT_DIR="."

usage() {
  cat <<'EOF'
Usage: install.sh [OPTIONS]

Install the dev-review-loop Agent Skill for one or more AI coding tools.

Options:
  --tool <name>    Target tool: antigravity, claude, cursor, codex, opencode, gemini, agents, all
                   (default: all)
  --scope <scope>  Installation scope: global or project (default: global)
  --dir <path>     Project root directory when --scope project (default: .)
  --repo <url>     Git repository URL used when running standalone via curl|bash
  -h, --help       Show this help message

Examples:
  ./install.sh --tool all --scope global
  ./install.sh --tool claude --scope project --dir /path/to/my-repo
  curl -fsSL https://raw.githubusercontent.com/miku39p/dev-review-loop/main/install.sh | bash -s -- --tool cursor
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tool|-t)
      TOOL="${2:?Missing value for --tool}"
      shift 2
      ;;
    --scope|-s)
      SCOPE="${2:?Missing value for --scope}"
      shift 2
      ;;
    --dir|-d)
      PROJECT_DIR="${2:?Missing value for --dir}"
      shift 2
      ;;
    --repo)
      REPO_URL="${2:?Missing value for --repo}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "[error] Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ "${SCOPE}" != "global" && "${SCOPE}" != "project" ]]; then
  echo "[error] --scope must be 'global' or 'project', got '${SCOPE}'" >&2
  exit 1
fi

TMP_CLONE=""
cleanup() {
  if [[ -n "${TMP_CLONE}" && -d "${TMP_CLONE}" ]]; then
    rm -rf "${TMP_CLONE}"
  fi
}
trap cleanup EXIT

# Locate source skill directory (local clone first, fallback to shallow git clone)
SOURCE_SKILL_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if [[ -f "${SCRIPT_DIR}/skills/${SKILL_NAME}/SKILL.md" ]]; then
    SOURCE_SKILL_DIR="${SCRIPT_DIR}/skills/${SKILL_NAME}"
  fi
fi

if [[ -z "${SOURCE_SKILL_DIR}" ]]; then
  if ! command -v git >/dev/null 2>&1; then
    echo "[error] git is required to download ${SKILL_NAME}." >&2
    exit 1
  fi
  TMP_CLONE="$(mktemp -d)"
  echo "[info] Cloning ${REPO_URL}..."
  git clone --depth=1 --quiet "${REPO_URL}" "${TMP_CLONE}"
  SOURCE_SKILL_DIR="${TMP_CLONE}/skills/${SKILL_NAME}"
fi

if [[ ! -f "${SOURCE_SKILL_DIR}/SKILL.md" ]]; then
  echo "[error] Could not find ${SKILL_NAME}/SKILL.md at ${SOURCE_SKILL_DIR}" >&2
  exit 1
fi

install_to_dir() {
  local dest_parent="$1"
  local label="$2"
  local dest="${dest_parent}/${SKILL_NAME}"
  mkdir -p "${dest_parent}"
  rm -rf "${dest}"
  cp -R "${SOURCE_SKILL_DIR}" "${dest}"
  chmod +x "${dest}/scripts/"*.sh 2>/dev/null || true
  echo "[ok] Installed ${SKILL_NAME} for ${label} -> ${dest}"
}

install_tool() {
  local t="$1"
  if [[ "${SCOPE}" == "global" ]]; then
    case "${t}" in
      antigravity) install_to_dir "${HOME}/.gemini/config/skills" "Antigravity" ;;
      claude)      install_to_dir "${HOME}/.claude/skills" "Claude Code" ;;
      cursor)      install_to_dir "${HOME}/.cursor/skills" "Cursor" ;;
      codex|opencode|agents)
                   install_to_dir "${HOME}/.agents/skills" "Codex / OpenCode (.agents)" ;;
      gemini)      install_to_dir "${HOME}/.gemini/skills" "Gemini CLI" ;;
      *)
        echo "[error] Unsupported tool: ${t}" >&2
        exit 1
        ;;
    esac
  else
    case "${t}" in
      antigravity|codex|opencode|agents)
                   install_to_dir "${PROJECT_DIR}/.agents/skills" "Antigravity / Codex / OpenCode (.agents)" ;;
      claude)      install_to_dir "${PROJECT_DIR}/.claude/skills" "Claude Code" ;;
      cursor)      install_to_dir "${PROJECT_DIR}/.cursor/skills" "Cursor" ;;
      gemini)      install_to_dir "${PROJECT_DIR}/.gemini/skills" "Gemini CLI" ;;
      *)
        echo "[error] Unsupported tool: ${t}" >&2
        exit 1
        ;;
    esac
  fi
}

if [[ "${TOOL}" == "all" ]]; then
  install_tool "agents"
  install_tool "claude"
  install_tool "cursor"
  install_tool "gemini"
  if [[ "${SCOPE}" == "global" ]]; then
    install_tool "antigravity"
  fi
else
  install_tool "${TOOL}"
fi

echo ""
echo "Done! Invoke the skill in your AI coding tool by saying:"
echo "  \"Use dev-review-loop to implement <your task>\""
