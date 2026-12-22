# Upgrading Ai-SDLC and Superpowers

This guide covers two maintenance workflows:
1. Raising the pinned `superpowers` version (currently `v7.0.2`).
2. Releasing a new `ai-sdlc` version and updating installed tools and projects.

---

## 1. Raising the pinned `superpowers` version

`ai-sdlc` pins `https://github.com/obra/superpowers.git` to an exact release tag and commit `sha` (`v7.0.2` / `22f0b463e7a5e579904dd6211a520321035526f7`) across Claude Code, OpenCode, Antigravity, and Codex.

### Steps in the `Ai-SDLC` repository

1. **Resolve the new tag and commit SHA** from upstream `obra/superpowers`:
   ```bash
   git ls-remote --tags https://github.com/obra/superpowers.git 'refs/tags/v*'
   ```
   If the tag is annotated, dereference it (`^{}`) to obtain the commit `sha` (not the tag object SHA).

2. **Update `.claude-plugin/marketplace.json` and `.agents/plugins/marketplace.json`**:
   - Under the `superpowers` entry in `plugins`:
     - Update `"version"` (without leading `v`, e.g. `"7.0.2"` → `"7.1.0"`) in `.claude-plugin/marketplace.json`.
     - Update `"description"` if it mentions the version in `.claude-plugin/marketplace.json`.
     - Update `"source.ref"` to the new tag (e.g. `"v7.1.0"`) in both `.claude-plugin/marketplace.json` and `.agents/plugins/marketplace.json`.
     - Update `"source.sha"` to the exact 40-character commit `sha` in `.claude-plugin/marketplace.json`.

3. **Update `scripts/install.sh`**:
   - Update `SP_VERSION` (without `v`) and `SP_SHA` (the full commit `sha`).
   - `install.sh` uses these for:
     - Claude Code `superpowers@ai-sdlc` version checks
     - OpenCode `superpowers@git+https://github.com/obra/superpowers.git#v<SP_VERSION>`
     - Antigravity `vendor_clone` tag + `sha` verification

4. **Update `scripts/doctor.sh`**:
   - Update `SP_VERSION` so `superpowers_single_pinned` checks for the new version across all four tools.

5. **Update docs and tests**:
   - Update version references in `README.md`, `UPGRADE.md`, `skills/sdlc-lifecycle/SKILL.md`, and `skills/sdlc-lifecycle/references/tool-notes.md`.
   - Update the pinned version/`sha` assertions and stub fixtures in `tests/run.sh`.

6. **Verify before tagging**:
   ```bash
   bash tests/run.sh
   bash scripts/install.sh --dry-run all
   ```

Because users will need an updated `ai-sdlc` release to pick up the new pin, continue to **Section 2** to bump and tag `ai-sdlc`.

---

## 2. Releasing a new `ai-sdlc` version

### Steps in the `Ai-SDLC` repository

1. **Bump the version in all four manifests and `package.json`** (keep them identical, e.g. `1.0.0` → `1.1.0`):
   - `.claude-plugin/plugin.json` (`"version"`)
   - `.claude-plugin/marketplace.json` (`plugins` entry for `"ai-sdlc"` → `"version"`)
   - `.antigravity-plugin/plugin.json` (`"version"`)
   - `.codex-plugin/plugin.json` (`"version"`)
   - `package.json` (`"version"`)

2. **Update the `lifecycle-rules.md` stamp**:
   - Edit line 1 of `skills/sdlc-lifecycle/references/lifecycle-rules.md` so the HTML comment stamp matches `plugin.json`:
     ```markdown
     <!-- ai-sdlc lifecycle rules v1.1.0 -->
     ```
   - `scripts/doctor.sh` (`rules_stamp_current`) compares this stamp in each project's `.ai-sdlc/lifecycle-rules.md` against `.claude-plugin/plugin.json` and fails if they differ.

3. **Update version expectations in `tests/run.sh` (and `README.md` examples if needed)** and run the full test suite:
   ```bash
   bash tests/run.sh
   ```
   Confirm every check passes (`manifests_parse`, `manifest_names`, `claude_validate`, `agy_validate`, `opencode_js`, `leak_check`, `rules_complete`, `docs_present`, and all `doctor`/`init`/`install` tests).

4. **Commit, merge, and tag the release**:
   OpenCode (`#v<version>`) and Antigravity (`git clone --branch v<version>`) install `ai-sdlc` directly from the git release tag, so tagging `main` is required before teammates can install or upgrade to the new version:
   ```bash
   git switch main
   git merge --ff-only feature/<release-branch>
   git tag v<version>
   git push origin main v<version>
   ```
   Then create the GitHub release for `v<version>` (for example with `gh release create v<version>`).

---

## 3. Upgrading tools and projects after a release

### Upgrade each AI tool

- **Claude Code:**
  `claude plugin marketplace update ai-sdlc` followed by `claude plugin update` is required for Claude Code upgrades (`install.sh` checks versions and does not overwrite an existing install):
  ```bash
  claude plugin marketplace update ai-sdlc
  claude plugin update ai-sdlc@ai-sdlc
  claude plugin update superpowers@ai-sdlc
  ```

- **OpenCode, Antigravity, and Codex:**
  Pull the latest `Ai-SDLC` repo (`git checkout main && git pull` or download the release) and re-run `install.sh`:
  ```bash
  bash scripts/install.sh opencode
  bash scripts/install.sh antigravity
  bash scripts/install.sh codex
  # or: bash scripts/install.sh all
  ```
  `install.sh` removes the older `ai-sdlc` / `obra/superpowers` ref in OpenCode and replaces the `$HOME/.ai-sdlc/vendor/` clone and `agy` plugin install for Antigravity. For Codex upgrades, run `codex plugin marketplace upgrade ai-sdlc && codex plugin add ai-sdlc@ai-sdlc && codex plugin add superpowers@ai-sdlc`.

### Upgrade each project repository

From inside each project that uses `ai-sdlc`, run:

- In your AI tool: `sdlc-lifecycle init --update` (Claude Code: `/ai-sdlc:sdlc-lifecycle init --update`)
- Or directly:
  ```bash
  bash /path/to/Ai-SDLC/scripts/init.sh --update
  ```

`init.sh --update` refreshes `.ai-sdlc/lifecycle-rules.md` (with the new version stamp), the plugin-managed `.ai-sdlc/rules/code-practices.md` and `.ai-sdlc/rules/figma-check.md` (stamped `<!-- ai-sdlc managed rules v<version> <set>: ... -->` on line 1), the plugin-managed `.ai-sdlc/rules/qa-check.md` (the standing QA checks), and the `<!-- ai-sdlc:start -->` ... `<!-- ai-sdlc:end -->` block in `AGENTS.md`, and creates any missing project file, including `.ai-sdlc/qa-cases.md` (app regression cases) and `.ai-sdlc/qa-log.md` (issues found after handoff). It never overwrites `.ai-sdlc/profile.md`, `.ai-sdlc/rules/test-environment.md`, `.ai-sdlc/qa-cases.md` or `.ai-sdlc/qa-log.md`, and never downgrades a file stamped by a newer plugin.

`doctor` also reports `node`, which the QA report script needs. Finally, verify everything passes and commit `.ai-sdlc/` (the refreshed files and the new QA files, plus `AGENTS.md` if updated) in the project repo; `git diff .ai-sdlc` shows which rules changed:

```bash
bash /path/to/Ai-SDLC/scripts/doctor.sh
```
