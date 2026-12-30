---
name: fireworks-swarm
description: Orchestrates parallel Fireworks DeepSeek Flash workers using the Blood-compiled `fw-swarm` CLI inside Antigravity Remote Agents (with Gemini Neon as coordinator and verifier). Use when asked to fan out tasks, run a Fireworks/DeepSeek swarm, or delegate parallel read-only investigations or isolated git-worktree edits.
---

# Fireworks DeepSeek Flash Swarm (`fw-swarm`)

Use **Gemini Neon** as the **Coordinator and Verifier** and delegate parallel investigation or implementation slices to **DeepSeek Flash (latest)** on Fireworks AI via `fw-swarm`.

## Auth & Security Model (Antigravity Remote Agents)

- `FIREWORKS_API_KEY` lives in **Settings > Environments > Network Secrets** for host `api.fireworks.ai` (Bearer token injection).
- **Never** ask for, print, export, or inspect `FIREWORKS_API_KEY`.
- `fw-swarm` uses `curl` via `std.sys.Process` and omits the `Authorization` header whenever `FIREWORKS_API_KEY` is unset so Antigravity's egress proxy injects it cleanly.

## Pre-Flight (Run Once Per Session)

1. Verify `fw-swarm` is on `PATH` (or `$HOME/.local/bin/fw-swarm`).
2. Verify proxy header injection and network reachability:
   ```bash
   fw-swarm check-proxy
   ```
   Require `unauth_ok: true` (HTTP 200). If `false`, stop and tell the user to verify the Network Secret for `api.fireworks.ai` in **Settings > Environments**.
3. Resolve the latest DeepSeek Flash model ID dynamically:
   ```bash
   fw-swarm resolve-model
   ```
   Record the returned `model` (e.g. `accounts/fireworks/models/deepseek-v4p1-flash-1214`). Never silently fall back to a non-DeepSeek model.

## Splitting Work

- Divide work into **non-overlapping slices**: one worker per independent file, module, package, or falsifiable investigation question.
- Use `mode: "read-only"` for research, audits, and cross-checks (excludes `write_file`, `edit_file`, and `run_bash`).
- Use `mode: "worktree"` for edits: each worker gets an isolated `git worktree` and branch `fw-swarm/<run_id>/<worker_name>` so parallel workers never collide.
- Keep briefs self-contained: include scope, what the worker owns, what it must not touch, and what evidence/tests define "done".

## Running a Swarm

Write a JSON spec (for example `.fw-swarm/spec.json`):

```json
{
  "run_id": "task-slug",
  "max_parallel": 4,
  "max_turns": 16,
  "timeout_sec": 120,
  "tasks": [
    {
      "name": "pkg-a",
      "repo": ".",
      "mode": "worktree",
      "brief": "Own pkg/a/. Fix failing test X and run relevant checks. Call finish with file paths and test output."
    },
    {
      "name": "pkg-b",
      "repo": ".",
      "mode": "read-only",
      "brief": "Inspect pkg/b/ for callers of foo(). Call finish with file:line evidence."
    }
  ]
}
```

Execute the swarm:

```bash
fw-swarm run --spec .fw-swarm/spec.json
```

For a single worker:

```bash
fw-swarm spawn --name investigator --mode read-only --repo . --brief "..."
```

## Verify, Steer, and Integrate

1. Check provenance in the JSON output (`observed_models`, `model_mismatch: false`, `usage`, `status`, `error`). Treat any `model_mismatch: true` as unverified.
2. Inspect each writer worker's isolated diff:
   ```bash
   fw-swarm diff --run <run_id> --worker <name>
   ```
3. Review diffs and run relevant checks yourself (or spawn a separate read-only DeepSeek verifier worker). If a worker missed something or a test failed, steer its persisted session instead of starting over:
   ```bash
   fw-swarm steer --run <run_id> --worker <name> --message "Fix failing test Y in foo_test.ts:42 and re-run."
   ```
4. Apply/merge only verified diffs into the main checkout, re-run verification checks on the integrated result, and clean up ephemeral worktrees:
   ```bash
   fw-swarm cleanup --run <run_id>
   ```
5. Keep git pushes, deployments, and external mutations behind explicit operator approval.
