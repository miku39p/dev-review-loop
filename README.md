# dev-review-loop

A cross-agent **Agent Skill** that enforces a disciplined engineering loop so different AI coding tools (Antigravity, Claude Code, Cursor, Codex, OpenCode, Gemini CLI) produce consistent, maintainable code and never turn a repository into spaghetti.

一个跨 AI 工具通用的自动化开发与审查 Skill，确保不同 AI 或不同会话接手同一个代码库时，始终遵循统一规范、写出真实有效的测试，防止项目沦为屎山。

---

## Workflow Overview / 工作流核心

```text
1. Plan (对齐方案)
   └─ Read AGENTS.md + Golden Examples -> short plan before editing
2. Implement + Inner Verify Loop (实现 + 内循环自动门禁)
   └─ Minimal scoped diff + real tests -> loop until `make verify` / `run-verify.sh` is green
3. Outer Adversarial Review (独立对抗式审查：代码 + 测试)
   └─ Fresh read-only subagent / clean context reviews full change set (tracked diff + untracked files)
   └─ Audits both production code AND test quality (anti-fake-test / mutation check)
4. Targeted Fix + Circuit Breaker (定点修 Blocker + 熔断机制)
   └─ Fix Blockers only (ignore Nits), re-verify, cap at max 2 rounds
5. Handoff Summary (交付摘要)
   └─ Concise file list, verification output, review summary for quick human `git diff` check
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

### 1. Bootstrap a repository once (一次性初始化仓库规范)
Ask any AI tool:
> "Use `dev-review-loop` to bootstrap `AGENTS.md`, verify command, and review checklist for this repo."

Or run the installed helper script directly (adjust path if installed for Claude/Cursor/Antigravity):
```bash
bash ~/.agents/skills/dev-review-loop/scripts/init-repo.sh /path/to/your-repo
```

### 2. Run on any feature or bug fix (日常开发一键调用)
Simply prompt your AI tool:
> "用 `dev-review-loop` 流程实现 XXX 功能"  
> or  
> "Use `dev-review-loop` to fix issue #42."

---

## Development & Self-Verification

This repository dogfoods its own workflow (`AGENTS.md`, `.ai/review-checklist.md`, `Makefile`, and GitHub Actions CI). Run the full gate locally:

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
├── .github/workflows/verify.yml                    # CI running `make verify`
├── tests/test_scripts.sh                           # Automated test suite for all scripts
└── skills/
    └── dev-review-loop/
        ├── SKILL.md                                # Open Agent Skill entry point
        ├── references/
        │   ├── review-checklist.md                 # Adversarial Code + Anti-Fake-Test rubric
        │   └── templates.md                        # AGENTS.md, verify & CI templates
        └── scripts/
            ├── init-repo.sh                        # Bootstrap AGENTS.md + .ai/review-checklist.md
            └── run-verify.sh                       # Auto-detecting unified verify runner
```

## License

MIT
