---
name: android-adb-testing
description: >-
  ADB device control, instrumentation execution, ObLogger logcat diagnosis, state injection, and
  binary-clean media/artifact capture for Android SDLC QA, Developer reopened-bug log-first triage,
  and live edge-state probing. Covers `am instrument -w -r` exit-code trap, `pm clear` vs
  `am force-stop`, `exec-out screencap -p`, `screenrecord --bugreport` + `pkill -INT`, device-side
  `logcat` filters (`ObLogger:D *:S`), `cmd wifi`/`uimode`/`connectivity`, `wm` reset hygiene, and
  `run-as <pkg>` artifact dumps. Use whenever driving emulators/devices via `adb`, diagnosing
  `REOPENED` bugs via `ObLogger` traces, or checking live Phone/Tablet builds.
license: Apache-2.0
metadata:
  attribution: Adapted from skydoves/android-testing-skills (adb/*, Apache-2.0) for OptimumBrew SDLC
  keywords:
  - adb
  - am-instrument
  - logcat
  - ObLogger
  - screencap
  - screenrecord
  - wm-size
  - cmd-wifi
  - pm-clear
  - run-as
---

# Android ADB Operations & Log-First Diagnosis

Use `android-cli` (`android run`, `android layout --pretty`, `android screen capture`) for high-level interactive inspection, and pair it with **raw `adb`** commands in this skill for fast batched QA execution, `[SDLC_DIAG]` reopened-bug log extraction, state/network injection, and multi-device Phone + Tablet runs.

## Environment & Fast Execution Preflight
- **Resolve SDK binaries explicitly** (non-interactive shells often lack `adb` / `emulator` in `$PATH`):
  ```bash
  ADB="${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb"
  EMU="${ANDROID_HOME:-$HOME/Library/Android/sdk}/emulator/emulator"
  ```
- **Build & Test Flavor Targets**: Use the flavor tasks and package listed in `.ai-sdlc/rules/test-environment.md` (e.g. `assemble<Flavor>Debug`, `test<Flavor>DebugUnitTest`; `.ai-sdlc/profile.md` lists the app's flavors). If `./gradlew` fails (e.g., shell syntax error or system Gradle 9+ `InternalProblems` mismatch with AGP 8.x), use the Gradle fallback that `.ai-sdlc/rules/test-environment.md` names; if it names none, record the failure as a blocker (`TODO(user):`) instead of guessing a Gradle install path.
- **Physical Device vs. Emulator Strategy**:
  - **No Physical Device Attached / `INJECT_EVENTS` Blocked**: Automatically boot and use the available Phone + Tablet emulator AVDs (listed in `.ai-sdlc/rules/test-environment.md`; `"$EMU" -list-avds` shows all) via `"$EMU" -avd <name> -no-snapshot-load`.
  - **Emulators**: Best for fast batched ADB tap/swipe flows, `wm size`/`wm density` parity, and deterministic Phone + Tablet (`sw600dp`) QA without OEM input blocks.
  - **Physical Devices**: When attached, use for real hardware, OEM status-bar/edge-to-edge behavior, and camera/gallery/share intents. If `adb shell input tap` throws `SecurityException: ... INJECT_EVENTS`, either enable **USB debugging (Security settings)** on the device or switch automated tap flows to the emulator.

## Core Reference Guides (Read On Demand)
- Device selection, Wi-Fi pairing, install/reset flags, port forwarding (`forward` vs `reverse`), CI `trap` cleanup & sharding: [adb-device-and-app-control.md](./references/adb-device-and-app-control.md)
- `am instrument -w -r` status parsing, `ObLogger` logcat filtering (`debug`/`qa` builds), `screencap`/`screenrecord`, & `run-as` pulls: [adb-instrumentation-logcat-capture.md](./references/adb-instrumentation-logcat-capture.md)

## Quick Workflows

### 1. Log-First Bug Diagnosis
1. **Verify debuggable build**: `ObLogger.isEnabledLog()` returns `false` on `release` (`!BuildConfig.DEBUG`) — always reproduce on `debug` or `qa` (`initWith debug`).
2. **Pin target & clear buffer before repro**:
   ```bash
   adb -s <serial> logcat -c
   ```
3. **Run exact QA reproduction steps** (`android run` or `adb -s <serial> shell am start -S -W <pkg>/<activity>`), then snapshot relevant logs at the device side (never pipe unfiltered all-buffer logcat into host `grep`):
   ```bash
   APP_PID="$(adb -s <serial> shell pidof -s <pkg>)"
   adb -s <serial> logcat -d --pid="$APP_PID" -b main,crash -v threadtime,year,UTC \
     | tee .superpowers/sdd/<plan>/logs/<BUG_ID>-R{n}.log
   # Or filter by specific tags (quotes wrap filter args safely):
   adb -s <serial> logcat -d -b main,crash -v threadtime "ObLogger:D" "AndroidRuntime:E" "*:S" \
     > .superpowers/sdd/<plan>/logs/<BUG_ID>-R{n}.log
   ```
4. Read `.superpowers/sdd/<plan>/logs/<BUG_ID>-R{n}.log` to confirm exact root cause empirically, apply fix, replay exact steps, verify fix in fresh logs, and strip temporary diagnostic log lines (keep permanent `ObLogger.e` checks).
5. An issue reopened twice runs in the lifecycle's debug mode (`skills/sdlc-lifecycle/references/debug-mode-prompt.md`), which uses this workflow with `[SDLC_DIAG]` logs; its logs go to `docs/superpowers/qa/<feature>/logs/`.

### 2. Device Runs for the Visual Check
1. **Use Virtual Emulators & Always Pass `--serial`:** Run on the phone and tablet emulators listed in `.ai-sdlc/rules/test-environment.md` (`"$ADB" devices -l`); always pass `--serial <serial>` to `agent-device` and `adb -s <serial>` (never naked `adb` when multiple emulators are running).
2. **Screenshots for the visual check:** `adb -s <serial> exec-out screencap -p > docs/superpowers/visual-checks/task-N/<screen>-app-<phone|tablet>.png` on each device, then compare as `.ai-sdlc/rules/figma-check.md` says.
3. **Hermetic setup & instrumentation safety:** Disable animation scales during automated runs (restore via `trap`), reset clean installs via `pm clear <pkg>` (use `am force-stop` alone for process-death checks), parse `am instrument -w -r` stdout for `INSTRUMENTATION_STATUS_CODE: -[12]$`, and use `adb -s <serial> exec-out screencap -p > out.png` for binary-clean PNGs.

### 3. Live Edge-State Probing (Offline / Dark Mode / Locale / Display)
- **Simulate offline / airplane / dark mode / locale on API 30+** (note `svc wifi` / `svc data` are no-ops on modern Android):
  ```bash
  adb -s <serial> shell cmd wifi set-wifi-enabled disabled
  adb -s <serial> shell cmd connectivity airplane-mode enable
  adb -s <serial> shell cmd uimode night yes
  adb -s <serial> shell cmd locale set-app-locales <pkg> hi
  ```
- **Cold-start timing**: `adb -s <serial> shell am start -S -W <pkg>/<activity>` prints `TotalTime`/`WaitTime` ms.
- **Display/Density checks**: If temporarily overriding `wm size` or `wm density` (Phone vs Tablet boundary check), ALWAYS restore in `finally`/`trap` via `wm size reset` and `wm density reset`.

## Mandatory Rules (Non-Negotiable)
- **MUST NOT** delete `~/.android/adbkey*` inside scripts (wiping keys silently breaks RSA auth and triggers physical-device prompt lockouts).
- **MUST** pair `-w` (wait) AND grep/parse `INSTRUMENTATION_STATUS_CODE: -[12]` when invoking `adb shell am instrument`, because `adb shell am instrument` exits `0` on test failures.
- **MUST** remember `adb -t <id>` is transport ID (NOT timeout) and `adb forward LOCAL REMOTE` vs `adb reverse REMOTE LOCAL` have opposite argument order.
- **MUST** restore mutated global state (`wm size reset`, `wm density reset`, animation scales = `1`, Wi-Fi/airplane mode, demo mode) inside a shell `trap cleanup EXIT` / teardown block.
- **MUST NOT** leave bare `adb shell input text "foo bar"` unencoded — encode spaces as `%s` and escape shell metacharacters.
- **PREFERRED:** Use `adb exec-out` for PNG/binary/tar streams (`screencap -p`, `run-as <pkg> tar cf - ...`) instead of `adb shell` redirection.

## Verification Checklist
- [ ] Target serial `-s <serial>` (Phone + Tablet separately) verified via `adb devices -l` with state `device`.
- [ ] All captured logs saved under `.superpowers/sdd/<plan>/logs/` and screenshots under `.superpowers/sdd/<plan>/screenshots/`.
- [ ] QA evidence for lifecycle QA runs is saved at the QA-06 paths: `docs/superpowers/qa/<feature>/videos|shots|logs/<id>-<device>-r<N>.*`.
- [ ] Non-zero test failure detection verified for any `am instrument -w -r` command.
- [ ] Device display (`wm`), animation scales, dark mode, and connectivity settings restored after test run.
