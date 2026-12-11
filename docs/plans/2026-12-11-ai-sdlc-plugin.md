# Ai-SDLC Plugin Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the folder-bound harness into the installable `ai-sdlc` plugin (repo `Abhi258054444/Ai-SDLC`) for Claude Code, OpenCode and Antigravity, with superpowers pinned at v7.0.2, then move LogoWiz onto it and remove the old harness.

**Architecture:** One repo with tool-neutral skills (`skills/`), per-tool thin layers (`.claude-plugin/`, `.opencode/` + `index.js`, `.antigravity-plugin/`), per-project templates copied by `scripts/init.sh`, checks in `scripts/doctor.sh`, per-tool setup in `scripts/install.sh`, and a self-test `tests/run.sh` that every task extends first (failing), then satisfies.

**Tech Stack:** bash, JSON manifests, Node ESM (OpenCode plugin), git/gh, `claude`, `agy` 1.5.26, OpenCode 2.4.3 (`/Applications/OpenCode.app/Contents/Resources/opencode-cli`).

**Spec:** `/Users/obmac-17/Documents/Ai-SDLC/docs/specs/2026-12-11-ai-sdlc-plugin-design.md`

## Global Constraints

- Repo: `/Users/obmac-17/Documents/Ai-SDLC` (clone of `https://github.com/Abhi258054444/Ai-SDLC`, branch `main`, public). Work on branch `feature/ai-sdlc-v1`; merge to `main` and tag `v1.0.0` in Task 7.
- Plugin name `ai-sdlc`, version `1.0.0`; skill `sdlc-lifecycle`; project folder `.ai-sdlc/`; marketplace name `ai-sdlc`.
- Superpowers pin: `https://github.com/obra/superpowers.git`, tag `v7.0.2`, sha `22f0b463e7a5e579904dd6211a520321035526f7`.
- Nothing from this Mac or LogoWiz inside the plugin: `tests/run.sh` leak check forbids `/Users/`, `obmac`, `Ai_Native_Dev`, `logowiz`, `LogoWiz`, `com.bg.logomaker`, `com.nra.logomaker`, `Medium_Phone`, `Medium_Tablet`, `5xuhj0ry`, `harness/`, `ob-harness` (allowed only in `docs/`).
- Skills name actions, not tool-specific tools (superpowers porting rule); tool specifics live in `skills/sdlc-lifecycle/references/tool-notes.md`.
- Scripts: bash, macOS; no hardcoded user paths (`$HOME` only); every user-level change in `install.sh` asks unless `--yes`; `--dry-run` prints commands only.
- OpenCode plugin JS adapted from superpowers' `.opencode/plugins/superpowers.js` (MIT): keep the skills-registration parts only, keep the MIT notice.
- Commit after each task with trailer `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **App/machine leaks into the plugin** → teammates get wrong paths/AVDs. Pinned by `leak_check` (Task 2) over the whole repo except `docs/`.
2. **Two superpowers active in one tool** (official + pinned) → double bootstrap, version drift. Pinned by doctor `superpowers_single_pinned` per tool (Task 4).
3. **Project rules copy outdated after a plugin update** → old rules silently govern. Pinned by doctor `rules_stamp_current` (Task 4) with a fixture whose stamp is `0.9.0`.
4. **`init` re-run** duplicates the AGENTS.md block or overwrites rule files the user edited. Pinned by `init_idempotent` (Task 5).
5. **Tool opened in a subfolder of the project** → wrong project root. Pinned by `doctor_from_subdir` (Task 4).

---

### Task 1: Manifests, OpenCode entry, self-test runner

**Files:**
- Create: `tests/run.sh`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `.antigravity-plugin/plugin.json`, `package.json`, `index.js`, `.opencode/plugins/ai-sdlc.js`, `.gitignore`

**Interfaces:**
- Produces: `tests/run.sh [--only <check>]` — runs `check_*` functions in file order, prints `PASS/FAIL <name>`, exits 1 on any FAIL or on an unknown `--only` name. Helpers `pass`, `fail`, `REPO` (repo root), `mkfixture <name>` (temp git repo under `$TMPDIR/ai-sdlc-tests/`, echoed path).

- [ ] **Step 1: Tests** `manifests_parse` (all 5 JSON files parse), `manifest_names` (`plugin.json` name `ai-sdlc` version `1.0.0` in both plugin manifests and `package.json`; marketplace name `ai-sdlc` with exactly two plugins: `ai-sdlc` source `"./"`, `superpowers` source `{"source":"url","url":"https://github.com/obra/superpowers.git","ref":"v7.0.2","sha":"22f0b463e7a5e579904dd6211a520321035526f7"}`), `claude_validate` (`claude plugin validate .` exit 0), `agy_validate` (`agy plugin validate .` exit 0), `opencode_js` (`node --check` both JS files; `node -e` import of `index.js` exports default with `id` and `setup`), `only_unknown_fails` (`tests/run.sh --only nope` exits 1).
- [ ] **Step 2: Run** `bash tests/run.sh` → all new checks FAIL except `only_unknown_fails`.
- [ ] **Step 3: Write the manifests** with the values above; `package.json` `"type":"module"`, `"main":".opencode/plugins/ai-sdlc.js"`; `index.js` re-exports default like superpowers'.
- [ ] **Step 4: Write `.opencode/plugins/ai-sdlc.js`**: skills dir `path.resolve(__dirname,'../../skills')`; V1 named export `AiSdlcPlugin` adding the dir to `config.skills.paths`; V2 default export `{ id: 'ai-sdlc', setup(ctx) }` registering each `skills/*/SKILL.md` through `ctx.skill.transform` exactly as superpowers does; no bootstrap injection.
- [ ] **Step 5: Run** → all PASS. **Commit** (include `docs/specs/` and `docs/plans/`) `feat: plugin manifests and OpenCode entry`.

### Task 2: Skills and Android reference (general, no leaks)

**Files:**
- Create: `skills/sdlc-lifecycle/SKILL.md`, `skills/sdlc-lifecycle/references/lifecycle-rules.md`, `skills/sdlc-lifecycle/references/tool-notes.md`
- Create: `skills/android-{adb-testing,instrumentation-testing,jvm-unit-testing,test-strategy}/` (from `Ai_Native_Dev_Optimumbrew_SDLC_V2/.claude/skills/`), `reference/android-architecture.md` (from `…/harness/reference/`)
- Modify: `tests/run.sh`

**Interfaces:**
- Consumes: Task 1 runner.
- Produces: `lifecycle-rules.md` first line `<!-- ai-sdlc lifecycle rules v1.0.0 -->`; rules numbered `1.`–`12.` with bold titles (same 12 as design §5.4); SKILL.md modes `start`, `resume`, `init`, `doctor`; script paths referenced as `<plugin>/scripts/init.sh` and `<plugin>/scripts/doctor.sh`, where tool-notes.md says how to find `<plugin>` in each tool.

- [ ] **Step 1: Tests** `leak_check` (grep forbidden strings from Global Constraints over repo minus `docs/`, `.git/`, `tests/run.sh` itself → nothing), `skill_frontmatter` (each `skills/*/SKILL.md` has `name:` = folder name and a `description:`), `rules_complete` (stamp line + rules 1–12 + words `Before design approval`, `--untracked-files=no`, `git commit -- <paths>`, `backup/`, `docs/superpowers/`), `skill_modes` (SKILL.md has headings `## start`, `## resume`, `## init`, `## doctor` and `git rev-parse --show-toplevel`), `tool_notes` (mentions `Claude Code`, `OpenCode`, `Antigravity`, `superpowers:<name>`, `task artifact`).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Write `lifecycle-rules.md`** from `Ai_Native_Dev_Optimumbrew_SDLC_V2/AGENTS.md` "Lifecycle overrides" (final-review version) generalised: rule files at `.ai-sdlc/rules/*`, "user's global instruction files" instead of `~/AGENTS.md`, rule 10 targets = this plugin repo (all projects) or `.ai-sdlc/` (one project).
- [ ] **Step 4: Write `SKILL.md`** from the harness `sdlc-lifecycle` with: project = git toplevel; start checks = run `<plugin>/scripts/doctor.sh` (offer `init` if `.ai-sdlc/` missing); clean-repo + build-on-top isolation; branch; the 4 superpowers skills under `.ai-sdlc/lifecycle-rules.md`; resume = newest unfinished `<project>/.superpowers/sdd/*/progress.md`, ask if several; `init` = run `<plugin>/scripts/init.sh`; `doctor` = run and explain.
- [ ] **Step 5: Write `tool-notes.md`**: per tool — how to locate `<plugin>` (Claude Code: `claude plugin list` "Read from"/install path; OpenCode: its plugin cache via `opencode debug paths`; Antigravity: `~/.ai-sdlc/vendor/ai-sdlc-<ver>`), skill naming (`superpowers:<name>` → `<name>` in OpenCode/Antigravity), subagent and todo mapping pointer to superpowers' `using-superpowers/references/*-tools.md`.
- [ ] **Step 6: Copy** the 4 Android skills and the reference; remove leaks (replace concrete AVD/package/Gradle-cache examples with `.ai-sdlc/rules/test-environment.md` pointers; `harness/` → `.ai-sdlc/`).
- [ ] **Step 7: Run** → PASS. **Commit** `feat: sdlc-lifecycle skill, rules, android skills`.

### Task 3: Templates

**Files:**
- Create: `templates/android/.ai-sdlc/{profile.md,rules/code-practices.md,rules/figma-check.md,rules/test-environment.md}`, same four under `templates/generic/.ai-sdlc/`
- Modify: `tests/run.sh`

**Interfaces:**
- Produces: placeholders `{{APP_NAME}}`, `{{PACKAGES}}`, `{{FLAVORS}}`, `{{ASSEMBLE_TASK}}`, `{{UNIT_TEST_TASK}}`, `{{LINT_TASK}}`, `{{PHONE_AVD}}`, `{{TABLET_AVD}}` (android only) that Task 5 fills; anything unfilled is rewritten to `TODO(user): <what>`.

- [ ] **Step 1: Test `templates_complete`**: both sets have the 4 files; android code-practices has `CP-01`…`CP-23` and no `~/AGENTS.md`; figma-check has `FC-01`…`FC-18`; test-environment has `TE-` lines and every placeholder above; generic set has CP/FC/TE ids and no Android words (`ObLogger`, `Extras`, `Gradle`).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Android set**: code-practices = harness CP-01…CP-20 + `~/AGENTS.md` Parts 1–3 as CP-21 (positive defensive checks, logic inside `if`, `else ObLogger.e(TAG, "method: reason")`, compound conditions, full names, `TAG` = class name), CP-22 (enum-driven screens: one constant per tool, one switch method per property, mandatory `default`, `""`/`0`, unknown resources `0` + flagged), CP-23 (`Extras.EXTRA_*` keys only, imported, new keys added to `Extras.java`); figma-check = harness FC-01…FC-18 verbatim; test-environment = harness TE lines with placeholders instead of LogoWiz values; profile = harness projects/README template.
- [ ] **Step 4: Generic set**: same ids, stack-neutral wording (logging, config, tests, lint), `TODO(user):` where stack facts go.
- [ ] **Step 5: Run** → PASS (incl. `leak_check`). **Commit** `feat: android and generic project templates`.

### Task 4: `scripts/doctor.sh`

**Files:**
- Create: `scripts/doctor.sh`; Modify: `tests/run.sh`

**Interfaces:**
- Produces: `doctor.sh [--project-only] [dir]` → project = `git -C <dir:-.> rev-parse --show-toplevel`; prints `PASS|FAIL|INFO <check>: <detail>`; exit 1 on FAIL. Checks: `git_repo`, `ai_sdlc_files` (4 files + `lifecycle-rules.md`), `rules_stamp_current` (stamp in `.ai-sdlc/lifecycle-rules.md` == version in the plugin's `.claude-plugin/plugin.json`, plugin dir = `$(dirname $0)/..`), `agents_md_pointer` (project `AGENTS.md` contains the marker `<!-- ai-sdlc:start -->`), `todo_user` (INFO: count of `TODO(user):`). Without `--project-only` also, per tool found on PATH (or OpenCode app path): `superpowers_single_pinned` — Claude Code: `claude plugin list` shows `superpowers@ai-sdlc` enabled 7.0.2 and official disabled; Antigravity: `agy plugin list` superpowers `7.0.2` from a local path; OpenCode: `opencode plugin list` contains `superpowers@git+https://github.com/obra/superpowers.git#v7.0.2`; plus `ai_sdlc_installed` per tool. `adb`/`emulator` → INFO only.

- [ ] **Step 1: Tests**: `doctor_fails_without_init` (fresh fixture → exit 1, `FAIL ai_sdlc_files`); `doctor_stale_stamp` (fixture with full `.ai-sdlc/` whose stamp is `v0.9.0` → `FAIL rules_stamp_current`); `doctor_from_subdir` (initialised fixture, run from `<fixture>/a/b` with `--project-only` → exit 0); `doctor_not_git` (plain temp dir → `FAIL git_repo`).
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** → PASS (the subdir test uses Task 5's init, so mark it `SKIP` until Task 5 exists and re-run there). **Commit** `feat: doctor`.

### Task 5: `scripts/init.sh`

**Files:**
- Create: `scripts/init.sh`; Modify: `tests/run.sh`

**Interfaces:**
- Produces: `init.sh [--template android|generic] [--update] [dir]`. Default template: `android` if the project has `settings.gradle*` + an `app/build.gradle*`, else ask on stdin, else `generic` with `--yes`. Copies template files only where missing; writes `.ai-sdlc/lifecycle-rules.md` from the plugin (always overwritten — it's the plugin's file); inserts the block between `<!-- ai-sdlc:start -->` / `<!-- ai-sdlc:end -->` in `AGENTS.md` (create file if missing; replace the block if present); if `CLAUDE.md` exists without an `@AGENTS.md` line, append one. Fills placeholders from: `applicationId` lines in `app/build.gradle*` (`{{PACKAGES}}`), `productFlavors` names (`{{FLAVORS}}`, first flavor → `assemble<F>Debug`, `test<F>DebugUnitTest`, `lint<F>Debug`), `emulator -list-avds` (first name containing `Tablet` → tablet, first other → phone), repo folder name → `{{APP_NAME}}`; unfilled → `TODO(user): …`. `--update` = only lifecycle-rules.md + AGENTS.md block.

- [ ] **Step 1: Tests**: `init_android_fixture` (fixture with `settings.gradle`, `app/build.gradle` containing `applicationId "com.example.app"` and flavor `V1` → files exist, test-environment contains `com.example.app` and `assembleV1Debug`, doctor `--project-only` exit 0); `init_idempotent` (edit a CP line, add text after the AGENTS.md block, re-run init → edit kept, block count 1, outer text kept); `init_update_refreshes_stamp` (set stamp to 0.9.0, `--update` → doctor PASS); `init_claude_md_import` (fixture with CLAUDE.md lacking `@AGENTS.md` → appended once after two runs). Un-skip `doctor_from_subdir`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run whole suite** → PASS. **Commit** `feat: init`.

### Task 6: `scripts/install.sh`

**Files:**
- Create: `scripts/install.sh`; Modify: `tests/run.sh`

**Interfaces:**
- Produces: `install.sh [--dry-run] [--yes] <claude|opencode|antigravity|all>` running exactly design §5.5; OpenCode CLI = `opencode` on PATH else `/Applications/OpenCode.app/Contents/Resources/opencode-cli`; Antigravity vendor dir `$HOME/.ai-sdlc/vendor/`; ai-sdlc version read from `.claude-plugin/plugin.json` → tag `v<version>`. Each step prints what it changes and asks `[y/N]` unless `--yes`. Re-run safe (skip what is already in place).

- [ ] **Step 1: Test `install_dry_run`**: `--dry-run all` prints, in order, `claude plugin marketplace add Abhi258054444/Ai-SDLC`, `claude plugin install ai-sdlc@ai-sdlc`, `claude plugin install superpowers@ai-sdlc`, `claude plugin disable superpowers@claude-plugins-official`, the two OpenCode `plugin add` specs with `#v7.0.2` and `#v1.0.0`, the `git clone --branch v7.0.2` and `agy plugin uninstall superpowers` / `agy plugin install` lines; exits 0 and changes nothing (`~/.claude/settings.json`, OpenCode config and `agy plugin list` identical before/after).
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** → PASS. **Commit** `feat: install`.

### Task 7: Docs, release

**Files:**
- Create: `README.md` (replace), `UPGRADE.md`; Modify: `tests/run.sh`

- [ ] **Step 1: Test `docs_present`**: README has sections `Install` (Claude Code, OpenCode, Antigravity), `Start a feature`, `Resume`, `Set up a project`, `New teammate`, `Where to change rules`; UPGRADE.md mentions `v7.0.2`, `sha`, `marketplace.json`, `install.sh`, `lifecycle-rules.md` stamp, tagging.
- [ ] **Step 2: Run** → FAIL. **Step 3: Write.** **Step 4: Run full suite** → PASS.
- [ ] **Step 5: Release**: commit; merge `feature/ai-sdlc-v1` → `main` (fast-forward); `git tag v1.0.0`; `git push origin main v1.0.0`; `gh release create v1.0.0 --notes-file` with the README install section.

### Task 8: Install in the three tools (this Mac)

- [ ] **Step 1:** Snapshot `~/.claude/settings.json`, `~/.claude/plugins/{known_marketplaces,installed_plugins}.json`, OpenCode config (path from `opencode debug paths`), `agy plugin list --json` into the scratchpad.
- [ ] **Step 2:** `bash scripts/install.sh --yes all` (user approved these user-level changes at plan approval).
- [ ] **Step 3:** `bash scripts/doctor.sh` from `/Users/obmac-17/Documents/Ai_Native_Dev_Optimumbrew_SDLC_V2/android_logowiz_bg_3` → tool checks PASS (project checks FAIL until Task 9 — expected).

### Task 9: Move LogoWiz onto the plugin

- [ ] **Step 1:** In `android_logowiz_bg_3`: `bash <repo>/scripts/init.sh --template android`.
- [ ] **Step 2:** Replace the three rule files with the LogoWiz-tuned ones from `Ai_Native_Dev_Optimumbrew_SDLC_V2/harness/rules/` and add CP-21…CP-23 from the template; `.ai-sdlc/profile.md` ← `harness/reference/projects/logowiz.md` (harness paths → `.ai-sdlc/`).
- [ ] **Step 3:** `doctor.sh` → all PASS. Headless checks from the app repo: `claude -p` lists `sdlc-lifecycle` + 15 `superpowers:` skills and one SessionStart injection; `agy plugin list` shows `ai-sdlc` and `superpowers 7.0.2`; `opencode plugin list` shows both specs. Leave `.ai-sdlc/` and the AGENTS.md change uncommitted (user commits).

### Task 10: Remove the old folder harness

- [ ] **Step 1:** Precondition: Task 9 Step 3 all PASS. Zip `harness .opencode .claude AGENTS.md CLAUDE.md` of `Ai_Native_Dev_Optimumbrew_SDLC_V2` into its `archive/folder-harness-2026-12-11.zip`; verify every file listed.
- [ ] **Step 2:** From that folder: `claude plugin uninstall superpowers@ob-harness --scope project`; `claude plugin marketplace remove ob-harness`; delete `harness/`, `.opencode/`, `.claude/skills/`; `.claude/settings.json` → `{}`; `AGENTS.md` → delete; `CLAUDE.md` → only `@/Users/obmac-17/AGENTS.md` plus one line "Feature work uses the ai-sdlc plugin; open the app repo itself".
- [ ] **Step 3:** Re-run Task 9 Step 3 checks from `android_logowiz_bg_3` → still PASS; `claude plugin list` no longer shows `ob-harness`.
