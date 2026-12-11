# ADB Instrumentation Execution, `ObLogger` Logcat, Media & Artifacts

> Detailed reference for `android-adb-testing`. Synthesized from `skydoves/android-testing-skills` (`adb/tests`, `adb/observability`, `adb/capture`, `adb/transfer`, Apache-2.0) and tailored for OptimumBrew `ObLogger` and `qa`/`debug` builds.

> **App package:** every command below uses `$PKG`. Set it once per shell from the project, never hardcode it:
> `PKG=<the applicationId listed in .ai-sdlc/rules/test-environment.md>`

---

## 1. Running `am instrument` Safely (Exit-Code Trap!)
**CRITICAL TRAP**: `adb shell am instrument` exits with code `0` even when JUnit assertions fail or crash unless you inspect output!
- Always pass **`-w`** (wait for completion) and **`-r`** (raw status output).
- Use `#` (NOT `.`) between class FQCN and method name (`com.example.FooTest#barMethod`).
- Status codes emitted in `-r` mode:
  - `1`: started
  - `0`: test passed
  - `-1`: error / unhandled exception / crash
  - `-2`: JUnit assertion failure
  - `-3`: ignored (`@Ignore`)
  - `-4`: assumption failure (`Assume.*` false)

```bash
# Guard against hung Espresso/IdlingResource tests (macOS-safe via python3 timeout, e.g. 90s)
if ! OUT="$(python3 -c '
import subprocess, sys
p = subprocess.run(sys.argv[1:], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=90)
print(p.stdout, end="")
sys.exit(p.returncode)
' adb -s "$SERIAL" shell am instrument -w -r \
  -e class "com.ui.feature.FeatureFlowInstrumentationTest" \
  "$PKG.test/androidx.test.runner.AndroidJUnitRunner")"; then
  echo "FAIL: instrumentation timed out or failed — capturing screen & TestRunner log" >&2
  adb -s "$SERIAL" exec-out screencap -p > .superpowers/sdd/<plan>/screenshots/instrument-hang.png
  adb -s "$SERIAL" logcat -d -b main,crash -v threadtime "TestRunner:D" "AndroidRuntime:E" "*:S" | tail -n 40
  exit 1
fi
printf '%s\n' "$OUT"

if printf '%s\n' "$OUT" | grep -qE '^INSTRUMENTATION_STATUS_CODE: -[12]$'; then
  echo "FAIL: instrumentation reported error/failure" >&2
  exit 1
fi
```

### Android Test Orchestrator Invocation via ADB
When `ANDROIDX_TEST_ORCHESTRATOR` (`androidTestUtil`) is configured, target the Orchestrator package and pass your runner in `-e targetInstrumentation`:
```bash
adb -s "$SERIAL" shell am instrument -w -r \
  -e clearPackageData true \
  -e targetInstrumentation "$PKG.test/androidx.test.runner.AndroidJUnitRunner" \
  androidx.test.orchestrator/androidx.test.orchestrator.AndroidTestOrchestrator
```
Useful flags: `-e size small|medium|large`, `-e numShards 4 -e shardIndex 0`, `-e package com.ui`.

---

## 2. `ObLogger` & Logcat Capture Protocol

### Why Build Type Matters in OptimumBrew (`ObLogger.isEnabledLog()`)
- In OptimumBrew apps, `ObLogger` is guarded by `BuildConfig.DEBUG` (some apps also have an `isForceFullyClose` override; check the project's `ObLogger.java`).
- `release` sets `BuildConfig.DEBUG = false` (silencing `ObLogger`), whereas **`debug`** and **`qa`** (`initWith debug`) enable `ObLogger`.
- Therefore, **ALL log-first bug captures and device API/crash captures MUST run on `debug` or `qa` builds**.

### Precision Logcat Recipes
1. **Clear buffer BEFORE reproducing** (`adb -s "$SERIAL" logcat -c`).
2. **Filter ON-DEVICE** instead of piping unfiltered firehose logcat through host `grep`:
   ```bash
   # Focus on specific diagnostic tag + errors/crashes; silence chatty system tags (*:S)
   adb -s "$SERIAL" logcat -d -b main,system,crash -v threadtime,year,UTC \
     "ActualClassName:D" "ObLogger:D" "AndroidRuntime:E" "DEBUG:F" "*:S" \
     > .superpowers/sdd/<plan>/logs/<BUG_ID>-R{n}.log
   ```
3. **Filter strictly by app PID** (captures ALL app classes including Volley/Glide/ObLogger without OS spam):
   ```bash
   PID="$(adb -s "$SERIAL" shell pidof -s "$PKG" || true)"
   if [ -n "$PID" ]; then
     adb -s "$SERIAL" logcat -d --pid="$PID" -b main,crash -v threadtime,year,UTC \
       > .superpowers/sdd/<plan>/logs/<BUG_ID>-R{n}.log
   fi
   ```
4. **Tail / JSON options**: `-t 500` (last 500 lines non-blocking), `-T '12-01 14:30:00.000'` (since timestamp), `-v json` (Android 11+ structured output), `-b crash` (dedicated crash ring even if `main` rotated).
5. **Host vs Device `-f` subtlety**: `adb logcat -f /tmp/host.log` writes on the host; `adb shell logcat -f /data/local/tmp/dev.log` writes on the device. Prefer host-side `>` redirection with `-d`.

---

## 3. Binary-Safe Screenshots, Video & Internal Artifact Pulls

### Screenshots (Must Use `exec-out` + `-p`)
- `adb shell screencap -p > out.png` often corrupts PNG headers via pseudo-terminal `\n -> \r\n` conversion!
- `adb exec-out screencap` (without `-p`) dumps raw uncompressed RGBA bytes!
- **Always use**:
  ```bash
  adb -s "$SERIAL" exec-out screencap -p > .superpowers/sdd/<plan>/screenshots/qa-R{n}-screen.png
  ```

### Screen Recording (180s Hardware Limit + Graceful Interrupt)
- `screenrecord` stops at **180 seconds** max. Never kill it with `kill -9` (corrupts MP4 `moov` atom, leaving an unplayable file!).
- Use `--bugreport` to burn timestamp/device/build banner overlay onto frames, then stop with `SIGINT`:
  ```bash
  adb -s "$SERIAL" shell screenrecord --bugreport --time-limit 120 /data/local/tmp/qa_flow.mp4 &
  REC_PID=$!
  # ... drive user flow ...
  adb -s "$SERIAL" shell pkill -INT screenrecord || true
  wait "$REC_PID" || true
  adb -s "$SERIAL" pull /data/local/tmp/qa_flow.mp4 .superpowers/sdd/<plan>/logs/
  adb -s "$SERIAL" shell rm -f /data/local/tmp/qa_flow.mp4
  ```

### Extracting Internal App Files / DBs / Logs (`run-as`)
| Device Path | Direct `adb pull`? | Notes |
| :--- | :--- | :--- |
| `/data/local/tmp/...` | Yes | World-writable by `shell` user |
| `/sdcard/Android/data/<pkg>/files/...` | Via `adb pull` (check scoped storage on API 30+) | Package external files |
| `/data/data/<pkg>/...` | **NO** (`Permission denied`) | **Requires debuggable build + `exec-out run-as <pkg>`** |

Binary-clean extraction from internal app storage (`SharedPreferences`, SQLite, saved files):
```bash
adb -s "$SERIAL" exec-out run-as "$PKG" cat shared_prefs/MyPrefs.xml > ./MyPrefs.xml
adb -s "$SERIAL" exec-out run-as "$PKG" tar cf - databases/ > ./databases.tar
```
