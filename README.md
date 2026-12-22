# Ai-SDLC

An installable AI-native software development lifecycle plugin for **Claude Code**, **OpenCode**, **Antigravity**, and **Codex**, built on [superpowers](https://github.com/obra/superpowers) (pinned at `v7.0.2`).

It packages the `sdlc-lifecycle` skill (with 15 lifecycle rules covering brainstorming, planning, subagent-driven implementation, visual checks, a QA stage, and clean local finishing), Android testing skills and architecture reference, and per-project templates (`.ai-sdlc/`).

## Install

Prerequisites: `git`, `node`, and the CLI for each AI tool you use (`claude`, `opencode`, `agy`, `codex`). On macOS, if `opencode` is not on `PATH`, the scripts also check `/Applications/OpenCode.app/Contents/Resources/opencode-cli`.

### Automated install (recommended)

Clone this repository and run `scripts/install.sh`. Every user-level change prints the exact command and asks `[y/N]` unless `--yes` is passed; `--dry-run` prints commands without changing anything.

```bash
git clone https://github.com/Abhi258054444/Ai-SDLC.git
cd Ai-SDLC

# Preview what will run
bash scripts/install.sh --dry-run all

# Install for all detected tools (or pass: claude | opencode | antigravity | codex)
bash scripts/install.sh all
```

To skip interactive prompts:

```bash
bash scripts/install.sh --yes all
```

### Claude Code

`scripts/install.sh claude` runs from `$HOME` so project settings do not override user scope:

```bash
claude plugin marketplace add Abhi258054444/Ai-SDLC
claude plugin install ai-sdlc@ai-sdlc
claude plugin install superpowers@ai-sdlc
claude plugin disable superpowers@claude-plugins-official
```

Disabling `superpowers@claude-plugins-official` ensures only the pinned `superpowers@ai-sdlc` (`7.0.2`) is active across your projects.

### OpenCode

`scripts/install.sh opencode` adds the pinned Git specs to your global OpenCode config (removing any other `obra/superpowers` ref or `ai-sdlc` version first):

```bash
opencode plugin add superpowers@git+https://github.com/obra/superpowers.git#v7.0.2
opencode plugin add ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.7
```

### Antigravity

`scripts/install.sh antigravity` clones both repositories at their release tags into `$HOME/.ai-sdlc/vendor/`, replaces any unpinned marketplace `superpowers`, and installs both local clones:

```bash
git clone --branch v7.0.2 --depth 1 https://github.com/obra/superpowers.git "$HOME/.ai-sdlc/vendor/superpowers-7.0.2"
agy plugin uninstall superpowers   # if a marketplace copy is installed
agy plugin install "$HOME/.ai-sdlc/vendor/superpowers-7.0.2"

git clone --branch v1.9.7 --depth 1 https://github.com/Abhi258054444/Ai-SDLC.git "$HOME/.ai-sdlc/vendor/ai-sdlc-1.9.7"
agy plugin install "$HOME/.ai-sdlc/vendor/ai-sdlc-1.9.7"
```

### Codex

`scripts/install.sh codex` adds the `ai-sdlc` marketplace and installs both plugins from it (with `superpowers` pinned to `v7.0.2`):

```bash
codex plugin marketplace add Abhi258054444/Ai-SDLC
codex plugin add ai-sdlc@ai-sdlc
codex plugin add superpowers@ai-sdlc
```

For subagent dispatch inside Codex, enable multi-agent support in `~/.codex/config.toml`:

```toml
[features]
multi_agent = true
```

### Verify installation

From inside any initialized project repository, run:

```bash
bash /path/to/Ai-SDLC/scripts/doctor.sh --tool claude   # or opencode | antigravity | codex
```

## Start a feature

Open your AI tool inside your project repository and invoke `sdlc-lifecycle` with your feature request (and any Figma links):

- **Claude Code:** `/ai-sdlc:sdlc-lifecycle <feature request + Figma links>`
- **OpenCode / Antigravity / Codex:** ask the agent to run `sdlc-lifecycle <feature request + Figma links>`

What happens:
1. **Start checks:** runs `doctor.sh --tool <current tool>` (verifies pinned `superpowers` `7.0.2`, `ai-sdlc`, and `.ai-sdlc/` with a current `lifecycle-rules.md` stamp) and reads `.ai-sdlc/` project files.
2. **Clean repo check:** if tracked files have uncommitted changes, stops and lets you choose to build on top (isolating pre-existing paths), commit first, or use a separate worktree.
3. **Branch:** records the current branch as the base and switches to `feature/<short-topic>` in place.
4. **Lifecycle:** runs `brainstorming` (Gate 1: design doc approval, mapping Figma frames first) → `writing-plans` (Gate 2: plan and test-case approval, adding visual-check steps to UI tasks) → `subagent-driven-development` (runs all tasks without asking, parks blockers in the ledger) → QA run and fix loop (see **QA and fix mode**) → `finishing-a-development-branch` (runs tests, creates `backup/<branch>-<short-sha>`, soft-resets to the base branch, and unstages `docs/superpowers/` so you review one clean local code-only change set).

## Resume

If a run hits a usage limit or you want to switch between Claude Code, OpenCode, Antigravity, and Codex mid-feature, open the project in any of the four tools and invoke:

- **Claude Code:** `/ai-sdlc:sdlc-lifecycle resume`
- **OpenCode / Antigravity / Codex:** ask the agent to run `sdlc-lifecycle resume`

Because progress lives in the project's ledger (`<project>/.superpowers/sdd/<plan>/progress.md`), any tool can pick up at the first task without a `complete` line (or at final review / finishing) while preserving the earlier commit trailer.

## Set up a project

Initialize a repository once so `.ai-sdlc/` and `AGENTS.md` are tracked alongside your code:

- From the tool: `/ai-sdlc:sdlc-lifecycle init` (or ask the agent to run `sdlc-lifecycle init`)
- Or directly from the terminal inside `<project>`:

```bash
bash /path/to/Ai-SDLC/scripts/init.sh [--template android|generic] [--yes]
```

What `init.sh` does:
- Auto-detects `android` if `settings.gradle*` and `app/build.gradle*` exist (otherwise asks `android` or `generic`, or picks `generic` with `--yes`).
- Writes the plugin-managed `.ai-sdlc/rules/code-practices.md`, `.ai-sdlc/rules/figma-check.md` and `.ai-sdlc/rules/qa-check.md` (version-stamped; replaced from the plugin on every run, so change rules in this repo, not in the project). Copies the project-owned `.ai-sdlc/profile.md`, `.ai-sdlc/rules/test-environment.md`, `.ai-sdlc/qa-cases.md` and `.ai-sdlc/qa-log.md` only where missing (never overwritten). For Android, it reads `applicationId`, `productFlavors`, Gradle debug tasks, and AVDs from `emulator -list-avds`, leaving anything unknown as `TODO(user): ...`.
- Writes `.ai-sdlc/lifecycle-rules.md` from the plugin (version-stamped).
- Adds or updates the `<!-- ai-sdlc:start -->` ... `<!-- ai-sdlc:end -->` pointer block in `AGENTS.md` (and appends `@AGENTS.md` to an existing `CLAUDE.md` that lacks it).

Review any `TODO(user):` lines printed at the end, fill them in, verify with `doctor`, and commit `.ai-sdlc/` and `AGENTS.md` (plus `CLAUDE.md` if modified) to your project repo.

## QA and fix mode

After the whole-branch review, the lifecycle tests the feature on real emulators before finishing. Phases:

1. Start checks (also reads `qa-check.md` and `qa-cases.md`)
2. Brainstorm and design (Gate 1; the design doc gets a "Testable behaviours" section)
3. Plan and test cases (Gate 2)
4. Subagent-driven-development setup
5. Build each task (with per-task visual checks)
6. Final whole-branch review
7. QA run and QA fix loop
8. Final verification (unit tests, build, lint on the post-QA code)
9. QA report
10. Finishing (the workspace is deleted only after `QA: complete`)
11. You test it; use `fix` mode for anything missed, then `learn`

**What you approve at Gate 2:** the plan and the test cases. The test cases are written by a fresh QA-author agent, before any code, from the design doc, Figma frames and API docs only.

**The loop:** the QA agent runs every test case (TC), the standing checks (`QA-13`…`QA-18`) and the app regression cases (`AR-nn`), on the phone first and then the tablet (one emulator at a time), recording a video, a screenshot and a log per test case per device. If an external blocker (such as missing credits, API, or device) remains after trying documented setup steps, QA pauses at preflight (when nothing can run) or right after the round (`QA: paused`) and asks you once to unblock before continuing. All failures of a round go to one fix agent, then a scoped review, then QA re-tests them. Maximum 10 rounds. When every P1/P2 case passes, QA does one full re-run. Items still open at round 10 are parked and listed for you.

**Debug mode:** an issue reopened twice switches to debug mode: capture logcat first, reproduce, read the log, find the root cause, then fix.

**Report:** `docs/superpowers/qa/<feature>/qa-report.html`, built by a script with no model tokens (needs `node`):

```bash
bash /path/to/Ai-SDLC/scripts/qa-report.sh docs/superpowers/qa/<feature>
```

Open the file locally in your browser. Videos sit next to it in `videos/`, and the Figma reference images in `figma/`.

**`fix` mode:** when you find a problem after handoff, run `sdlc-lifecycle fix "<issue>"` (Claude Code: `/ai-sdlc:sdlc-lifecycle fix "<issue>"`; screenshots or video welcome). It logs an `ESC-nn` entry in `.ai-sdlc/qa-log.md`, adds a `TC-Ann` test case if none covers the issue, runs the same fix and QA loop, and ends with the feature staged again for your review (nothing is pushed). Saying "still same issue" counts as a reopen, so two of them trigger debug mode.

**`learn` and `qa-log.md`:** `sdlc-lifecycle learn` reads the unresolved `qa-log.md` entries and turns each into a `QA-nn` standing check (in this plugin), an `AR-nn` regression case (in the project's `.ai-sdlc/qa-cases.md`), or a note in that feature's design doc.

## New teammate

If your team's repository already has `.ai-sdlc/` and `AGENTS.md` committed:

1. Install `ai-sdlc` and pinned `superpowers` `v7.0.2` for your tool(s) using the **Install** steps above (`git clone https://github.com/Abhi258054444/Ai-SDLC.git` and `bash Ai-SDLC/scripts/install.sh <claude|opencode|antigravity|codex|all>`).
2. Open the project repository in your AI tool (no need to re-run `init`).
3. Verify the setup by running `sdlc-lifecycle doctor` in your tool or from the terminal inside the project:
   ```bash
   bash /path/to/Ai-SDLC/scripts/doctor.sh
   ```
4. **Optional Android tools:** `doctor.sh` reports `adb`, `emulator` and `node` as `INFO` lines. `adb` and `emulator` are not required unless you are building or visually verifying Android tasks on devices/emulators; `node` is needed to build the QA report.

## Where to change rules

Use `sdlc-lifecycle learn [what was missed]` after fixing a missed check to generalize it, check for rule conflicts, and propose where to put it (asks before editing):

- **Facts about one app** (test/build commands, devices, app profile): edit `<project>/.ai-sdlc/rules/test-environment.md` or `<project>/.ai-sdlc/profile.md` and commit them in that project's repository. App-specific QA regression cases (`AR-nn`) go in the project-owned `<project>/.ai-sdlc/qa-cases.md`. There are no project-only rules: `code-practices.md`, `figma-check.md` and `qa-check.md` are plugin-managed.
- **For all projects** (the 15 lifecycle rules, templates, `sdlc-lifecycle` or Android skills): edit this `Ai-SDLC` repository (`skills/sdlc-lifecycle/references/lifecycle-rules.md`, `templates/`, or `skills/`), release a new version (see [UPGRADE.md](UPGRADE.md)), and run `sdlc-lifecycle init --update` (or `bash <plugin>/scripts/init.sh --update`) in each project. Never edit `<project>/.ai-sdlc/lifecycle-rules.md`, `rules/code-practices.md`, `rules/figma-check.md` or `rules/qa-check.md` by hand — `init --update` overwrites them from the plugin.
- **For one feature only**: record feature-specific decisions in that feature's design doc rather than in rule files.
