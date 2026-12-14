# Plugin-managed rule sync — design

Date: 2026-12-14 · Base branch: `main` · Plugin version at design time: 1.2.1

## 1. Intent and why

**The user's workflow:** build a feature in an app with ai-sdlc → an issue is raised and fixed → run
`sdlc-lifecycle learn` → the rule file in this repo's `templates/` is updated → cut a new plugin version → update
the plugin and run the update in each existing project (3+ apps).

**Only the last step is broken today.** `init.sh --update` refreshes `.ai-sdlc/lifecycle-rules.md` and the
`AGENTS.md` block but skips `.ai-sdlc/rules/*` (init.sh:198), and `init.sh` without `--update` keeps every rule file
that exists. So each rule change (e.g. CP-04 / CP-11 / FC-12 in commit 8c34983) has to be copied by hand into every app.

**What the user wants:** everything centralized in the plugin: update the plugin, and every project's rules follow.
The rules must still be visible as files in the project. There are **no project-level rules**; per-app facts live in
`profile.md` and `test-environment.md`.

## 2. Goals, non-goals, anti-goals

**Goals**
- G1. After a plugin update, `sdlc-lifecycle init --update` in an app makes `rules/code-practices.md` and
  `rules/figma-check.md` exactly the plugin's text. No manual copying, no deleting files.
- G2. The rules stay visible as files in `.ai-sdlc/rules/`.
- G3. The user commits the refreshed files in the app repo (as `UPGRADE.md` §3 already says for `lifecycle-rules.md`).
- G4. Doctor reports a project whose rule files are behind the plugin.

**Non-goals**
- Project-level rules (no local rules file, no local rule IDs).
- Syncing `profile.md` or `test-environment.md` (per-app facts: packages, flavors, AVDs, answered `TODO(user):`).
- Line-by-line merging; symlinks or reading rules from the plugin folder (the installed path is versioned, e.g.
  `~/.claude/plugins/cache/ai-sdlc/ai-sdlc/1.2.1/`, differs per tool, and `tool-notes.md:18` forbids writing it into
  project files).
- Automatic sync at feature start/resume, and commits made by the plugin.

**Anti-goals**
- A1. Rules change in the middle of a feature without the user choosing to update.
- A2. A tool with an older plugin silently rolls a project's rules back.

## 3. Constraints (verified in the code)

- `code-practices.md` and `figma-check.md` contain **no** `{{placeholders}}` in either template set, so they are copied
  verbatim. `test-environment.md` (android) carries all the placeholders.
- `init.sh` runs no git write commands and prints one line per file (`created | kept | updated | unchanged`).
- `doctor.sh` `rules_stamp_current` compares the line-1 stamp of `lifecycle-rules.md` with `.claude-plugin/plugin.json`.
- The template set (android/generic) used at init is **not recorded** in the project today.
- App projects commit `.ai-sdlc/`, so git keeps every earlier version of the rule files.

## 4. Approaches considered

| | Approach | Trade-off | Verdict |
|---|---|---|---|
| A | Plugin-managed copies, overwritten on update | Copies must be refreshed by a command | Mechanism used |
| B | No copies: projects read rules from the plugin folder | Zero sync, **but** not visible in the project; plugin path versioned and per tool | **User's pick in spirit**, with the condition that rules are visible in the project |
| C | Merge rule by rule inside one file | Fragile parsing, ID collisions, hard to test | Rejected |

Pure B can't meet the visibility condition, so B's intent ("the plugin owns the rules") is built with A's mechanism:
a read-only, stamped copy that `init --update` refreshes. Copies are committed by the user.

## 5. The design

### 5.1 File ownership in `<project>/.ai-sdlc/`

| File | Owner | On init | On `init --update` |
|---|---|---|---|
| `lifecycle-rules.md` | plugin | written | overwritten (as today) |
| `rules/code-practices.md` | **plugin (new)** | written with stamp | overwritten when different |
| `rules/figma-check.md` | **plugin (new)** | written with stamp | overwritten when different |
| `rules/test-environment.md` | project | created if missing (placeholders filled) | never touched |
| `profile.md` | project | created if missing | never touched |

### 5.2 Managed-file stamp

`init.sh` writes line 1 of each managed file (templates stay unstamped, so a release edits no extra files):

```
<!-- ai-sdlc managed rules v1.2.1 android: generated from the ai-sdlc plugin, do not edit; change it in the Ai-SDLC repo -->
```

- Version = `version` in `.claude-plugin/plugin.json` (the source doctor uses).
- The template set is recorded so `--update` knows which set to sync from.
- Body = the template file, byte for byte, after the stamp line.

### 5.3 `init.sh`

Managed files are synced on **every** run (with or without `--update`):

1. **Template set for managed files:** the set in an existing managed stamp → else `--template` → else the existing
   detection (`is_android` → android; else the current ask / `--yes` → generic). Under `--update` with no stamp and
   no `--template`: `is_android` → android, else generic (no question). If the two stamps name different sets, exit 1.
2. **For each managed file**, with `NEW` = stamp + template body:
   - missing → write → `created`
   - same bytes as `NEW` → `unchanged`
   - stamp version **newer** than the plugin (numeric `MAJOR.MINOR.PATCH`) → leave it →
     `kept      … (project vX is newer than plugin vY: update the plugin in this tool)`. The same never-downgrade rule
     applies to `lifecycle-rules.md`.
   - anything else (older stamp, no stamp, or edited) → overwrite → `updated (vOLD → vNEW)` or `updated (stamped)`.
     Local edits are replaced; the old text stays in git history and shows in `git diff` before the user commits.
3. `--update` now refreshes lifecycle-rules + the AGENTS block + the managed rule files, and creates any **missing**
   project-owned file. It never overwrites `profile.md` or `test-environment.md`.
4. Header comment and `--help` describe the new behaviour.

### 5.4 `doctor.sh`

- New check **`managed_rules_current`** for the two managed files: stamp present and equal to the plugin version →
  PASS; older or missing stamp → FAIL (`run sdlc-lifecycle init --update`); file missing → INFO skip (already a FAIL in
  `ai_sdlc_files`).
- Both stamp checks compare versions in order: project **newer** than plugin → INFO `plugin_older_than_project`
  ("update the ai-sdlc plugin in this tool"), which does not stop a run.
- Header comment lists the new check.

### 5.5 `sdlc-lifecycle` skill, lifecycle rules, AGENTS block, templates, docs

- **Start check 1:** today's behaviour ("stamp outdated → **offer** `init --update`"), now triggered by
  `rules_stamp_current` **or** `managed_rules_current`. The user decides when to update.
- **`init` mode text:** `--update` now also refreshes `code-practices.md` and `figma-check.md`; it never overwrites
  `profile.md` or `test-environment.md`. Afterwards show the `updated` lines and remind the user to commit `.ai-sdlc/`.
- **`doctor` mode text:** fix for `managed_rules_current` = `init --update`.
- **`learn` mode:** a rule goes in this repo (`templates/`, `lifecycle-rules.md` or a skill); a fact about one app goes
  in that app's `profile.md`; a decision about one feature goes in its design doc. Never edit a managed rule file in a
  project. Remove the sentence "since `init --update` skips `.ai-sdlc/rules/*`" and the offer to add a rule to the
  app's rule files.
- **`lifecycle-rules.md` rule 10:** same three destinations as `learn`; drop "a rule for one project goes in that
  project's `.ai-sdlc/` (`rules/*` …)".
- **`AGENTS.md` block text:** says `code-practices.md` / `figma-check.md` are plugin-managed (every project gets the new
  block on its next update).
- **Template headers** of `code-practices.md` / `figma-check.md`: replace "Edit this file when a review … next free
  number" with "Plugin-managed: change it in the Ai-SDLC repo (`sdlc-lifecycle learn`)".
- **`README.md`, `UPGRADE.md` §3:** what `--update` now does; commit `.ai-sdlc/` afterwards.

### 5.6 Tests (`tests/run.sh`)

- Fresh android and generic init: stamped managed files with the right version and set; body == template.
- `--update`: older stamp → rewritten; same version → `unchanged`; unstamped (pre-change project) → stamped and
  replaced; locally edited → replaced.
- `--update` on a generic project stays generic (set read from the stamp, no `settings.gradle`).
- Never downgrade: stamp newer than the plugin → `kept`, file unchanged; doctor INFO, not FAIL. Same for `lifecycle-rules.md`.
- `profile.md` and `test-environment.md` never overwritten by `--update`; mismatched sets in the two stamps → exit 1.
- doctor: `managed_rules_current` PASS / FAIL (old version, no stamp).
- Existing tests keep passing (update expected output where new lines appear).

## 6. Calls I made (check these while reading)

- C1. Only `code-practices.md` and `figma-check.md` are plugin-managed.
- C2. `test-environment.md` stays project-owned even though TE-04 / TE-06 are generic; a generic TE change still needs
  a hand copy.
- C3. The stamp is written by `init.sh`, not stored in the templates.
- C4. Local edits to managed files are overwritten without a backup file; git keeps the old text.
- C5. No automatic sync and no plugin-made commits: `init --update` refreshes, the user commits.
- C6. A tool with an older plugin never downgrades a project; doctor reports INFO.

## 7. Left to the builder

- Message wording and README/UPGRADE prose; shell structure in `init.sh` / `doctor.sh`; test helper refactoring.
- Whether this ships as 1.3.0; the release follows `UPGRADE.md`, and only when the user asks.
