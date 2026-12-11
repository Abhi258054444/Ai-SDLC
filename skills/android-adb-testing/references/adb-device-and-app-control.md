# ADB Device Management, App Control, State Injection & CI Scripting

> Detailed reference for `android-adb-testing`. Synthesized from `skydoves/android-testing-skills` (`adb/architecture`, `adb/devices`, `adb/apps`, `adb/control`, `adb/automation`; Apache-2.0) and tailored for OptimumBrew multi-device QA.

> **App package:** every command below uses `$PKG`. Set it once per shell from the project, never hardcode it:
> `PKG=<the applicationId listed in .ai-sdlc/rules/test-environment.md>`

---

## 1. Architecture & Connection Troubleshooting
- **3-piece stack**: host `adb` client (`$ANDROID_HOME/platform-tools/adb`) -> host server (`localhost:5037`, log at `$TMPDIR/adb.$UID.log`) -> device `adbd`.
- **Single canonical binary**: Avoid mixed `adb` versions in PATH (`which -a adb`); version mismatches silently bounce port `5037` on every call.
- **Recovering offline/stuck connections**:
  1. `adb reconnect offline` (re-probes only `offline` entries without disrupting healthy emulators).
  2. Never rm `~/.android/adbkey*` in automation! An `unauthorized` device waits for RSA dialog acceptance on the device screen (or `adb reconnect`).
  3. Last resort only: `adb kill-server && adb start-server`.

### Waiting for Boot Readiness (Canonical Syntax)
`adb wait-for-device-online` does **NOT** exist. Canonical grammar:
`adb wait-for[-TRANSPORT]-<state>` (`TRANSPORT` ∈ `{usb, local, any}`; `state` ∈ `{device, recovery, rescue, sideload, bootloader, disconnect}`).
An online `adbd` is NOT ready for UI tests until launcher/PackageManager settle:
```bash
adb -s "$SERIAL" wait-for-device
adb -s "$SERIAL" shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done'
```

### Multi-Device Phone + Tablet Fan-Out
Always extract serials explicitly (never let `adb` fail on `more than one device/emulator`):
```bash
for SERIAL in $(adb devices | awk 'NR>1 && $2=="device"{print $1}'); do
  echo "Running on $SERIAL..."
done
```
`-t <transport_id>` selects a specific transport ID from `adb devices -l` (useful when USB serials collide) — **`-t` is NOT a timeout flag!** Wrap hangs with `timeout`/`gtimeout`.

### Wireless ADB (Android 11+ vs Legacy)
- **Android 11+**: `Settings -> Developer options -> Wireless debugging` exposes TWO different ports:
  1. One-time pair: `adb pair <ip>:<pairing_port>` (enters 6-digit code).
  2. Connect: `adb connect <ip>:<connect_port>` (displayed on main Wireless debugging screen; mDNS `_adb-tls-connect._tcp`).
- **Pre-Android 11 legacy**: USB attached -> `adb -d tcpip 5555` -> unplug -> `adb connect <device-ip>:5555`.

---

## 2. Installing, Clearing & Process Control
```bash
# Reinstall (-r), allow downgrade (-d), allow testOnly APK (-t), auto-grant runtime perms (-g)
adb -s "$SERIAL" install -r -d -t -g app-v1-qa.apk

# Split APKs / App Bundle base + split slices (all slices in ONE command)
adb -s "$SERIAL" install-multiple -r -d -t -g base.apk split_config.arm64_v8a.apk split_config.xxhdpi.apk

# List third-party installed packages (confirm "$PKG" is the installed flavor)
adb -s "$SERIAL" shell pm list packages -3
```

### `pm clear` vs `am force-stop` vs App Standby (Critical Difference)
| Command | Data (`SharedPreferences`, SQLite, files, tokens) | Process | When to use |
| :--- | :--- | :--- | :--- |
| `adb shell pm clear <pkg>` | **WIPED** (plus runtime permissions may reset depending on flags) | Killed | Clean first-launch onboarding / guest-login test |
| `adb shell am force-stop <pkg>` | **PRESERVED** | Killed | Process-death / state restoration testing (`onSaveInstanceState` / DB recovery) |
| `adb shell cmd package clear-cache <pkg>` | Cache only | Preserved | Testing cold `obglide` / `MyVolley` disk-cache re-fetch |

### Double-Quoting Through `adb shell` (Platform Tools 23+)
`adb shell` runs `sh -c` remotely (ssh-style flattening). Quote multi-arg or special-char commands cleanly:
```bash
adb -s "$SERIAL" shell "pm grant $PKG android.permission.POST_NOTIFICATIONS"
```

---

## 3. Input, Display, Activity & Connectivity State Injection
- **`input text` space trap**: `adb shell input text "Logo Maker"` FAILS at the space! Encode spaces as `%s`:
  ```bash
  adb -s "$SERIAL" shell input text 'Logo%sMaker'
  ```
- **Common navigation / gestures & `uiautomator dump` coordinate discovery**:
  - **OEM `INJECT_EVENTS` Trap**: Physical Xiaomi/HyperOS, Oppo/ColorOS, and Vivo devices throw `SecurityException: ... INJECT_EVENTS` on `adb shell input tap` unless **Developer options → USB debugging (Security settings)** is enabled. If blocked, switch automated tap flows to an emulator AVD (`emulator -avd <name> -no-snapshot-load`).
  - **Never guess tap coordinates** — dump the live view tree and parse clickable `bounds`:
    ```bash
    adb -s "$SERIAL" shell uiautomator dump /sdcard/ui.xml
    adb -s "$SERIAL" shell cat /sdcard/ui.xml | python3 -c "
    import sys, xml.etree.ElementTree as ET
    for n in ET.parse(sys.stdin).getroot().iter('node'):
        rid = n.attrib.get('resource-id','').split('/')[-1]
        txt, b = n.attrib.get('text',''), n.attrib.get('bounds','')
        if n.attrib.get('clickable')=='true' or txt:
            print(f'{rid} | {txt!r} | {b}')
    "
    ```
  ```bash
  adb -s "$SERIAL" shell input keyevent KEYCODE_BACK
  adb -s "$SERIAL" shell input tap 540 1200
  adb -s "$SERIAL" shell input swipe 540 1600 540 400 300   # vertical scroll (duration ms >= 200)
  ```
- **Launch & measure cold start** (resolve launcher dynamically instead of hardcoding):
  ```bash
  LAUNCHER=$(adb -s "$SERIAL" shell cmd package resolve-activity --brief "$PKG" | tail -n 1)
  adb -s "$SERIAL" shell am start -S -W "$LAUNCHER"   # e.g. $PKG/com.ui.activity.SplashActivity
  # Typed Intent extras for deep-link / Extras contract testing:
  adb -s "$SERIAL" shell am start -S -W -a android.intent.action.VIEW -d "<app-scheme>://<path>"   # scheme from the app's AndroidManifest intent-filter
  ```
- **API 30+ Connectivity / UI Mode / Locale (`svc` is a no-op on modern Android)**:
  - Airplane mode: `adb -s "$SERIAL" shell cmd connectivity airplane-mode enable` / `disable`
  - Wi-Fi: `adb -s "$SERIAL" shell cmd wifi set-wifi-enabled disabled` / `enabled`
  - Night / Dark Mode: `adb -s "$SERIAL" shell cmd uimode night yes` / `no`
  - Per-app locale: `adb -s "$SERIAL" shell cmd locale set-app-locales <pkg> <bcp47>` (`""` resets)
- **Display Size / Density (`wm`) — Mandatory Reset**:
  ```bash
  adb -s "$SERIAL" shell wm size 1600x2560
  adb -s "$SERIAL" shell wm density 320
  # ALWAYS restore in cleanup:
  adb -s "$SERIAL" shell wm size reset
  adb -s "$SERIAL" shell wm density reset
  ```

---

## 4. `forward` vs `reverse` Argument-Order Trap & Cleanup Hygiene
- **`forward`** (`host -> device`, e.g., host profiler connecting to device port):
  `adb -s "$SERIAL" forward tcp:<HOST_PORT> tcp:<DEVICE_PORT>`  *(LOCAL REMOTE)*
- **`reverse`** (`device -> host`, e.g., Android app hitting local mock/staging server on `localhost:8080`):
  `adb -s "$SERIAL" reverse tcp:<DEVICE_PORT> tcp:<HOST_PORT>`  *(REMOTE LOCAL — OPPOSITE ORDER!)*

### Mandatory Shell `trap cleanup EXIT` Template
```bash
#!/usr/bin/env bash
set -euo pipefail
SERIAL="${1:?pass device serial}"

cleanup() {
  adb -s "$SERIAL" shell wm size reset >/dev/null 2>&1 || true
  adb -s "$SERIAL" shell wm density reset >/dev/null 2>&1 || true
  adb -s "$SERIAL" shell settings put global window_animation_scale 1 >/dev/null 2>&1 || true
  adb -s "$SERIAL" shell settings put global transition_animation_scale 1 >/dev/null 2>&1 || true
  adb -s "$SERIAL" shell settings put global animator_duration_scale 1 >/dev/null 2>&1 || true
  adb -s "$SERIAL" shell cmd connectivity airplane-mode disable >/dev/null 2>&1 || true
  adb -s "$SERIAL" shell cmd wifi set-wifi-enabled enabled >/dev/null 2>&1 || true
}
trap cleanup EXIT
```
