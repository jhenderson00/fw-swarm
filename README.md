# `fw-swarm` (Blood `v0.0.28`)

A pure-`std` Blood multi-model worker runner that lets **Gemini Neon** (as orchestrator and verifier) fan out parallel workers across **any Fireworks AI model and speed/router tier** inside **Antigravity Remote Agents** or local environments.

## Architecture & Highlights

- **Orchestrator / Verifier:** Gemini Neon in Antigravity Remote Agents (App **Remote** mode, `antigravity.google.com`, or `agy --remote-agent`).
- **Universal Fireworks Model & Speed Support:** Works with the full live Fireworks `/models` catalog — zero DeepSeek-only restriction (defaults to the latest DeepSeek Flash snapshot when unspecified, and supports DeepSeek, Kimi, GLM, Qwen, MiniMax, Ember, Nemotron, GPT-OSS, Inkling, Muse, `firerouter/auto`, or any future model/router ID).
- **Dynamic Speed & Router Tiers:** Supports `standard` (`models/`), `fast`, `ultrafast`, `flex`, `spot`, `flex-spot`, `us`, `us-spot`, `auto` (`firerouter/auto`), and any future `-<tag>` router suffix via `--speed`, `family@speed` specs, or per-task `speed` fields — plus live speed/model switching on `steer`.
- **Capability Filtering:** Symbolic queries automatically filter out models with `supports_tools: false` and non-agent artifacts (`embedding`, `reranker`, `gguf`, `base`, `vl`, `vision`).
- **Structured Concurrency:** Executes parallel swarm workers via Blood's `std.tasks.for_n_bounded` and runs consecutive read-only tool batches (`read_file`, `list_files`, `glob`, `grep`) in parallel inside each worker turn.
- **Auth & Transport Hardening:**
  - Uses `curl` via `std.sys.Process` so Antigravity Remote Agents' `HTTPS_PROXY`, proxy CA certificates, and **Network Secrets** header injection work automatically without unaudited TLS code.
  - Pipes JSON request bodies over `stdin` (`--data-binary @-`) and passes `Authorization` via a `0600` temp `-K` config file (never on `argv`) with CR/LF header-injection rejection.
  - Respects HTTP `Retry-After` headers with bounded exponential backoff.
  - `check-proxy` runs **3 parallel probes** (`unauth`, `dummy_auth`, and `auth` when `FIREWORKS_API_KEY` is set) and exits `0` whenever `unauth_ok || auth_ok`.
- **Isolation & Safety:**
  - `read-only` mode exposes `read_file`, `list_files`, `glob`, `grep`, and `finish`, and refuses write/shell tool calls.
  - `worktree` mode creates an isolated `git worktree` and branch `fw-swarm/<run_id>/<worker_name>` (configurable via `--base-ref`), adds `write_file`, `edit_file` (unique-match by default, atomic write, optional `replace_all`), `multi_edit` (in-memory validated atomic batch), and `run_bash`, and confines all relative/absolute paths and symlinks (including dangling symlinks via `lstat`) strictly to the workspace root.
- **Token Efficiency & Provenance:**
  - Strips `reasoning_content` (and non-protocol fields) before persisting and replaying conversation history, eliminating multi-turn context bloat.
  - Router-aware `models_match` verifies provenance across direct `models/`, speed `routers/`, and `auto`/`firerouter/auto` without false `model_mismatch` alerts.
  - `diff` and `apply` include both tracked changes and **untracked new files**; `run` reports cross-worker file `conflicts` automatically.
- **Testability:** Fireworks HTTP calls sit behind Blood's typed `FireworksApi` service (`CurlFireworksApi` / `CurlFireworksApiWithKey` live layers; mocked layers in `*_tests.blood`).

## Model Specs & Speed Tiers

Model selection accepts:
- **Empty / default:** Latest `deepseek-flash` (`standard` tier).
- **Symbolic aliases:** `@fast` / `@latest` (latest DeepSeek Flash), `@standard` (latest DeepSeek Flash from `models/`), `@strong` (highest-ranked flagship tool-capable model, e.g. `qwen4-max`), `@auto` (`firerouter/auto` with fallbacks).
- **Family or short name + optional `@<speed>`:** e.g. `deepseek-flash@ultrafast`, `kimi-k3p1-pro@ultrafast`, `glm-5p3-flash@flex-spot`, `ember-1@spot`, `qwen4-max@standard`, or separate `--model <family> --speed <tier>`.
- **Literal Fireworks IDs:** Full `accounts/fireworks/models/...`, `accounts/fireworks/routers/...`, `auto`, or `firerouter/auto`.

Supported speed tiers: `standard`, `fast`, `ultrafast`, `flex`, `spot`, `flex-spot`, `us`, `us-spot`, `auto`, plus any future `-<tag>` router suffix. Note that `spot` / `flex-spot` / `us-spot` routers may require account-level entitlement on Fireworks (otherwise pass `--fallback-standard` or `"fallback_standard": true` to fail over automatically from HTTP `403` to `standard`).

### Recommended Model & Speed Playbook

| Use case | Recommended spec | Notes |
| --- | --- | --- |
| Fast parallel recon & audits (`read-only`) | `deepseek-flash@ultrafast` | Fastest low-cost default (~2–3s turns); `glm-5p3-flash@ultrafast` / `@standard` also work well. |
| Complex edits & cross-model verification | `kimi-k3p1-pro@ultrafast` or `@strong` | `@strong` picks the top flagship tool-capable model (e.g. `qwen4-max`); `glm-5p4@standard` / `minimax-m4@standard` are strong alternatives. |
| Cost-optimized batch runs | `@spot` / `@flex-spot` + `--fallback-standard` | Gracefully fails over from HTTP `403` when spot entitlement is unavailable. |
| Mid-session escalation | `fw-swarm steer --model kimi-k3p1-pro --speed ultrafast` | Escalates only stuck workers without restarting or losing conversation state. |

## Quick Install (Prebuilt Binary)

Install the latest SHA256-verified release binary into `~/.local/bin/fw-swarm` (~1s, no Blood or Clang required; falls back to source build if no prebuilt archive exists yet for your platform):

```bash
curl -fsSL https://raw.githubusercontent.com/jhenderson00/fw-swarm/main/install.sh | bash
```

Optional overrides: `FW_SWARM_VERSION=v0.2.1` (pin a release) and `FW_SWARM_INSTALL_DIR=/path/to/bin`.

## Antigravity Remote Agent Setup

1. Confirm your **Network Secret** in **Settings > Environments > Network secrets**:
   - **Host:** `api.fireworks.ai`
   - **Auth:** Bearer token (`FIREWORKS_API_KEY`)
2. **Cross-project usage (no need to attach this repo):** Save `.agents/skills/fireworks-swarm/` as a global Antigravity skill (**Plugins > Skills > + Add Skill** or `save_skill`), and either let the skill install `fw-swarm` on demand or add this one-liner to your reusable Environment setup:
   ```bash
   command -v fw-swarm >/dev/null 2>&1 || curl -fsSL https://raw.githubusercontent.com/jhenderson00/fw-swarm/main/install.sh | bash
   ```
   Set `FW_SWARM_STATE_DIR=/tmp/fw-swarm` (or rely on `$XDG_STATE_HOME/fw-swarm`) when targeting external repos that do not gitignore `.fw-swarm/`.
3. **Developing `fw-swarm` itself:** Attach this repo — `.agents/environment.json` builds `fw-swarm` automatically and rebuilds whenever any top-level `.blood` file is newer than `$HOME/.local/bin/fw-swarm`.
4. Inside the Remote session, verify proxy injection/auth and browse available models:
   ```bash
   fw-swarm --version
   fw-swarm check-proxy
   fw-swarm models --tools-only
   fw-swarm resolve-model --spec deepseek-flash@ultrafast --list-speeds
   ```
   - `check-proxy` exits `0` when `unauth_ok || auth_ok`.
   - In keyless proxy-injection mode (`FIREWORKS_API_KEY` unset), expect `unauth_ok: true`.
   - In proxy-swapped Network Secret mode (`FIREWORKS_API_KEY` exported as a stand-in value by Remote Agents), expect `auth_ok: true` and keep `FIREWORKS_API_KEY` set (never print or log it).

## CLI Reference

```bash
fw-swarm --help
fw-swarm --version
fw-swarm check-proxy [--base-url URL]
fw-swarm models [--family FILTER] [--speed TIER] [--tools-only | --all] [--base-url URL] [--timeout-sec S]
fw-swarm resolve-model [--spec SPEC] [--model MODEL] [--speed TIER] [--family FAMILY] [--list-speeds] [--base-url URL] [--timeout-sec S] [--state-dir DIR]
fw-swarm spawn --name NAME --brief TEXT [--repo PATH] [--mode read-only|worktree] [--model ID] [--speed TIER] [--fallback-standard] [--run-id ID] [--base-ref REF] [--max-turns N] [--timeout-sec S] [--max-tokens N] [--temperature F] [--state-dir DIR] [--base-url URL] [--progress] [--json-events]
fw-swarm run --spec FILE [--model ID] [--speed TIER] [--fallback-standard] [--max-parallel N] [--max-turns N] [--timeout-sec S] [--max-total-tokens N] [--max-tokens-per-task N] [--max-wall-sec S] [--state-dir DIR] [--base-url URL] [--progress] [--json-events]
fw-swarm steer --run RUN_ID --worker NAME --message TEXT [--model MODEL] [--speed TIER] [--fallback-standard] [--max-turns N] [--timeout-sec S] [--state-dir DIR] [--base-url URL] [--progress] [--json-events]
fw-swarm status --run RUN_ID [--state-dir DIR]
fw-swarm diff --run RUN_ID --worker NAME [--state-dir DIR]
fw-swarm apply --run RUN_ID --worker NAME [--dry-run] [--state-dir DIR]
fw-swarm cleanup --run RUN_ID [--worker NAME] [--keep-branch] [--dry-run] [--purge-state] [--state-dir DIR]
```

### Subcommand Notes

- **`models`**: Queries `/models` and emits `{base_url, total, models, entries}` where each `ModelInfo` entry includes `id`, `base_model`, `kind`, `speed`, `supports_chat`, `supports_tools`, `context_length`, and `created`. Filter with `--family`, `--speed`, and `--tools-only` (or `--all`).
- **`resolve-model`**: Resolves `--spec`, `--model`, `--family`, and `--speed` against `/models` (optionally cached under `--state-dir`) and lists discovered speeds (`--list-speeds`).
- **`spawn` / `run`**: Supports `--model` and `--speed` globally or per-task in the spec JSON, `--fallback-standard` (opt-in HTTP `403` failover from spot/router tiers to the direct `standard` model), `--base-ref` for worktree creation, `--max-tokens` / `--temperature`, optional budgets (`--max-total-tokens`, `--max-tokens-per-task`, `--max-wall-sec`, or `budget` in spec JSON), and streaming progress (`--progress` human lines or `--json-events` NDJSON on `stderr`). Token budgets default to `0` (unlimited — rely on `max_turns` and `max_wall_sec` for normal runs); when `max_total_tokens` is set, workers share a dynamic run-wide atomic token pool rather than a rigid `1/N` split (use `--max-tokens-per-task` / `budget.max_tokens_per_task` for an explicit per-worker cap). Workers hitting `max_turns` or a token limit perform one graceful `finish`-only wrap-up turn so findings are preserved.
- **`steer`**: Resumes a persisted worker conversation and optionally switches model (`--model`) or speed tier (`--speed`) mid-session while preserving provenance (and supports `--fallback-standard`).
- **`diff` / `apply`**: `diff` outputs tracked patches plus `untracked_files`; `apply` validates (`--dry-run`) and cleanly applies both tracked patches and untracked new files into the target repo.
- **`cleanup`**: Removes worktrees and branches (`--keep-branch` retains branches, `--dry-run` previews actions, `--purge-state` also deletes `<state_dir>/<run_id>`).

All commands emit machine-readable JSON on `stdout` (except `--help` / `--version`) and human-readable errors / optional progress events on `stderr`. Persisted worker state (`meta.json`, `messages.json`, `provenance.json`, `result.json`) lives under `<state_dir>/<run_id>/<worker_name>/`, where default `<state_dir>` is `$FW_SWARM_STATE_DIR`, else `$XDG_STATE_HOME/fw-swarm`, else `.fw-swarm` (worktree runs warn if an in-repo state dir is not gitignored).

## Local Development & Verification

Requires Blood `v0.0.28` and Clang 16+:

```bash
blood check
blood test
blood lint
BLOOD_CPU=generic blood build --release -o dist/fw-swarm
./dist/fw-swarm --help
```

For local live testing (outside Remote Agents), export `FIREWORKS_API_KEY` in your shell before running `fw-swarm check-proxy`, `fw-swarm models`, or `fw-swarm resolve-model`.
