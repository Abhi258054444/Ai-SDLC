# Universal Phase Boundary & Simple Token Counter Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace leaky in-session compaction/subagent-spawning with a universal fresh-session phase boundary across all CLIs/tools (`codex`, `claude`, `opencode`, `antigravity`), add minimal 4-number token telemetry to the dashboard, and apply zero-quality-loss prompt guardrails from the `redeem-offer` audit.

**Architecture:** `scripts/workflow.mjs` becomes the single source of truth for phase boundaries: when `ai-sdlc done` completes a `type: "compact"` step, it emits `phaseBoundary: true`, `handoffFile`, `nextStepId`, and a one-line `resumePrompt` so the current session exits cleanly and the next phase starts fresh at ~15K tokens (never relying on `/compact` or parent-polling `spawn_agent`). `scripts/dashboard.mjs` parses existing Codex/Claude JSONL session files to display 4 plain numbers (`Total`, `Cached / Uncached`, `Output`, `Polls`) with zero charts or complex alerting. Workflow and skill docs enforce long waits, observation masking, XML launch debugging, and upfront `CP-nn` checklists without capping reviews.

**Tech Stack:** Node.js (`.mjs`), Bash (`tests/run.sh`), JSON (`workflows/full-feature.json`), Markdown (`skills/sdlc-lifecycle/SKILL.md`).

**Spec:** [redeem-offer-lifecycle-audit.md](file:///Users/obmac-17/.gemini/antigravity/brain/e0fcd549-3ccf-434a-beec-5c09e30b9473/redeem-offer-lifecycle-audit.md)

## Global Constraints

- **Zero quality loss:** Never cap/skip review rounds when a `FAIL` remains, never drop relevant `CP-nn` rules, never skip final `[Figma | App]` visual inspection, and never strip `keep` fields from `handoff-*.md`.
- **Tool-agnostic:** The `compact-*` phase boundary must work identically for `codex`, `claude`, `opencode`, and `antigravity` without depending on tool-specific `/compact` commands or `spawn_agent`.
- **Keep telemetry simple:** Display only 4 plain counters (`Total`, `Cached / Uncached`, `Output`, `Polls`), showing `—` when a tool's session log lacks usage fields. No charts, no new database, no complex alerting engine.
- **Zero new npm dependencies.**

## Review Focus

1. `ai-sdlc done` on a `type: "compact"` step that is the **last** step in a workflow (`nextStepId: null`) must still emit `phaseBoundary: true` without throwing.
2. `ai-sdlc done` on a regular `type: "step"` step must keep its exact existing JSON response shape (no `phaseBoundary` field added).
3. `readSessionTokenStats` on malformed JSONL lines, empty files, or logs with no `token_count` / `usage` entries must return `null` cleanly instead of crashing the dashboard.
4. `readSessionTokenStats` for Claude logs must sum `input_tokens`, `cache_read_input_tokens`, and `output_tokens` only when present, and never miscount `wait_agent` if the field is absent (`polls: 0`).
5. `dashboard.mjs` UI rendering when `stats` is `null` (e.g., empty or unsupported CLI log) must show `—` cleanly without `NaN` or `undefined`.

---

## File Structure

- Modify: `scripts/workflow.mjs` — emit `phaseBoundary`, `handoffFile`, `nextStepId`, and `resumePrompt` in `cmdDone` when `step.type === 'compact'`.
- Modify: `scripts/dashboard.mjs` — add minimal `readSessionTokenStats(file, tool)` helper and render the 4 counters (`Total`, `Cached / Uncached`, `Output`, `Polls`) in session rows.
- Modify: `workflows/full-feature.json` — update all 3 `compact-*` step instructions to stop immediately after `ai-sdlc done`, and tighten `implement` instructions (long wait timeouts, XML launch debugging, observation masking, upfront `CP-nn` checklist + consolidated Round 1 review).
- Modify: `skills/sdlc-lifecycle/SKILL.md` — mirror the universal fresh-session phase boundary rule and zero-quality-loss prompt rules.
- Modify: `tests/run.sh` — add focused tests covering `phaseBoundary` output on `compact` vs normal steps, last-step boundary safety, and `readSessionTokenStats` parsing/fallback.

---

### Task 1: Emit Universal Phase Boundary From `ai-sdlc done`

**Files:**
- Modify: `scripts/workflow.mjs:835-855`
- Test: `tests/run.sh`

**Interfaces:**
- Consumes: `step` (`type`, `requireFiles`), `check.workflow`, `state` (after `step.completed`), `runName`, `round`
- Produces (JSON stdout of `ai-sdlc done <compact-step> --status pass`):
  ```json
  {
    "ok": true,
    "run": "<run>",
    "stepId": "<stepId>",
    "status": "pass",
    "round": 1,
    "phaseBoundary": true,
    "handoffFile": ".ai-sdlc/runs/<run>/handoff-after-plan.md",
    "nextStepId": "implement",
    "resumePrompt": "sdlc-lifecycle Resume run --run <run> from implement reading ONLY .ai-sdlc/runs/<run>/handoff-after-plan.md."
  }
  ```
  (When `step.type !== 'compact'`, output is unchanged. When no next step remains, `nextStepId` is `null` and `resumePrompt` is `null`.)

- [ ] **Step 1: Add failing test in `tests/run.sh`**

Test that completing a `type: "compact"` step emits `"phaseBoundary": true`, `"handoffFile"`, `"nextStepId"`, and `"resumePrompt"`, while completing a regular `type: "step"` omits `"phaseBoundary"`. Also test completing a `compact` step when it is the final step (`nextStepId: null`, `resumePrompt: null`).

- [ ] **Step 2: Run `tests/run.sh` to verify the new test fails**

Run: `bash tests/run.sh`
Expected: FAIL on missing `phaseBoundary` field.

- [ ] **Step 3: Update `cmdDone` in `scripts/workflow.mjs`**

Right after `appendEvent(..., { type: 'step.completed', ... })`:
- If `step.type === 'compact'`:
  - Re-fold state with the newly completed event (or read `events` + the new event) and call `pickNextStep(check.workflow, nextState)`.
  - Compute `handoffFile = (step.requireFiles && step.requireFiles[0]) ? expandTemplate(step.requireFiles[0], state.vars) : null`.
  - Compute `skillPrefix = state.cliTool === 'claude' ? '/ai-sdlc:sdlc-lifecycle' : 'sdlc-lifecycle'`.
  - Compute `nextStepId = next && next.kind === 'step' ? next.step.id : null`.
  - Compute `resumePrompt = nextStepId && handoffFile ? `${skillPrefix} Resume run --run ${runName} from ${nextStepId} reading ONLY ${handoffFile}.` : null`.
  - Include `phaseBoundary: true, handoffFile, nextStepId, resumePrompt` in the JSON output.
- Else keep the exact existing `printJson({ ok: true, run: runName, stepId, status: 'pass', round })`.

- [ ] **Step 4: Run `bash tests/run.sh` to verify PASS**

Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add scripts/workflow.mjs tests/run.sh
git commit -m "feat: emit universal phaseBoundary metadata on compact steps"
```

---

### Task 2: Add Simple 4-Number Token Counter to `dashboard.mjs`

**Files:**
- Modify: `scripts/dashboard.mjs:620-715` (session discovery + compact inline HTML display)
- Test: `tests/run.sh` (unit-check via `node -e` against fixture JSONL)

**Interfaces:**
- Produces: `tokenStats` on each discovered session object (or `null` when unavailable):
  ```js
  { total: number, cached: number, uncached: number, output: number, polls: number }
  ```
- Exported/helper name: `readSessionTokenStats(raw, tool)` (takes JSONL string + `'codex' | 'claude'`, returns the object above or `null`).

- [ ] **Step 1: Write failing test in `tests/run.sh`**

Use `node` to feed minimal Codex and Claude JSONL fixtures plus an empty/malformed line fixture and verify:
- Codex fixture: extracts last `token_count.info.total_token_usage` (`input_tokens`, `cached_input_tokens`, `output_tokens`, `total_tokens`), computes `uncached = Math.max(0, input_tokens - cached_input_tokens)`, counts `response_item` `function_call` with `name === "wait_agent"` as `polls`.
- Claude fixture: sums `message.usage` (`input_tokens`, `cache_read_input_tokens`, `output_tokens`) when present; `polls: 0`.
- Empty/malformed fixture: returns `null` without throwing.

- [ ] **Step 2: Run test to verify it fails**

Run: `bash tests/run.sh`
Expected: FAIL (`readSessionTokenStats` missing or stats not attached).

- [ ] **Step 3: Implement `readSessionTokenStats(raw, tool)` and render the 4 counters in `scripts/dashboard.mjs`**

Attach `tokenStats: readSessionTokenStats(raw, 'codex' | 'claude')` during session scanning (already reading `raw` in memory — zero extra disk I/O!). Render a compact single-line summary inside each session row:
`Total: 14.3M · Cached/Uncached: 14.1M / 138K · Out: 21K · Polls: 51` (or `—` when `tokenStats` is `null`). Format numbers with a tiny `fmtTokens(n)` helper (`123`, `14.2K`, `1.3M`).

- [ ] **Step 4: Run `bash tests/run.sh` and `node --check scripts/dashboard.mjs`**

Expected: PASS and zero syntax errors.

- [ ] **Step 5: Commit**

```bash
git add scripts/dashboard.mjs tests/run.sh
git commit -m "feat: add simple 4-number token and poll counters to dashboard"
```

---

### Task 3: Update `full-feature.json` and `SKILL.md` With Verified Best Practices

**Files:**
- Modify: `workflows/full-feature.json`
- Modify: `skills/sdlc-lifecycle/SKILL.md`

**Interfaces:**
- Consumes: Task 1's `phaseBoundary` / `resumePrompt` output contract from `ai-sdlc done`.

- [ ] **Step 1: Update `compact-after-plan`, `compact-after-implement`, and `compact-after-review` in `workflows/full-feature.json`**

Replace `"ACTUALLY compact the conversation or start a fresh phase session"` with:
- Write `handoff-*.md` keeping every item in `keep`.
- Call `ai-sdlc done <step-id> --run {run} --summary "..."` (which returns `phaseBoundary: true` and `resumePrompt`).
- Print the single-line `resumePrompt` and **STOP the current session/turn immediately** (do **NOT** call `spawn_agent`, do **NOT** poll, and do **NOT** continue inside the current context window). Works identically in Codex, Claude Code, OpenCode, and Antigravity.

- [ ] **Step 2: Tighten `implement` in `workflows/full-feature.json`**

Add concise, zero-quality-loss guardrails:
- `wait_agent` / subagent waits must use `timeout_ms: 300000-600000` (never 45–60s polling loops).
- Observation masking: save raw Figma layout JSON / long logs to disk and emit filtered `<2 KB` extracts to stdout.
- Use `uiautomator` XML/bounds checks for launch/tap debugging; reserve `view_image` for final `[Figma | App]` composite pairs (plus one re-check after any visual fix).
- Include the task's relevant `CP-nn` rules upfront in each implementer brief, and require Round 1 reviewers to emit **all** failing `CP-nn` findings in one consolidated list (never cap or skip re-reviews when a real `FAIL` exists).

- [ ] **Step 3: Mirror the universal fresh-session boundary & guardrails in `skills/sdlc-lifecycle/SKILL.md`**

Update item 3 (`Real compaction boundary`) and item 4 (`subagent-driven-development`) in `SKILL.md` so all 4 tools follow the exact same rule as `full-feature.json`.

- [ ] **Step 4: Validate JSON and run full test suite**

Run: `node -e "JSON.parse(require('fs').readFileSync('workflows/full-feature.json','utf8'))" && bash tests/run.sh`
Expected: Valid JSON and all tests PASS.

- [ ] **Step 5: Commit**

```bash
git add workflows/full-feature.json skills/sdlc-lifecycle/SKILL.md
git commit -m "docs: enforce universal fresh-session phase boundaries and token guardrails"
```
