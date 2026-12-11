---
name: android-jvm-unit-testing
description: >-
  JVM unit testing on Android modules (`src/test/`) for mixed Java 8 and Kotlin (`2.2+`) apps:
  JUnit4 + `androidx.test.ext.junit.runners.AndroidJUnit4`, `ApplicationProvider`, Truth Android
  subjects (`IntentSubject`, `BundleSubject`), Mockito 5 (`mockito-kotlin` DSL + Java `@Rule
  Strictness.STRICT_STUBS`), MockK, Robolectric (`includeAndroidResources = true` & mandatory
  `ShadowLooper.idle()`), `runTest` + `MainDispatcherRule`, and Turbine Flow assertions. Use when
  writing or debugging JVM unit tests while implementing or verifying a task.
license: Apache-2.0
metadata:
  attribution: Adapted from skydoves/android-testing-skills (jvm-tests/*, kotlin/*; Apache-2.0) for OptimumBrew SDLC
  keywords:
  - jvm-unit-tests
  - junit4
  - AndroidJUnit4
  - mockito
  - robolectric
  - ShadowLooper
  - runTest
  - turbine
  - Truth
  - ObLogger
---

# Android JVM Unit Testing (`src/test/`) — Java 8 & Kotlin 2.2+

Execute fast `Small` and `Medium` unit tests on the host JVM for OptimumBrew Android modules (read `minSdk` / `compileSdk` from the application module's `build.gradle`). Works cleanly across both **Java 8** (`*Test.java`) and **Kotlin** (`*Test.kt`).

## Reference Guides (Read On Demand)
- Mockito 5 (`Strictness.STRICT_STUBS`, Java & `mockito-kotlin`), matcher rules, `mock-maker-inline`, & MockK reference: [mockito-and-mockk-patterns.md](./references/mockito-and-mockk-patterns.md)
- Robolectric `@Config`, `ShadowLooper` draining, `ObLogger` `ShadowLog`, Coroutines `runTest` / `MainDispatcherRule`, & Turbine Flow assertions: [robolectric-coroutines-turbine.md](./references/robolectric-coroutines-turbine.md)

## 1. Canonical Gradle Matrix (`src/test/`)
```groovy
android {
    testOptions {
        unitTests {
            includeAndroidResources = true   // mandatory for R.* / layouts / Robolectric tests
        }
    }
}

dependencies {
    testImplementation "junit:junit:4.13.2"
    testImplementation "androidx.test:core:1.7.0"
    testImplementation "androidx.test:core-ktx:1.6.1"
    testImplementation "androidx.test:runner:1.7.0"
    testImplementation "androidx.test:rules:1.7.0"
    testImplementation "androidx.test.ext:junit:1.3.0"
    testImplementation "androidx.test.ext:junit-ktx:1.3.0"
    testImplementation "androidx.test.ext:truth:1.7.0"
    testImplementation "com.google.truth:truth:1.4.4"
    testImplementation "org.mockito:mockito-core:5.14.2"
    testImplementation "org.mockito.kotlin:mockito-kotlin:5.4.0"   // Kotlin DSL
    testImplementation "org.robolectric:robolectric:4.x"            // match compileSdk 36
    testImplementation "org.jetbrains.kotlinx:kotlinx-coroutines-test:1.10.1"
    testImplementation "app.cash.turbine:turbine:1.x"
}
```
*(In Groovy `build.gradle`, use `includeAndroidResources = true`; in Kotlin DSL `build.gradle.kts`, use `isIncludeAndroidResources = true`.)*

## 2. Canonical Imports (Avoid Deprecated Trap!)
| Always Use (`CANONICAL`) | NEVER Use (`@Deprecated` / Wrong) |
| :--- | :--- |
| `androidx.test.ext.junit.runners.AndroidJUnit4` | `androidx.test.runner.AndroidJUnit4` |
| `androidx.test.platform.app.InstrumentationRegistry` | `androidx.test.InstrumentationRegistry` |
| `ApplicationProvider.getApplicationContext()` | `InstrumentationRegistry.getInstrumentation().getTargetContext()` (deprecated `getContext()`) |
| `androidx.test.ext.truth.content.IntentSubject.assertThat` / `BundleSubject` | Fragile manual `intent.getExtras().getString(...)` chains without type checks |
| `kotlinx.coroutines.test.runTest` | `runBlockingTest` / `dispatchTimeoutMs` (deprecated error) |

## 3. Core Rules by Scenario
1. **Pure Logic (the project's tool enum, calculators, Gson POJOs)**: Plain `@RunWith(JUnit4.class)` — zero Robolectric startup cost.
2. **Android Framework (`Intent`/`Bundle` `Extras`, `SharedPreferences`, `ObLogger` classes, `SQLite`)**:
   - Annotate `@RunWith(AndroidJUnit4.class)` + `@Config(minSdk = <app minSdk>)` (from `build.gradle`, or `@Config(sdk = [34])` for fast single-SDK commit gates).
   - Enable `includeAndroidResources = true` to avoid `Resources$NotFoundException`.
   - **Drain Looper**: Whenever tested code posts via `Handler` / `Looper`, call `shadowOf(Looper.getMainLooper()).idle()` (default `LooperMode.PAUSED` never auto-runs!).
   - **`ObLogger` safety**: Production code using `ObLogger.e(...)` calls `android.util.Log`. Running those classes under `@RunWith(AndroidJUnit4.class)` (Robolectric) + `ShadowLog.stream = System.out` handles logging natively without weakening global stubs.
3. **Mocking Stack**: Follow AOSP & mixed Java/Kotlin preference -> **Mockito 5 + `mockito-kotlin`** with `MockitoJUnit.rule().strictness(Strictness.STRICT_STUBS)`. Never mix Mockito and MockK in the same module. Prefer Fakes over mocks for stateful collaborators (see [android-test-strategy](../android-test-strategy/SKILL.md)).
4. **Kotlin Coroutines & Flows**: Always install `MainDispatcherRule` (`StandardTestDispatcher`), pass its dispatcher into `runTest(...)` (avoid the two-scheduler trap!), inject `CoroutineDispatcher` (never hardcode `Dispatchers.IO`), and test `StateFlow`/`SharedFlow` with Turbine ending in `cancelAndIgnoreRemainingEvents()` (remember `StateFlow` emits seed value first).

## Mandatory Rules
- **MUST NOT** import `androidx.test.runner.AndroidJUnit4` or `androidx.test.InstrumentationRegistry`.
- **MUST NOT** put Robolectric on tests with zero `android.*` imports (wastes 1–3s per class).
- **MUST NOT** use `Thread.sleep` anywhere in `src/test/`.
- **MUST** check the Java vs Kotlin rule in [mockito-and-mockk-patterns.md](./references/mockito-and-mockk-patterns.md): in Java `*Test.java`, `Mockito.when(...)` / `@Captor ArgumentCaptor` are standard; in Kotlin `*Test.kt`, use `whenever(...)` / `argumentCaptor<T>()`.

## Verification
- [ ] Run `./gradlew <unitTestTask> --tests <com.example.YourTest>` (or target variant) and confirm exact `Tests run: N, Failures: 0` with zero skipped assertions.
- [ ] `grep -rnE "androidx\.test\.(runner\.AndroidJUnit4|InstrumentationRegistry)|initMocks|runBlockingTest|Thread\.sleep" app/src/test` returns empty.
