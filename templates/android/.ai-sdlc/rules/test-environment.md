# Test environment ({{APP_NAME}})

Used by implementers for builds/tests and by every device check. Unknowns are `TODO(user):` — never guess them.

## Build
- **TE-01** App repo: `{{APP_NAME}}`. Flavors {{FLAVORS}} → packages {{PACKAGES}} (flavor → package mapping in `.ai-sdlc/profile.md` §1).
- **TE-02** Tasks: `{{ASSEMBLE_TASK}}`, `{{UNIT_TEST_TASK}}`, `{{LINT_TASK}}` (run through `./gradlew`).
- **TE-03** If `./gradlew` fails (e.g. no network), use a cached Gradle distribution with `--offline`.
  TODO(user): the exact fallback command on this machine (a `gradle` binary under `~/.gradle/wrapper/dists/`).
- **TE-04** Record the lint error count at the start of a plan as the baseline (CP-19).

## Devices
- **TE-05** Phone emulator AVD `{{PHONE_AVD}}`; tablet emulator AVD `{{TABLET_AVD}}`. Start with
  `emulator -avd <name> -no-snapshot-load` (`emulator` = `$ANDROID_HOME/emulator/emulator` if not on PATH);
  always pass `-s <serial>` to adb.
- **TE-06** Use `debug` builds for device checks (ObLogger is silent on `release`).

## App state to seed (through the app's own UI only)
- **TE-07** Paid actions (coins/credits): TODO(user): what a generation or other paid action costs, and how a test account gets enough coins/credits for one.
- **TE-08** TODO(user): test account logins to use (and whether each emulator should use a different one).
- **TE-09** Pro/purchase and intro-shown flags.
  TODO(user): how to switch Pro on/off for testing and how to reset the intro-shown flags without clearing all app data.
- **TE-10** Try the documented setup steps first (TE-03, TE-05–TE-09). When a check still can't run because of app state or an external limit (coins, credits, login, API, device), record it as a blocker in the ledger (`QA: paused`) so QA can ask the user to unblock; never fake the result.
