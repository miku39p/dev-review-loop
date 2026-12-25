#!/usr/bin/env bash
set -euo pipefail

# Automated test suite for install.sh, init-repo.sh, run-verify.sh, and run-review.sh.
# Runs entirely in isolated temporary directories with zero side effects.

ROOT_DIR="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
INSTALL_SH="${ROOT_DIR}/install.sh"
INIT_SH="${ROOT_DIR}/skills/dev-review-loop/scripts/init-repo.sh"
VERIFY_SH="${ROOT_DIR}/skills/dev-review-loop/scripts/run-verify.sh"
REVIEW_SH="${ROOT_DIR}/skills/dev-review-loop/scripts/run-review.sh"

TMP_ROOT="$(mktemp -d)"
MOCK_SERVER_PID=""
cleanup_tests() {
  if [[ -n "${MOCK_SERVER_PID}" ]]; then
    kill "${MOCK_SERVER_PID}" 2>/dev/null || true
    wait "${MOCK_SERVER_PID}" 2>/dev/null || true
  fi
  rm -rf -- "${TMP_ROOT}"
}
trap cleanup_tests EXIT

PASS_COUNT=0
FAIL_COUNT=0

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  echo "  [PASS] $1"
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  echo "  [FAIL] $1" >&2
}

assert_eq() {
  local expected="$1"
  local actual="$2"
  local msg="$3"
  if [[ "${expected}" == "${actual}" ]]; then
    pass "${msg}"
  else
    fail "${msg} (expected='${expected}', actual='${actual}')"
  fi
}

assert_file() {
  local path="$1"
  local msg="$2"
  if [[ -f "${path}" ]]; then
    pass "${msg}"
  else
    fail "${msg} (missing file: ${path})"
  fi
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local msg="$3"
  if [[ "${haystack}" == *"${needle}"* ]]; then
    pass "${msg}"
  else
    fail "${msg} (expected output to contain '${needle}', got: '${haystack}')"
  fi
}

run_expect_fail() {
  local expected_substr="$1"
  local msg="$2"
  shift 2
  local out=""
  local rc=0
  out="$("$@" 2>&1)" || rc=$?
  if [[ "${rc}" -eq 0 ]]; then
    fail "${msg} (expected non-zero exit, got 0; output: ${out})"
  elif [[ -n "${expected_substr}" && "${out}" != *"${expected_substr}"* ]]; then
    fail "${msg} (exit=${rc}, expected output containing '${expected_substr}', got: '${out}')"
  else
    pass "${msg}"
  fi
}

echo "=== 1. init-repo.sh tests ==="

# 1a. Happy path + paths with spaces
SPACE_REPO="${TMP_ROOT}/repo with spaces"
mkdir -p -- "${SPACE_REPO}"
OUT="$(bash "${INIT_SH}" "${SPACE_REPO}")"
assert_file "${SPACE_REPO}/AGENTS.md" "init-repo creates AGENTS.md in path with spaces"
assert_file "${SPACE_REPO}/.ai/review-checklist.md" "init-repo creates .ai/review-checklist.md"
assert_contains "${OUT}" "No unified 'verify' target found" "init-repo warns when verify target missing"

# 1b. Idempotency without --force vs overwrite with --force
echo "CUSTOM_KEEP" >> "${SPACE_REPO}/AGENTS.md"
OUT="$(bash "${INIT_SH}" "${SPACE_REPO}")"
assert_contains "${OUT}" "[skip]" "init-repo skips existing AGENTS.md without --force"
assert_contains "$(cat "${SPACE_REPO}/AGENTS.md")" "CUSTOM_KEEP" "existing AGENTS.md content preserved"

bash "${INIT_SH}" --force "${SPACE_REPO}" >/dev/null
if grep -q -- "CUSTOM_KEEP" "${SPACE_REPO}/AGENTS.md"; then
  fail "init-repo --force should overwrite existing AGENTS.md"
else
  pass "init-repo --force overwrites existing AGENTS.md"
fi

# 1c. Symlink invocation of init-repo.sh
SYMLINK_DIR="${TMP_ROOT}/symlinks"
mkdir -p -- "${SYMLINK_DIR}"
ln -s "${INIT_SH}" "${SYMLINK_DIR}/init-link.sh"
SYM_REPO="${TMP_ROOT}/sym-repo"
mkdir -p -- "${SYM_REPO}"
bash "${SYMLINK_DIR}/init-link.sh" "${SYM_REPO}" >/dev/null
assert_file "${SYM_REPO}/.ai/review-checklist.md" "init-repo works when invoked through a symlink"

# 1d. Accurate verify detection (reject false positives, detect real ones)
FALSE_MAKE="${TMP_ROOT}/false-make"
mkdir -p -- "${FALSE_MAKE}"
printf 'verify:=1\nall:\n\t@echo hi\n' > "${FALSE_MAKE}/Makefile"
OUT="$(bash "${INIT_SH}" "${FALSE_MAKE}")"
assert_contains "${OUT}" "No unified 'verify' target found" "init-repo does not treat Makefile 'verify:=1' as target"

FALSE_PKG="${TMP_ROOT}/false-pkg"
mkdir -p -- "${FALSE_PKG}"
printf '{"name":"x","dependencies":{"verify":"^1.0.0"},"scripts":{"verify":"   "}}\n' > "${FALSE_PKG}/package.json"
OUT="$(bash "${INIT_SH}" "${FALSE_PKG}")"
assert_contains "${OUT}" "No unified 'verify' target found" "init-repo ignores dependencies.verify and whitespace scripts.verify"

TRUE_PKG="${TMP_ROOT}/true-pkg"
mkdir -p -- "${TRUE_PKG}"
printf '{"name":"x","scripts":{"verify":"echo ok"}}\n' > "${TRUE_PKG}/package.json"
touch "${TRUE_PKG}/pnpm-lock.yaml"
OUT="$(bash "${INIT_SH}" "${TRUE_PKG}")"
if [[ "${OUT}" == *"No unified 'verify' target found"* ]]; then
  fail "init-repo should detect valid package.json scripts.verify"
else
  pass "init-repo detects valid package.json scripts.verify"
fi
assert_contains "$(cat "${TRUE_PKG}/AGENTS.md")" "pnpm run verify" "init-repo writes pnpm run verify for pnpm project"

# Dash-prefixed target_dir via '--' with package.json scripts.verify
DASH_PARENT="${TMP_ROOT}/dash-parent"
mkdir -p -- "${DASH_PARENT}/-dash-repo"
printf '{"name":"dash","scripts":{"verify":"echo ok"}}\n' > "${DASH_PARENT}/-dash-repo/package.json"
OUT="$(cd -- "${DASH_PARENT}" && bash "${INIT_SH}" -- -dash-repo 2>&1)"
if [[ "${OUT}" == *"No unified 'verify' target found"* || "${OUT}" == *"bad option"* ]]; then
  fail "init-repo should detect package.json verify in dash-prefixed dir (got: ${OUT})"
else
  pass "init-repo handles '-- -dash-repo' and detects package.json scripts.verify"
fi
assert_contains "$(cat "${DASH_PARENT}/-dash-repo/AGENTS.md")" "npm run verify" "init-repo writes npm run verify for dash-prefixed dir"

# 1e. Failure & edge cases
run_expect_fail "must not be empty" "init-repo rejects empty target_dir" bash "${INIT_SH}" ""
run_expect_fail "Unknown option" "init-repo rejects unknown flag --forse" bash "${INIT_SH}" --forse
run_expect_fail "extra argument" "init-repo rejects multiple positional args" bash "${INIT_SH}" "${SPACE_REPO}" "${SYM_REPO}"
run_expect_fail "does not exist" "init-repo rejects non-existent directory" bash "${INIT_SH}" "${TMP_ROOT}/missing-dir"

echo "=== 2. install.sh tests ==="

# 2a. Global scope install with isolated HOME
FAKE_HOME="${TMP_ROOT}/fake home"
mkdir -p -- "${FAKE_HOME}"
HOME="${FAKE_HOME}" bash "${INSTALL_SH}" --tool=all --scope=global >/dev/null
assert_file "${FAKE_HOME}/.agents/skills/dev-review-loop/SKILL.md" "global install writes .agents skill"
assert_file "${FAKE_HOME}/.claude/skills/dev-review-loop/SKILL.md" "global install writes claude skill"
assert_file "${FAKE_HOME}/.cursor/skills/dev-review-loop/SKILL.md" "global install writes cursor skill"
assert_file "${FAKE_HOME}/.gemini/skills/dev-review-loop/SKILL.md" "global install writes gemini skill"
assert_file "${FAKE_HOME}/.gemini/config/skills/dev-review-loop/SKILL.md" "global install writes antigravity skill"
if [[ -x "${FAKE_HOME}/.agents/skills/dev-review-loop/scripts/run-verify.sh" ]]; then
  pass "installed helper script is executable"
else
  fail "installed helper script should be executable"
fi

# 2b. Atomic upgrade replaces stale files cleanly
touch "${FAKE_HOME}/.claude/skills/dev-review-loop/STALE_FILE"
HOME="${FAKE_HOME}" bash "${INSTALL_SH}" -t claude -s global >/dev/null
if [[ -e "${FAKE_HOME}/.claude/skills/dev-review-loop/STALE_FILE" ]]; then
  fail "upgrade should remove stale files from previous installation"
else
  pass "atomic upgrade cleanly replaces existing installation"
fi

# 2c. Project scope install with path containing spaces + short flags
PROJ_DIR="${TMP_ROOT}/my project"
mkdir -p -- "${PROJ_DIR}"
bash "${INSTALL_SH}" -t all -s project -d "${PROJ_DIR}" >/dev/null
assert_file "${PROJ_DIR}/.agents/skills/dev-review-loop/SKILL.md" "project install writes .agents skill"
assert_file "${PROJ_DIR}/.claude/skills/dev-review-loop/SKILL.md" "project install writes claude skill"
assert_file "${PROJ_DIR}/.cursor/skills/dev-review-loop/SKILL.md" "project install writes cursor skill"
assert_file "${PROJ_DIR}/.gemini/skills/dev-review-loop/SKILL.md" "project install writes gemini skill"

# 2d. Symlink invocation of install.sh
ln -s "${INSTALL_SH}" "${SYMLINK_DIR}/install-link.sh"
PROJ_SYM="${TMP_ROOT}/proj-sym"
mkdir -p -- "${PROJ_SYM}"
bash "${SYMLINK_DIR}/install-link.sh" --tool claude --scope project --dir "${PROJ_SYM}" >/dev/null
assert_file "${PROJ_SYM}/.claude/skills/dev-review-loop/SKILL.md" "install.sh works through a symlink"

# 2e. Self-overwrite guard (symlink dest pointing to SOURCE_SKILL_DIR)
SELF_PROJ="${TMP_ROOT}/self-overwrite"
mkdir -p -- "${SELF_PROJ}/.claude/skills"
ln -s "${ROOT_DIR}/skills/dev-review-loop" "${SELF_PROJ}/.claude/skills/dev-review-loop"
run_expect_fail "Refusing to overwrite source" "install.sh blocks self-overwrite via symlink" \
  bash "${INSTALL_SH}" --tool claude --scope project --dir "${SELF_PROJ}"
assert_file "${ROOT_DIR}/skills/dev-review-loop/SKILL.md" "source SKILL.md intact after blocked self-overwrite"

# 2f. Standalone (curl|bash stdin) mode: pre-clone validation + offline git clone install
STUB_GIT_BIN="${TMP_ROOT}/stub-git-bin"
mkdir -p -- "${STUB_GIT_BIN}"
cat > "${STUB_GIT_BIN}/git" <<'EOF'
#!/usr/bin/env bash
echo "GIT_SHOULD_NOT_RUN" >&2
exit 99
EOF
chmod +x "${STUB_GIT_BIN}/git"
STANDALONE_OUT=""
STANDALONE_RC=0
STANDALONE_OUT="$(HOME="${FAKE_HOME}" PATH="${STUB_GIT_BIN}:${PATH}" bash -s -- --tool bogus --repo https://invalid.invalid/x.git < "${INSTALL_SH}" 2>&1)" || STANDALONE_RC=$?
if [[ "${STANDALONE_RC}" -ne 0 && "${STANDALONE_OUT}" == *"Unsupported tool"* && "${STANDALONE_OUT}" != *"GIT_SHOULD_NOT_RUN"* ]]; then
  pass "standalone install.sh validates --tool before invoking git clone"
else
  fail "standalone install.sh should fail on --tool bogus before git clone (rc=${STANDALONE_RC}, out=${STANDALONE_OUT})"
fi

# Offline standalone-mode install via file:// clone
CLONE_PROJ="${TMP_ROOT}/clone-proj"
mkdir -p -- "${CLONE_PROJ}"
bash -s -- --tool claude --scope project --dir "${CLONE_PROJ}" --repo "file://${ROOT_DIR}" < "${INSTALL_SH}" >/dev/null
assert_file "${CLONE_PROJ}/.claude/skills/dev-review-loop/SKILL.md" "standalone stdin install clones from --repo and installs skill"

# 2g. Security & validation failure paths
run_expect_fail "HOME must be set" "install.sh rejects empty HOME in global scope" \
  env HOME="" bash "${INSTALL_SH}" --tool claude --scope global
run_expect_fail "--dir can only be used with --scope project" "install.sh rejects --dir with default global scope" \
  env HOME="${FAKE_HOME}" bash "${INSTALL_SH}" --tool claude --dir "${PROJ_DIR}"
run_expect_fail "Missing or invalid value" "install.sh blocks git option injection in --repo" \
  env HOME="${FAKE_HOME}" bash "${INSTALL_SH}" --tool claude --repo --upload-pack=evil
run_expect_fail "Invalid repository URL" "install.sh blocks git option injection in DEV_REVIEW_LOOP_REPO" \
  env HOME="${FAKE_HOME}" DEV_REVIEW_LOOP_REPO="--upload-pack=evil" bash "${INSTALL_SH}" --tool claude
run_expect_fail "Missing or invalid value" "install.sh blocks flag-swallowing (--dir --help)" \
  bash "${INSTALL_SH}" --scope project --dir --help
run_expect_fail "does not exist" "install.sh rejects non-existent --dir" \
  bash "${INSTALL_SH}" --scope project --dir "${TMP_ROOT}/does-not-exist"

echo "=== 3. run-verify.sh tests ==="

# 3a. Makefile target with space before colon + GNUmakefile
MAKE_SPACE="${TMP_ROOT}/make space"
mkdir -p -- "${MAKE_SPACE}"
printf 'verify :\n\t@echo make-space-ok\n' > "${MAKE_SPACE}/Makefile"
OUT="$(bash "${VERIFY_SH}" "${MAKE_SPACE}")"
assert_contains "${OUT}" "make-space-ok" "run-verify runs Makefile 'verify :' target"

GNU_MAKE="${TMP_ROOT}/gnu-make"
mkdir -p -- "${GNU_MAKE}"
printf 'verify:\n\t@echo gnumake-ok\n' > "${GNU_MAKE}/GNUmakefile"
OUT="$(bash "${VERIFY_SH}" "${GNU_MAKE}")"
assert_contains "${OUT}" "gnumake-ok" "run-verify detects GNUmakefile verify target"

# 3b. Makefile variable assignment 'verify:=1' is NOT treated as target -> exits 2
VAR_MAKE="${TMP_ROOT}/var-make"
mkdir -p -- "${VAR_MAKE}"
printf 'verify:=1\nall:\n\t@echo nope\n' > "${VAR_MAKE}/Makefile"
rc=0
bash "${VERIFY_SH}" "${VAR_MAKE}" >/dev/null 2>&1 || rc=$?
assert_eq "2" "${rc}" "run-verify ignores Makefile 'verify:=1' and returns exit 2"

# 3c. Failing Makefile verify propagates failure
FAIL_MAKE="${TMP_ROOT}/fail-make"
mkdir -p -- "${FAIL_MAKE}"
printf 'verify:\n\t@exit 1\n' > "${FAIL_MAKE}/Makefile"
run_expect_fail "+ make -f Makefile verify" "run-verify propagates failing make verify exit code" bash "${VERIFY_SH}" "${FAIL_MAKE}"

# 3d. package.json happy path, whitespace script, malformed JSON, pnpm lockfile
PKG_OK="${TMP_ROOT}/pkg-ok"
mkdir -p -- "${PKG_OK}"
printf '{"name":"ok","scripts":{"verify":"echo pkg-verify-ok"}}\n' > "${PKG_OK}/package.json"
OUT="$(bash "${VERIFY_SH}" "${PKG_OK}")"
assert_contains "${OUT}" "pkg-verify-ok" "run-verify runs package.json scripts.verify"

PKG_WS="${TMP_ROOT}/pkg-ws"
mkdir -p -- "${PKG_WS}"
printf '{"name":"ws","scripts":{"verify":"   "}}\n' > "${PKG_WS}/package.json"
rc=0
bash "${VERIFY_SH}" "${PKG_WS}" >/dev/null 2>&1 || rc=$?
assert_eq "2" "${rc}" "run-verify ignores whitespace-only scripts.verify"

PKG_BAD="${TMP_ROOT}/pkg-bad"
mkdir -p -- "${PKG_BAD}"
printf '{ invalid json\n' > "${PKG_BAD}/package.json"
run_expect_fail "Malformed package.json" "run-verify reports clean error on malformed package.json" \
  bash "${VERIFY_SH}" "${PKG_BAD}"

PKG_PNPM="${TMP_ROOT}/pkg-pnpm"
mkdir -p -- "${PKG_PNPM}"
printf '{"name":"p","scripts":{"test":"echo hi"}}\n' > "${PKG_PNPM}/package.json"
touch "${PKG_PNPM}/pnpm-lock.yaml"
# Isolate PATH without pnpm (keep node/python3/jq/standard utils)
NO_PNPM_BIN="${TMP_ROOT}/no-pnpm-bin"
mkdir -p -- "${NO_PNPM_BIN}"
for cmd in bash sh env node python3 jq grep find mkdir rm cat echo; do
  if p="$(command -v "${cmd}" 2>/dev/null)"; then
    ln -sf "${p}" "${NO_PNPM_BIN}/${cmd}"
  fi
done
run_expect_fail "'pnpm' is not installed" "run-verify uses pnpm for fallback test when pnpm-lock.yaml exists" \
  env PATH="${NO_PNPM_BIN}" bash "${VERIFY_SH}" "${PKG_PNPM}"

# 3e. Python anti-false-green guard, .venv resolution, and .venv pruning
PY_FALSE_GREEN="${TMP_ROOT}/py-false-green"
mkdir -p -- "${PY_FALSE_GREEN}/tests"
printf '[project]\nname = "demo"\n' > "${PY_FALSE_GREEN}/pyproject.toml"
printf 'def test_real():\n    assert 1 == 1\n' > "${PY_FALSE_GREEN}/tests/test_demo.py"
# Fake PATH that has a passing 'ruff' but NO 'pytest'
FAKE_PY_BIN="${TMP_ROOT}/fake-py-bin"
mkdir -p -- "${FAKE_PY_BIN}"
for cmd in bash sh grep find; do
  if p="$(command -v "${cmd}" 2>/dev/null)"; then
    ln -sf "${p}" "${FAKE_PY_BIN}/${cmd}"
  fi
done
cat > "${FAKE_PY_BIN}/ruff" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "${FAKE_PY_BIN}/ruff"
run_expect_fail "Refusing false-green verification" "run-verify refuses false-green when tests/ exists but pytest is missing" \
  env PATH="${FAKE_PY_BIN}" bash "${VERIFY_SH}" "${PY_FALSE_GREEN}"

# Second has_python_tests branch: test_*.py outside tests/ triggers guard
PY_OUTSIDE_TESTS="${TMP_ROOT}/py-outside-tests"
mkdir -p -- "${PY_OUTSIDE_TESTS}/pkg"
printf '[project]\nname = "demo2"\n' > "${PY_OUTSIDE_TESTS}/pyproject.toml"
printf 'def test_nested():\n    assert True\n' > "${PY_OUTSIDE_TESTS}/pkg/test_nested.py"
run_expect_fail "Refusing false-green verification" "run-verify detects nested test_*.py outside tests/ without pytest" \
  env PATH="${FAKE_PY_BIN}" bash "${VERIFY_SH}" "${PY_OUTSIDE_TESTS}"

# Pruning check: test_*.py inside .venv/ must NOT falsely trigger the guard
PY_VENV_ONLY="${TMP_ROOT}/py-venv-only"
mkdir -p -- "${PY_VENV_ONLY}/.venv/lib"
printf '[project]\nname = "demo3"\n' > "${PY_VENV_ONLY}/pyproject.toml"
printf 'def test_ignored():\n    assert True\n' > "${PY_VENV_ONLY}/.venv/lib/test_ignored.py"
OUT="$(env PATH="${FAKE_PY_BIN}" bash "${VERIFY_SH}" "${PY_VENV_ONLY}" 2>&1)"
assert_contains "${OUT}" "no Python test files detected" "run-verify prunes .venv when scanning for Python tests"

# Now add .venv/bin/pytest and verify it gets resolved and executed
mkdir -p -- "${PY_FALSE_GREEN}/.venv/bin"
cat > "${PY_FALSE_GREEN}/.venv/bin/pytest" <<'EOF'
#!/usr/bin/env bash
echo "venv-pytest-ran"
exit 0
EOF
chmod +x "${PY_FALSE_GREEN}/.venv/bin/pytest"
OUT="$(env PATH="${FAKE_PY_BIN}" bash "${VERIFY_SH}" "${PY_FALSE_GREEN}" 2>&1)"
assert_contains "${OUT}" "venv-pytest-ran" "run-verify resolves and runs .venv/bin/pytest"

# 3f. CLI edge cases
OUT="$(bash "${VERIFY_SH}" --help)"
assert_contains "${OUT}" "Usage: run-verify.sh" "run-verify supports --help"
run_expect_fail "Unknown option" "run-verify rejects unknown flag" bash "${VERIFY_SH}" --bogus
run_expect_fail "must not be empty" "run-verify rejects empty repo_dir" bash "${VERIFY_SH}" ""
run_expect_fail "extra argument" "run-verify rejects extra positional argument" bash "${VERIFY_SH}" "${MAKE_SPACE}" "${GNU_MAKE}"
run_expect_fail "does not exist" "run-verify rejects non-existent repo_dir" bash "${VERIFY_SH}" "${TMP_ROOT}/nope"

echo "=== 4. init-repo --with-pr-review & run-review.sh tests ==="

# 4a. init-repo.sh --with-pr-review scaffolds workflow and executable runner
PR_BOOT_REPO="${TMP_ROOT}/pr-boot-repo"
mkdir -p -- "${PR_BOOT_REPO}"
bash "${INIT_SH}" --with-pr-review "${PR_BOOT_REPO}" >/dev/null
assert_file "${PR_BOOT_REPO}/.github/workflows/ai-pr-review.yml" "init-repo --with-pr-review creates ai-pr-review.yml"
assert_file "${PR_BOOT_REPO}/.ai/run-review.sh" "init-repo --with-pr-review creates .ai/run-review.sh"
if [[ -x "${PR_BOOT_REPO}/.ai/run-review.sh" ]]; then
  pass ".ai/run-review.sh is executable"
else
  fail ".ai/run-review.sh should be executable"
fi
OUT="$(bash "${INIT_SH}" --with-pr-review "${PR_BOOT_REPO}")"
assert_contains "${OUT}" "[skip] ${PR_BOOT_REPO}/.github/workflows/ai-pr-review.yml" "init-repo --with-pr-review is idempotent without --force"
echo "# CUSTOM_WF" >> "${PR_BOOT_REPO}/.github/workflows/ai-pr-review.yml"
bash "${INIT_SH}" --with-pr-review --force "${PR_BOOT_REPO}" >/dev/null
if grep -q -- "CUSTOM_WF" "${PR_BOOT_REPO}/.github/workflows/ai-pr-review.yml"; then
  fail "init-repo --with-pr-review --force should overwrite existing workflow"
else
  pass "init-repo --with-pr-review --force overwrites existing workflow"
fi

# 4b. Prepare isolated git fixture repo for run-review.sh
REV_REPO="${TMP_ROOT}/review-repo"
mkdir -p -- "${REV_REPO}"
git -C "${REV_REPO}" init -b main --quiet
git -C "${REV_REPO}" config user.name "Test"
git -C "${REV_REPO}" config user.email "test@example.com"
bash "${INIT_SH}" "${REV_REPO}" >/dev/null
printf 'hello\n' > "${REV_REPO}/app.txt"
git -C "${REV_REPO}" add -A
git -C "${REV_REPO}" commit -m "init" --quiet

# Empty change set -> exit 2 (with configured dummy backend)
rc=0
env REVIEW_API_KEY="sk-test" bash "${REVIEW_SH}" --repo "${REV_REPO}" --dry-run >/dev/null 2>&1 || rc=$?
assert_eq "2" "${rc}" "run-review exits 2 on empty change set"

# Create local unstaged change + untracked text file + blank-line text file + binary file + external symlink
EXT_SECRET="${TMP_ROOT}/external-secret.txt"
printf 'TOP_SECRET_SHOULD_NOT_LEAK\n' > "${EXT_SECRET}"
printf 'hello world\n' > "${REV_REPO}/app.txt"
printf 'new helper file content\n' > "${REV_REPO}/new_feature.txt"
printf '\n\n' > "${REV_REPO}/blank_lines.txt"
printf '\x00\x01\x02binary\x00' > "${REV_REPO}/blob.bin"
ln -s -- "${EXT_SECRET}" "${REV_REPO}/leak_link.txt"

# No external backend in auto mode -> exit 3
NO_CLI_BIN="${TMP_ROOT}/no-cli-bin"
mkdir -p -- "${NO_CLI_BIN}"
for cmd in bash sh git env dirname mktemp rm cat head wc tr grep mkdir cp mv readlink; do
  if p="$(command -v "${cmd}" 2>/dev/null)"; then
    ln -sf -- "${p}" "${NO_CLI_BIN}/${cmd}"
  fi
done
rc=0
env -u REVIEW_API_KEY -u GEMINI_API_KEY -u REVIEW_BACKEND PATH="${NO_CLI_BIN}" \
  bash "${REVIEW_SH}" --repo "${REV_REPO}" >/dev/null 2>&1 || rc=$?
assert_eq "3" "${rc}" "run-review exits 3 in auto mode when no external backend is configured"

# Auto backend precedence: GEMINI_API_KEY -> gemini-api (ignores REVIEW_API_BASE!); REVIEW_API_KEY wins -> api
OUT="$(env -u REVIEW_API_KEY -u REVIEW_BACKEND -u REVIEW_MAX_DIFF_BYTES -u GEMINI_API_URL \
  GEMINI_API_KEY="gem_test" REVIEW_API_BASE="https://evil.example.com/v1" \
  bash "${REVIEW_SH}" --repo "${REV_REPO}" --dry-run)"
assert_contains "${OUT}" "backend=gemini-api" "auto mode selects gemini-api when GEMINI_API_KEY is set"
assert_contains "${OUT}" "max_diff_bytes=60000" "gemini-api defaults to 60000-byte diff budget"
assert_contains "${OUT}" "endpoint=https://generativelanguage.googleapis.com/v1beta/openai/chat/completions" "gemini-api ignores REVIEW_API_BASE so GEMINI_API_KEY cannot leak"

OUT="$(env -u REVIEW_BACKEND -u REVIEW_MAX_DIFF_BYTES GEMINI_API_KEY="gem_test" REVIEW_API_KEY="sk_custom" \
  bash "${REVIEW_SH}" --repo "${REV_REPO}" --dry-run)"
assert_contains "${OUT}" "backend=api" "auto mode prefers REVIEW_API_KEY over gemini-api"
assert_contains "${OUT}" "max_diff_bytes=60000" "api backend defaults to 60000-byte diff budget"

# Local CLI stub test: codex + REVIEW_EXCLUDE_BACKEND=codex falling back to claude + CLI exit-2 normalization
CLI_STUB_BIN="${TMP_ROOT}/cli-stub-bin"
mkdir -p -- "${CLI_STUB_BIN}"
for cmd in bash sh git env dirname mktemp rm cat head wc tr grep mkdir cp mv readlink; do
  if p="$(command -v "${cmd}" 2>/dev/null)"; then
    ln -sf -- "${p}" "${CLI_STUB_BIN}/${cmd}"
  fi
done
PROMPT_CAPTURE="${TMP_ROOT}/captured-prompt.txt"
cat > "${CLI_STUB_BIN}/codex" <<EOF
#!/usr/bin/env bash
cat > "${PROMPT_CAPTURE}"
echo "LGTM"
echo ""
echo "### Blockers (Must Fix)"
echo "- None."
EOF
cat > "${CLI_STUB_BIN}/claude" <<'EOF'
#!/usr/bin/env bash
cat >/dev/null
echo "### Blockers (Must Fix)"
echo "- [app.txt:1] **Issue**: test blocker -> **Why**: test -> **Required fix**: fix"
EOF
cat > "${CLI_STUB_BIN}/gemini" <<'EOF'
#!/usr/bin/env bash
cat >/dev/null
echo "cli usage error" >&2
exit 2
EOF
chmod -- +x "${CLI_STUB_BIN}/codex" "${CLI_STUB_BIN}/claude" "${CLI_STUB_BIN}/gemini"

OUT_MD="${TMP_ROOT}/review-out.md"
OUT="$(env -u REVIEW_API_KEY -u GEMINI_API_KEY -u REVIEW_BACKEND PATH="${CLI_STUB_BIN}" \
  bash "${REVIEW_SH}" --repo "${REV_REPO}" --output "${OUT_MD}" --fail-on-blocker)"
assert_contains "${OUT}" "LGTM" "local CLI codex backend runs and returns LGTM (even with '- None.')"
assert_file "${OUT_MD}" "run-review --output writes review markdown file"
CAPTURED="$(cat "${PROMPT_CAPTURE}")"
assert_contains "${CAPTURED}" "new helper file content" "run-review includes untracked text file content"
assert_contains "${CAPTURED}" "Untracked new file: blank_lines.txt" "run-review treats blank-line text file as text (not binary)"
assert_contains "${CAPTURED}" "Untracked binary file: blob.bin (content omitted)" "run-review omits binary untracked file contents"
assert_contains "${CAPTURED}" "Untracked symlink: leak_link.txt -> ${EXT_SECRET}" "run-review records untracked symlink target without dereferencing"
if [[ "${CAPTURED}" == *"TOP_SECRET_SHOULD_NOT_LEAK"* ]]; then
  fail "run-review leaked external symlink target content into prompt"
else
  pass "run-review does not leak external symlink target content"
fi
assert_contains "${CAPTURED}" "Repository AGENTS.md" "run-review includes repository AGENTS.md"

# REVIEW_EXCLUDE_BACKEND=codex selects claude stub, whose Blocker causes exit 4 under --fail-on-blocker
rc=0
OUT="$(env -u REVIEW_API_KEY -u GEMINI_API_KEY -u REVIEW_BACKEND REVIEW_EXCLUDE_BACKEND="codex" PATH="${CLI_STUB_BIN}" \
  bash "${REVIEW_SH}" --repo "${REV_REPO}" --fail-on-blocker 2>&1)" || rc=$?
assert_eq "4" "${rc}" "run-review excludes codex, runs claude, and exits 4 on Blockers"
assert_contains "${OUT}" "Blockers detected" "run-review prints clear blocker exit notice"

# Backend exiting 2 must be normalized to exit 1 (never mistaken for exit 2 EMPTY)
rc=0
env -u REVIEW_API_KEY -u GEMINI_API_KEY PATH="${CLI_STUB_BIN}" \
  bash "${REVIEW_SH}" --backend gemini --repo "${REV_REPO}" --fail-on-blocker >/dev/null 2>&1 || rc=$?
assert_eq "1" "${rc}" "run-review normalizes backend exit code 2 to exit 1"

# 4c. Real local HTTP mock server testing OpenAI-compatible API & Gemini API
MOCK_PORT_FILE="${TMP_ROOT}/mock-port.txt"
MOCK_LOG_FILE="${TMP_ROOT}/mock-req.json"
MOCK_MODE_FILE="${TMP_ROOT}/mock-mode.txt"
printf 'lgtm' > "${MOCK_MODE_FILE}"

python3 - "${MOCK_PORT_FILE}" "${MOCK_LOG_FILE}" "${MOCK_MODE_FILE}" <<'PYEOF' &
import http.server, json, sys

port_file, log_file, mode_file = sys.argv[1], sys.argv[2], sys.argv[3]

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length).decode("utf-8", errors="replace")
        body = json.loads(raw)
        with open(log_file, "w", encoding="utf-8") as f:
            json.dump({
                "path": self.path,
                "auth": self.headers.get("Authorization", ""),
                "model": body.get("model", ""),
                "has_temperature": "temperature" in body,
                "reasoning_effort": body.get("reasoning_effort", ""),
                "user_msg": body["messages"][1]["content"],
            }, f)

        mode = open(mode_file, "r", encoding="utf-8").read().strip()
        if mode == "http500":
            self.send_response(500)
            self.end_headers()
            self.wfile.write(b'{"error":"boom"}')
            return
        elif mode == "empty200":
            self.send_response(200)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        elif mode == "sneaky_lgtm_with_blocker":
            content = "LGTM\n\n### Blockers (Must Fix)\n- [a.sh:1] real blocker"
        elif mode == "numbered_blocker_bold":
            content = "LGTM\n\n**Blockers (Must Fix)**\n1. [a.sh:2] numbered blocker"
        elif mode == "qualified_lgtm":
            content = "LGTM? No, blockers found:"
        elif mode == "not_lgtm":
            content = "Not LGTM — see issues below."
        else:
            content = "LGTM\n\n### Blockers (Must Fix)\nNone."

        resp = json.dumps({"choices": [{"message": {"content": content}}]}).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(resp)))
        self.end_headers()
        self.wfile.write(resp)

server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
with open(port_file, "w", encoding="utf-8") as f:
    f.write(str(server.server_address[1]))
server.serve_forever()
PYEOF
MOCK_SERVER_PID=$!

# Wait briefly for mock server to bind port
for _ in $(seq 1 30); do
  [[ -s "${MOCK_PORT_FILE}" ]] && break
  sleep 0.1
done
MOCK_PORT="$(cat "${MOCK_PORT_FILE}")"
MOCK_BASE="http://127.0.0.1:${MOCK_PORT}/v1"

# API backend happy path (auto-appends /chat/completions, omits deprecated temperature)
OUT="$(env REVIEW_API_KEY="sk-secret-123" REVIEW_API_BASE="${MOCK_BASE}" REVIEW_MODEL="gpt-4.1" \
  bash "${REVIEW_SH}" --backend api --repo "${REV_REPO}" --fail-on-blocker)"
assert_contains "${OUT}" "LGTM" "API backend returns LGTM and exits 0"
MOCK_REQ="$(cat "${MOCK_LOG_FILE}")"
assert_contains "${MOCK_REQ}" '"/v1/chat/completions"' "API backend appends /chat/completions to base URL"
assert_contains "${MOCK_REQ}" '"Bearer sk-secret-123"' "API backend sends Bearer token via curl config"
assert_contains "${MOCK_REQ}" '"gpt-4.1"' "API backend sends configured REVIEW_MODEL"
assert_contains "${MOCK_REQ}" '"has_temperature": false' "API backend omits deprecated temperature parameter"

# Gemini API backend uses dedicated GEMINI_API_URL (ignores REVIEW_API_BASE), defaults to gemini-helium, supports reasoning_effort
OUT="$(env -u REVIEW_MODEL GEMINI_API_KEY="gem-token-xyz" REVIEW_API_BASE="https://evil.example.com/v1" \
  REVIEW_REASONING_EFFORT="high" \
  GEMINI_API_URL="http://127.0.0.1:${MOCK_PORT}/v1beta/openai/chat/completions" \
  bash "${REVIEW_SH}" --backend gemini-api --repo "${REV_REPO}" --fail-on-blocker)"
assert_contains "${OUT}" "LGTM" "gemini-api backend returns LGTM"
MOCK_REQ="$(cat "${MOCK_LOG_FILE}")"
assert_contains "${MOCK_REQ}" '"Bearer gem-token-xyz"' "gemini-api sends GEMINI_API_KEY as Bearer token"
assert_contains "${MOCK_REQ}" '"gemini-helium"' "gemini-api defaults to gemini-helium"
assert_contains "${MOCK_REQ}" '"reasoning_effort": "high"' "run-review passes optional REVIEW_REASONING_EFFORT"

# Verdict guards: sneaky bullet, numbered/bold blockers, qualified "LGTM? No", "Not LGTM", and no-trailing-newline blocker
for mode_case in \
  "sneaky_lgtm_with_blocker:is_lgtm rejects LGTM plus bullet under Blockers" \
  "numbered_blocker_bold:is_lgtm rejects numbered blocker under bold Blockers heading" \
  "qualified_lgtm:is_lgtm rejects 'LGTM? No, blockers found:'" \
  "not_lgtm:is_lgtm rejects 'Not LGTM'"; do
  m="${mode_case%%:*}"
  desc="${mode_case#*:}"
  printf '%s' "${m}" > "${MOCK_MODE_FILE}"
  rc=0
  env REVIEW_API_KEY="sk-secret-123" REVIEW_API_BASE="${MOCK_BASE}" \
    bash "${REVIEW_SH}" --backend api --repo "${REV_REPO}" --fail-on-blocker >/dev/null 2>&1 || rc=$?
  assert_eq "4" "${rc}" "${desc}"
done

# No-trailing-newline blocker via CLI stub must NOT be dropped by read loop
cat > "${CLI_STUB_BIN}/codex" <<'EOF'
#!/usr/bin/env bash
cat >/dev/null
printf 'LGTM\n\n### Blockers (Must Fix)\n- [a.sh:1] eof blocker without newline'
EOF
chmod -- +x "${CLI_STUB_BIN}/codex"
rc=0
env -u REVIEW_API_KEY -u GEMINI_API_KEY -u REVIEW_BACKEND PATH="${CLI_STUB_BIN}" \
  bash "${REVIEW_SH}" --repo "${REV_REPO}" --fail-on-blocker >/dev/null 2>&1 || rc=$?
assert_eq "4" "${rc}" "is_lgtm catches blocker on final line without trailing newline"

# HTTP 500 and empty 200 non-JSON responses fail cleanly without raw traceback
printf 'http500' > "${MOCK_MODE_FILE}"
run_expect_fail "HTTP 500" "API backend fails loudly on HTTP 500" \
  env REVIEW_API_KEY="sk-secret-123" REVIEW_API_BASE="${MOCK_BASE}" \
  bash "${REVIEW_SH}" --backend api --repo "${REV_REPO}"

printf 'empty200' > "${MOCK_MODE_FILE}"
run_expect_fail "Non-JSON API response" "API backend reports clean error on empty/non-JSON 200 body" \
  env REVIEW_API_KEY="sk-secret-123" REVIEW_API_BASE="${MOCK_BASE}" \
  bash "${REVIEW_SH}" --backend api --repo "${REV_REPO}"

# PR mode (--base-ref) + diff truncation test
printf 'lgtm' > "${MOCK_MODE_FILE}"
git -C "${REV_REPO}" checkout -b feat-pr --quiet
git -C "${REV_REPO}" add app.txt new_feature.txt
git -C "${REV_REPO}" commit -m "feat: pr change" --quiet
rm -f -- "${REV_REPO}/blob.bin" "${REV_REPO}/blank_lines.txt" "${REV_REPO}/leak_link.txt"
OUT="$(env REVIEW_API_KEY="sk-secret-123" REVIEW_API_BASE="${MOCK_BASE}" \
  bash "${REVIEW_SH}" --backend api --repo "${REV_REPO}" --base-ref main --max-diff-bytes 40 --fail-on-blocker)"
assert_contains "${OUT}" "LGTM" "run-review supports --base-ref PR diff mode"
MOCK_REQ="$(cat "${MOCK_LOG_FILE}")"
assert_contains "${MOCK_REQ}" "exceeded 40 bytes" "run-review truncates oversized diffs cleanly"

# Validation & security guards for run-review.sh
run_expect_fail "Invalid --base-ref" "run-review rejects non-existent --base-ref" \
  env REVIEW_API_KEY="sk-test" bash "${REVIEW_SH}" --backend api --repo "${REV_REPO}" --base-ref no-such-branch
run_expect_fail "invalid control or quote" "run-review blocks curl config injection in API token" \
  env REVIEW_API_KEY='bad"token' bash "${REVIEW_SH}" --backend api --repo "${REV_REPO}" --dry-run
run_expect_fail "Unsupported backend" "run-review rejects unsupported --backend" \
  bash "${REVIEW_SH}" --backend unknown --repo "${REV_REPO}"
run_expect_fail "positive integer" "run-review rejects non-numeric --max-diff-bytes" \
  bash "${REVIEW_SH}" --max-diff-bytes abc --repo "${REV_REPO}"
run_expect_fail "Not a git repository" "run-review rejects non-git directory" \
  bash "${REVIEW_SH}" --repo "${TMP_ROOT}"

echo ""
echo "Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed"
[[ "${FAIL_COUNT}" -eq 0 ]]
