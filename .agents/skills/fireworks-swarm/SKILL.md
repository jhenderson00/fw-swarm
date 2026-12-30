---
name: fireworks-swarm
description: Orchestrates parallel Fireworks AI workers across all Fireworks models and speed/router tiers using the Blood-compiled `fw-swarm` CLI inside Antigravity Remote Agents (with Gemini Neon as coordinator and verifier). Use when asked to fan out tasks, run a Fireworks/DeepSeek/Kimi/GLM/Qwen swarm, or delegate parallel read-only investigations or isolated git-worktree edits.
---

# Fireworks Multi-Model Swarm (`fw-swarm`)

Use **Gemini Neon** as the **Coordinator and Verifier** and delegate parallel investigation or implementation slices to **any Fireworks AI model and speed tier** via `fw-swarm` (defaults to the latest DeepSeek Flash snapshot when no model is specified).

## Auth & Security Model (Antigravity Remote Agents)

- `FIREWORKS_API_KEY` lives in **Settings > Environments > Network Secrets** for host `api.fireworks.ai` (Bearer token injection or proxy-swapped stand-in env var).
- **Never** ask for, print, echo, or log `FIREWORKS_API_KEY`.
- `fw-swarm` calls `curl` via `std.sys.Process`, pipes request bodies over `stdin` (`--data-binary @-`), and passes auth via a `0600` temp `-K` config file (never on `argv`). When `FIREWORKS_API_KEY` is unset, it omits the `Authorization` header so the egress proxy injects it cleanly.
- File tools strictly confine relative/absolute paths and symlinks (including dangling symlinks via `lstat`) to the workspace root, so relative `"repo": "."` works safely.

## Pre-Flight (Run Once Per Session)

1. Verify `fw-swarm` is on `PATH` (or `$HOME/.local/bin/fw-swarm`).
2. Run the 3-probe parallel proxy/auth check:
   ```bash
   fw-swarm check-proxy
   ```
   - `check-proxy` probes `unauth`, `dummy_auth`, and (when `FIREWORKS_API_KEY` is set) `auth` in parallel and exits `0` whenever `unauth_ok || auth_ok`.
   - When `FIREWORKS_API_KEY` is **unset** (keyless egress injection), look for `unauth_ok: true` (HTTP `200`).
   - When Remote Agents exports `FIREWORKS_API_KEY` as a **proxy-swapped Network Secret**, look for `auth_ok: true` (HTTP `200`) and follow `recommendation` (keep `FIREWORKS_API_KEY` set).
   - If exit code is non-zero (`unauth_ok: false` and `auth_ok: false`), stop and ask the user to verify the Network Secret for `api.fireworks.ai`.
3. Inspect available models and speed tiers as needed:
   ```bash
   fw-swarm models --tools-only
   fw-swarm models --speed ultrafast
   fw-swarm models --family kimi
   fw-swarm resolve-model --spec deepseek-flash@ultrafast --list-speeds
   ```

## Universal Model Selection & Speed Tiers

Zero DeepSeek-only restriction — pick the best Fireworks model and speed tier per swarm or per worker:

- **Defaults & aliases:**
  - Empty / `@fast` / `@latest` → latest DeepSeek Flash (`models/deepseek-v4p1-flash-...`)
  - `@standard` → latest DeepSeek Flash direct `models/` entry
  - `@strong` → highest-ranked flagship tool-capable model (e.g. `models/qwen4-max`)
  - `@auto` → `firerouter/auto` (with DeepSeek Flash fallbacks)
- **Family + speed specs:** Use `--spec <family>@<speed>`, `--model <family> --speed <tier>`, or per-task `"model"` and `"speed"` fields in a spec JSON (e.g. `deepseek-flash@ultrafast`, `kimi-k3p1-pro@ultrafast`, `glm-5p3-flash@standard`, `qwen4-max@standard`, `ember-1@spot`, or any literal `accounts/fireworks/models/...` / `accounts/fireworks/routers/...` ID).
- **Speed tiers:** `standard`, `fast`, `ultrafast`, `flex`, `spot`, `flex-spot`, `us`, `us-spot`, `auto`, plus any future `-<tag>` router suffix.
- **Capability filtering:** Symbolic queries automatically exclude `supports_tools: false` and non-agent artifacts (`embedding`, `reranker`, `gguf`, `base`, `vl`, `vision`).
- **Spot entitlement note:** `spot` / `flex-spot` / `us-spot` routers may return HTTP `403 permission_denied` on accounts without spot entitlement; pass `--fallback-standard` (or `"fallback_standard": true` in spec JSON) to automatically fail over to the direct `standard` model.

## Splitting Work & Worker Tools

- Divide work into **non-overlapping slices**: one worker per independent file, module, package, or falsifiable investigation question.
- **`mode: "read-only"`** (research, audits, cross-checks): exposes `read_file` (with 1-based line numbers), `list_files`, `glob`, `grep`, and `finish`; executes consecutive read-only tool calls in parallel batches and refuses write/shell tools.
- **`mode: "worktree"`** (code edits): creates an isolated `git worktree` and branch `fw-swarm/<run_id>/<worker_name>` (anchored at `--base-ref`, default `HEAD`) and adds `write_file`, `edit_file` (atomic, unique-match by default or `replace_all: true`), `multi_edit` (in-memory validated atomic multi-replacement), and `run_bash`.
- `reasoning_content` is automatically stripped before persistence/replay to keep multi-turn token usage compact.
- Default state dir: `$FW_SWARM_STATE_DIR`, else `$XDG_STATE_HOME/fw-swarm`, else `.fw-swarm` (worktree runs warn if an in-repo state dir is not gitignored).
- Keep briefs self-contained: include scope, owned files, forbidden files, and what evidence/tests define "done".

## Running a Swarm

Write a JSON spec (for example `.fw-swarm/spec.json`) supporting heterogeneous per-task models/speeds and budgets:

```json
{
  "run_id": "task-slug",
  "max_parallel": 4,
  "max_turns": 16,
  "timeout_sec": 120,
  "budget": {
    "max_total_tokens": 250000,
    "max_wall_sec": 300
  },
  "tasks": [
    {
      "name": "pkg-a",
      "repo": ".",
      "mode": "worktree",
      "model": "deepseek-flash",
      "speed": "ultrafast",
      "brief": "Own pkg/a/. Fix failing test X and run relevant checks. Call finish with file paths and test output."
    },
    {
      "name": "pkg-b",
      "repo": ".",
      "mode": "read-only",
      "model": "kimi-k3p1-pro",
      "speed": "ultrafast",
      "brief": "Inspect pkg/b/ for callers of foo(). Call finish with file:line evidence."
    }
  ]
}
```

Execute the swarm (add `--progress` for live human status lines or `--json-events` for NDJSON events on `stderr`):

```bash
fw-swarm run --spec .fw-swarm/spec.json --progress
```

CLI overrides available on `run`: `--model`, `--speed`, `--fallback-standard`, `--max-parallel`, `--max-turns`, `--timeout-sec`, `--max-total-tokens`, `--max-wall-sec`, `--state-dir`, `--base-url`, `--progress`, `--json-events`.

For a single worker:

```bash
fw-swarm spawn --name investigator --mode read-only --repo . --model deepseek-flash --speed ultrafast --progress --brief "..."
```

Additional `spawn` flags: `--run-id`, `--base-ref`, `--fallback-standard`, `--max-turns`, `--timeout-sec`, `--max-tokens`, `--temperature`, `--state-dir`, `--base-url`, `--json-events`.

## Verify, Steer, Apply, and Cleanup

1. **Verify provenance & conflicts:** Check stdout JSON (`status`, `observed_models`, `model_mismatch: false`, `usage`, `conflicts`, `warnings`, `error`). Router-aware `models_match` accepts matching base models for speed routers and `auto`; treat any `model_mismatch: true` as unverified. Check `conflicts` for overlapping modified files across parallel `worktree` workers.
2. **Inspect isolated diffs (tracked + untracked files):**
   ```bash
   fw-swarm diff --run <run_id> --worker <name>
   ```
   `diff` returns both tracked patches and `untracked_files`.
3. **Steer persisted sessions (with optional model/speed switching):**
   If a worker missed something or needs a faster/stronger model to finish, resume its persisted session instead of starting over:
   ```bash
   fw-swarm steer --run <run_id> --worker <name> --speed ultrafast --progress --message "Fix failing test Y in foo_test.ts:42 and re-run."
   ```
   Supports `--model`, `--speed`, `--fallback-standard`, `--max-turns`, `--timeout-sec`, `--state-dir`, `--base-url`, `--progress`, `--json-events`.
4. **Dry-run and apply verified diffs (tracked + untracked files):**
   ```bash
   fw-swarm apply --run <run_id> --worker <name> --dry-run
   fw-swarm apply --run <run_id> --worker <name>
   ```
   Re-run verification tests on the integrated working tree.
5. **Clean up ephemeral worktrees, branches, and (optionally) state:**
   ```bash
   fw-swarm cleanup --run <run_id> --dry-run
   fw-swarm cleanup --run <run_id> --purge-state
   ```
   Use `--worker <name>` to target one worker, `--keep-branch` to preserve its git branch, or `--purge-state` to also delete `.fw-swarm/<run_id>`.
6. Keep git pushes, deployments, and external mutations behind explicit operator approval.
