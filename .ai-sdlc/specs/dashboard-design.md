# Design: Ai-SDLC Live Project Dashboard

**Size:** Medium-small (self-contained local web page + `init.sh` / `doctor.sh` updates, zero new dependencies).

## Intent & Why
Give users and teammates a single, `yok`-style local browser dashboard for the current project so they can see:
- All runs/tasks and their status (`running`, `done`, `failed`/`blocked`)
- Which stage is currently running (with live elapsed timer)
- How much time each completed stage took (plus total run duration)
- All artifacts stored inside `.ai-sdlc/` (design specs, plans, handoff notes, test cases, QA report, screenshots/logs)

## Goals / Non-Goals / Anti-Goals
- **Goals:**
  - Single-project live dashboard reading `.ai-sdlc/` (`runs/`, `specs/`, `plans/`, `qa/`, `worktrees/`, `workflows/`).
  - Auto-updates every 3 seconds in the browser with no manual refresh.
  - Renders Markdown artifacts nicely inside the page, previews images/logs, and embeds/opens `qa-report.html`.
  - Automatic team setup: `scripts/init.sh` prepares the `.ai-sdlc/` subdirectories; `scripts/doctor.sh` checks `workflow.mjs`, `dashboard.mjs`, and `node`.
  - Zero external npm packages — pure built-in Node (`node:http`, `node:fs`, `node:path`) matching `scripts/qa-report.mjs`.
- **Non-Goals:**
  - Multi-project switcher (explicitly deferred — one project at a time).
  - Editing files or launching/stopping agents from the browser UI (read-only observer).
  - Remote hosting, login, or background daemon service.
- **Anti-Goals:**
  - Never expose files outside `<project>/.ai-sdlc/` (strict path traversal guard).
  - Never require teammates to run `npm install` or install Bun/Docker/databases.

## Approaches Considered
1. **Static HTML file (`.ai-sdlc/dashboard.html`)** — no server, like `qa-report.html`. Rejected because it requires manual refreshes and cannot render live running timers or formatted Markdown artifacts cleanly.
2. **Live local server (`scripts/dashboard.mjs` + `scripts/dashboard.sh`)** — *(Selected)* runs on `http://127.0.0.1:4321` (configurable with `--port`), reads `.ai-sdlc/runs/*/events.jsonl` live, serves a clean dark/light UI, renders Markdown/images/HTML artifacts safely, and stops cleanly when you press Ctrl-C.

## Components
1. **`scripts/dashboard.mjs`** — lightweight HTTP server with JSON endpoints:
   - `GET /` — self-contained dashboard UI (inline CSS/JS, no CDN needed).
   - `GET /api/runs` — list of all runs from `.ai-sdlc/runs/*/events.jsonl` with folded status, active step, per-step durations, total duration, branch/worktree info, and discovered artifacts inside `.ai-sdlc/`.
   - `GET /api/artifact?path=<rel-path>` — safely serves files strictly inside `<project>/.ai-sdlc/` (Markdown, JSON/JSONL, text/logs, PNG/JPG/WebP, MP4, HTML).
   - CLI flags: `--port <num>` (default `4321`), `--project <dir>` (default git root), `--open` (opens default browser on macOS/Linux).
2. **`scripts/dashboard.sh`** — thin wrapper matching `scripts/qa-report.sh`.
3. **`scripts/init.sh`** — ensures `.ai-sdlc/{workflows,runs,specs,plans,qa}` exist on `init` / `init --update` (without overwriting user files) and never creates `.superpowers/` or `docs/`.
4. **`scripts/doctor.sh`** — updates `node` INFO message to include the workflow tracker and dashboard, and adds `workflow_dashboard_ready` check verifying `scripts/workflow.mjs`, `scripts/dashboard.mjs`, and `scripts/dashboard.sh` are present (no breaking change to existing checks).
5. **Tests in `tests/run.sh`** — `check_dashboard` starts `dashboard.mjs` on a free port against a fixture project, verifies `/`, `/api/runs` (status + duration), `/api/artifact` (valid file + blocks `../` traversal), and cleanly stops the server.

## Security & Robustness
- Binds to `127.0.0.1` only (never exposed to the network).
- All artifact paths are resolved and checked to start with `<project>/.ai-sdlc/`.
- Handles empty projects (0 runs yet) with a friendly getting-started hint showing the `init` command.
- Skips corrupt JSONL lines gracefully instead of crashing.
