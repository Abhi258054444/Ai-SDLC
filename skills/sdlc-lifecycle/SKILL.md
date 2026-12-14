---
name: sdlc-lifecycle
description: Start, resume, set up, check, or learn from a feature built with the Ai-SDLC lifecycle (superpowers brainstorming → writing-plans → subagent-driven-development → finishing, under 12 lifecycle rules). Use for "sdlc-lifecycle <feature request + Figma links>" to build a new feature, "sdlc-lifecycle resume" to continue one after a usage limit or a switch between Claude Code, OpenCode and Antigravity, "sdlc-lifecycle init" to set up a project, "sdlc-lifecycle doctor" to check one, and "sdlc-lifecycle learn [what was missed]" to turn a missed issue into a generalized, conflict-checked rule.
---

# SDLC lifecycle

**Project** = the output of `git rev-parse --show-toplevel` in the working directory. Every path below is relative
to it; there are no fixed paths. If the working directory is not inside a git repo, stop and say so.

**`<plugin>`** = the folder of the installed ai-sdlc plugin (two folders above this `SKILL.md`). How to find it in
each tool, and how skill names, subagents and todo lists map per tool: `references/tool-notes.md`.

**The rules.** `<project>/.ai-sdlc/lifecycle-rules.md` governs; it is the project copy of this plugin's
`references/lifecycle-rules.md` (its source), written by `init`. The rules take precedence over the superpowers
skills. Read the project copy before step 1; do not restate the rules, follow them. Rule numbers below refer to it.

Argument: `resume`, `init`, `doctor` or `learn` → that mode. Anything else → `start`; the argument is the feature request.

## Start checks (start and resume)

1. **Doctor.** Run `bash <plugin>/scripts/doctor.sh --tool <current tool>` from the project (`--tool` name per tool:
   see `references/tool-notes.md`), so other installed tools cannot block this one. It checks that superpowers
   7.0.2 is the only superpowers in this tool, that ai-sdlc is installed, and that `.ai-sdlc/` is complete and its
   `lifecycle-rules.md` stamp matches the plugin version.
   - `.ai-sdlc/` missing → offer `init` (this question is allowed; it comes before the design gate). Without
     `.ai-sdlc/` the lifecycle does not run.
   - `rules_stamp_current` or `managed_rules_current` FAIL (project rules older than the plugin) → offer
     `init --update`.
   - `plugin_older_than_project` INFO → the project was updated by a newer plugin in another tool; tell the user to
     update the ai-sdlc plugin in this tool, and continue.
   - Any other FAIL → stop, explain it as in `doctor` below.
   - INFO lines (e.g. `adb`/`emulator` not found, `TODO(user):` count) do not stop the run; note them.
2. **Project files.** Read `.ai-sdlc/lifecycle-rules.md`, `.ai-sdlc/profile.md`, `.ai-sdlc/rules/code-practices.md`,
   `.ai-sdlc/rules/figma-check.md` and `.ai-sdlc/rules/test-environment.md` now; the rule-file paths go into every
   helper brief later (rule 7). A `TODO(user):` that the feature needs is asked before the design gate, never guessed.
   For an Android project also read `<plugin>/reference/android-architecture.md`.

## start

3. **Clean project check** (rule 12). Run `git status --porcelain --untracked-files=no`. If it prints anything, show
   the list (and, for information only, the untracked files) and ask the user to choose; never stash, discard or
   mix silently:
   - **Build on top**: keep the changes and branch from them. Record their paths in the ledger as pre-existing;
     every implementer brief says to commit only its own files (`git commit -- <paths>`), every reviewer brief says
     to leave the pre-existing paths out, and the final report lists them separately.
   - **Commit them first**: the user commits; then continue.
   - **Separate worktree**: create one with superpowers:using-git-worktrees and work there.
4. **Branch** (rule 11). Record the current branch as the base in the design doc and, later, in the ledger. Then
   `git switch -c feature/<short-topic>`. Work in this folder (no worktree unless chosen in step 3).
5. **Run the lifecycle** under `.ai-sdlc/lifecycle-rules.md`, in order:
   1. superpowers:brainstorming (gate 1: the user approves the design doc). With a Figma link, map every frame to
      a screen first (rule 4).
   2. superpowers:writing-plans (gate 2: the user approves the plan). Every UI task gets a visual-check step
      (rule 5). Execution method: subagent-driven, unless the user chose otherwise.
   3. superpowers:subagent-driven-development: no questions from here (rules 1–3, 6, 7).
   4. superpowers:finishing-a-development-branch: the ending in rule 8.

## resume

1. Run the start checks.
2. Find the unfinished ledgers: `<project>/.superpowers/sdd/*/progress.md` whose plan still has a task, the final
   review or finishing without a `complete` line. Take the newest; if more than one is unfinished, ask which.
   The ledger's first line names the plan.
3. Follow superpowers:subagent-driven-development's resume rules: tasks with a `Task N: complete` line are done;
   continue at the first task without one. Never redo completed work. Keep the commit trailer the earlier tasks
   used (rule 9). The ledger lives in the project, so this works from any of the three tools.
4. If every task is complete, continue at the final review or at finishing, whichever has no ledger line.

## init

Run `bash <plugin>/scripts/init.sh [--template android|generic] [--update] [--yes]` from the project. It writes the
plugin-managed `.ai-sdlc/rules/code-practices.md` and `.ai-sdlc/rules/figma-check.md` (line 1 is a version stamp;
they are replaced from the plugin on every run and never edited in the project), copies the project-owned
`.ai-sdlc/profile.md` and `.ai-sdlc/rules/test-environment.md` where missing, fills what it can read from the code
and leaves the rest as `TODO(user):`, writes `.ai-sdlc/lifecycle-rules.md` from the plugin, and adds the ai-sdlc
block to the project's `AGENTS.md`. `--update` refreshes `lifecycle-rules.md`, the `AGENTS.md` block and the two
managed rule files, and creates missing project files; it never overwrites `profile.md` or `test-environment.md`.
If the template is not clear from the project, ask the user (android or generic). Afterwards show the `updated`
and `TODO(user):` lines and run `doctor`. The user commits `.ai-sdlc/`.

## doctor

Run `bash <plugin>/scripts/doctor.sh` from the project: it checks every installed tool (`--tool <name>` checks only
that tool, `--project-only` skips the per-tool checks). For every
`FAIL` line, explain what it means and the fix (e.g. `ai_sdlc_files` → run `init`; `rules_stamp_current` or
`managed_rules_current` → `init --update`; `superpowers_single_pinned` → reinstall with `<plugin>/scripts/install.sh` for that tool). Report
`INFO` lines without treating them as failures. Change nothing unless the user asks.

## learn

Manual-only mode (never auto-triggered during normal fixes). Turns a specific issue the harness missed into a generalized, conflict-checked rule:

1. **Identify the miss.** Use the argument passed to `learn` or the fix/correction just handled in this conversation. If neither gives enough context, ask in one short question what the harness missed; never guess.
2. **Generalize and check for conflicts.** Read `.ai-sdlc/lifecycle-rules.md`, `AGENTS.md`, the matching `.ai-sdlc/rules/*` file + `.ai-sdlc/profile.md`, and any relevant `SKILL.md` for that step:
   - Frame the fix for the general class of problems, not one screen or feature.
   - Check whether an existing rule already covers it, whether two rules/skills contradict each other (or a brief omitted the rule), and whether the new rule would conflict with anything existing. Prefer resolving the conflict or tightening an existing rule over adding a duplicate.
3. **Classify where it belongs.**
   - **One feature only:** note it in that feature's design doc (no rule file change).
   - **A fact about this app only** (its tool enum, shared hosts, flavors, build or device setup): `<project>/.ai-sdlc/profile.md` or `rules/test-environment.md`.
   - **A rule (all projects):** the `Ai-SDLC` git source repo (`lifecycle-rules.md`, a skill, or `templates/`); a plugin release plus `init --update` in each project carries it everywhere. Never edit the installed plugin cache/vendor directory (`<plugin>` when installed as a cache), and never edit a project's plugin-managed `rules/code-practices.md` or `rules/figma-check.md`.
4. **Propose naturally and wait.** Present the **Problem**, any **Conflict or gap found** (when applicable), the **Generalized solution**, and **Where it belongs**, then ask the user before making any edits.
5. **Apply only after confirmation.**
   - *An app fact:* edit that project's `.ai-sdlc/profile.md` or `rules/test-environment.md` directly.
   - *A rule (`Ai-SDLC`):* if the working repo is `Ai-SDLC`, edit it locally and run `bash tests/run.sh`. If inside an app repo, ask for the local `Ai-SDLC` repo path (or output the ready-to-apply change if inaccessible). Never `git push` or cut a release unless the user explicitly asks to push/release (following `UPGRADE.md`).
