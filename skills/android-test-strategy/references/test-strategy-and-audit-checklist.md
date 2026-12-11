# Test Strategy, Edge-Case Discovery, Audit Checklist & Legacy Migration

> Reference companion for `android-test-strategy`. Synthesized from `skydoves/android-testing-skills` (`fundamentals/*`, `compose/audit`, `platform/legacy`; Apache-2.0) and tailored for OptimumBrew SDLC Stages 2, 3, 4, 6, and 8.

---

## 1. Edge-Case Interrogation Matrix (design questions)
Cross-check every feature screen in `spec.md` against all 5 testable state categories:
1. **Empty / Loading / Error / Partial Data**: First-time user empty state, API 500/timeout retry button, partial null fields in JSON response (`Gson`), image URL 404 placeholder in `obglide`.
2. **Auth & App-State Edge Cases**: Guest vs signed-in user, `INVALID_TOKEN_CODE` silent guest re-login mid-action, `TOKEN_EXPIRED_CODE` mid-upload retry, insufficient app-specific balance / pro paywall redirect (`isProEnabled`).
3. **Navigation & State Persistence**: Hardware back (`OnBackPressedCallback` -> `handleAppBackPress()`), toolbar back, unsaved draft confirmation dialog, Phone vs Tablet (`*Tab`) split behavior, process death restoring `Intent`/`Bundle` `Extras` keys.
4. **System & Input Boundaries**: Permission denial & "Don't ask again" Settings deep-link, rotation (`ActivityScenario.recreate()`), dark mode, offline airplane-mode mid-flow, rapid double-tap debounce (`lastTimeClicked`), IME keyboard covering bottom CTAs.

---

## 2. Testability Architecture Patterns (planning and implementation)
In non-Hilt OptimumBrew codebases (`MyVolley` / `SessionManager` / tool-enum singletons):
- **Extract Pure Decision Helpers**: Keep balance/quota math, JSON/POJO mapping, pagination state, and enum routing (tool-enum switch-case methods) free of `Context`/`View` so they run as millisecond `Small` tests in `src/test/`.
- **Constructor / Package-Private Test Seams**: Add package-private or constructor overloads accepting `(HelperDeps deps, Clock clock)` while keeping the public production no-arg/Context signature intact.
- **`ObLogger` in Unit Tests**: Because production methods call `ObLogger.e(TAG, ...)` (.ai-sdlc/rules/code-practices.md CP-21), methods invoking `android.util.Log` under the hood throw `Method ... not mocked` on bare JVM unless:
  1. The test runs under `@RunWith(AndroidJUnit4::class)` with Robolectric (`ShadowLog`), **OR**
  2. Pure logic is separated from the Android `ObLogger` caller (or Robolectric handles Android-touching classes). Do **NOT** weaken `unitTests.returnDefaultValues = true` globally without realizing it hides real framework bugs!

---

## 3. Test-Suite Smell Audit (reviewers)
Run this 6-phase audit (adapted from `skydoves/android-testing-skills/compose/audit`) over any new or edited `*Test.java` / `*Test.kt` and Gradle changes:

### Phase 1 — Setup & Source-Set Integrity (`ERROR`)
- Deprecated runner: `grep -rn 'import androidx.test.runner.AndroidJUnit4' app/src/` -> **0 hits** (must be `androidx.test.ext.junit.runners.AndroidJUnit4`).
- Deprecated registry: `grep -rn 'import androidx.test.InstrumentationRegistry' app/src/` -> **0 hits** (must be `androidx.test.platform.app.InstrumentationRegistry`).
- Legacy SDK tests: `grep -rn 'import android\.test\.' app/src/` -> **0 hits** (migrated per table below).
- Deprecated rules: `ActivityTestRule` (use `ActivityScenarioRule`), `IntentsTestRule` (use `IntentsRule`).
- `sharedTest` AGP >= 7.2 bug: `grep -rn 'sharedTest' app/build.gradle*` -> never assign the same folder to both `test` and `androidTest`.
- Missing Robolectric resources flag: verify `testOptions.unitTests.includeAndroidResources = true` if unit tests touch `R.*` or layouts.
- Orchestrator config check: `androidx.test:orchestrator` must be `androidTestUtil`, NEVER `androidTestImplementation`.

### Phase 2 — Determinism & Synchronization (`ERROR` / `WARN`)
- `grep -rn 'Thread\.sleep' app/src/test app/src/androidTest` -> **FLAG EVERY HIT as `ERROR`** (only exception: `src/androidTest/` waiting on OS `RenderThread` with an explanatory comment; strictly forbidden in `src/test/`). Replace with `CountingIdlingResource`, `ShadowLooper.idle()`, `runTest` virtual time, or UiAutomator `device.wait(Until...)`.
- Coroutines deprecations: `grep -rnE 'runBlockingTest|dispatchTimeoutMs|runBlocking\b' app/src/test` -> replace `runBlockingTest`/`dispatchTimeoutMs` (`ERROR`); flag `runBlocking` in tests (`WARN` -> use `runTest`).
- Turbine hot-flow hangs: `StateFlow`/`SharedFlow` tests must end `flow.test { ... }` with `cancelAndIgnoreRemainingEvents()` / `cancel()`, never `awaitComplete()` or `.toList()`.
- Robolectric looper stall: any Robolectric test posting to `Handler`/`Looper` must call `shadowOf(Looper.getMainLooper()).idle()`.

### Phase 3 — Mocking & Double Discipline (`WARN`)
- No mixed Mockito + MockK imports in the same test file.
- Deprecated Mockito init: `grep -rn 'MockitoAnnotations\.initMocks' app/src/` -> must be `MockitoJUnit.rule().strictness(Strictness.STRICT_STUBS)` or `openMocks(this)` closed in `@After`.
- Kotlin `mockito-kotlin` checks (in `.kt` tests only): flag backtick `` `when`( `` (use `whenever`), flag un-matched `eq(...)` mixing. In `.java` tests, standard `Mockito.when(...)` and `ArgumentCaptor` are valid!
- MockK checks (if MockK used): every file using `mockkObject`/`mockkStatic`/`mockkConstructor` MUST call `unmockkAll()` in `@After`.
- Flag `mock<Context>`/`mock<List>` where a real test Context or `Fake` would avoid brittle mocks.

### Phase 4 — Instrumentation & Espresso Discipline (`ERROR` / `WARN`)
- `Dialog` / `Popup` root trap: Dialog/spinner assertions must specify `.inRoot(isDialog())` or `.inRoot(isPlatformPopup())`.
- `FragmentScenario` theme trap: AppCompat/Material fragments MUST pass `themeResId` (default `EmptyFragmentActivity` uses legacy Holo/ActionBar theme).
- `ActivityScenario` thread safety: never call `scenario.onActivity` inside `@UiThreadTest`; never hold references to `Activity` outside `onActivity`.
- DEX identifier safety: `grep -rn 'fun `.*`' app/src/androidTest` -> **ERROR** (breaks pre-API-30 DEX).

### Phase 5 — Compose Interop (Only If `ComposeView` Is Introduced)
- `ui-test-manifest` MUST be on `debugImplementation` (device) / `testImplementation` (host), never `androidTestImplementation` or `implementation`.
- `Espresso.onView(...)` MUST run on the test thread after `waitForIdle()`, NEVER inside `runOnIdle { }` / `runOnUiThread { }`.

---

## 4. Legacy `android.test.*` Migration Map (Platform Deprecations)
| Deprecated `android.test.*` | Current AndroidX Replacement |
| :--- | :--- |
| `android.test.InstrumentationTestRunner` | `androidx.test.runner.AndroidJUnitRunner` |
| `InstrumentationTestCase` / `AndroidTestCase` | `@RunWith(AndroidJUnit4)` + `InstrumentationRegistry.getInstrumentation()` / `ApplicationProvider.getApplicationContext()` |
| `ActivityInstrumentationTestCase2<T>` | `ActivityScenarioRule<T>` / `ActivityScenario.launch` + Espresso |
| `ServiceTestCase<T>` / `ProviderTestCase2<T>` | `ServiceTestRule` / `ProviderTestRule` |
| `MoreAsserts.*` | Google Truth (`androidx.test.ext:truth`) or JUnit `Assert` / `kotlin.test` |
| `ViewAsserts.*` / `TouchUtils.*` | Espresso `ViewAssertions` (`matches(isCompletelyDisplayed())`) & `ViewActions` |
| `android.test.suitebuilder.annotation.*` | `androidx.test.filters.SmallTest` / `MediumTest` / `LargeTest` |
| `android.test.mock.MockContext` / `MockPackageManager` | Robolectric `ApplicationProvider.getApplicationContext()` or Mockito |
| `junit.framework.TestCase` (`testFoo()`) | JUnit4 `@Test` + `@Before` / `@After` |
