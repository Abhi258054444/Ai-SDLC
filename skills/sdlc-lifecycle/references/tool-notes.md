# Tool notes: Claude Code, OpenCode, Antigravity, Codex

The `sdlc-lifecycle` skill and the lifecycle rules name actions ("run the doctor script", "dispatch a subagent",
"create a todo"). This file says what those actions are in each tool. Nothing else in the plugin is tool-specific.

## Finding `<plugin>` (the installed ai-sdlc folder)

In every tool, first try: `<plugin>` is two folders above the `sdlc-lifecycle/SKILL.md` the tool loaded
(`<plugin>/skills/sdlc-lifecycle/SKILL.md`). It must contain `scripts/doctor.sh` and `.claude-plugin/plugin.json`.
If the tool did not show where the skill came from:

| Tool | Where the plugin is installed |
|---|---|
| Claude Code | `claude plugin list --json` → the `installPath` of `ai-sdlc@ai-sdlc`. In the plain `claude plugin list` output, a plugin installed from a local folder shows it as `Read from:`. |
| OpenCode | Git plugins are cached by OpenCode. Run `opencode debug paths` (the desktop app ships the CLI inside the app bundle as `opencode-cli` when `opencode` is not on `PATH`) and search its `cache` and `data` folders for `skills/sdlc-lifecycle/SKILL.md`; `<plugin>` is two folders above it. |
| Antigravity | `~/.ai-sdlc/vendor/ai-sdlc-<version>` (the release clone `install.sh` installs with `agy plugin install`); `agy plugin list` shows the installed version. |
| Codex | Installed by `codex plugin add ai-sdlc@ai-sdlc`; check `codex plugin list --json` and `~/.codex/plugins/` or `~/.codex/.tmp/marketplaces/ai-sdlc` if the skill path is not shown. |

Never hardcode the path found here into project files; find it again in each session.

## Doctor `--tool` name

The start checks run `<plugin>/scripts/doctor.sh --tool <name>` with the name of the tool the lifecycle runs in:

| Tool | `--tool` name |
|---|---|
| Claude Code | `claude` |
| OpenCode | `opencode` |
| Antigravity | `antigravity` |
| Codex | `codex` |

## Skill names

| Tool | How to invoke a skill |
|---|---|
| Claude Code | `superpowers:<name>` as written (e.g. `superpowers:brainstorming`); this plugin's skill is `ai-sdlc:sdlc-lifecycle`, invoked as `/ai-sdlc:sdlc-lifecycle <args>`. |
| OpenCode | `superpowers:<name>` means the skill `<name>` (no prefix), loaded with the native `skill` tool (`superpowers:writing-plans` → `writing-plans`). Load `using-superpowers` first. |
| Antigravity | `superpowers:<name>` means the skill `<name>` (no prefix). Load `using-superpowers` first. |
| Codex | `superpowers:<name>` means the skill `<name>` (no prefix). Load `using-superpowers` first. |

If a tool cannot load a superpowers skill by name, read its `SKILL.md` from the installed superpowers 7.0.2 folder
(`skills/<name>/SKILL.md`), found the same way as `<plugin>` above.

## Subagents and todo lists

Superpowers 7.0.2 maps its actions per tool; use its mapping rather than a copy here:

- **Claude Code**: the reference tool for superpowers. Subagent = `Agent` tool; todos = the todo tool. Notes:
  superpowers `skills/using-superpowers/references/claude-code-tools.md`.
- **OpenCode**: the superpowers plugin injects the mapping at session start. V1: subagent = `task`
  (`subagent_type: "general"`), todos = `todowrite`. V2 (2.0.4+): subagent = `subagent` (`agent: "general"`), no
  todo tool (track the plan in a markdown file). Details: superpowers `docs/README.opencode.md`.
- **Antigravity**: subagent = `invoke_subagent` (`self` for full work, `research` for read-only). There is no todo
  tool: keep a **task artifact** (a markdown checklist saved as an artifact of type `task`) and tick it off as
  steps finish; `manage_task` is for background processes, not todos. Details: superpowers
  `skills/using-superpowers/references/antigravity-tools.md`.
- **Codex**: requires `[features] multi_agent = true` in `~/.codex/config.toml` for subagent dispatch.
  Spawn **every** subagent (including `qa_author`, implementers, reviewers, QA runner, and debug agents) with
  `spawn_agent {fork_turns: "none"}` (setting `model` and `reasoning_effort` explicitly) so zero parent history
  or images leak into child contexts. Resume implementers with `followup_task`. Wait in long bounded stretches
  (`wait_agent` **300000–600000 ms** — never short 50s polling loops, which re-bill the entire parent context on
  every poll). At every `type: "compact"` step (`compact-after-plan`, `compact-after-implement`,
  `compact-after-review`), write `handoff-*.md` and trigger actual context compaction or instruct the user to
  start/resume a fresh phase session reading only that handoff note—do **not** continue building in a 100K+
  context window. No todo tool: track the plan in the ledger markdown file. If running in a detached-HEAD
  Codex App worktree where branch/push is blocked, commit locally and note it for handoff. Details: superpowers
  `skills/using-superpowers/references/codex-tools.md`.

The ledger (`<project>/.ai-sdlc/runs/<run>/progress.md`) is a plain file in the project in every tool; it, not
the tool's todo list, is what `resume` reads.

## Device driving for QA

The QA agent (`references/qa-runner-prompt.md`) needs adb and an emulator.

- **Claude Code**, **OpenCode**, and **Codex**: the QA agent drives adb and the emulator itself.
- **Antigravity**: if the `invoke_subagent` (`self`) subagent can run adb and emulator commands, the QA agent drives
  them itself, as above. If it cannot, the QA agent writes `flows/<id>.sh` for each TC; the main agent runs them
  (recording, screenshot and logs into the QA-06 paths); a second QA dispatch then judges that evidence.
  Verdicts always come from the QA agent, never from the main agent.

## Project instructions

All four tools load the project's `AGENTS.md`, where `init` adds the block that points to
`.ai-sdlc/lifecycle-rules.md`. Claude Code reads `CLAUDE.md`; `init` adds `@AGENTS.md` to an existing `CLAUDE.md`
that lacks it.
