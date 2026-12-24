#!/usr/bin/env bash
set -euo pipefail

# One-command installer for the dev-review-loop skill across AI coding tools.
# Works both from a local clone and via:
#   curl -fsSL https://raw.githubusercontent.com/miku39p/dev-review-loop/main/install.sh | bash -s -- --tool all

SKILL_NAME="dev-review-loop"
REPO_URL="${DEV_REVIEW_LOOP_REPO:-https://github.com/miku39p/dev-review-loop.git}"
TOOL="all"
SCOPE="global"
PROJECT_DIR="."
DIR_SET=false

usage() {
  cat <<'EOF'
Usage: install.sh [OPTIONS]

Install the dev-review-loop Agent Skill for one or more AI coding tools.

Options:
  -t, --tool <name>    Target tool: antigravity, claude, cursor, codex, opencode,
                       gemini, agents, all (default: all)
  -s, --scope <scope>  Installation scope: global or project (default: global)
  -d, --dir <path>     Project root directory (requires --scope project; default: .)
      --repo <url>     Git repository URL used when running standalone via curl|bash
                       (also configurable via DEV_REVIEW_LOOP_REPO env var)
  -h, --help           Show this help message

Both '--flag value' and '--flag=value' forms are supported.

Examples:
  ./install.sh --tool all --scope global
  ./install.sh --tool=claude --scope=project --dir=/path/to/my-repo
  curl -fsSL https://raw.githubusercontent.com/miku39p/dev-review-loop/main/install.sh | bash -s -- --tool cursor
EOF
}

die() {
  echo "[error] $*" >&2
  exit 1
}

require_value() {
  local flag="$1"
  local val="${2:-}"
  if [[ -z "${val}" || "${val}" == -* ]]; then
    die "Missing or invalid value for ${flag}: '${val}' (if passing a path starting with '-', prefix with './')"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -t|--tool)
      require_value "$1" "${2:-}"
      TOOL="$2"
      shift 2
      ;;
    --tool=*)
      TOOL="${1#*=}"
      require_value "--tool" "${TOOL}"
      shift
      ;;
    -s|--scope)
      require_value "$1" "${2:-}"
      SCOPE="$2"
      shift 2
      ;;
    --scope=*)
      SCOPE="${1#*=}"
      require_value "--scope" "${SCOPE}"
      shift
      ;;
    -d|--dir)
      require_value "$1" "${2:-}"
      PROJECT_DIR="$2"
      DIR_SET=true
      shift 2
      ;;
    --dir=*)
      PROJECT_DIR="${1#*=}"
      require_value "--dir" "${PROJECT_DIR}"
      DIR_SET=true
      shift
      ;;
    --repo)
      require_value "$1" "${2:-}"
      REPO_URL="$2"
      shift 2
      ;;
    --repo=*)
      REPO_URL="${1#*=}"
      require_value "--repo" "${REPO_URL}"
      shift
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

# Validate all arguments BEFORE any network or filesystem action
if [[ "${SCOPE}" != "global" && "${SCOPE}" != "project" ]]; then
  die "--scope must be 'global' or 'project', got '${SCOPE}'"
fi

case "${TOOL}" in
  antigravity|claude|cursor|codex|opencode|gemini|agents|all) ;;
  *) die "Unsupported tool: '${TOOL}'. Expected one of: antigravity, claude, cursor, codex, opencode, gemini, agents, all" ;;
esac

if [[ "${DIR_SET}" == "true" && "${SCOPE}" != "project" ]]; then
  die "--dir can only be used with --scope project (got --scope ${SCOPE})"
fi

if [[ -z "${REPO_URL}" || "${REPO_URL}" == -* ]]; then
  die "Invalid repository URL: '${REPO_URL}'"
fi

if [[ "${SCOPE}" == "global" ]]; then
  if [[ -z "${HOME:-}" || ! -d "${HOME}" ]]; then
    die "HOME must be set to an existing directory for --scope global"
  fi
else
  if [[ -z "${PROJECT_DIR}" || ! -d "${PROJECT_DIR}" ]]; then
    die "Target project directory does not exist: '${PROJECT_DIR}'"
  fi
fi

# Portable symlink-dereferencing script directory resolver (Linux + macOS)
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

TMP_CLONE=""
ACTIVE_STAGING=""
cleanup() {
  if [[ -n "${ACTIVE_STAGING}" && -d "${ACTIVE_STAGING}" ]]; then
    rm -rf -- "${ACTIVE_STAGING}"
  fi
  if [[ -n "${TMP_CLONE}" && -d "${TMP_CLONE}" ]]; then
    rm -rf -- "${TMP_CLONE}"
  fi
}
trap cleanup EXIT

# Locate source skill directory (local clone first, fallback to shallow git clone)
SOURCE_SKILL_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
  SCRIPT_DIR="$(resolve_script_dir "${BASH_SOURCE[0]}")"
  if [[ -f "${SCRIPT_DIR}/skills/${SKILL_NAME}/SKILL.md" ]]; then
    SOURCE_SKILL_DIR="${SCRIPT_DIR}/skills/${SKILL_NAME}"
  fi
fi

if [[ -z "${SOURCE_SKILL_DIR}" ]]; then
  command -v git >/dev/null 2>&1 || die "git is required to download ${SKILL_NAME}."
  TMP_CLONE="$(mktemp -d)"
  echo "[info] Cloning ${REPO_URL}..."
  GIT_TERMINAL_PROMPT=0 git clone --depth=1 --quiet -- "${REPO_URL}" "${TMP_CLONE}"
  SOURCE_SKILL_DIR="${TMP_CLONE}/skills/${SKILL_NAME}"
fi

[[ -f "${SOURCE_SKILL_DIR}/SKILL.md" ]] || die "Could not find ${SKILL_NAME}/SKILL.md at ${SOURCE_SKILL_DIR}"
SOURCE_REAL="$(cd -P -- "${SOURCE_SKILL_DIR}" && pwd -P)"

install_to_dir() {
  local dest_parent="$1"
  local label="$2"
  local dest="${dest_parent}/${SKILL_NAME}"

  mkdir -p -- "${dest_parent}"
  local dest_parent_real
  dest_parent_real="$(cd -P -- "${dest_parent}" && pwd -P)"
  local dest_real="${dest_parent_real}/${SKILL_NAME}"

  # Guard against self-overwrite or overlapping source/destination trees
  if [[ "${dest_real}" == "${SOURCE_REAL}" || "${SOURCE_REAL}" == "${dest_real}/"* || "${dest_real}" == "${SOURCE_REAL}/"* ]]; then
    die "Refusing to overwrite source skill directory (${SOURCE_REAL} overlaps ${dest_real})"
  fi
  if [[ -e "${dest}" || -L "${dest}" ]]; then
    if [[ -d "${dest}" ]]; then
      local existing_real
      existing_real="$(cd -P -- "${dest}" && pwd -P)"
      if [[ "${existing_real}" == "${SOURCE_REAL}" || "${SOURCE_REAL}" == "${existing_real}/"* ]]; then
        die "Refusing to overwrite source skill directory via existing destination (${dest} -> ${existing_real})"
      fi
    fi
  fi

  # Stage into a sibling temp directory for atomic swap
  ACTIVE_STAGING="$(mktemp -d "${dest_parent_real}/.${SKILL_NAME}.tmp.XXXXXX")"
  cp -R -- "${SOURCE_REAL}" "${ACTIVE_STAGING}/${SKILL_NAME}"

  local script_file
  for script_file in "${ACTIVE_STAGING}/${SKILL_NAME}/scripts/"*.sh; do
    [[ -e "${script_file}" ]] || continue
    chmod -- +x "${script_file}"
  done

  local had_existing=false
  if [[ -e "${dest}" || -L "${dest}" ]]; then
    mv -- "${dest}" "${ACTIVE_STAGING}/backup"
    had_existing=true
  fi

  if ! mv -- "${ACTIVE_STAGING}/${SKILL_NAME}" "${dest}"; then
    if [[ "${had_existing}" == "true" ]]; then
      if ! mv -- "${ACTIVE_STAGING}/backup" "${dest}"; then
        echo "[warn] Failed to restore backup at ${dest}; previous files remain in ${ACTIVE_STAGING}/backup" >&2
        ACTIVE_STAGING=""
      fi
    fi
    die "Failed to move staged skill into ${dest}"
  fi

  rm -rf -- "${ACTIVE_STAGING}"
  ACTIVE_STAGING=""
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
    esac
  else
    case "${t}" in
      antigravity|codex|opencode|agents)
                   install_to_dir "${PROJECT_DIR}/.agents/skills" "Antigravity / Codex / OpenCode (.agents)" ;;
      claude)      install_to_dir "${PROJECT_DIR}/.claude/skills" "Claude Code" ;;
      cursor)      install_to_dir "${PROJECT_DIR}/.cursor/skills" "Cursor" ;;
      gemini)      install_to_dir "${PROJECT_DIR}/.gemini/skills" "Gemini CLI" ;;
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
