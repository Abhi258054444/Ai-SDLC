<!-- ai-sdlc lifecycle rules v1.2.1 -->
# Ai-SDLC lifecycle rules

These rules govern every feature built with the `sdlc-lifecycle` skill. They take precedence over the superpowers
skills (using-superpowers: user instructions come first). This file is the plugin's source copy; `init` copies it to
`<project>/.ai-sdlc/lifecycle-rules.md`, and that project copy is what governs a project (the project's `AGENTS.md`
points to it). Do not edit the project copy by hand: change the plugin and run `init --update` (rule 10).

Terms: **project** = `git rev-parse --show-toplevel` of the working directory. **Ledger** =
`<project>/.superpowers/sdd/<plan>/progress.md`. **Rule files** = `<project>/.ai-sdlc/rules/*`.

1. **Two gates only.** Before design approval, brainstorming asks whatever it needs. After the plan is approved, run every task through the final review and finishing without asking anything; parked blockers (rule 3) are collected for the final report.
   Why: the user had to say "you have your plan, no need to ask, complete all tasks".
2. **Plan approval is the plan-first approval.** Approving the plan satisfies every "present a plan and wait for confirmation" rule in the user's global instruction files and in the rule files, for every task in the plan. Instructions there to run an analysis → verification → scrutiny loop, ask questions in between or publish the outcome (for example as an artifact) apply to the controller's messages to the user (gates and final report). Helper subagents return text only: no artifacts, no questions.
   Why: otherwise rule 1 and the user's global instructions contradict each other mid-run.
3. **Blockers are parked, not asked.** A missing API, missing credentials, a conflict with Figma or an environment limit (e.g. no device available, not enough account credits): write it in the ledger, finish everything else, list all blockers in the final report. Never fake a result to get past one.
   Why: one blocker must not stop the other tasks.
4. **Brainstorming maps Figma.** With a Figma link, list every frame (node id) and map it to an app screen (new / reused) before writing the design. Raise every difference from Figma as a question; never decide one silently.
   Why: a feature's design drifted from Figma in three places until the user corrected it.
5. **Every UI task has a visual check.** writing-plans gives each task that adds or changes a screen a final step that follows `.ai-sdlc/rules/figma-check.md` on the devices `.ai-sdlc/rules/test-environment.md` names (e.g. a phone and a tablet emulator).
   Why: the user had to ask for visual checks during planning.
6. **The controller sees the evidence.** Before marking a UI task complete, the controller opens every Figma/app screenshot pair itself. A helper's ✅ table is not evidence.
   Why: an agent approved a screen from a ✅ table that did not match Figma.
7. **Rule files in every brief.** Implementer briefs name `.ai-sdlc/rules/code-practices.md` (and `.ai-sdlc/rules/test-environment.md` when devices or builds are used). Reviewer briefs require one `CP-nn PASS|FAIL|N/A` line per rule. Visual checks fill in `.ai-sdlc/rules/figma-check.md`.
   Why: helpers only see what their brief gives them.
8. **Local commits, one code-only change set at the end.** Per-task commits stay (reviews and resume need them) on the feature branch only, never pushed. Finishing: run the tests, create `backup/<branch>-<short-sha>`, soft-reset to the base branch recorded at start, then unstage `docs/superpowers/` so spec, plan and screenshots stay on disk but out of the change set. Report; no merge/push/PR menu.
   Why: the user reviews everything at once and never wants a push.
9. **Resume in any tool.** A usage limit is not an end: the same or another tool (Claude Code, OpenCode, Antigravity) runs `sdlc-lifecycle` in `resume` mode, continues from the ledger, and keeps the commit trailer the earlier tasks used.
   Why: a feature had to be finished in a second tool after the first one hit its usage limit.
10. **Corrections become rules (manual `learn`).** When the user invokes `sdlc-lifecycle learn`, generalize the missed issue, check relevant rules/skills for contradictions or duplicates (prefer tightening or resolving existing rules over adding new ones), and explain the **Problem**, any **Conflict or gap found**, the **Generalized solution**, and **Where it belongs** before editing anything. A rule goes in the `Ai-SDLC` plugin source repo (never the installed plugin cache, and never pushed/released without explicit user approval); `init --update` carries it into each project's plugin-managed `rules/code-practices.md` / `rules/figma-check.md`, which are never edited in a project. A fact about one app goes in that project's `.ai-sdlc/profile.md` or `rules/test-environment.md`. Decisions about one feature go in that feature's design doc, not in rule files.
    Why: a generalized fix made once in the right place prevents repeat misses without noisy mid-work prompts or conflicting rules.
11. **Workspace: in place.** Work in the project folder on a new branch `feature/<topic>` created from the branch checked out at start; record that branch as the base. Do not create a git worktree unless chosen under rule 12. (This is the stated preference superpowers:using-git-worktrees looks for.)
    Why: a second folder needs its own build setup (SDK, Gradle, emulators).
12. **Project not clean at start.** If `git status --porcelain --untracked-files=no` shows changes when a feature starts, stop before brainstorming, list them (untracked files are shown for information only) and ask: build on top, commit them first (the user does it), or separate worktree. Never stash, discard or mix silently. With build on top, record the pre-existing paths in the ledger: implementers commit only their own files (`git commit -- <paths>`), reviewers leave the recorded paths out of their review, and the final report lists them apart from the feature's changes.
    Why: unreviewed work must not be hidden or mixed into a new feature.
