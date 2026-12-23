# Design: Yok-Style Persistent `tmux` Sessions for Ai-SDLC

**Size:** Small-medium (4 files: `scripts/workflow.mjs`, `scripts/dashboard.mjs`, `scripts/ai-sdlc`, `tests/run.sh`; zero new npm dependencies).

## Intent & Why
When a user runs `ai-sdlc start <workflow> --name <run> --prompt "..." --cli codex`, the CLI session currently starts directly inside their external shell via `spawnSync(..., { stdio: 'inherit' })`. Because the dashboard's embedded terminal only tracks in-memory PTYs created by `POST /api/terminals`, the browser dashboard cannot see or attach to that live CLI session.

This design adopts `yok`'s pattern: run every launched CLI session inside a named, detached `tmux` session so the browser dashboard, the user's terminal, and dashboard restarts all share the **same live session**.

## Goals / Non-Goals / Anti-Goals
- **Goals:**
  - `ai-sdlc start ... --cli <codex|claude|opencode>` starts the CLI inside a detached `tmux` session named `ai-sdlc-<run>` (sanitized, unique per run).
  - Record `tmuxSession` (and `cliTool`) in the `run.started` event in `events.jsonl`.
  - Always open the browser to `http://127.0.0.1:<port>/?run=<run>`, **even if the dashboard server is already running**.
  - The dashboard auto-selects `?run=<name>`, detects its live `tmux` session via `tmux has-session`, and attaches its embedded terminal pane via `tmux attach-session -t <session>`.
  - Add `ai-sdlc attach --run <name>` so users can attach from any external terminal to the exact same live session.
  - Closing the browser tab or restarting the dashboard does **not** kill the running CLI session.
  - Graceful fallback: if `tmux` is not installed, print a clear note and fall back to the current `spawnSync` behavior in the user's shell.
- **Non-Goals:**
  - Auto-killing running `tmux` sessions when the dashboard stops (the whole point is persistence).
  - Replacing manual `+ Codex` / `+ Claude` / `+ OpenCode` / `+ Shell` buttons in the dashboard.
  - Requiring `tmux` for users who don't pass `--cli`.
  - Changing the notify-only gate banner (`v1.9.7`).
- **Anti-Goals:**
  - Never interpolate raw user prompt text into a shell command string (always pass the short kickoff prompt referencing `request.md`, safely escaped/quoted).
  - Never spawn duplicate `tmux` attach PTYs for the same session inside the dashboard.
  - Never leave `dashboard.mjs` crashing when `tmux` is absent.

## Constraints
- Zero new npm dependencies — uses system `tmux` binary (already `3.8a` on this machine) and existing `node-pty` in `scripts/dashboard.mjs`.
- Must keep all existing `bash tests/run.sh` checks green.
- Must work cleanly for `codex`, `claude`, and `opencode`.

## Approaches Considered
1. **Yok-style persistent `tmux` sessions (Selected)** — start the CLI in a detached `tmux` session (`ai-sdlc-<run>`), attach from the dashboard PTY and/or `ai-sdlc attach --run <name>`. Survives browser closes and dashboard restarts; matches `yok` directly. Trade-off: requires `tmux` (with fallback if missing).
2. **Dashboard-only PTY (no `tmux`)** — `workflow.mjs` asks the dashboard server to spawn the CLI via `POST /api/terminals`. Rejected because restarting the dashboard kills the agent and users cannot attach from an external terminal.

## Components
1. **`scripts/workflow.mjs`**
   - Add small helpers: `hasTmux()`, `tmuxSessionName(runName)` (`ai-sdlc-<sanitized>`), `tmuxHasSession(sessionName)`, and `openBrowser(url)`.
   - In `cmdInit`:
     - When `--cli` is set and `hasTmux()` is true:
       - Launch the CLI detached inside `tmux new-session -d -s <session> -c <targetDir> <cmd>` (passing the short kickoff prompt pointing to `request.md` using safe shell quoting).
       - Record `tmuxSession` and `cliTool` in `run.started`.
       - Ensure dashboard is running, wait briefly for readiness if newly spawned, then **always** call `openBrowser('http://127.0.0.1:<port>/?run=<run>')`.
       - Print JSON summary (including `tmuxSession`, `attachCmd`, `dashboardUrl`) and exit cleanly.
     - When `--cli` is set and `hasTmux()` is false:
       - Log a warning to stderr (`tmux not found; running <cli> in current terminal instead`), open the dashboard URL, and fall back to existing `spawnSync`.
   - Add `cmdAttach(flags)`:
     - Reads `events.jsonl` for `--run <name>`, finds `tmuxSession` (or falls back to `ai-sdlc-<run>`), verifies it exists, and runs `spawnSync('tmux', ['attach-session', '-t', session], { stdio: 'inherit' })`.
   - In `cmdCleanup`:
     - If `state.tmuxSession` is still alive, report it in the output (do not force-kill without `--kill-session`, or leave explicit control to user).
2. **`scripts/dashboard.mjs`**
   - Fold `tmuxSession` and `cliTool` from `run.started` in `buildRunSummary()`.
   - Expose `tmuxSession` and `tmuxAlive` (checked via `tmux has-session -t <name>`) on `/api/runs`.
   - Extend `createTerminalSession()` / `POST /api/terminals` to support `tmuxSession`:
     - Validates `tmuxSession` with a strict safe pattern (`/^[a-zA-Z0-9._-]+$/`) and verifies `tmuxHasSession(tmuxSession)`.
     - Deduplicates: if an alive PTY in `ptySessions` is already attached to that `tmuxSession`, return it instead of spawning a second one.
     - Otherwise spawns `tmux attach-session -t <tmuxSession>` inside `node-pty` so the browser shows the exact live session.
   - Frontend:
     - Read `?run=<name>` from `window.location.search` on startup and select that run automatically.
     - When the selected run has `tmuxAlive === true`, automatically show the terminal dock and attach to that `tmuxSession` once (without re-opening if the user manually closes the tab during the same view).
     - Show a clear `Attach` / `Reattach` button on a run when its `tmuxSession` is alive but not currently open in a tab.
3. **`scripts/ai-sdlc`**
   - Forward `attach` to `node "$PLUGIN_DIR/scripts/workflow.mjs" attach "$@"`.
   - Add `attach --run <name>` to `show_help()`.
4. **`tests/run.sh`**
   - Verify `tmux` session helpers gracefully report status and verify `dashboard.mjs` serves `tmuxSession` / `tmuxAlive` fields on `/api/runs` and accepts `?run=<name>` cleanly (skipping live `tmux` spawn only if `tmux` is unavailable in the test environment).

## Left to Builder
- Exact single-quote shell escaping helper for the `tmux new-session` command string.
- Enabling `tmux set-option -t <session> mouse on` so scrolling works smoothly inside the browser terminal pane.
