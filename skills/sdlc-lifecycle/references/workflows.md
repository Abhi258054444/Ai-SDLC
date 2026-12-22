# Workflow Runner & Custom Workflows

`Ai-SDLC` includes a simple step tracker modeled after `yok`'s `init` → `next` → `done` pattern. It works in **Claude Code, OpenCode, Antigravity, and Codex** with no background server and no extra dependencies.

`scripts/install.sh` installs a short **`ai-sdlc`** command at `~/.local/bin/ai-sdlc` so you never have to type `node`, `bash`, or plugin folder paths. (If `ai-sdlc` is not installed yet, you can still use `node <plugin>/scripts/workflow.mjs` directly.)

## IDE Chat Shortcuts (No Paths Needed)

| Say in IDE chat | What happens |
|---|---|
| `sdlc-lifecycle quick-fix <bug>` | Runs the `quick-fix` workflow strictly in order |
| `sdlc-lifecycle qa-only` | Runs the `qa-only` workflow and builds the HTML report |
| `sdlc-lifecycle run <workflow> <feature>` | Runs any built-in or custom workflow strictly in order |
| `sdlc-lifecycle dashboard` | Opens the live project dashboard |
| `sdlc-lifecycle status` | Shows progress for your run |

## Built-in Workflows

| Name | When to use |
|---|---|
| `full-feature` | Full 15-rule SDLC lifecycle (design, plan + tests, build, review, QA loop, report, finish). |
| `quick-fix` | Small, clear bug fixes (diagnose, fix, review, verify, finish). Skips design and plan. |
| `qa-only` | Run QA checks and build the HTML report only. |

List everything available (including your project's custom workflows):

```bash
ai-sdlc list
```

## One Folder: `.ai-sdlc/`

Everything the workflow runner creates stays inside **`.ai-sdlc/`** — no scattered `.superpowers/` or `docs/` folders:

```text
.ai-sdlc/
├── config.json                    # Project settings (baseBranch, branchPrefix, useWorktree, defaultWorkflow, dashboardPort)
├── runs/<run-name>/events.jsonl   # Step tracker progress log
├── worktrees/<run-name>/          # Optional isolated git worktree (--worktree)
├── specs/<feature>-design.md      # Design doc (Gate 1)
├── plans/<feature>.md             # Implementation plan (Gate 2)
├── qa/<feature>/                  # Test cases, results, and HTML report
└── workflows/                     # Your custom workflow files
```

## How the Step Tracker Keeps Runs on Track

1. **Start a run (auto-opens the dashboard unless `--no-dashboard`):**
   ```bash
   ai-sdlc start full-feature --name my-feature --feature my-feature
   ```
   Creates `.ai-sdlc/runs/my-feature/events.jsonl` to record every step.
2. **Ask for the next step:**
   ```bash
   ai-sdlc next --run my-feature
   ```
   Prints the **one** step to do right now (with its title, instructions, required files, and exact `done` command).
3. **Complete the step (proof is checked automatically):**
   ```bash
   ai-sdlc done <step-id> --run my-feature --summary "Done."
   ```
   - Cannot skip ahead — `done` refuses steps that are not active.
   - If a step lists `requireFiles` or `verifyCmd`, `done` **fails** until those files exist and the check passes.
   - For retry loops (`maxRounds > 1`), pass `--status fail` to send the workflow into the next round.
4. **Check progress anytime:**
   ```bash
   ai-sdlc status --run my-feature
   ```

## Isolated Worktrees (Like `yok`)

Pass `--worktree` to `start` so the run works in its own git branch inside `.ai-sdlc/worktrees/<run-name>/` without touching your main folder:

```bash
ai-sdlc start full-feature --name my-feature --feature my-feature --worktree
```

- Every `next` reply includes `worktreePath`, `branch`, and `baseBranch`.
- `requireFiles` and `verifyCmd` are checked inside the worktree automatically.
- When you are done with the run, remove the worktree safely with:
  ```bash
  ai-sdlc cleanup --run my-feature
  ```

## Safe Compact Steps (No Quality Loss)

`full-feature` includes `type: "compact"` steps right at clean phase boundaries (matching `yok`):
- **After planning** (before building)
- **After building** (before final review)
- **After final review** (before QA loop)

Each compact step saves a short handoff note inside `.ai-sdlc/runs/<run-name>/handoff-*.md` listing the exact `keep` facts (approved plan, branch, changed files, Figma map, blockers) **before** compacting the chat. That clears old noise while guaranteeing zero lost decisions.

## Live Project Dashboard

See all tasks/runs, which stage is running, live elapsed time per stage, total time, and preview all artifacts inside `.ai-sdlc/` (design doc, plan, handoff notes, test cases, QA report, screenshots, and logs):

```bash
ai-sdlc dashboard
```

Options:
- `--port 4321` — pick a different local port
- `--project <dir>` — point at another project folder
- `--no-open` — start the server without opening the browser tab
- Starting a run with `ai-sdlc start` automatically starts and opens the dashboard unless you pass `--no-dashboard` (or set `"autoOpenDashboard": false` in `.ai-sdlc/config.json`)
- Runs strictly on `127.0.0.1` and only serves files inside `.ai-sdlc/`

## Create Your Own Custom Workflow (3 Steps)

1. Copy any file from `<plugin>/workflows/` into your project's `.ai-sdlc/workflows/my-workflow.json`.
2. Edit `name`, `description`, and `steps` (each step supports `id`, `title`, `instructions`, and optional `type` (`"step"` or `"compact"`), `keep`, `dependsOn`, `requireFiles`, `verifyCmd`, `maxRounds`, `allowFailure`).
3. Validate it:
   ```bash
   ai-sdlc verify .ai-sdlc/workflows/my-workflow.json
   ```

If a project workflow has the same `name` as a built-in one, the project copy wins automatically.
