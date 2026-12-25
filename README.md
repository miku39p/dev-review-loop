# dev-review-loop

A cross-agent **Agent Skill** that enforces a disciplined **dual-review engineering loop** (local independent review + automated GitHub Actions PR second-pass review) so different AI coding tools (Antigravity, Claude Code, Cursor, Codex, OpenCode, Gemini CLI) produce consistent, maintainable code and never turn a repository into spaghetti.

一个跨 AI 工具通用的自动化开发与双重审查 Skill（**本地独立 Review + 提交 PR 后 GitHub Actions 跨模型二审阻断门禁**），确保不同 AI 或不同会话接手同一个代码库时，始终遵循统一规范、写出真实有效的测试，防止项目沦为屎山。

---

## Workflow Overview / 工作流核心

```text
1. Plan (对齐方案)
   └─ Read AGENTS.md + Golden Examples -> short plan before editing
2. Implement + Inner Verify Loop (实现 + 内循环自动门禁)
   └─ Minimal scoped diff + real tests -> loop until `make verify` / `run-verify.sh` is green
3. Local Outer Adversarial Review (本地一审：代码 + 测试)
   └─ `run-review.sh` (external CLI / API) or fresh read-only subagent reviews full change set
   └─ Audits production code AND test quality (anti-fake-test / mutation check)
4. Targeted Fix + Circuit Breaker (定点修 Blocker + 最多 2 轮熔断)
   └─ Fix Blockers only (ignore Nits), re-verify until local LGTM
5. PR GitHub Actions Second-Pass Review (提交 PR 后 Actions 跨模型二审)
   └─ `.github/workflows/ai-pr-review.yml` automatically reviews `origin/<base>...HEAD`
   └─ Supports `GEMINI_API_KEY` (Google AI Pro $10/mo credits or free tier) or `REVIEW_API_KEY` (OpenRouter / OpenAI / etc.)
   └─ Posts/updates a single PR comment & fails the check on Blockers until fixed and pushed
```

---

## One-Command Installation / 一键安装

### Option 1: Universal `skills` CLI (Recommended)
Compatible with Claude Code, Cursor, Codex, OpenCode, Gemini CLI, Antigravity, and other Agent Skills hosts:

```bash
npx skills add miku39p/dev-review-loop
```

### Option 2: Zero-Dependency Shell Installer (`curl | bash`)

Install globally for **all supported tools**:
```bash
curl -fsSL https://raw.githubusercontent.com/miku39p/dev-review-loop/main/install.sh | bash -s -- --tool all --scope global
```

Install for a **specific tool** (`antigravity`, `claude`, `cursor`, `codex`, `opencode`, `gemini`, `agents`):
```bash
# Example: Claude Code (global)
curl -fsSL https://raw.githubusercontent.com/miku39p/dev-review-loop/main/install.sh | bash -s -- --tool claude --scope global

# Example: Project-level (.agents/skills + .claude/skills + .cursor/skills + .gemini/skills)
curl -fsSL https://raw.githubusercontent.com/miku39p/dev-review-loop/main/install.sh | bash -s -- --tool all --scope project --dir .
```

### Supported Tools & Paths

| Tool | Project Path | Global Path |
| :--- | :--- | :--- |
| **Antigravity** | `.agents/skills/dev-review-loop/` | `~/.gemini/config/skills/dev-review-loop/` |
| **Claude Code** | `.claude/skills/dev-review-loop/` | `~/.claude/skills/dev-review-loop/` |
| **Cursor** | `.cursor/skills/dev-review-loop/` | `~/.cursor/skills/dev-review-loop/` |
| **Codex / OpenCode** | `.agents/skills/dev-review-loop/` | `~/.agents/skills/dev-review-loop/` |
| **Gemini CLI** | `.gemini/skills/dev-review-loop/` | `~/.gemini/skills/dev-review-loop/` |

---

## Usage / 使用方式

### 1. Bootstrap a repository once (一次性初始化仓库规范 + PR 自动二审)
Ask any AI tool:
> "Use `dev-review-loop` to bootstrap `AGENTS.md`, verify command, review checklist, and GitHub Actions PR review for this repo."

Or run directly:
```bash
bash ~/.agents/skills/dev-review-loop/scripts/init-repo.sh --with-pr-review /path/to/your-repo
```

### 2. Local Cross-Model Review (本地一审)
Run directly or let the skill invoke it:
```bash
# Auto-detect backend (REVIEW_API_KEY -> GEMINI_API_KEY -> installed codex/claude/gemini CLI)
bash ~/.agents/skills/dev-review-loop/scripts/run-review.sh --fail-on-blocker

# Force another local CLI (e.g., coding in Claude Code, reviewing with Gemini or Codex)
REVIEW_BACKEND=codex bash ~/.agents/skills/dev-review-loop/scripts/run-review.sh --fail-on-blocker
```

### 3. GitHub Actions PR Second-Pass Review (PR 二审)
Once `.github/workflows/ai-pr-review.yml` and `.ai/run-review.sh` are committed to your repo, add **one** Secret under GitHub **Settings → Secrets and variables → Actions**:

- **Option A — Gemini API (Recommended if you have Google AI Pro $10/mo credits or free tier)**:
  - Secret `GEMINI_API_KEY`: your Gemini API key (calls `https://generativelanguage.googleapis.com/v1beta/openai/chat/completions`, defaulting to **`gemini-helium`**).
  - Optional Variable `REVIEW_MODEL`: e.g., `gemini-helium` (default), `gemini-4-carbon` (strongest reasoning), or `gemini-3.8-flash` (fast & free-tier friendly).
  - Optional Variable `REVIEW_REASONING_EFFORT`: `low`, `medium`, `high` (avoid deprecated `temperature`).
- **Option B — Any OpenAI-compatible provider (OpenRouter, OpenAI, LiteLLM, etc.)**:
  - Secret `REVIEW_API_KEY`: your API key
  - Variable `REVIEW_API_BASE`: e.g. `https://openrouter.ai/api/v1` or `https://api.openai.com/v1`
  - Variable `REVIEW_MODEL`: e.g. `openai/gpt-4.1`, `anthropic/claude-sonnet-4`
- **Merge-blocking gate**: When Blockers are found, the workflow posts/updates a single PR comment and fails the `AI PR Review` check. Once you fix and push, it re-runs and turns green on `LGTM`. (Before any key is configured, it posts a setup notice instead of breaking PRs; set Variable `REVIEW_REQUIRE_KEY=true` to require a key strictly.)

---

## Development & Self-Verification

This repository dogfoods its own workflow (`AGENTS.md`, `.ai/review-checklist.md`, `Makefile`, `Verify` CI, and `AI PR Review` CI). Run the full gate locally:

```bash
make verify
```

---

## Repository Structure

```text
dev-review-loop/
├── AGENTS.md                                       # Repo guardrails for AI agents
├── Makefile                                        # Unified `make verify` gate
├── install.sh                                      # Cross-tool 1-command installer
├── .ai/review-checklist.md                         # Repo review checklist
├── .github/workflows/
│   ├── verify.yml                                  # CI running `make verify` (Linux + macOS)
│   └── ai-pr-review.yml                            # Second-pass cross-model PR review gate
├── tests/test_scripts.sh                           # Automated test suite for all scripts
└── skills/
    └── dev-review-loop/
        ├── SKILL.md                                # Open Agent Skill entry point
        ├── references/
        │   ├── review-checklist.md                 # Adversarial Code + Anti-Fake-Test rubric
        │   └── templates.md                        # AGENTS.md, verify & CI templates
        ├── templates/
        │   └── ai-pr-review.yml                    # Reusable PR review workflow template
        └── scripts/
            ├── init-repo.sh                        # Bootstrap AGENTS.md, checklist & PR workflow
            ├── run-verify.sh                       # Auto-detecting unified verify runner
            └── run-review.sh                       # Cross-model local & PR review runner
```

## License

MIT
