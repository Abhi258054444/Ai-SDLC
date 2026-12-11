---
name: android-instrumentation-testing
description: >-
  On-device Android instrumentation testing (`src/androidTest/`) for XML ViewBinding apps like
  OptimumBrew apps: AndroidJUnitRunner + Test Orchestrator, ActivityScenario /
  ActivityScenarioRule, FragmentScenario (AppCompat/Material themeResId requirement), Espresso
  (`inRoot(isDialog())`, RecyclerViewActions, IntentsRule, CountingIdlingResource for
  MyVolley/obglide), UiAutomator (`BySelector` for permissions/gallery/share sheets), and Gradle
  Managed Devices (`aosp-atd` Phone + Tablet matrix). Use when planning tests, adding UI
  testability hooks, or verifying on devices.
license: Apache-2.0
metadata:
  attribution: Adapted from skydoves/android-testing-skills (instrumentation/*, compose/interop; Apache-2.0) for OptimumBrew SDLC
  keywords:
  - instrumentation
  - espresso
  - ActivityScenario
  - FragmentScenario
  - UiAutomator
  - AndroidJUnit4
  - TestOrchestrator
  - IdlingResource
  - GradleManagedDevices
  - ViewBinding
---

# Android Instrumentation Testing (`src/androidTest/`) — ViewBinding, Scenarios & Devices

Build and execute deterministic on-device verification for XML / ViewBinding OptimumBrew apps (`ActivityConfiguration`, `BaseFragmentActivity`, Phone + `*Tab` activities, external share/storage intents, `MyVolley` + `obglide` async loading).

## Reference Guide (Read On Demand)
- Complete ActivityScenario, FragmentScenario, Espresso, UiAutomator, Gradle Managed Devices (Phone+Tablet), Compose-Espresso Interop, & Legacy `android.test.*` Migration Examples: [espresso-scenarios-and-uiautomator.md](./references/espresso-scenarios-and-uiautomator.md)

## 1. Gradle Matrix (`src/androidTest/` & `debugImplementation`)
```groovy
android {
    defaultConfig {
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        testInstrumentationRunnerArguments["clearPackageData"] = "true"
    }
    testOptions {
        execution = "ANDROIDX_TEST_ORCHESTRATOR"
        animationsDisabled = true
    }
}

dependencies {
    androidTestImplementation "androidx.test:core:1.7.0"
    androidTestImplementation "androidx.test:runner:1.7.0"
    androidTestImplementation "androidx.test:rules:1.7.0"
    androidTestImplementation "androidx.test.ext:junit:1.3.0"
    androidTestImplementation "androidx.test.espresso:espresso-core:3.7.0"
    androidTestImplementation "androidx.test.espresso:espresso-contrib:3.7.0"
    androidTestImplementation "androidx.test.espresso:espresso-intents:3.7.0"
    androidTestImplementation "androidx.fragment:fragment-testing:1.8.5"
    debugImplementation "androidx.fragment:fragment-testing-manifest:1.8.5"   // NOT androidTestImplementation!
    androidTestImplementation "androidx.test.uiautomator:uiautomator:2.3.0"
    androidTestUtil "androidx.test:orchestrator:1.6.1"                       // NOT androidTestImplementation!
}
```
*(In Kotlin DSL `build.gradle.kts`, use `implementation` / `testInstrumentationRunnerArguments["clearPackageData"] = "true"` cleanly; add `espresso-idling-resource:3.7.0` on `implementation` ONLY if production code wraps `CountingIdlingResource`.)*

## 2. Critical Framework Traps (Avoid Instant Failures!)
1. **Canonical Imports**: Always `androidx.test.ext.junit.runners.AndroidJUnit4`, `androidx.test.platform.app.InstrumentationRegistry`, `androidx.test.ext.junit.rules.ActivityScenarioRule` (NEVER `androidx.test.runner.AndroidJUnit4`, deprecated `ActivityTestRule`, or `IntentsTestRule`).
2. **Dialogs & Popup Menus (`RootMatchers`)**: `Espresso.onView(...)` uses `RootMatchers.DEFAULT` (top non-floating Activity window) — clicking views inside an `AlertDialog` or `PopupMenu` fails unless you add `.inRoot(isDialog())` or `.inRoot(isPlatformPopup())`!
3. **`FragmentScenario` Theme Crash (`EmptyFragmentActivity`)**: Default `EmptyFragmentActivity` uses `Theme.Holo`-style `FragmentScenarioEmptyFragmentActivityTheme`, NOT `AppCompat`/`MaterialComponents`! Any OptimumBrew `BaseFragment` inflating Material views or theme attrs **MUST** pass `themeResId = R.style.AppTheme` (matching `AndroidManifest.xml`).
4. **No `Activity` Leakage / No `@UiThreadTest` Deadlock**: Never call `ActivityScenario.launch` or `onActivity(...)` from `@UiThreadTest` (throws/deadlocks), and never store the `Activity` instance outside `scenario.onActivity { ... }` because `recreate()` destroys it.
5. **UiAutomator Modern Selectors & Queries**: Use `By.res(...)`/`By.text(...)` + `UiObject2` (`device.wait(Until.hasObject(...), 5000)`) — NEVER legacy `UiSelector`/`UiObject`. On Android 11+ (API 30+), add `<queries>` to `src/androidTest/AndroidManifest.xml` when resolving third-party packages. Catch/re-query on `StaleObjectException`.
6. **Phone + Tablet (`*Tab`) Dual-Device Execution**: Use Gradle Managed Devices `managedDevices.groups { create("phoneAndTab") { ... } }` or multi-serial `adb` loops so Phone and `*Tab` layouts both run before certifying `ALPHA_READY`.
7. **Idling Sync vs `Thread.sleep`**: Never use `Thread.sleep` to wait for `MyVolley` API responses or `obglide` images! Wire an Espresso `IdlingResource` (or `CountingIdlingResource`) / callback synchronization hook.

## Mandatory Rules
- **MUST** put `fragment-testing-manifest` on `debugImplementation` and `orchestrator` on `androidTestUtil`.
- **MUST** pass AppCompat/Material `themeResId` to `FragmentScenario.launchInContainer(...)`.
- **MUST** add `.inRoot(isDialog())` / `.inRoot(isPlatformPopup())` when asserting on dialogs, pickers, or dropdowns.
- **MUST NOT** put spaces in Kotlin backtick test method names in `src/androidTest/` (pre-API-30 DEX failure).
- **MUST** revoke `adb`/`GrantPermissionRule` assumptions honestly: `GrantPermissionRule` grants runtime permissions cleanly for tests, while UI flow tests canceling/denying permissions must use `UiAutomator` (`By.text(...)` / system permission dialog).

## Verification
- [ ] Phone AND Tablet (`*Tab`) tests pass under `./gradlew connected<Flavor>DebugAndroidTest` (or Gradle Managed Device group `./gradlew phoneAndTabGroupDebugAndroidTest`).
- [ ] `grep -rnE "ActivityTestRule|IntentsTestRule|androidx\.test\.runner\.AndroidJUnit4|android\.test\." app/src/androidTest` returns empty.
- [ ] Back-navigation tests verify `ActivityScenario.recreate()`, `Espresso.pressBack()` (`OnBackPressedCallback` -> `handleAppBackPress()`), and unsaved-change dialogs (`inRoot(isDialog())`).
