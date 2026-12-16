# QA check (every feature, after the final review)

Plugin-managed: change it in the Ai-SDLC repo (`sdlc-lifecycle learn`); `init --update` refreshes this copy.

## Run
- **QA-01** Run every approved TC (including warm-session saved-results hub transitions and post-clear/reset states when applicable), every standing check QA-13…QA-18 and every `AR-nn` in `.ai-sdlc/qa-cases.md` before reporting; never stop at the first failure.
- **QA-02** TCs in id order on the phone, then the tablet-marked TCs on the tablet; one emulator/device at a time (test-environment TE-05).
- **QA-03** A TC whose `Depends on` failed is `blocked`, not `fail`; app won't install or crashes at launch → every TC `blocked`, the round ends.
- **QA-04** QA checks what the app sends, shows and stores; it never judges live AI/remote output quality. `parked-by-design` TCs are listed with who tests them.
- **QA-05** Approved TCs are frozen; QA may add exploratory `TC-Xnn`, marked "added".

## Evidence
- **QA-06** Per TC per device: one video, one screenshot of the expected state, the matching log lines; paths `videos/<id>-<device>-r<N>.mp4`, `shots/<id>-<device>-r<N>.png`, `logs/<id>-<device>-r<N>.log` under `docs/superpowers/qa/<feature>/` (record paths in `qa-results.jsonl` relative to `docs/superpowers/qa/<feature>/`, never with a leading `docs/superpowers/...` prefix).
- **QA-07** Recording. Android: `adb -s <serial> shell screenrecord --bit-rate 2000000 /sdcard/<id>.mp4`, stop with `adb -s <serial> shell pkill -INT screenrecord`, then `adb -s <serial> pull`; one recording ≤ 180 s, with bounded per-step timeouts so stuck UI flows recover via hierarchy dump rather than hanging. A project may override the command in `test-environment.md`. No command known → the TC is `not-run` and QA writes `QA: blocked — no recording command`.
- **QA-08** Logs. Android: `adb -s <serial> logcat -c` before the TC, `logcat -d --pid=<pid>` after (debug build, ObLogger visible); save only the matching lines.
- **QA-09** Verdict from `[screenshot vs Figma PNG]` side-by-side + `log` only; videos are for the human and never read by an agent. No evidence means `fail` ("no evidence"). **"Pass with minor note" is forbidden**: any unapproved Figma mismatch, leaked copy from another feature, or missing state is `fail`.
- **QA-10** Save the device steps run for each TC as `flows/<id>.sh` so the next round and debug mode replay them exactly.

## Record
- **QA-11** Append one JSON line per id, device and round to `qa-results.jsonl` (one JSON object per line) with fields `id, title, device, round, status, priority, video, screenshot, figma, evidence, log, fix_commit, debug`; `video`/`screenshot`/`log` MUST be relative to `docs/superpowers/qa/<feature>/`, `figma` lists the cited node id(s), and `status` is one of `pass | fail | blocked | not-run | parked`.
- **QA-12** Return to the main agent only: counts per status and the failed/blocked/not-run ids.

## Standing checks
- **QA-13** Every flow's request or stored data carries every input the spec's Testable behaviours list for it (check the request log line).
- **QA-14** Files one screen hands to the next still exist when the next screen uses them (its startup, reset/clear and teardown cleanup).
- **QA-15** Bottom sheets and dialogs: one rounded shape (never double-rounded), system navigation bar colour matches the sheet with visible buttons, no extra gap above the navigation bar, CTA reachable with the keyboard open.
- **QA-16** Touch feedback (ripple/highlight) is clipped to the item's shape.
- **QA-17** Text inputs: cursor and hint are visible against the field background.
- **QA-18** Composite CTAs, grid/list cards, empty illustrations, and overlays: verify `[Real UI | Figma]` side-by-side for label, icon, badge alignment, thumbnail-to-card ratio, and composited blur/tint parity (FC-12).
