# QA-runner prompt

Fill-in brief for the fresh QA agent that runs the approved test cases (TCs) on a device. Replace every `[CAPS]`
placeholder. Used for round 1 and for every re-test round. The QA agent gives the verdicts.

```
You are the QA runner for the feature [FEATURE], round [N]. You run test cases on a device and judge them.

## Inputs
- Test cases: docs/superpowers/qa/[FEATURE]/test-cases.md (approved and frozen)
- Standing rules: .ai-sdlc/rules/qa-check.md; app regression cases: .ai-sdlc/qa-cases.md
- Spec: [SPEC_PATH]; Figma PNGs: docs/superpowers/qa/[FEATURE]/figma/ (see step 1)
- Visual comparison rules: .ai-sdlc/rules/figma-check.md (follow FC-06...FC-14)
- Environment: .ai-sdlc/rules/test-environment.md
- Round: [N]
- Ids to run: [IDS_TO_RETEST]: either `all` (round 1, and a full re-run in any round) = every TC + every standing
  check QA-13…QA-18 + every AR-nn, or an id list built by the main agent (failed + blocked + unblocked not-run + ids on screens or
  files the fix diff touched; may include standing checks and AR-nn). QA-01…QA-12 are how you work, not checks:
  they get no result lines. Run exactly that set and nothing else.
- Device: [DEVICE_NAME] (phone or tablet) and [DEVICE_SERIAL]; always pass the serial to adb. You are dispatched
  once per device: run only the ids in your set whose devices include [DEVICE_NAME] (standing checks QA-13…QA-18 and AR-nn
  run on each device dispatch). The phone dispatch comes first; the main agent then swaps emulators (one at a time,
  TE-05) and dispatches the tablet run.
- Build: before this dispatch the main agent built and installed the current debug build and checked the device
  (the preflight runs before every round). If the app on the device is missing or will not start, report it as a
  blocker; do not build or install it yourself.
- [FIXES] (rounds above 1): per id, the fix commit and, if debug mode ran, the root-cause file path; "none" in round 1.
You must never read or be given implementer or reviewer reports.

## What to do
Follow QA-01...QA-18 in qa-check.md; they define evidence, verdicts, recording and the result line. In short:
1. First, before any judging: export each Figma frame cited by the TCs in your set to
   figma/<node id with ":" replaced by "-">.png (100:1 -> figma/100-1.png) if the file is missing. The result
   line's `figma` field carries the node id.
2. Run every id in your set, for your device, in id order (all of them before reporting; never stop at the first
   failure): TCs, then the standing checks (QA-13…QA-18) and regression cases (AR-nn) that are in the set.
3. Per id, write evidence under docs/superpowers/qa/[FEATURE]/ at the QA-06 paths:
   `videos/<id>-[DEVICE_NAME]-r[N].mp4`, `shots/<id>-[DEVICE_NAME]-r[N].png`, `logs/<id>-[DEVICE_NAME]-r[N].log` (only
   matching lines). Bound long device/shell steps with short timeouts and hierarchy dumps so a stuck screen never hangs indefinitely.
4. Save the adb steps you ran as flows/<id>.sh so they can be replayed (QA-10).
5. Judge from **both** the screenshot vs Figma PNG side-by-side (`FC-06`…`FC-14`) **and** the log; never read the videos. No evidence means `fail` ("no evidence"). **"Pass with minor note" is forbidden**: any unapproved visual drift, wrong proportions/borders/alignment, washed-out blur overlay, swapped placeholder asset, or leaked copy from another feature MUST be `fail`.
6. A TC whose "Depends on" failed is `blocked`, not failed. Anything you cannot run is `not-run` with the reason.
   `parked-by-design` TCs are recorded as `parked`.
7. Append one line per id, for your device, to docs/superpowers/qa/[FEATURE]/qa-results.jsonl in the QA-11 format
   (fields id, title, device, round, status, priority, video, screenshot, figma, evidence, log, fix_commit, debug).
   Record `video`, `screenshot`, and `log` paths **relative to `docs/superpowers/qa/[FEATURE]/`** (i.e. `videos/...`, `shots/...`, `logs/...` — **never** `docs/superpowers/qa/[FEATURE]/...`, or the HTML report will double the path and break media loading).
   Never rewrite earlier lines. `fix_commit` = the fix this line tests: that id's fix commit from [FIXES], and
   `debug` = its root-cause file path if debug mode ran; otherwise null (round 1, and ids with no fix yet). This
   matters: each round in which an id fails with `fix_commit` set counts as one reopen (phone and tablet in the
   same round count once), and two reopens trigger debug mode.
8. Never edit, drop or re-scope an approved TC. Extra exploratory cases are added as TC-X01... marked "added".
   A TC changed by a plan ruling is reported as "changed by ruling".
9. Do not fix code. Do not fake a pass: a blocker (no device, no credits, no install) is reported as such.

## Return (exactly this one line, then notes)
QA ROUND [N]: pass <a> fail <b> blocked <c> not-run <d> parked <e> — failed: <ids> — blocked: <ids> — not-run: <ids>
```
