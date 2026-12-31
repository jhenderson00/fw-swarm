---
name: fireworks-swarm
description: Orchestrates parallel Fireworks AI workers across all Fireworks models and speed/router tiers using the Blood-compiled `fw-swarm` CLI (with the host coding agent as coordinator and verifier). Use when asked to fan out tasks, run a Fireworks/DeepSeek/Kimi/GLM/Qwen/MiniMax swarm, run parallel read-only investigations or isolated git-worktree edits, switch model speeds/routers, or do cross-model verification.
---

# Fireworks Multi-Model Swarm (`fw-swarm`)

Use the **host coding agent** (e.g., Gemini Neon in Antigravity or Amp) as the **Coordinator and Verifier** and delegate parallel investigation, implementation, or independent verification slices to **any Fireworks AI model and speed tier** via `fw-swarm`.

## When to Use (and Skip) `fw-swarm`

- **Skip `fw-swarm`** for 1–2 quick file reads, lookups, or tiny edits — the host agent alone is faster with zero orchestration overhead.
- **Use `fw-swarm`** for:
  - **3+ parallel read-only investigations/audits** across modules or questions,
  - **Non-overlapping multi-module edits** using isolated `git worktree` branches,
  - **Parallel test generation** or doc audits,
  - **Independent cross-model verification** (e.g., DeepSeek writes, Kimi/GLM or the host agent verifies).
- **Relation to `/swarm`:** Use `fw-swarm` directly for fast, low-cost Fireworks fan-out under host-agent verification. In Antigravity, combine it with `/swarm` when you also want multiple persistent specialists collaborating on a shared message board.

## Model & Speed Routing Playbook

Every model and speed/router tier exposed by Fireworks `/models` works (`standard`, `fast`, `ultrafast`, `flex`, `spot`, `flex-spot`, `us`, `us-spot`, `auto`, plus any future `-<tag>` router suffix). No hardcoded family allowlist.

| Goal | Recommended spec | Notes |
| --- | --- | --- |
| Fast parallel recon, grep/read audits (`read-only`) | `deepseek-flash@ultrafast` | Fastest low-cost default (~2–3s turns); `glm-5p3-flash@ultrafast` or `@standard` also work well. |
| Complex edits, heavy reasoning, cross-model verifier | `kimi-k3p1-pro@ultrafast` or `@strong` | `@strong` picks top flagship tool-capable model (e.g. `qwen4-max`); `glm-5p4@standard` / `minimax-m4@standard` are strong alternatives. |
| Cost-optimized batch runs | `@spot` or `@flex-spot` + `--fallback-standard` | Always pair spot tiers with `--fallback-standard` (or `"fallback_standard": true`) so accounts without spot entitlement fail over cleanly from HTTP `403` to `standard`. |
| Adaptive escalation | `fw-swarm steer --model kimi-k3p1-pro --speed ultrafast` | Start fast (`deepseek-flash@ultrafast`) and escalate only stuck or complex workers mid-session without losing context. |
| Fireworks auto-routing | `@auto` (`firerouter/auto`) | Matches any returned model in provenance (`models_match` is router- and `auto`-aware). |

- Symbolic queries automatically exclude `supports_tools: false` and non-agent artifacts (`embedding`, `reranker`, `gguf`, `base`, `vl`, `vision`).
- Explicit literal IDs (`accounts/fireworks/models/...`, `accounts/fireworks/routers/...`, `auto`, `firerouter/auto`) pass through verbatim.

## Auth & Security Model

- **Antigravity Remote Agents:** `FIREWORKS_API_KEY` lives in **Settings > Environments > Network Secrets** for host `api.fireworks.ai` (keyless proxy injection or proxy-swapped stand-in env var).
- **Amp (ampcode.com Orbs & Runners):** `FIREWORKS_API_KEY` lives in **Personal Settings > Secrets & Env Vars** (or project/workspace secrets).
- **Local CLI / shell:** `export FIREWORKS_API_KEY=...` in your shell environment.
- **Never** ask for, print, echo, or log `FIREWORKS_API_KEY`.
- `fw-swarm` pipes JSON request bodies over `stdin` (`--data-binary @-`) and passes auth via a `0600` temp `-K` config file (never on `argv`). When `FIREWORKS_API_KEY` is unset, it omits `Authorization` so an egress proxy can inject it cleanly.
- File tools strictly confine relative/absolute paths and symlinks (including intermediate dangling symlinks via `lstat`) to the workspace root, so relative `"repo": "."` works safely.

## Pre-Flight & Cross-Repo Bootstrap

1. **Check installation:**
   ```bash
   fw-swarm --version   # check PATH or $HOME/.local/bin/fw-swarm
   ```
   If `fw-swarm` is missing in a fresh VM/Orb/machine, install via the public `install.sh` (downloads the SHA256-verified prebuilt release binary for `linux-x86_64`, `linux-arm64`, or `macos-arm64` in ~1s, and falls back to building from source if needed):
   ```bash
   curl -fsSL https://raw.githubusercontent.com/jhenderson00/fw-swarm/main/install.sh | bash
   export PATH="$HOME/.local/bin:$PATH"
   ```
   - Supports `FW_SWARM_VERSION=v0.2.1` and `FW_SWARM_INSTALL_DIR=...`.
   - If outbound GitHub downloads are blocked by an environment's host allowlist, allow `raw.githubusercontent.com`, `github.com`, `release-assets.githubusercontent.com`, and `objects.githubusercontent.com`, or preinstall using that command in Antigravity's Environment setup script or Amp's Pre-setup Script / `.agents/setup`.
2. **Verify proxy/auth reachability (3 parallel probes):**
   ```bash
   fw-swarm check-proxy
   ```
   - Exits `0` whenever `unauth_ok || auth_ok`.
   - When `FIREWORKS_API_KEY` is **unset** (keyless egress injection), expect `unauth_ok: true` (HTTP `200`).
   - When `FIREWORKS_API_KEY` is set (either directly in the shell / Amp Orb or as a proxy-swapped stand-in in Antigravity Remote Agents), expect `auth_ok: true` (HTTP `200`) and keep it set.
   - If exit code is non-zero, stop and ask the user to verify `FIREWORKS_API_KEY` (Antigravity: **Settings > Environments > Network Secrets** for `api.fireworks.ai`; Amp: **Personal Settings > Secrets & Env Vars**; local: shell `FIREWORKS_API_KEY`).
3. **Discover live models & speeds (as needed):**
   ```bash
   fw-swarm models --tools-only
   fw-swarm models --speed ultrafast
   fw-swarm resolve-model --model kimi-k3p1-pro --speed ultrafast --list-speeds
   ```

## Foreign-Repo Hygiene, Splitting Work & Running a Swarm

- **Keep external repos clean:** In repositories that do not gitignore `.fw-swarm/`, set `FW_SWARM_STATE_DIR=/tmp/fw-swarm` (or pass `--state-dir /tmp/fw-swarm`, or rely on `$XDG_STATE_HOME/fw-swarm`) so `git status` stays clean. Worktree runs automatically warn if an in-repo state dir is unignored.
- **Slice non-overlapping ownership:** One worker per independent file, module, package, or falsifiable question.
- **`mode: "read-only"`** (recon, audits, cross-checks): `read_file` (1-based line numbers + EOF/continuation hints), `list_files`, `glob`, `grep`, `finish`; executes consecutive read-only tool calls in parallel batches and blocks writes/shell.
- **`mode: "worktree"`** (code edits): isolated `git worktree` + branch `fw-swarm/<run_id>/<worker_name>` anchored at `--base-ref` (default `HEAD`); adds `write_file`, `edit_file` (atomic, unique-match by default or `replace_all: true`), `multi_edit` (atomic validated batch), and `run_bash`.
- `reasoning_content` is stripped before persistence/replay to avoid quadratic multi-turn prompt bloat.
- **Write self-contained briefs:** Include owned files, forbidden files, exact verification commands, and concrete evidence required for `finish`. Tell workers to prefer scoped `glob`/`grep` (`files_with_matches`) and windowed `read_file` (`start_line`/`end_line`) on large files. Always pass `--progress` (or `--json-events` on `stderr`).
- **Token budgets (unlimited by default):** Rely on `max_turns` (default `16`) and `max_wall_sec` (e.g. `300`) by default and leave `max_total_tokens` / `max_tokens_per_task` unset (`0` = unlimited) for normal runs. Only set a high `max_total_tokens` (e.g. `1000000+`, shared dynamically across all workers—never split `1/N`) or `--max-tokens-per-task` as an explicit runaway-cost ceiling. When a worker hits `max_turns` or a token limit, it automatically performs one graceful `finish`-only wrap-up turn so findings aren't lost.

Write a JSON spec (for example `${FW_SWARM_STATE_DIR:-.fw-swarm}/spec.json`):

```json
{
  "run_id": "task-slug",
  "max_parallel": 4,
  "max_turns": 16,
  "timeout_sec": 120,
  "budget": {
    "max_wall_sec": 300
  },
  "tasks": [
    {
      "name": "pkg-a",
      "repo": ".",
      "mode": "worktree",
      "model": "deepseek-flash",
      "speed": "ultrafast",
      "fallback_standard": true,
      "brief": "Own pkg/a/. Do not touch other dirs. Fix failing test X and run checks. Call finish with file paths and test output."
    },
    {
      "name": "pkg-b-audit",
      "repo": ".",
      "mode": "read-only",
      "model": "kimi-k3p1-pro",
      "speed": "ultrafast",
      "brief": "Inspect pkg/b/ for callers of foo(). Call finish with file:line evidence."
    }
  ]
}
```

Execute with live progress on `stderr` (pure JSON remains on `stdout`):

```bash
fw-swarm run --spec .fw-swarm/spec.json --progress
```

Single-worker shortcut:

```bash
fw-swarm spawn --name investigator --mode read-only --repo . --model deepseek-flash --speed ultrafast --progress --brief "..."
```

Useful overrides:
- `run`: `--model`, `--speed`, `--fallback-standard`, `--max-parallel`, `--max-turns`, `--timeout-sec`, `--max-total-tokens`, `--max-tokens-per-task`, `--max-wall-sec`, `--state-dir`, `--base-url`, `--progress`, `--json-events`.
- `spawn`: `--run-id`, `--base-ref`, `--fallback-standard`, `--max-turns`, `--timeout-sec`, `--max-tokens`, `--temperature`, `--state-dir`, `--base-url`, `--progress`, `--json-events`.

## Verify, Steer, Apply, and Cleanup

1. **Verify provenance & conflicts:** Check stdout JSON (`status`, `models`, `observed_models`, `model_mismatch: false`, `usage`, `conflicts`, `warnings`, `error`). Router-aware `models_match` handles speed routers and `auto`; treat any `model_mismatch: true` as unverified. Always review `conflicts` across parallel `worktree` workers.
2. **Inspect isolated diffs (tracked + untracked files):**
   ```bash
   fw-swarm diff --run <run_id> --worker <name>
   ```
3. **Steer / escalate persisted sessions:**
   ```bash
   fw-swarm steer --run <run_id> --worker <name> --model kimi-k3p1-pro --speed ultrafast --fallback-standard --progress --message "Fix failing test Y in foo_test.ts:42 and re-run."
   ```
4. **Dry-run and apply verified diffs (tracked + untracked files):**
   ```bash
   fw-swarm apply --run <run_id> --worker <name> --dry-run
   fw-swarm apply --run <run_id> --worker <name>
   ```
   Re-run relevant verification checks on the integrated tree.
5. **Clean up ephemeral worktrees, branches, and state:**
   ```bash
   fw-swarm cleanup --run <run_id> --dry-run
   fw-swarm cleanup --run <run_id> --purge-state
   ```
   Use `--worker <name>` to target one worker, or `--keep-branch` to preserve its branch.
6. Keep `git push`, deployments, and external mutations behind explicit user approval.
