---
name: android-test-strategy
description: >-
  Android test selection, testing pyramid, test doubles (Fakes vs Mocks), determinism, Gradle
  source sets (`src/test` vs `src/androidTest`), and test-suite code-smell auditing for OptimumBrew
  design, planning, implementation and review.
  Covers the 5 testable state categories, `Fake > Mock > Stub > Spy` hierarchy, AGP 7.2+ `sharedTest`
  breakage, API 30+ backtick method-name DEX restriction, and deprecated API audit checks. Use when
  clarifying edge cases, planning verification in the implementation plan, deciding JVM vs device placement, or
  auditing test diffs.
license: Apache-2.0
metadata:
  attribution: Adapted from skydoves/android-testing-skills (fundamentals/*, audit, platform; Apache-2.0) for OptimumBrew SDLC
  keywords:
  - testing-pyramid
  - test-doubles
  - fake-vs-mock
  - source-sets
  - sharedTest
  - determinism
  - what-to-test
  - test-audit
  - deprecated-test-api
---

# Android Test Strategy, Testability & Smell Audit

Use this skill across **design (edge-case questions)**, **planning (testability)**, **implementation (test authoring)**, and **review (test-code audit)** to ensure tests verify real user/contract behavior deterministically in the right source set.

## Detailed Reference Guide (Read On Demand)
- Edge-Case Clarification Matrix, Non-Hilt Testability Seam Patterns, Grep-First Smell Audit & Legacy `android.test.*` Migration Table: [test-strategy-and-audit-checklist.md](./references/test-strategy-and-audit-checklist.md)

## 1. The 5 Categories of What to Test (Skip Framework Glue)
Test **observable behavior and contracts**, NOT whether Android `Activity`/`ViewBinding` internals or third-party Glide/Volley internals work:
1. **State on Screen**: User-visible widgets, disabled/loading states, Figma parity, error banners (`TextView`/`RecyclerView`/dialogs).
2. **State Held in Memory**: State models, Presenter/ViewModel/Helper state transitions, form validation, app-specific state calculations (balances, quotas), pagination cursors.
3. **Persisted State**: `BusinessCardContentProvider`/SQLite DAOs, `SessionManager`/`SharedPreferences`, offline cached JSON, downloaded templates/assets.
4. **System & Lifecycle State**: Predictive back (`OnBackPressedCallback` -> `handleAppBackPress()`), Phone vs Tablet (`*Tab` / `sw600dp`), rotation/process recreation (`Bundle` `Extras`), permissions, dark mode.
5. **Errors & Edge Cases**: Empty lists, malformed API payloads, `INVALID_TOKEN_CODE` / `TOKEN_EXPIRED_CODE` recovery, timeouts/offline mode, rapid double-taps, extreme string lengths.

## 2. Testing Pyramid & Source Set Placement
| Size / Axis | Source Set | Runner | Use For in OptimumBrew apps | Never Use For |
| :--- | :--- | :--- | :--- | :--- |
| **Small (Pure JVM)** | `src/test/` | JUnit4 (`testImplementation`) | Parsers, POJOs, tool-enum logic, validators, pure Java/Kotlin helpers | Classes invoking `android.util.Log`/`ObLogger` unmocked, `Bundle`, `Looper` |
| **Medium (Robolectric JVM)** | `src/test/` | `AndroidJUnit4` (`testImplementation` + `includeAndroidResources = true`) | `Intent`/`Bundle` `Extras`, `SharedPreferences`/`SessionManager`, `SQLite`/DAO, `MyVolley` request assembly, `View` visibility/binding logic | Real animations, `RenderThread`/ripples, pixel parity, real soft keyboard (`IME`), real runtime permissions |
| **Big (Instrumented Device)** | `src/androidTest/` | `AndroidJUnit4` + `AndroidJUnitRunner` (`androidTestImplementation`) | E2E Fragment/Activity back-navigation, `AlertDialog`/Popup interactions (`Espresso`), Phone + `*Tab` layout checks, `ContentProvider`, external share/gallery (`UiAutomator`), Figma screenshot parity | Fast combinatorics already covered in `src/test/` |

**CRITICAL AGP 7.2+ Rule**: Never share `src/sharedTest/java` across `test` and `androidTest` via `sourceSets { ... srcDirs += ... }` — AGP >= 7.2 fails with `Source directory already added to source set`. Place shared helpers in a separate module or `testFixtures` if needed, never shared `srcDirs`.

## 3. Test Doubles Rule (`Fake > Mock > Stub > Spy`)
- Per Android Developers guidance: **fakes are preferred** over mocks and stubs for collaborators with real state or business rules (e.g., an in-memory `FakeSessionStore`, `FakeLogoRepository`, deterministic `FakeClock`), because mocks verify *how* code was called rather than *whether it works* and couple tests to refactors.
- Reserve **Mockito** (`mockito-core` / `mockito-kotlin`) for thin boundary collaborators (analytics event fired, API queue enqueued once, callback invoked) with `Strictness.STRICT_STUBS`.
- Reserve **Spies** (`@Spy`) for rare partial-real objects; never build brittle chains of stubbed mocks returning mocks.

## 4. Determinism & DEX Pitfalls
- **Inject non-determinism**: Accept `Clock` / time supplier, coroutine `DispatcherProvider` (or `Executor`), and `Random` via constructor/method seam instead of calling `System.currentTimeMillis()`, `Dispatchers.IO`, or `new Random()` inline inside testable logic.
- **Disable system animations** in `build.gradle` (`testOptions { animationsDisabled = true }`) or via `adb` for instrumentation runs.
- **NO spaces/punctuation in `src/androidTest/` method names**: Kotlin backtick names like `` `should show error on 401` `` compile in `src/test/` (JVM) but fail to install on Android `< API 30` (DEX 035 forbids spaces in identifiers). Always use standard camelCase/underscore names (`testErrorBannerShownOn401`) in Android instrumentation tests!
- **Dependency-injection reality**: Only use `@HiltAndroidTest` / `@BindValue` if a module adopts Hilt; in singleton-heavy OptimumBrew codebases, pass collaborators/fakes via constructors, factory methods, or package-private test seams.

## Mandatory Rules
- **MUST** place every pure/Robolectric test in `src/test/` (`testImplementation`) and every on-device UI/cross-app test in `src/androidTest/` (`androidTestImplementation`).
- **MUST NOT** share one directory via `srcDirs += 'src/sharedTest'` on AGP 7.2+.
- **MUST NOT** put Robolectric-impossible checks (screenshots, ripple/RenderThread animation fidelity, accessibility service checks) in `src/test/`.
- **MUST** enforce snake_case or camelCase test method names (zero backtick spaces) in `src/androidTest/`.
- **MUST NOT** use deprecated testing APIs (`androidx.test.runner.AndroidJUnit4`, `androidx.test.InstrumentationRegistry`, `ActivityTestRule`, `IntentsTestRule`, `MockitoAnnotations.initMocks`, `runBlockingTest`, `android.test.*`, or `Thread.sleep` outside explicit RenderThread screenshot waits).

## Verification
- [ ] Every test maps to a concrete requirement/edge-case category in the implementation plan's tests.
- [ ] Pure JVM vs Robolectric (`includeAndroidResources`) vs Instrumented (`androidTest`) split respects hardware/RenderThread boundaries.
- [ ] Final review grep audit (see reference doc) returns zero deprecated runners, `Thread.sleep` smells, or `android.test.*` usages.
