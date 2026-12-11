# Robolectric, Coroutines `runTest`, Turbine Flows & `kotlin.test`

> Reference companion for `android-jvm-unit-testing`. Synthesized from `skydoves/android-testing-skills` (`jvm-tests/robolectric`, `jvm-tests/coroutines`, `kotlin/kotlin-test`; Apache-2.0) and tailored for OptimumBrew Android apps.

---

## 1. Robolectric Configuration & Looper Rules
- **Gradle**: Require `includeAndroidResources = true` (Groovy) / `isIncludeAndroidResources = true` (Kotlin DSL) inside `android.testOptions.unitTests`.
- **Runner Choice**:
  - Default **`androidx.test.ext.junit.runners.AndroidJUnit4`**: routes to Robolectric on JVM (match the app's `minSdk`: `@Config(minSdk = <app minSdk>)`, or `@Config(sdk = [34])` for fast commit runs; reserve `@Config(sdk = [26, 30, 34])` multi-SDK matrices for merge/nightlies since each SDK re-runs the class). `sdk` and `minSdk`/`maxSdk` cannot be combined on the same `@Config`.
  - Use `org.robolectric.RobolectricTestRunner` (or `ParameterizedRobolectricTestRunner`) ONLY when JVM-only `Shadow*` APIs or `@Parameters` matrices are used.
- **Drain the Main Looper (`LooperMode.PAUSED`)**:
  ```java
  // Java
  ShadowLooper.shadowMainLooper().idle();
  ShadowLooper.runUiThreadTasksIncludingDelayedTasks();
  ```
  ```kotlin
  // Kotlin
  shadowOf(Looper.getMainLooper()).idle()
  shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(500))
  ```
  Without draining, `Handler.post` / `postDelayed` runnables stay queued and tests fail (or falsely assert initial values)!
- **Capturing `ObLogger` in Robolectric**: Set `ShadowLog.stream = System.out;` in `@Before` to inspect `ObLogger.e` defensive error logs cleanly during unit tests (`ShadowLog.getLogsForTag("ActualClassName")`).
- **Common Shadows**: `ShadowApplication`, `ShadowPackageManager`, `ShadowSystemClock`, `ShadowLooper`, `ShadowContentResolver`, `ShadowNotificationManager`.
- **Where NOT to Use Robolectric**: Real `RenderThread` / ripples, pixel-accurate screenshot diffs, `AccessibilityValidator` (logs `Build.FINGERPRINT == "robolectric"` warning — inconclusive!), or `Choreographer` frame fidelity -> run in `src/androidTest/` (`android-instrumentation-testing`).

---

## 2. Coroutines Testing with `runTest` (Kotlin `viewModelScope` / `suspend fun`)
Dependency ONLY on `testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.10.1")`.

```kotlin
@OptIn(ExperimentalCoroutinesApi::class)
class MainDispatcherRule(
    val testDispatcher: TestDispatcher = StandardTestDispatcher(),
) : TestWatcher() {
    override fun starting(description: Description) { Dispatchers.setMain(testDispatcher) }
    override fun finished(description: Description) { Dispatchers.resetMain() }
}
```

### Critical Rules
1. **Always share ONE scheduler** (avoid the "two schedulers" trap): pass `mainDispatcherRule.testDispatcher` into `runTest(mainDispatcherRule.testDispatcher) { ... }` AND inject `mainDispatcherRule.testDispatcher` into the SUT for IO/Default dispatchers (`Dispatchers.IO` ignores virtual time!).
2. **`StandardTestDispatcher` default**: Queued work will NOT execute until you call `runCurrent()`, `advanceTimeBy(delta)`, or `advanceUntilIdle()`.
3. **Never use `runBlocking` / `runBlockingTest` / `dispatchTimeoutMs`**: `runBlocking` runs real wall-clock waits and swallows child exceptions differently; `runBlockingTest` & `dispatchTimeoutMs` are `@Deprecated`.
4. **Hot collectors**: Launch indefinite `collect` loops on `backgroundScope` (`launchIn(backgroundScope)`), NOT `TestScope` directly (otherwise `runTest` hangs for 60s waiting for child completion).
5. **Single-expression return** (`@Test fun loads() = runTest(...) { ... }`): Safe across both Android JVM and KMP `TestResult` targets.

---

## 3. Flow Assertions with Cash App Turbine (`testImplementation("app.cash.turbine:turbine:1.x")`)
| Flow Type | Completes? | Seed Emitted First? | End of `flow.test { ... }` |
| :--- | :--- | :--- | :--- |
| Cold `flowOf` / `flow { }` | Yes | First emitted item | `awaitComplete()` (or use `.toList()` for simple lists) |
| `MutableSharedFlow` (`replay = 0`) | **Never** | Next emission | **MUST call `cancelAndIgnoreRemainingEvents()` or `cancel()`** |
| `MutableStateFlow` (`replay = 1`) | **Never** | **YES (seed value)** | Call `awaitItem()` for seed OR `skipItems(1)`, then end with `cancelAndIgnoreRemainingEvents()` |

- **Conflated `StateFlow` final state**: Use `expectMostRecentItem()` after `advanceUntilIdle()`.
- **Multi-flow interleaving**: Use `turbineScope { val s = state.testIn(backgroundScope, name = "state"); val e = events.testIn(backgroundScope, name = "events"); ...; s.cancel(); e.cancel() }`.
- **Non-Flow callbacks**: Use standalone `val clicks = Turbine<Long>(); Adapter(clicks::add)` -> `assertEquals(42L, clicks.awaitItem()); clicks.ensureAllEventsConsumed();`.
- **Wall-clock trap**: Turbine's 3-second `awaitItem()` timeout is **wall-clock** (independent of `runTest` `advanceTimeBy`). Pass `timeout = 10.seconds` or `withTurbineTimeout(10.seconds)` only when waiting on real IO.

---

## 4. Truth Subjects & `kotlin.test` Note
- **Truth (`androidx.test.ext:truth:1.7.0`)**: Works smoothly in both Java & Kotlin Robolectric tests (`IntentSubject.assertThat(intent).hasExtra(...)`, `BundleSubject.assertThat(bundle).bool(Extras.EXTRA_...)`, `ParcelableSubject` round-trip check).
- **`kotlin.test` (`testImplementation(kotlin("test"))`)**: Reserved for Kotlin Multiplatform (`commonTest`) or Kotlin-only projects preferring `@BeforeTest`/`@AfterTest` + `assertFailsWith<E> { }` + `@OnlyInputTypes` compile-time safety (do NOT strip `kotlin-test-junit` adapter or IDE comparison diffs degrade).
