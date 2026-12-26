# Reusable Multi-Agent Team Kit (`.agents/`)

## Mobile Quickstart

To run this team from your phone, either start a coordinated session with `/swarm` (e.g., `/swarm Act as project-manager, read PROJECT_CONTEXT.md and .agents/PROJECT_GUARDRAILS.md, and decompose lib/app/app.dart on a new branch refactor/split-app-shell using developer-worker and independent-verifier`) or send a normal prompt naming the role you want (e.g., `Use project-manager to plan and execute <milestone> on branch <name>, and run independent-verifier before reporting back`). All agents automatically read `PROJECT_CONTEXT.md` and `.agents/PROJECT_GUARDRAILS.md` first, isolate work on a feature branch, enforce non-overlapping file ownership, and require read-only verification before handing you a concise mobile summary.

## Agent Roster

| Agent | File | Scope |
|---|---|---|
| `project-manager` | `.agents/agents/project-manager.md` | Orchestrator: plans non-overlapping file splits, manages feature branches, gates on verification, returns mobile summary |
| `ui-ux-worker` | `.agents/agents/ui-ux-worker.md` | UI/UX & design system: screens, layouts, components, tokens, themes, responsiveness, accessibility |
| `developer-worker` | `.agents/agents/developer-worker.md` | Core dev & refactoring: modularization, file splits, dead-code removal, adapters, bug fixes, l10n/strings |
| `tooling-ci-worker` | `.agents/agents/tooling-ci-worker.md` | Tests, tooling & CI: test runners, OS/SDK compatibility, linter/analyzer fixes, `.gitignore`, CI workflows |
| `independent-verifier` | `.agents/agents/independent-verifier.md` | Strictly read-only QA guard: audits `git diff` vs. `PROTECTED_PATHS`, runs lint/format/tests, issues `PASS`/`FAIL` |

Project-specific rules live solely in `.agents/PROJECT_GUARDRAILS.md` (alongside root `PROJECT_CONTEXT.md`).

---

## Reuse in Other Git Repositories (Copy-Paste Prompt)

Copy `.agents/agents/` into any other Git repository (or paste the prompt below directly in a new Antigravity chat connected to that repository) to install the exact same agent kit and auto-generate its `.agents/PROJECT_GUARDRAILS.md`:

```text
Audit this repository (read-only first) and install my reusable multi-agent team kit on a new branch `chore/setup-agent-team` (do NOT push to `main` or modify application code):

1. If `PROJECT_CONTEXT.md` does not exist at the repo root, inspect the codebase and create a concise `PROJECT_CONTEXT.md` covering stack, architecture, key paths, coding conventions, exact setup/lint/type-check/test commands, and a `PROTECTED_PATHS` section.
2. Create the 5 project-agnostic subagent definitions under `.agents/agents/` with valid YAML frontmatter (`name`, `description`, `subagent: true`) and `# System Prompt` / `# Startup Checklist` / `# Responsibilities` / `# Boundaries` sections, all reading `PROJECT_CONTEXT.md` and `.agents/PROJECT_GUARDRAILS.md` at startup:
   - `project-manager.md` (orchestrator: feature branches only, strictly non-overlapping file ownership, mandatory `independent-verifier` gate, concise mobile summary)
   - `ui-ux-worker.md` (UI/UX, components, tokens, responsiveness, accessibility; no core logic/DB/CI edits)
   - `developer-worker.md` (modularization, refactoring, dead-code cleanup, adapters, bug fixes, l10n; preserves behavior & protected paths)
   - `tooling-ci-worker.md` (test runners, OS/SDK fixes, linter/analyzer errors, repo hygiene, CI; no unapproved lockfile/snapshot overwrites or secrets)
   - `independent-verifier.md` (strictly read-only QA & safety guard: audits `git status`/`git diff` against `PROTECTED_PATHS`, runs exact checks from `PROJECT_CONTEXT.md`, never edits code)
3. Auto-fill `.agents/PROJECT_GUARDRAILS.md` specifically for THIS repository using findings from `PROJECT_CONTEXT.md`, listing exact `PROTECTED_PATHS` (e.g. auth/security, billing/core domain math, DB migrations, lockfiles, release/deploy configs, snapshot masters), hard coding rules, and manual approval gates.
4. Create `.agents/README.md` with a 1-paragraph mobile quickstart and roster table, and reference `.agents/PROJECT_GUARDRAILS.md` from `PROJECT_CONTEXT.md`.
5. Commit everything on `chore/setup-agent-team` and wait for my approval before pushing.
```
