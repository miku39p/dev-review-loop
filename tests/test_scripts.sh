#!/usr/bin/env bash
set -euo pipefail

# Automated test suite for install.sh, init-repo.sh, and run-verify.sh.
# Runs entirely in isolated temporary directories with zero side effects.

ROOT_DIR="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
INSTALL_SH="${ROOT_DIR}/install.sh"
INIT_SH="${ROOT_DIR}/skills/dev-review-loop/scripts/init-repo.sh"
VERIFY_SH="${ROOT_DIR}/skills/dev-review-loop/scripts/run-verify.sh"

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf -- "${TMP_ROOT}"' EXIT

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

echo ""
echo "Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed"
[[ "${FAIL_COUNT}" -eq 0 ]]
