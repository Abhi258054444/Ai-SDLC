# QA stage, fix mode and QA feedback loop — design

Date: 2026-12-14 · Base branch: `main` · Plugin version at design time: 1.4.0 · Superpowers: 7.0.2 (unchanged)

## 1. Intent and why

**Evidence.** In the AI Logo Mockup feature (Antigravity session, 14 Dec 2026), the lifecycle reported "done, all ✅".
The user then had to send **9 correction messages carrying 19 issues**: 17 visual (Figma parity), 1 functional, 1
caused by an earlier fix. Two issues came back after a fix ("still same issue"). The functional one was the worst:
the logo image was **not sent in any of the 3 generation flows**, and it passed unit tests, the task reviews, the
final review and the visual check. The earlier Redeem Offer feature had the same shape at a smaller scale (1 message,
2 visual issues). Every one of these was found by the user on a device after handoff.

**Root causes in today's lifecycle**
- The agent that builds a screen also checks it. Its visual-check table marked all 9 Mockup screens ✅; the user then
  found 17 visual issues on them. Rule 6 / FC-16 ("controller opens the images itself") was not enough.
- No one runs a feature **end to end**. The user said "don't test live AI results"; that was read as "don't run the
  flow", so the request that lacked the image was never looked at, although the log shows it without judging any AI
  output.
- Fixes after handoff (all 9 Mockup rounds) were only built and unit-tested: no review, no device re-test. Two did
  not fix the issue; one added a new gap.
- A repeated failure got another guess, never a log-first investigation.

**What the user wants:** a QA section in the lifecycle that finds these before the user does, with a feedback loop
that makes later features better, and final proof (every test case with status and video) as a cheap,
PR-review-like web page.

## 2. Goals, non-goals, anti-goals

**Goals**
- G1. Every feature gets numbered **test cases (TCs)** written before any code, from the spec, Figma and API docs,
  by an agent that did not and will not build the feature. The user reviews them with the plan (gate 2).
- G2. After the final review, an independent **QA agent** runs all TCs + standing checks + app regression cases on
  the phone and tablet, records a **video per TC**, and decides pass/fail from screenshots and logs.
- G3. Failures go back through SDD (implementer → scoped review) and QA re-tests, **max 10 rounds**.
- G4. An issue **reopened twice** stops guess-fixing: log-first debugging proves the root cause before a fix.
- G5. A script (not an agent) builds one **local HTML report**: every TC, status, video, evidence, round history.
- G6. Issues found by the user after handoff go through **`sdlc-lifecycle fix`**: same fix → review → QA re-test →
  report steps, and reopen counting.
- G7. Every issue that reaches the user is logged and can become a standing check or an app regression case
  (`learn`), so "issues that reached the user per feature" can fall from 19 toward 0.

**Non-goals**
- Judging live AI output quality (the user tests that on their device). QA checks what the app **sends and shows**.
- Pixel-diff automation against Figma, Espresso UI suites per feature, CI.
- Changing superpowers. QA is added through the Ai-SDLC lifecycle rules, which take precedence (as rule 8 already
  changes finishing).
- Publishing the report as a claude.ai artifact (the user has no login there; videos are large).

**Anti-goals** (failure even if it technically works)
- A1. The builders write or edit the test cases, or QA reads the builders' reports.
- A2. A ✅ without a screenshot, log line or video behind it.
- A3. The report or the video review costs many tokens (an agent writing HTML, or reading videos).
- A4. QA stops at the first failure and hands over one issue at a time.
- A5. A third guess-fix of the same issue.
- A6. QA asks the user questions mid-run (rule 1 still holds: park, never ask).
- A7. Faked results to get past a blocker (rule 3).

## 3. Constraints (verified)

- Superpowers SDD 7.0.2 (`subagent-driven-development/SKILL.md`, `references/final-review.md`): after the final
  review "delete this plan's workspace", "there is no second fix wave", the controller never fixes code itself, one
  implementer at a time, ledger lines drive resume. The QA rule must override the first two explicitly.
- `sdlc-lifecycle` `resume` finds unfinished ledgers by missing `complete` lines for tasks, final review or finishing.
- Managed rule files: `init.sh` `MANAGED_FILES=(rules/code-practices.md rules/figma-check.md)`, doctor's
  `MANAGED_FILES` / `PROJECT_FILES`, stamp regex in `version-lib.sh`. Tests: `check_templates_complete`
  (`has_ids` per prefix), `check_rules_complete` (rules 1–12 bold-titled, version stamp), `check_skill_modes`
  (headings start/resume/init/doctor/learn), `check_leak_check` (no app names outside `docs/`).
- `android-adb-testing` already has the log-first workflow (`logcat -c`, repro, `--pid` dump to
  `.superpowers/sdd/<plan>/logs/<BUG_ID>-R{n}.log`, strip diagnostics) and `screenrecord`; `systematic-debugging`
  exists in superpowers. Nothing in the lifecycle triggers them today.
- Machine: `node` 24, `jq`, `python3` present; **`ffmpeg` absent**. `adb screenrecord` caps one recording at 180 s.
- The user runs **one emulator at a time** (phone, then tablet).
- In Antigravity, the Mockup session's main agent ran the emulators; whether `invoke_subagent` (`self`) can drive
  adb/emulators is not yet confirmed. In Claude Code and OpenCode, subagents have a shell.
- Rule 8 unstages `docs/superpowers/` at finishing, so everything QA writes there stays on disk, out of the change set.

## 4. Approaches considered

| | Approach | Trade-off | Verdict |
|---|---|---|---|
| A | Separate QA stage after the final review, run by a fresh QA agent with its own checklist; failures go through SDD fixes; QA re-tests | More agent and device time per feature; independence is what was missing | **Chosen by the user** |
| B | Make each task's visual check stricter (same agent, no new stage) | Cheaper, earlier; but the builder still checks itself, and cross-task bugs (the logo handoff) fall between tasks | Rejected |
| C | Automated Espresso + Figma screenshot diff | Repeatable, but noisy diffs (fonts, status bar, sample data) and heavy per feature | Rejected as the main approach; its "replayable" idea is kept: QA saves each TC's adb steps as a script |

Test-case authorship (user's question): builders writing TCs test what they built, not what was asked → a **fresh
QA-author agent writes them at plan time, from spec/Figma/API only**, and the user approves them at gate 2.

## 5. The design

### 5.1 The lifecycle with QA (phase map)

```
1  Start checks                 (+ reads qa-check.md, qa-cases.md)
2  Brainstorm + design   GATE 1 (+ spec gets a "Testable behaviours" section)
3  Plan + test cases     GATE 2 (+ QA-author writes test-cases.md; user approves plan AND TCs)
4  SDD setup                     (unchanged)
5  Build each task (SDD)         (unchanged, incl. per-task visual check, rules 5–7)
6  Final whole-branch review     (unchanged, but the workspace is NOT deleted)
7  QA run ⇄ QA fix loop          (NEW, max 10 rounds; reopened ×2 → debug mode)
8  Final verification            (unit tests, build, lint vs baseline on the post-QA code)
9  QA report                     (NEW, script-built HTML)
10 Finishing (rule 8)            (+ delete workspace only after "QA: complete")
11 User tests → `fix` mode → qa-log.md → `learn`   (NEW)
```

### 5.2 Spec: "Testable behaviours" (phase 2)

brainstorming's design doc gets one more section, written by the main agent and approved at gate 1: per flow, what
the app must **send** (request, fields, attached files), **show** (screen + Figma frame per state), **store**
(files, prefs, DB), and what is **out of QA's reach** (e.g. live AI result quality → the user). This is the
QA-author's main input. The lifecycle rule tells brainstorming to include it; brainstorming itself is unchanged.

### 5.3 Test cases (phase 3)

- **Who:** a fresh **QA-author** subagent, dispatched by the main agent after the plan is written, with the brief
  `skills/sdlc-lifecycle/references/qa-author-prompt.md`. Inputs: spec (incl. Testable behaviours), Figma frame map
  and exported PNGs, API docs the user gave, `rules/qa-check.md`, `qa-cases.md`. **Never** the plan's code, the
  repo's changed files, or any implementer report.
- **Output:** `docs/superpowers/qa/<feature>/test-cases.md`. One block per TC:

  ```
  ### TC-07 — Let AI Decide sends the logo image          P1 · device · phone+tablet
  Source: spec §5 Testable behaviours "Let AI Decide"; Figma 757:17123
  Depends on: TC-02
  Steps: 1. From AI Tools open AI Logo Mockup … 4. Tap Generate
  Expect (screen): chat shows the user's prompt bubble with the logo thumbnail (757:17123)
  Expect (log/request): aiMockupChatbot request has an `image` part (or multi_images) — ObLogger request line
  ```
  Fields: id, title, priority (P1 must pass / P2 should pass), kind (`device` | `log` | `parked-by-design`),
  devices, source, depends on, steps, expected screen (Figma frame), expected log/request line.
- **Coverage rule:** every Testable behaviour and every Figma frame/state in the frame map is covered by ≥ 1 TC;
  the file ends with a coverage table (behaviour/frame → TC ids). `parked-by-design` TCs say who tests them
  (e.g. live AI quality → the user).
- **Gate 2:** the main agent shows the plan and the TC list together; the user approves or edits both. Approved TCs
  are **frozen**: later agents never edit or drop them. QA may add exploratory TCs (`TC-X01…`, marked added).
- **Plan ruling changes behaviour mid-run** (SDD ruling): the main agent notes the affected TC ids in the ledger;
  QA reports them as "changed by ruling", never silently re-scoped.

### 5.4 QA run (phase 7)

Starts when the final review's fix wave is re-reviewed. The rule overrides final-review.md's "delete the workspace".

**QA always runs, for every feature and both template sets.** A feature with no screens gets `log` TCs only
(requests, stored files, log lines), run on one device. A project whose recording or device driving is not set up
(generic set with `TODO(user):` left, §5.12) runs what it can, writes `QA: blocked — <what is missing>` for the rest,
marks those TCs `not-run`, and still builds the report and writes `QA: complete`, so resume never stalls on it.

1. **Preflight (main agent):** debug build installed (TE-06); test account and credits (TE-07/08); start the phone
   emulator only (TE-05). A blocker (no device, no credits) → ledger `QA: blocked — <why>`, every affected TC
   `not-run`, report still built; never faked (rule 3).
2. **Dispatch the QA agent** (fresh, standard-or-better model) with `qa-runner-prompt.md`: TC file, qa-check.md,
   qa-cases.md, the spec, Figma PNGs, test-environment.md, the round number, and for rounds > 1 the TC ids to re-test.
   Not the implementer or reviewer reports.
3. **The QA agent runs everything before reporting** (user decision): all TCs in id order on the phone, then the
   main agent swaps to the tablet and the TCs marked tablet run there. Never stop at the first failure. A TC whose
   `Depends on` failed is `blocked` (not failed) and re-runs next round. App won't install / crashes at launch →
   every TC `blocked`, the round ends at once and goes to the fix loop.
4. **Per TC, per device:** `adb screenrecord --bit-rate 2000000` → `videos/TC-07-phone-r1.mp4` (stop with
   `pkill -INT screenrecord`; one TC ≤ 180 s); screenshot of the expected state; `logcat -c` before and a `--pid`
   dump after, saving only the matching lines as evidence; the adb steps it ran → `flows/TC-07.sh` (replayable).
5. **Verdict** from screenshot + log only (videos are for the human, never read by an agent). Visual comparison
   follows figma-check.md FC-06…FC-14 and qa-check.md. Each verdict needs evidence: a screenshot path and/or the log
   line; none → the verdict is `fail` ("no evidence").
6. **Standing checks** (`rules/qa-check.md`) and **app regression cases** (`.ai-sdlc/qa-cases.md`) run in the same
   round, recorded like TCs (ids `QA-nn`, `AR-nn`).
7. **Output:** one JSON line per TC/check per device per round appended to
   `docs/superpowers/qa/<feature>/qa-results.jsonl`:

   ```json
   {"id":"TC-07","title":"Let AI Decide sends the logo image","device":"phone","round":1,
    "status":"fail","priority":"P1","video":"videos/TC-07-phone-r1.mp4","screenshot":"shots/TC-07-phone-r1.png",
    "figma":"757:17123","evidence":"request_data has no image part","log":"logs/TC-07-phone-r1.log",
    "fix_commit":null,"debug":null}
   ```
   `status` ∈ `pass | fail | blocked | not-run | parked`. The QA agent returns only counts + failed ids.

**Device driving in Antigravity:** if the builder confirms subagents can run adb/emulator commands there, the QA
agent drives the device as in the other tools. If not, the QA agent writes `flows/TC-nn.sh` per TC, the main agent
runs them (recording + screenshots + logs into the same paths), and a second QA dispatch judges the evidence. Either
way the verdicts come from the independent QA agent.

### 5.5 QA fix loop (max 10 rounds)

```
round N (1..10):
  failures (all of them) → ONE fix subagent (SDD implementer template + the failing TCs and their evidence paths)
    rounds 1–3: resume the original implementer of the touched task(s) where the tool allows, else fresh
    rounds 4+: fresh implementer on a stronger model (SDD Model Selection)
  → scoped re-review of the fix diff (SDD re-review-prompt, CP-nn PASS/FAIL lines, rule 7)
  → QA re-tests: failed + blocked TCs, plus every TC on a screen/file the fix diff touched
  ledger: QA: round N/10 (X fixed, Y open — TC ids; commits a7..b7)
all P1/P2 pass → FULL re-run of every TC once (catches fixes that broke something else)
  new failure → back into the loop (same round count)
round 10 still failing → each open TC parked with evidence: "QA: parked TC-nn — <why>"
```

Commits from QA fixes stay on the feature branch (rule 8 soft-resets them at finishing).

### 5.6 Reopened twice → debug mode

- **Reopened** = an issue (a TC, standing check, regression case, or a `fix`-mode issue) fails again after a fix
  that claimed to fix it. Counted per issue id. The count is derived from `qa-results.jsonl`: the number of distinct rounds in which the id has a `fail`
  line whose `fix_commit` (the fix that line tests) is set; phone and tablet in one round count once, and a user
  "still same issue" line takes its own round (build-time ruling). It stays on disk after the workspace is deleted; the ledger line
  `QA: TC-07 reopened 2` is a convenience copy. **Counts carry across the handoff:** a TC reopened once in QA and then
  reported by the user as "still same issue" in `fix` mode is at reopen 2 → debug mode. A `fix`-mode issue with no TC
  gets one (§5.10 step 3) and is counted the same way; its `qa-log.md` `Reopened:` field mirrors the count.
- At **reopened 2** the next fix for that issue runs in **debug mode**, brief `debug-mode-prompt.md`, fresh
  implementer on a stronger model, with superpowers `systematic-debugging` and `android-adb-testing` (log-first):
  1. No code fix yet. List what was tried and why it failed (from the report file).
  2. Add temporary logs on the path: `ObLogger.d(TAG, "[SDLC_DIAG] <ISSUE-ID> …")` — inputs, branch taken, file
     exists, request body, view size/colour. (Generic set: the project's logger, named in profile.md.)
  3. Debug build → `logcat -c` → reproduce the exact TC steps (`flows/TC-nn.sh`, recorded) → filtered logcat →
     `logs/<ISSUE-ID>-r<N>.log`. **UI issue:** also `uiautomator dump` (view tree: real sizes, padding, drawables).
  4. Write the root cause quoting the log/view-tree lines that prove it.
  5. Fix the root cause → reproduce again → a fresh log shows the fix → QA re-test with video.
  6. Remove every `[SDLC_DIAG]` line (the fix diff must contain none); keep permanent `ObLogger.e` checks.
- The scoped re-reviewer rejects a root cause the quoted log does not support.
- Fails again after debug mode → debug mode again (never back to guessing), within the 10-round cap.
- Root cause + log excerpt go to `docs/superpowers/qa/<feature>/logs/` and into the result line's `debug` field.

### 5.7 Final verification (phase 8)

On the post-QA code: unit tests, assemble, lint vs the TE-04 baseline. Failures here go into the QA loop as
`BUILD-nn` issues (same cap). Then ledger `QA: complete (P pass, B blocked, K parked; rounds used R)`.

### 5.8 QA report (phase 9)

- **`scripts/qa-report.mjs`** (node, no dependencies; wrapper `scripts/qa-report.sh`), run by the main agent:
  `bash <plugin>/scripts/qa-report.sh docs/superpowers/qa/<feature>`. Reads `test-cases.md` (titles, priority,
  source) and `qa-results.jsonl`; writes `qa-report.html` next to them from a fixed template
  (`scripts/qa-report-template.html`). Zero model tokens.
- **Page:** header totals (pass / fail / blocked / parked / not-run, rounds used, issues debugged); filters (All,
  Failed, Parked, Fixed in a round, Debugged) and search; one row per TC with phone/tablet status; expand → videos
  (`<video>` with relative `src`), Figma vs app screenshots side by side, evidence/log line, history across rounds
  (r1 ❌ evidence → fix commit → r2 ✅), debug root cause with its log lines; a coverage table (behaviour/frame → TCs).
- Opened with `open` (macOS) / the path printed for others. Stays on disk; unstaged by rule 8.
- `fix` mode re-runs the script, so the page always shows the latest state.

### 5.9 Finishing (phase 10)

Rule 8 as today, plus: the workspace (`.superpowers/sdd/<plan>/`) is deleted only after `QA: complete`; the final
message lists rulings, parked items, blocked TCs and the path of `qa-report.html`.

### 5.10 `fix` mode (phase 11) and the feedback log

New mode **`sdlc-lifecycle fix "<issue>"`** (screenshots/video welcome), for issues the user finds after handoff:

1. Start checks. Context = the feature's spec, plan, `docs/superpowers/qa/<feature>/` and `backup/<branch>-<sha>`.
   The workspace is gone, so `fix` keeps one ledger per issue: `.superpowers/sdd/<feature>-fix-<ESC-nn>/progress.md`
   (build-time ruling); its QA rounds continue from the feature's highest round in `qa-results.jsonl`.
2. Log the issue in `.ai-sdlc/qa-log.md` (§5.11) with an id `ESC-nn`, its type, and which TC / check should have
   caught it and why it didn't (QA-author or QA agent answers, not the user).
3. If no TC covers it, the QA-author adds one (`TC-Ann`, marked "added after handoff") — shown to the user in the
   final message; no gate.
4. Fix → scoped review → QA re-test (that TC + TCs on touched screens, with video) → new result lines → report
   regenerated. A "still same issue" from the user counts as a reopen; at 2 → debug mode (§5.6). Cap 10 rounds per issue.
5. **Git state — never undo the user's work.** At fix start the main agent records `START = HEAD` and reads the
   state:
   - **Rule-8 state** (feature staged, uncommitted): commit the staged set as a temporary snapshot commit
     (`ai-sdlc: fix-mode snapshot`) so fixes have a clean diff to review.
   - **User already committed or merged the feature:** nothing to snapshot; fixes build on their commit.
   - **Unstaged or unrelated edits of the user's own:** rule 12 applies: stop and ask (build on top / commit first /
     worktree). Never mix silently. Rule 12's check is otherwise not run in `fix` mode, since the staged feature is
     expected.
   Fix commits go on top. At the end: create `backup/<branch>-<sha>` of the final commit, then
   `git reset --soft START`: the snapshot (if any) and the fixes end up staged together, and **nothing at or below
   `START` is ever reset**. Then unstage `docs/superpowers/` as rule 8 does. No push.

`.ai-sdlc/qa-log.md` (project-owned) — one entry per escaped issue:

```
### ESC-07 — Generate button has extra space below on bottom sheets      2026-12-14 · AI Logo Mockup
Type: visual | functional | regression | crash · Found by: user (fix mode)
Should have been caught by: QA-12 (bottom sheet insets) — missed because: check only looked above the nav bar
Fix: <commit/summary> · Reopened: 0 · Became: QA-12 tightened (learn, v1.5.x) | AR-04 | feature-only
```
The file ends with a per-feature tally ("issues that reached the user").

### 5.11 `learn` reads the log

`learn` (rule 10, unchanged process: problem → conflict → generalized solution → where it belongs → user confirms)
also reads `qa-log.md` entries with no "Became:" yet. Generic misses → tighten/add a `QA-nn` in the plugin's
`qa-check.md`; app-specific → a new `AR-nn` in the project's `.ai-sdlc/qa-cases.md`; one-feature only → that
feature's spec. It then fills "Became:".

### 5.12 Plugin changes

| Area | Change |
|---|---|
| `lifecycle-rules.md` | New **13 QA stage** (§5.3–5.4, 5.7, 5.9), **14 QA fix loop** (§5.5–5.6), **15 Fixes after handoff** (§5.10–5.11). Rule 1: "…through the final review, QA and finishing…". Rule 2: QA agents are helpers (text/files only). Rule 3: QA blockers. Rule 5: per-task visual check stays (QA does not replace it). Rule 8: workspace deletion after `QA: complete`; `docs/superpowers/` incl. `qa/`. Rule 9: resume covers QA and fix ledgers. Rule 10: reads qa-log.md. Stamp → v1.5.0. |
| Templates (android + generic) | New managed `rules/qa-check.md` (ids `QA-01…`; header "Plugin-managed: change it in the Ai-SDLC repo"): how TCs are run and evidenced, video/log rules, blocked vs failed, standing checks seeded from the Mockup misses (bottom-sheet corners/insets/nav-bar colour+icons, ripple masks match shape, cursor/hint contrast on dark inputs, grid thumbnail ratio, CTA badge alignment, files handed to the next screen survive its startup/clear, every flow's request carries the inputs the spec lists). New project-owned `qa-cases.md` (`AR-nn`, empty with a header) and `qa-log.md` (header + tally). Recording and log reading live in the **managed `qa-check.md`**, so existing projects get them on `init --update` (`test-environment.md` is never overwritten): android = `adb screenrecord --bit-rate 2000000`, ObLogger + `logcat --pid`; generic = "use the commands in `test-environment.md`/`profile.md`; if none, the TC is `not-run` and QA writes `QA: blocked`". A project may override them in `test-environment.md` (qa-check.md says so); no new TE ids. |
| `scripts/init.sh` | `MANAGED_FILES` += `rules/qa-check.md`; creates missing `qa-cases.md`, `qa-log.md`; never overwrites them. |
| `scripts/doctor.sh` | `MANAGED_FILES` / `PROJECT_FILES` updated; INFO when `node` is missing (report can't be built); INFO when `ffmpeg` is missing is **not** needed. |
| `scripts/qa-report.sh` + `qa-report.mjs` + `qa-report-template.html` | New (§5.8). |
| `skills/sdlc-lifecycle/SKILL.md` | start: phases 3, 7–9; resume: QA and `fix` ledgers; new `## fix` mode; learn: reads qa-log.md; doctor text for the new files. |
| `skills/sdlc-lifecycle/references/` | New `qa-author-prompt.md`, `qa-runner-prompt.md`, `debug-mode-prompt.md`; `tool-notes.md`: device driving per tool (§5.4). |
| `skills/android-adb-testing` | Link the lifecycle's debug mode to its log-first workflow; per-TC recording/screenshot/log paths under `docs/superpowers/qa/<feature>/`. |
| Version + docs | 1.5.0 in all manifests, README (phases, fix mode, report), UPGRADE (`init --update` adds qa-check.md and the two project files; commit `.ai-sdlc/`). |
| `tests/run.sh` | `rules_complete` 1–15 + v1.5.0; `templates_complete` includes qa-check.md (`QA` ids), qa-cases.md, qa-log.md (TE stays 10); `skill_modes` includes `## fix`; init creates/never overwrites the project QA files and manages qa-check.md; doctor passes with them; qa-report.mjs builds a page from a fixture jsonl (all statuses, missing video, HTML-escaped text); leak check stays clean. |

### 5.13 Ledger lines (resume reads these)

```
QA: test cases authored (N TCs, approved at gate 2)
QA: blocked — <why>
QA: round N/10 (X fixed, Y open — TC ids; commits a7..b7)
QA: TC-07 reopened 2 → debug mode
QA: full re-run clean | QA: full re-run — new failures TC ids
QA: parked TC-nn — <why>
QA: complete (P pass, B blocked, K parked; rounds used R)
```
`resume` continues at the first QA step without its line; a QA round without its line re-runs that round.

## 6. Calls I made (check these while reading)

- C1. QA runs **after** the final review, not per task; the per-task visual check (rule 5) stays.
- C2. One fix subagent per round with all failures; rounds 4+ fresh on a stronger model; full re-run at the end.
- C3. Reopened ×2 replaces my earlier "same TC fails 3 times" escalation; debug mode repeats on later failures.
- C4. Verdicts from screenshot + log; videos for the human only. A verdict without evidence is a fail.
- C5. P1/P2 priorities; the loop aims at all P1 and P2 passing; parked items list both.
- C6. Report = local HTML built by node; not an artifact.
- C7. `fix` mode keeps its own ledger and the staged-not-committed convention; no gate for a TC added after handoff.
- C8. New file names: `rules/qa-check.md` (managed), `.ai-sdlc/qa-cases.md`, `.ai-sdlc/qa-log.md` (project-owned);
  ids `TC-`, `QA-`, `AR-`, `ESC-`, `BUILD-`.
- C9. Video at 2 Mbit/s without ffmpeg; one recording per TC per device per round.
- C10. Version 1.5.0 (minor: new stage and mode, no breaking file moves).
- C11. `fix` mode never resets below the HEAD it started from; the user's commits stay; their own uncommitted edits
  trigger rule 12's question (builder-check Q1).
- C12. Recording and log commands go in the managed `qa-check.md`, overridable in `test-environment.md`; no TE-11/12
  (builder-check Q2).
- C13. QA always runs; no-screen features get `log` TCs; anything that can't run is `not-run` + `QA: blocked`, and
  `QA: complete` is still written (builder-check Q3).
- C14. Reopen counts come from `qa-results.jsonl` and carry from QA into `fix` mode (builder-check Q4).

## 7. Left to the builder

- Exact wording of the three prompts, qa-check.md items beyond the seeded list, and README/UPGRADE prose.
- Confirm in Antigravity whether subagents can drive adb/emulator; implement the §5.4 fallback either way in
  `tool-notes.md`.
- Report page styling and the template's structure; how `test-cases.md` is parsed (keep the block format strict).
- Test fixture contents; shell/node structure.
- The release itself follows `UPGRADE.md`, only when the user asks.
