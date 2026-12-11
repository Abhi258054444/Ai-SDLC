# Ai-SDLC plugin — Design

Date: 2026-12-11 · Status: DRAFT v2 — builder check done, user answers folded in (awaiting approval) · Repo: https://github.com/Abhi258054444/Ai-SDLC (public)
Supersedes the folder-bound harness in `Ai_Native_Dev_Optimumbrew_SDLC_V2/docs/superpowers/specs/2026-12-11-sdlc-lifecycle-harness-design.md`.

## 1. Intent and why

The harness built earlier works, but only in one folder, for one app, in two tools: `sdlc-lifecycle` hardcodes
`/Users/obmac-17/Documents/Ai_Native_Dev_Optimumbrew_SDLC_V2`, the 12 rules live in that folder's `AGENTS.md`, and
LogoWiz facts sit in the harness. The user wants the same lifecycle as an installable plugin — like superpowers —
usable in **any project** and in **Claude Code, OpenCode and Antigravity**, with nothing app- or folder-specific
inside it. Changes for everyone are made in this repo; changes for one app are made in that app's repo.

## 2. Goals, non-goals, anti-goals

Goals
- G1. One plugin repo (`Ai-SDLC`) installable in Claude Code, OpenCode and Antigravity.
- G2. Same lifecycle as before: brainstorming → writing-plans → subagent-driven-development → finishing, with the
  12 general rules travelling inside the plugin.
- G3. Superpowers pinned at **7.0.2** (tag `v7.0.2` → commit `22f0b463e7a5e579904dd6211a520321035526f7`) in every tool.
- G4. Each project keeps its own rule files and profile in its own repo, created by an `init` mode from templates.
- G5. Start anywhere: the project is the git repo the tool was opened in — no hub folder.

Non-goals
- Copying superpowers into this repo (user chose approach A).
- Other tools (Cursor, Codex, Gemini CLI…) now; the layout leaves room to add them like superpowers does.
- Editing superpowers or `~/AGENTS.md`.

Anti-goals
- Anything LogoWiz-specific or path-specific inside the plugin.
- Two superpowers versions active in one tool.
- A tool install that silently changes the user's other settings.

## 3. Constraints (verified 2026-12-11)

- `obra/superpowers` tag `v7.0.2` exists and dereferences to `22f0b46…` (same as the pinned copy used so far).
- Claude Code: a marketplace's plugin entry can point at another GitHub repo; project/user `enabledPlugins` decides
  what is on; a plugin's skill prefix is its `plugin.json` name. Local directory marketplaces load in place.
- OpenCode: plugins are installed from git (`name@git+https://…#<tag>`) and register skills from JS
  (V1: `config.skills.paths`; V2: `ctx.skill.transform`) — superpowers' `.opencode/plugins/superpowers.js` is the
  reference (MIT). Skill IDs = folder names, no `superpowers:` prefix.
- Antigravity (`agy` 1.5.26 installed here): `agy plugin install <dir | plugin@marketplace>`; manifest
  `.antigravity-plugin/plugin.json`; superpowers 7.0.2 is currently installed from `antigravity-plugins-partners`
  (unpinned — will follow that marketplace). Tool mapping exists in superpowers
  `skills/using-superpowers/references/antigravity-tools.md` (no todo tool; task artifact instead).
- Per-task commits are load-bearing for subagent-driven-development (reviews + resume) — unchanged.
- The user's GitHub CLI is logged in as `Abhi258054444` (admin on the repo).

## 4. Approaches considered
- **A. Thin plugin; superpowers pinned by tag per tool (CHOSEN).** This repo holds only our skills/templates;
  each tool installs superpowers from `obra/superpowers` at `v7.0.2`.
- B. Vendor superpowers 7.0.2 inside this repo. One install, certain pin, but ~2 MB of foreign code to carry,
  per-tool bootstrap to rebuild, and name clashes with an official install. Rejected.
- (Earlier) Folder-bound harness. Rejected: not reusable.

## 5. Design

### 5.1 Repo layout (`Ai-SDLC`)
```
README.md                         what it is, install per tool, daily use, how to change rules
.claude-plugin/plugin.json        name "ai-sdlc", version 1.0.0
.claude-plugin/marketplace.json   marketplace "ai-sdlc": plugins
                                    - ai-sdlc      source "./"
                                    - superpowers  source github obra/superpowers, ref v7.0.2, sha 22f0b46…
.antigravity-plugin/plugin.json   name "ai-sdlc"
.opencode/plugins/ai-sdlc.js      registers ./skills (V1 + V2), no bootstrap (superpowers already injects one)
index.js, package.json            OpenCode V2 directory/git entry (same shape as superpowers)
skills/sdlc-lifecycle/SKILL.md    modes: start, resume, init, doctor
skills/sdlc-lifecycle/references/lifecycle-rules.md   the 12 rules (general wording)
skills/sdlc-lifecycle/references/tool-notes.md        Claude Code / OpenCode / Antigravity specifics
skills/android-{adb-testing,instrumentation-testing,jvm-unit-testing,test-strategy}/   from the harness
reference/android-architecture.md                    OptimumBrew Android background (app-neutral)
templates/android/.ai-sdlc/{profile.md, rules/code-practices.md, rules/figma-check.md, rules/test-environment.md}
templates/generic/.ai-sdlc/{profile.md, rules/code-practices.md, rules/figma-check.md, rules/test-environment.md}
scripts/doctor.sh                 checks a project + the tools present (superpowers 7.0.2, ai-sdlc, .ai-sdlc/ files)
scripts/install.sh                per-tool install with the pin (asks before changing user settings)
tests/run.sh                      repo self-checks (manifests parse, no app/path leaks, templates complete)
docs/specs/, docs/plans/          this design and its plan
UPGRADE.md                        raising the superpowers pin; releasing a new ai-sdlc version
```

### 5.2 Per-project files (live in each app repo, committed there)
```
.ai-sdlc/profile.md                    app facts (LogoWiz = today's harness/reference/projects/logowiz.md)
.ai-sdlc/rules/code-practices.md       CP- lines (template + app edits)
.ai-sdlc/rules/figma-check.md          FC- lines
.ai-sdlc/rules/test-environment.md     TE- lines, TODO(user): for unknowns
```
`init` copies a template set (android or generic, asked once) into the repo and fills what it can read from the
code (applicationId, flavors, Gradle tasks, AVDs from `emulator -list-avds`); everything else stays `TODO(user):`.

### 5.3 The skill `sdlc-lifecycle` (tool-neutral wording; names actions, not tools)
- **Project** = `git rev-parse --show-toplevel` of the working directory. No fixed paths anywhere.
- **start <request>**: doctor checks (superpowers 7.0.2 present, `.ai-sdlc/` complete — if missing, offer `init`)
  → clean-repo check (`git status --porcelain --untracked-files=no`; 3 choices) → branch `feature/<topic>` from the
  checked-out branch → superpowers:brainstorming → writing-plans → subagent-driven-development → finishing, under
  `references/lifecycle-rules.md`.
- **resume**: newest unfinished `<project>/.superpowers/sdd/*/progress.md` (ask if more than one); continue at the
  first task without a `complete` line. Works across tools because the ledger is in the repo.
- **init**: §5.2.
- **doctor**: runs `scripts/doctor.sh`, explains each FAIL.

### 5.4 The 12 rules (general wording of the harness overrides, final-review fixes included)
1 two gates (questions allowed before design approval; none after plan approval; proposals + blockers to the final
report) · 2 plan approval = plan-first approval in the user's global instruction files; their "loop / ask / publish"
instructions apply to messages to the user, helpers return text only · 3 blockers parked · 4 brainstorming maps
Figma frames · 5 every UI task has a visual check per `.ai-sdlc/rules/figma-check.md` · 6 controller opens every
screenshot pair · 7 rule-file paths in every brief, reviewers mark `CP-nn` · 8 local commits; finish = backup branch,
soft-reset to base, unstage `docs/superpowers/` · 9 resume in any tool · 10 corrections become one line in the
plugin repo (all projects) or `.ai-sdlc/` (one project) after the user's OK · 11 work in place on a new branch ·
12 dirty repo → 3 choices, build-on-top isolates pre-existing paths.

### 5.5 Pinning and install per tool (`scripts/install.sh <claude|opencode|antigravity|all>`)
- **Claude Code**: `claude plugin marketplace add Abhi258054444/Ai-SDLC`; install `ai-sdlc@ai-sdlc` and
  `superpowers@ai-sdlc` (user scope); set `superpowers@claude-plugins-official` to false. Asks first: this replaces
  the official superpowers for every project of that user.
- **OpenCode**: add to the user's OpenCode config `plugins`:
  `superpowers@git+https://github.com/obra/superpowers.git#v7.0.2` and
  `ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v<ai-sdlc version>`. Asks first.
- **Antigravity**: `git clone --branch v7.0.2 --depth 1 https://github.com/obra/superpowers ~/.ai-sdlc/vendor/superpowers-7.0.2`,
  `agy plugin uninstall superpowers` (the unpinned partner copy), `agy plugin install ~/.ai-sdlc/vendor/superpowers-7.0.2`;
  clone this repo at its release tag to `~/.ai-sdlc/vendor/ai-sdlc-<ver>` and `agy plugin install` it. Asks first.
- Releases of ai-sdlc are git tags (`v1.0.0`, …); OpenCode and Antigravity pin to them; Claude Code follows the
  marketplace (user runs `/plugin marketplace update ai-sdlc`).

### 5.6 Migration of what exists today
- LogoWiz: `harness/rules/*` + `harness/reference/projects/logowiz.md` → `android_logowiz_bg_3/.ai-sdlc/` (left
  uncommitted; the user commits it when ready — that repo currently holds the staged Edit with AI change set).
- Old folder harness at `Ai_Native_Dev_Optimumbrew_SDLC_V2`: zip into its `archive/`, then remove
  `harness/`, `.opencode/`, `.claude/skills/{sdlc-lifecycle,android-*}`, the `ob-harness` marketplace/plugin entries,
  and the harness text in its `AGENTS.md`/`CLAUDE.md` — after the plugin is installed and `doctor` passes in Claude Code.

## 6. Decided by the user
- Repo stays **public**; OptimumBrew Android names (ObLogger, Extras, MyVolley, GlideImageLoader…) may be in it.
- Users: the user first, then their team. So: macOS only for now, but **no paths, AVD names, Gradle caches or
  accounts from this Mac** in the plugin; README has a "new teammate" setup section; adb/emulator optional
  (doctor reports them, doesn't require them for non-device work).
GitHub repo `Abhi258054444/Ai-SDLC` (public) is the single place for shared changes; app repos hold app rules;
tools now: Claude Code, OpenCode, Antigravity; approach A (thin plugin, superpowers pinned by tag `v7.0.2`);
skill name `sdlc-lifecycle`; all earlier lifecycle decisions (two gates, code-only change set, in-place branch,
dirty-repo 3 choices, rule files, corrections → rules).

## 7. Calls made by the designer (user to check)
- **How the 12 rules keep priority** (skills don't outrank skills, and references drop out after compaction and
  inside helpers): `init` writes `.ai-sdlc/lifecycle-rules.md` (a copy stamped with the plugin version) and adds a
  short block to the project's `AGENTS.md` (created if missing; `CLAUDE.md` gets `@AGENTS.md` if it exists without
  it) saying "Ai-SDLC lifecycle rules: follow `.ai-sdlc/lifecycle-rules.md`; they override skills". Project
  instruction files are loaded by all three tools, survive compaction and reach helpers. `doctor` fails when the
  copy's version stamp differs from the installed plugin; `init --update` refreshes it.
- **`~/AGENTS.md` Parts 1–3** (defensive checks, enum screens, Extras keys) are copied into the android template's
  `code-practices.md` as CP lines, so the template works on any machine; no pointer to `~/AGENTS.md`.
- **OpenCode target**: the OpenCode desktop app installed here (version read during the build); V1/V2 handled by
  copying superpowers' dual plugin shape.
- **Old harness removal** is the plan's last task and runs only after `doctor` passes in all three tools; the zip
  is taken first.
- Plugin name `ai-sdlc` (from the repo name); project folder `.ai-sdlc/`; first release `v1.0.0`.
- Local clone of the repo at `/Users/obmac-17/Documents/Ai-SDLC`.
- Two template sets (android, generic); the 4 Android skills and the Android reference ship in the plugin.
- install.sh asks before each user-level change and is safe to re-run.
- Builder verifies: OpenCode git-plugin install with `#tag` loads our skills (V2 2.0.4+); `agy plugin install <dir>`
  for both; Claude Code marketplace entry with `ref`+`sha` installs superpowers at 7.0.2.
- Acceptance: in each of the three tools, opened in `android_logowiz_bg_3`, the agent lists `sdlc-lifecycle` and
  superpowers 7.0.2 skills, and `sdlc-lifecycle doctor` passes; `tests/run.sh` passes in the repo.
