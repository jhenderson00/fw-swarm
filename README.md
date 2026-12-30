# `fw-swarm` (Blood `v0.0.28`)

A pure-`std` Blood worker runner that lets **Gemini Neon** (as orchestrator and verifier) fan out parallel **DeepSeek Flash (latest)** workers on **Fireworks AI** inside **Antigravity Remote Agents**.

## Architecture

- **Orchestrator / Verifier:** Gemini Neon in Antigravity Remote Agents (App **Remote** mode, `antigravity.google.com`, or `agy --remote-agent`).
- **Workers:** Parallel DeepSeek Flash coding/investigation agents executed by `fw-swarm` using Blood's `std.tasks.for_n_bounded` structured concurrency.
- **Auth & TLS:** Calls `curl` via `std.sys.Process` so Antigravity Remote Agents' `HTTPS_PROXY`, proxy CA certificates, and **Network Secrets** header injection work automatically without unaudited TLS code. When `FIREWORKS_API_KEY` is unset (the Remote Agents default), `fw-swarm` **omits** the `Authorization` header so Antigravity's egress proxy injects `Authorization: Bearer <secret>` for `api.fireworks.ai` cleanly.
- **Isolation:**
  - `read-only` mode exposes only `read_file`, `list_files`, `grep`, and `finish`, and refuses write/shell tool calls.
  - `worktree` mode creates an isolated `git worktree` and branch `fw-swarm/<run_id>/<worker_name>` per worker and confines file paths to the workspace root.
- **Testability:** Fireworks HTTP calls sit behind Blood's typed `FireworksApi` service (`CurlFireworksApi` live layer; mocked layers in `*_tests.blood`).

## Antigravity Remote Agent Setup

1. Confirm your **Network Secret** in **Settings > Environments > Network secrets**:
   - **Host:** `api.fireworks.ai`
   - **Auth:** Bearer token (`FIREWORKS_API_KEY`)
2. Attach the repo containing `.agents/environment.json` and `.agents/skills/fireworks-swarm/SKILL.md` to a **Remote** project (or upload `.agents/skills/fireworks-swarm/` under **Plugins > Skills > + Add Skill** so it is available across all Remote projects).
3. Inside the Remote session, verify proxy injection and model resolution:
   ```bash
   fw-swarm check-proxy
   fw-swarm resolve-model
   ```

## CLI Reference

```bash
fw-swarm --help
fw-swarm check-proxy [--base-url URL]
fw-swarm resolve-model [--base-url URL] [--timeout-sec S]
fw-swarm spawn --name NAME --brief TEXT [--repo PATH] [--mode read-only|worktree] [--model ID] [--run-id ID] [--max-turns N] [--timeout-sec S] [--state-dir DIR] [--base-url URL]
fw-swarm run --spec FILE [--model ID] [--max-parallel N] [--max-turns N] [--timeout-sec S] [--state-dir DIR] [--base-url URL]
fw-swarm steer --run RUN_ID --worker NAME --message TEXT [--max-turns N] [--timeout-sec S] [--state-dir DIR] [--base-url URL]
fw-swarm status --run RUN_ID [--state-dir DIR]
fw-swarm diff --run RUN_ID --worker NAME [--state-dir DIR]
fw-swarm cleanup --run RUN_ID [--worker NAME] [--state-dir DIR]
```

All commands emit machine-readable JSON on `stdout` and human-readable errors on `stderr`. Persisted worker state (`meta.json`, `messages.json`, `provenance.json`, `result.json`) lives under `<state_dir>/<run_id>/<worker_name>/` (default `.fw-swarm`).

## Local Development & Verification

Requires Blood `v0.0.28` and Clang 16+:

```bash
blood check
blood test
blood lint
BLOOD_CPU=generic blood build --release -o dist/fw-swarm
./dist/fw-swarm --help
```

For local live testing (outside Remote Agents), export `FIREWORKS_API_KEY` in your shell before running `fw-swarm check-proxy` or `fw-swarm resolve-model`.
