# Ai-SDLC

An installable AI-native software development lifecycle plugin for **Claude Code**, **OpenCode**, and **Antigravity**, built on [superpowers](https://github.com/obra/superpowers) (pinned at `v7.0.2`).

It packages the `sdlc-lifecycle` skill (with 12 lifecycle rules covering brainstorming, planning, subagent-driven implementation, visual checks, and clean local finishing), Android testing skills and architecture reference, and per-project templates (`.ai-sdlc/`).

## Install

Prerequisites: `git`, `node`, and the CLI for each AI tool you use (`claude`, `opencode`, `agy`). On macOS, if `opencode` is not on `PATH`, the scripts also check `/Applications/OpenCode.app/Contents/Resources/opencode-cli`.

### Automated install (recommended)

Clone this repository and run `scripts/install.sh`. Every user-level change prints the exact command and asks `[y/N]` unless `--yes` is passed; `--dry-run` prints commands without changing anything.

```bash
git clone https://github.com/Abhi258054444/Ai-SDLC.git
cd Ai-SDLC

# Preview what will run
bash scripts/install.sh --dry-run all

# Install for all detected tools (or pass: claude | opencode | antigravity)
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
opencode plugin add ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.4.0
```

### Antigravity

`scripts/install.sh antigravity` clones both repositories at their release tags into `$HOME/.ai-sdlc/vendor/`, replaces any unpinned marketplace `superpowers`, and installs both local clones:

```bash
git clone --branch v7.0.2 --depth 1 https://github.com/obra/superpowers.git "$HOME/.ai-sdlc/vendor/superpowers-7.0.2"
agy plugin uninstall superpowers   # if a marketplace copy is installed
agy plugin install "$HOME/.ai-sdlc/vendor/superpowers-7.0.2"

git clone --branch v1.4.0 --depth 1 https://github.com/Abhi258054444/Ai-SDLC.git "$HOME/.ai-sdlc/vendor/ai-sdlc-1.4.0"
agy plugin install "$HOME/.ai-sdlc/vendor/ai-sdlc-1.4.0"
```

### Verify installation

From inside any initialized project repository, run:

```bash
bash /path/to/Ai-SDLC/scripts/doctor.sh --tool claude   # or opencode | antigravity
```

## Start a feature

Open your AI tool inside your project repository and invoke `sdlc-lifecycle` with your feature request (and any Figma links):

- **Claude Code:** `/ai-sdlc:sdlc-lifecycle <feature request + Figma links>`
- **OpenCode / Antigravity:** ask the agent to run `sdlc-lifecycle <feature request + Figma links>`

What happens:
1. **Start checks:** runs `doctor.sh --tool <current tool>` (verifies pinned `superpowers` `7.0.2`, `ai-sdlc`, and `.ai-sdlc/` with a current `lifecycle-rules.md` stamp) and reads `.ai-sdlc/` project files.
2. **Clean repo check:** if tracked files have uncommitted changes, stops and lets you choose to build on top (isolating pre-existing paths), commit first, or use a separate worktree.
3. **Branch:** records the current branch as the base and switches to `feature/<short-topic>` in place.
4. **Lifecycle:** runs `brainstorming` (Gate 1: design doc approval, mapping Figma frames first) → `writing-plans` (Gate 2: plan approval, adding visual-check steps to UI tasks) → `subagent-driven-development` (runs all tasks without asking, parks blockers in the ledger) → `finishing-a-development-branch` (runs tests, creates `backup/<branch>-<short-sha>`, soft-resets to the base branch, and unstages `docs/superpowers/` so you review one clean local code-only change set).

## Resume

If a run hits a usage limit or you want to switch between Claude Code, OpenCode, and Antigravity mid-feature, open the project in any of the three tools and invoke:

- **Claude Code:** `/ai-sdlc:sdlc-lifecycle resume`
- **OpenCode / Antigravity:** ask the agent to run `sdlc-lifecycle resume`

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
- Writes the plugin-managed `.ai-sdlc/rules/code-practices.md` and `.ai-sdlc/rules/figma-check.md` (version-stamped; replaced from the plugin on every run, so change rules in this repo, not in the project). Copies the project-owned `.ai-sdlc/profile.md` and `.ai-sdlc/rules/test-environment.md` only where missing. For Android, it reads `applicationId`, `productFlavors`, Gradle debug tasks, and AVDs from `emulator -list-avds`, leaving anything unknown as `TODO(user): ...`.
- Writes `.ai-sdlc/lifecycle-rules.md` from the plugin (version-stamped).
- Adds or updates the `<!-- ai-sdlc:start -->` ... `<!-- ai-sdlc:end -->` pointer block in `AGENTS.md` (and appends `@AGENTS.md` to an existing `CLAUDE.md` that lacks it).

Review any `TODO(user):` lines printed at the end, fill them in, verify with `doctor`, and commit `.ai-sdlc/` and `AGENTS.md` (plus `CLAUDE.md` if modified) to your project repo.

## New teammate

If your team's repository already has `.ai-sdlc/` and `AGENTS.md` committed:

1. Install `ai-sdlc` and pinned `superpowers` `v7.0.2` for your tool(s) using the **Install** steps above (`git clone https://github.com/Abhi258054444/Ai-SDLC.git` and `bash Ai-SDLC/scripts/install.sh <claude|opencode|antigravity|all>`).
2. Open the project repository in your AI tool (no need to re-run `init`).
3. Verify the setup by running `sdlc-lifecycle doctor` in your tool or from the terminal inside the project:
   ```bash
   bash /path/to/Ai-SDLC/scripts/doctor.sh
   ```
4. **Optional Android tools:** `doctor.sh` reports `adb` and `emulator` as `INFO` lines. They are not required unless you are building or visually verifying Android tasks on devices/emulators.

## Where to change rules

Use `sdlc-lifecycle learn [what was missed]` after fixing a missed check to generalize it, check for rule conflicts, and propose where to put it (asks before editing):

- **Facts about one app** (test/build commands, devices, app profile): edit `<project>/.ai-sdlc/rules/test-environment.md` or `<project>/.ai-sdlc/profile.md` and commit them in that project's repository. There are no project-only rules: `code-practices.md` and `figma-check.md` are plugin-managed.
- **For all projects** (the 12 lifecycle rules, templates, `sdlc-lifecycle` or Android skills): edit this `Ai-SDLC` repository (`skills/sdlc-lifecycle/references/lifecycle-rules.md`, `templates/`, or `skills/`), release a new version (see [UPGRADE.md](UPGRADE.md)), and run `sdlc-lifecycle init --update` (or `bash <plugin>/scripts/init.sh --update`) in each project. Never edit `<project>/.ai-sdlc/lifecycle-rules.md`, `rules/code-practices.md` or `rules/figma-check.md` by hand — `init --update` overwrites them from the plugin.
- **For one feature only**: record feature-specific decisions in that feature's design doc rather than in rule files.
