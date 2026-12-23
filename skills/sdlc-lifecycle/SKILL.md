---
name: sdlc-lifecycle
description: Start, resume, set up, check, or learn from a feature built with the Ai-SDLC lifecycle (superpowers brainstorming → writing-plans → subagent-driven-development → finishing, under 15 lifecycle rules). Use for "sdlc-lifecycle <feature request + Figma links>" to build a new feature, "sdlc-lifecycle resume" to continue one after a usage limit or a switch between Claude Code, OpenCode, Antigravity and Codex, "sdlc-lifecycle init" to set up a project, "sdlc-lifecycle doctor" to check one, "sdlc-lifecycle fix \"<issue>\"" to fix an issue found after handoff, and "sdlc-lifecycle learn [what was missed]" to turn a missed issue into a generalized, conflict-checked rule.
---

# SDLC lifecycle

**Project** = the output of `git rev-parse --show-toplevel` in the working directory. Every path below is relative
to it; there are no fixed paths. If the working directory is not inside a git repo, stop and say so.

**`<plugin>`** = the folder of the installed ai-sdlc plugin (two folders above this `SKILL.md`). How to find it in
each tool, and how skill names, subagents and todo lists map per tool: `references/tool-notes.md`.

**The rules.** `<project>/.ai-sdlc/lifecycle-rules.md` governs; it is the project copy of this plugin's
`references/lifecycle-rules.md` (its source), written by `init`. The rules take precedence over the superpowers
skills. Read the project copy before step 1; do not restate the rules, follow them. Rule numbers below refer to it.

Argument: `resume`, `init`, `doctor`, `learn`, `fix`, `dashboard`, `status`, `quick-fix`, `qa-only`, or `run` → that mode. Anything else → `start`; the argument is the feature request.

## Step tracker & IDE shortcuts

Use the short `ai-sdlc` command when it is on `PATH` (installed by `scripts/install.sh`); otherwise fall back to `node <plugin>/scripts/workflow.mjs` / `bash <plugin>/scripts/dashboard.sh`. The user never needs to type paths.

- `sdlc-lifecycle dashboard` → run `ai-sdlc dashboard` (or `bash <plugin>/scripts/dashboard.sh --open`).
- `sdlc-lifecycle status [<run>]` → run `ai-sdlc status --run <run>` (if omitted, list runs in `.ai-sdlc/runs/`).
- `sdlc-lifecycle quick-fix <bug>` → start the `quick-fix` workflow via the step tracker strictly in order.
- `sdlc-lifecycle qa-only [<feature>]` → start the `qa-only` workflow via the step tracker strictly in order.
- `sdlc-lifecycle run <workflow> <feature>` → start any built-in (`full-feature`, `quick-fix`, `qa-only`) or custom (`.ai-sdlc/workflows/*.json`) workflow strictly in order.

For every tracked run: `ai-sdlc start <workflow> --name <run> --feature <slug>` (auto-opens the live dashboard unless `--no-dashboard`), then strictly loop `ai-sdlc next --run <run>` → do the **one** returned step → `ai-sdlc done <step-id> --run <run> --summary "..."` until `kind: "finished"`. See `references/workflows.md`.

## Start checks (start and resume)

1. **Doctor.** Run `bash <plugin>/scripts/doctor.sh --tool <current tool>` from the project (`--tool` name per tool:
   see `references/tool-notes.md`), so other installed tools cannot block this one. It checks that superpowers
   7.0.2 is the only superpowers in this tool, that ai-sdlc is installed, and that `.ai-sdlc/` is complete and its
   `lifecycle-rules.md` stamp matches the plugin version.
   - `.ai-sdlc/` missing → offer `init` (this question is allowed; it comes before the design gate). Without
     `.ai-sdlc/` the lifecycle does not run.
   - `rules_stamp_current` or `managed_rules_current` FAIL (project rules older than the plugin) → offer
     `init --update`.
   - `ai_sdlc_files` FAIL whose hint is `init --update` (the project has `lifecycle-rules.md` but lacks the QA
     files) → offer `init --update`, as for `managed_rules_current`; a hint of `init` → offer `init`.
   - `plugin_older_than_project` INFO → the project was updated by a newer plugin in another tool; tell the user to
     update the ai-sdlc plugin in this tool, and continue.
   - Any other FAIL → stop, explain it as in `doctor` below.
   - INFO lines (e.g. `adb`/`emulator` not found, `TODO(user):` count) do not stop the run; note them.
2. **Project files (role-scoped reads).** Read `.ai-sdlc/lifecycle-rules.md` and `.ai-sdlc/profile.md` first, plus only the rule files needed for the current phase (`.ai-sdlc/rules/code-practices.md` and `.ai-sdlc/rules/figma-check.md` during design/plan; `.ai-sdlc/rules/test-environment.md`, `.ai-sdlc/rules/qa-check.md`, and `.ai-sdlc/qa-cases.md` during QA planning/execution). Pass **paths and concise role-scoped checklists** into every helper brief later (rule 7)—never dump all 53 KB of docs into every subagent. A `TODO(user):` that the feature needs is asked before the design gate, never guessed.
   For an Android project also read `<plugin>/reference/android-architecture.md` when designing or planning.

## start

3. **Start the tracked run & open the dashboard.** Run `ai-sdlc start full-feature --name <short-topic> --feature <short-topic>`
   (or `node <plugin>/scripts/workflow.mjs start full-feature --name <short-topic> --feature <short-topic>` if `ai-sdlc`
   is not on `PATH`). Do **not** pass `--no-dashboard` unless the user explicitly asks. This creates
   `.ai-sdlc/runs/<short-topic>/events.jsonl`, creates an isolated worktree at `.ai-sdlc/worktrees/<short-topic>`
   on `feature/<short-topic>` (when `useWorktree: true`, the default), and automatically launches and opens the live
   dashboard. If `worktreePath` is returned, perform **all** file edits, builds, git commits, **and** `.ai-sdlc/` writes (`specs/`, `plans/`, `qa/`, `runs/progress.md`, `runs/handoff-*.md`) directly inside `worktreePath`—never write specs/plans/QA files to the main repo or mirror-copy them with `cp` (`events.jsonl` stays managed by `ai-sdlc`).
   Then drive the run strictly via `ai-sdlc next --run <short-topic>` and `ai-sdlc done <step-id> --run <short-topic> --summary "..."`
   (never skip `done` or only check `status`). All artifacts live inside `.ai-sdlc/` (`specs/`, `plans/`, `qa/`, `runs/`).
4. **Clean project check** (rule 12). When running in an isolated worktree (`worktreePath` set), the worktree is already clean from `baseBranch` — verify it and continue. When running in-place (`useWorktree: false`), run `git status --porcelain --untracked-files=no`. If it prints anything, call `ai-sdlc wait clean-and-branch --run <short-topic> --question "..." --options "Build on top,Commit first,Separate worktree"`, show the list (and untracked files for information only), and wait for the user's choice; never stash, discard or mix silently:
   - **Build on top**: keep the changes and branch from them. Record their paths in the ledger as pre-existing;
     every implementer brief says to commit only its own files (`git commit -- <paths>`), every reviewer brief says
     to leave the pre-existing paths out, and the final report lists them separately.
   - **Commit them first**: the user commits; then continue.
   - **Separate worktree**: create one with superpowers:using-git-worktrees (or `ai-sdlc start --worktree`) and work there.
5. **Branch** (rule 11). Record the base branch and `feature/<short-topic>` in the design doc and ledger. When `useWorktree: false`, run `git switch -c feature/<short-topic>`. When `worktreePath` is active, `ai-sdlc start` already created `feature/<short-topic>` in `.ai-sdlc/worktrees/<short-topic>`.
6. **Run the lifecycle** under `.ai-sdlc/lifecycle-rules.md`, in order:
   1. superpowers:brainstorming (gate 1: the user approves the design doc at `.ai-sdlc/specs/<feature>-design.md`). With a Figma link, use the **`figma-bridge` MCP**
      (`get_design_context`, `save_screenshots`, `get_selection`, etc.) to export a full-board overview PNG to `.ai-sdlc/qa/<feature>/figma/board-overview.png` and map every
      section/frame to a screen (rule 4). Never suggest or fall back to a different Figma connector; if `figma-bridge` tools
      are missing, tell the user to run `scripts/install.sh` for this tool and restart it. Phrase every question in plain
      product/UI words. The design adds the Testable behaviours section (rule 13). Before asking for Gate 1 approval (or any clarifying question), run `ai-sdlc wait design --run <short-topic> --question "Approve design doc for <feature>?" --options "Approve,Request changes" --artifact "specs/<feature>-design.md"` so the dashboard alerts the user. After Gate 1 approval (via chat or dashboard), run `ai-sdlc done design --run <short-topic> --summary "..."`.
   2. superpowers:writing-plans (saving to `.ai-sdlc/plans/<feature>.md`), then the **isolated** QA-author dispatch (rule 13, always zero inherited history / `fork_turns: "none"` in Codex, saving to `.ai-sdlc/qa/<feature>/test-cases.md`); gate 2: run `ai-sdlc wait plan-and-tests --run <short-topic> --question "Approve implementation plan and QA test cases?" --options "Approve,Request changes" --artifact "plans/<feature>.md"` and present plan and test cases together for Gate 2 approval. Every UI task gets a visual-check step (rule 5). Execution method: subagent-driven,
      unless the user chose otherwise. After Gate 2 approval, run `ai-sdlc done plan-and-tests --run <short-topic> --summary "..."`.
   3. **Universal fresh-session phase boundary (`compact-*` steps).** At every `type: "compact"` step (`compact-after-plan`, `compact-after-implement`, `compact-after-review`), write the concise handoff note to `.ai-sdlc/runs/<short-topic>/handoff-*.md`, run `ai-sdlc done <step-id> --run <short-topic> --summary "..."` (which emits `phaseBoundary: true` and `resumePrompt`), print the single-line `resumePrompt`, and **STOP the current session/turn immediately**. Do **NOT** call `spawn_agent`, do **NOT** rely on `/compact` alone across phase transitions, and do **NOT** continue inside the current context window — start a fresh session for the next phase (works identically in Codex, Claude Code, OpenCode, and Antigravity).
   4. superpowers:subagent-driven-development: no questions from here (rules 1–3, 6, 7). Include each task's relevant `CP-nn` rules upfront in its implementer brief, and have Round 1 reviewers emit all failing `CP-nn` findings in one consolidated list (never cap or skip re-reviews when a real `FAIL` remains). Wait for subagents with long timeouts (`300000–600000 ms`) or completion notifications (never 45–60s polling loops). Save raw Figma JSON and long logs to disk and emit filtered `<2 KB` extracts to stdout. Use `uiautomator` XML/bounds checks for launch/tap debugging; inspect each final `[Figma | App]` screenshot pair once after the UI subagent finishes (plus one re-check only after a visual fix). Keep the controller out of inline `gradle`/`adb` debugging while a subagent is already running it. After its final review:
      the QA stage and fix loop (rules 13–14), then the report (`bash <plugin>/scripts/qa-report.sh
      .ai-sdlc/qa/<feature>`).
   5. superpowers:finishing-a-development-branch: the ending in rule 8.

## resume

1. Run the start checks.
2. Find the unfinished ledgers: `<project>/.ai-sdlc/runs/*/progress.md` whose plan still has a task, the final
   review, QA or finishing without a `complete` line; a ledger is unfinished while it lacks `QA: complete`.
   `fix` ledgers (`*-fix-*/progress.md`, one per fix run) without `QA: complete` are resumed in `fix` mode. Take
   the newest; if more than one is unfinished, ask which.
   The ledger's first line names the plan.
3. Follow superpowers:subagent-driven-development's resume rules: tasks with a `Task N: complete` line are done;
   continue at the first task without one. Never redo completed work. Keep the commit trailer the earlier tasks
   used (rule 9). The ledger lives in the project, so this works from any of the four tools.
4. If every task is complete, continue at the first stage without a ledger line, in order: final review → QA
   steps (rule 14; a QA round without its line is re-run; if paused with `QA: paused — ...`, re-run preflight and
   continue with the rule-14 fix if `fail` ids exist, else re-test the unblocked `not-run` and `blocked` ids in the
   next round) → finishing.

## fix

`sdlc-lifecycle fix "<issue>"` (screenshots or video welcome): an issue the user found after handoff (rule 15).
Resuming a `fix` ledger: continue at its first unfinished step and read `START` and `snapshot` from it; never
re-record `START`.

1. **Start checks** as above, but rule 12's clean-project check is skipped except for the user's own unstaged or
   unrelated edits, which are not the staged feature (rule 15). Find the feature the issue belongs to (its spec,
   plan and `.ai-sdlc/qa/<feature>/`); if more than one could match, ask which. Context also includes
   `backup/<branch>-<sha>`. The plan workspace is gone, so each fix run keeps its own ledger at
   `.ai-sdlc/runs/<feature>-fix-<ESC-nn>/progress.md`, where `ESC-nn` is the next free id in
   `.ai-sdlc/qa-log.md` (reserved now, written in step 3).
2. **Git start** (rule 15), before any fix: record `START = HEAD` and write `START: <sha>` into the fix ledger;
   then, if the feature is in the rule-8 state (staged), commit it as a snapshot. Write `snapshot: yes|no`.
3. **Log it.** Add `ESC-nn` to `.ai-sdlc/qa-log.md`: type, and which test case or check should have caught it. The
   QA-author (step 4) or the QA agent answers "missed because", not the user.
4. **Test case.** If no test case covers it, dispatch the QA-author's "after handoff" variant
   (`references/qa-author-prompt.md`): it appends one `TC-Ann` marked "added after handoff" (no gate; shown in the
   final message) and returns `TCS: added TC-Ann — missed because: <one line>`; copy that line into the `ESC-nn`
   entry's `missed because:`.
5. **Loop** under rule 14 for this issue (including Smart Pause if an external blocker stops preflight or leaves required TCs `not-run` after a QA round). Fix-mode QA rounds continue from the feature's highest round in
   `qa-results.jsonl` (next round = highest + 1, including the user-report line, which takes its own round
   number); the per-issue cap of 10 rounds is counted in the fix ledger. Every QA dispatch is preceded by the
   rule-13 preflight (build and install the current debug build, check the device). Carry the reopen counts from
   `qa-results.jsonl`; a user's "still same issue" is written as a `fail` line (`fix_commit` = the latest fix
   commit for that id) before the next fix, so the count is right; at 2 reopens → debug mode. The `Reopened:`
   field of the `ESC-nn` entry mirrors that count.
6. **Report.** After every round regenerate it: `bash <plugin>/scripts/qa-report.sh .ai-sdlc/qa/<feature>`.
7. **Git end** (rule 15): never reset below `START`; create the `backup/…` branch if missing (so a resumed run can
   repeat this step), `git reset --soft START`,
   unstage `.ai-sdlc/`; no push.
8. **Close.** Write `QA: complete (P pass, B blocked, K parked; rounds used R)` to the fix ledger. The final
   message lists the `ESC-nn` id, the `TC-Ann` added, the rounds used, the debug-mode root cause (if any), the
   parked items, the blocked TCs and the path of `.ai-sdlc/qa/<feature>/qa-report.html`.

## init

Run `bash <plugin>/scripts/init.sh [--template android|generic] [--update] [--yes]` from the project. It writes the
plugin-managed `.ai-sdlc/rules/code-practices.md`, `.ai-sdlc/rules/figma-check.md` and `.ai-sdlc/rules/qa-check.md`
(line 1 is a version stamp; they are replaced from the plugin on every run and never edited in the project),
copies the project-owned `.ai-sdlc/profile.md`, `.ai-sdlc/rules/test-environment.md`, `.ai-sdlc/qa-cases.md` and
`.ai-sdlc/qa-log.md` where missing, fills what it can read from the code
and leaves the rest as `TODO(user):`, writes `.ai-sdlc/lifecycle-rules.md` from the plugin, and adds the ai-sdlc
block to the project's `AGENTS.md`. `--update` refreshes `lifecycle-rules.md`, the `AGENTS.md` block and the three
managed rule files, and creates missing project files (including `qa-cases.md` and `qa-log.md`); it never
overwrites `profile.md`, `test-environment.md`, `qa-cases.md` or `qa-log.md`.
If the template is not clear from the project, ask the user (android or generic). Afterwards show the `updated`
and `TODO(user):` lines and run `doctor`. The user commits `.ai-sdlc/`.

## doctor

Run `bash <plugin>/scripts/doctor.sh` from the project: it checks every installed tool (`--tool <name>` checks only
that tool, `--project-only` skips the per-tool checks). For every
`FAIL` line, explain what it means and the fix (e.g. `ai_sdlc_files` → run `init`, or `init --update` when its hint says so; `rules_stamp_current` or
`managed_rules_current` → `init --update`; `superpowers_single_pinned` → reinstall with `<plugin>/scripts/install.sh` for that tool). Report
`INFO` lines without treating them as failures. Change nothing unless the user asks.

## learn

Manual-only mode (never auto-triggered during normal fixes). Turns a specific issue the harness missed into a generalized, conflict-checked rule:

1. **Identify the miss.** Use the argument passed to `learn` or the fix/correction just handled in this conversation. If neither gives enough context, ask in one short question what the harness missed; never guess.
2. **Generalize and check for conflicts.** Read `.ai-sdlc/lifecycle-rules.md`, `AGENTS.md`, the unresolved `.ai-sdlc/qa-log.md` entries (no `Became:` yet), the matching `.ai-sdlc/rules/*` file + `.ai-sdlc/profile.md`, and any relevant `SKILL.md` for that step:
   - Frame the fix for the general class of problems, not one screen or feature.
   - Check whether an existing rule already covers it, whether two rules/skills contradict each other (or a brief omitted the rule), and whether the new rule would conflict with anything existing. Prefer resolving the conflict or tightening an existing rule over adding a duplicate.
3. **Classify where it belongs.**
   - **One feature only:** note it in that feature's design doc (no rule file change).
   - **A QA miss** (rule 10): a generic one tightens or adds a `QA-nn` in the plugin's `qa-check.md` (the `Ai-SDLC` repo); an app-specific one becomes an `AR-nn` in the project's `.ai-sdlc/qa-cases.md`; one feature only goes in that feature's spec.
   - **A fact about this app only** (its tool enum, shared hosts, flavors, build or device setup): `<project>/.ai-sdlc/profile.md` or `rules/test-environment.md`.
   - **A rule (all projects):** the `Ai-SDLC` git source repo (`lifecycle-rules.md`, a skill, or `templates/`); a plugin release plus `init --update` in each project carries it everywhere. Never edit the installed plugin cache/vendor directory (`<plugin>` when installed as a cache), and never edit a project's plugin-managed `rules/code-practices.md`, `rules/figma-check.md` or `rules/qa-check.md`.
4. **Propose naturally and wait.** Present the **Problem**, any **Conflict or gap found** (when applicable), the **Generalized solution**, and **Where it belongs**, then ask the user before making any edits.
5. **Apply only after confirmation.**
   - *An app fact:* edit that project's `.ai-sdlc/profile.md` or `rules/test-environment.md` directly.
   - *An app-specific QA miss:* add the `AR-nn` to the project's `.ai-sdlc/qa-cases.md`.
   - *A `qa-log.md` entry:* fill its `Became:` field.
   - *A rule (`Ai-SDLC`):* if the working repo is `Ai-SDLC`, edit it locally and run `bash tests/run.sh`. If inside an app repo, ask for the local `Ai-SDLC` repo path (or output the ready-to-apply change if inaccessible). Never `git push` or cut a release unless the user explicitly asks to push/release (following `UPGRADE.md`).
