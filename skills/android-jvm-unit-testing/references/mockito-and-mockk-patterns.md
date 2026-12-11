# Mockito 5, `mockito-kotlin` & MockK Patterns (Java 8 + Kotlin 2.2+)

> Reference companion for `android-jvm-unit-testing`. Synthesized from `skydoves/android-testing-skills` (`jvm-tests/mocking/*`; Apache-2.0) and adapted for OptimumBrew's hybrid Java + Kotlin codebase.

---

## 1. Mockito 5 (Default Choice for Mixed Java/Kotlin + AOSP Alignment)
Mockito 5 enables the inline mock-maker by default (can mock Kotlin `final` classes on JVM JDK 11+ out of the box). For legacy Mockito 4.x modules, add a single-line file `app/src/test/resources/mockito-extensions/org.mockito.plugins.MockMaker` containing `mock-maker-inline`.

### Java 8 Pattern (`*Test.java`)
```java
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import org.junit.Rule;
import org.junit.Test;
import org.mockito.ArgumentCaptor;
import org.mockito.Captor;
import org.mockito.Mock;
import org.mockito.junit.MockitoJUnit;
import org.mockito.junit.MockitoRule;
import org.mockito.quality.Strictness;

public class SaveDesignHelperTest {

    @Rule
    public MockitoRule mockitoRule = MockitoJUnit.rule().strictness(Strictness.STRICT_STUBS);

    @Mock
    private AnalyticsTracker analyticsTracker;

    @Captor
    private ArgumentCaptor<String> eventCaptor;

    @Test
    public void saveDesign_recordsAnalytics() {
        when(analyticsTracker.isEnabled()).thenReturn(true);
        // ... run SUT ...
        verify(analyticsTracker).logEvent(eq("design_saved"), eventCaptor.capture());
    }
}
```
- Manual lifecycle alternative (if `@Rule` is unavailable): call `closeable = MockitoAnnotations.openMocks(this);` in `@Before` and `closeable.close();` in `@After` (NEVER use deprecated `MockitoAnnotations.initMocks(this)`).

### Kotlin Pattern (`*Test.kt` with `mockito-kotlin`)
```kotlin
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import org.junit.Rule
import org.junit.Test
import org.mockito.junit.MockitoJUnit
import org.mockito.quality.Strictness
import org.mockito.kotlin.any
import org.mockito.kotlin.argumentCaptor
import org.mockito.kotlin.atLeastOnce
import org.mockito.kotlin.doReturn
import org.mockito.kotlin.eq
import org.mockito.kotlin.mock
import org.mockito.kotlin.verify
import org.mockito.kotlin.whenever

class UserViewModelTest {
    @get:Rule val mockitoRule = MockitoJUnit.rule().strictness(Strictness.STRICT_STUBS)
    @get:Rule val mainDispatcherRule = MainDispatcherRule()

    private val repo: UserRepository = mock()
    private val analytics: Analytics = mock {
        on { isEnabled() } doReturn true
    }

    @Test fun loadsUser() = runTest(mainDispatcherRule.testDispatcher) {
        whenever(repo.findById(7L)) doReturn User("Jane") // runTest is already suspend!
        val vm = UserViewModel(repo, analytics, mainDispatcherRule.testDispatcher)
        vm.load(7L)
        advanceUntilIdle()

        val captor = argumentCaptor<AnalyticsEvent>()
        verify(analytics, atLeastOnce()).log(captor.capture())
        verify(repo).findById(eq(7L))
    }
}
```

### Critical Mockito Pitfalls
1. **Matcher-Mixing Crash**: If ANY argument in `when`/`whenever`/`verify` uses a matcher (`any()`, `eq()`), **ALL** arguments must use matchers — otherwise `InvalidUseOfMatchersException` throws (`verify(repo).save(any(), eq("id"))`).
2. **Kotlin Non-Null Safety**: In `.kt` files, always import `any()`, `anyOrNull()`, `eq()`, `whenever()`, `argumentCaptor()` from `org.mockito.kotlin.*` (raw `Mockito.any()` returns Java `null` and triggers NPE on non-null Kotlin params; `when` requires ugly backticks).
3. **`Strictness.STRICT_STUBS`**: Always enable strict stubs so unused stubs or wrong-argument calls fail with `PotentialStubbingProblem` instead of silent false passes.
4. **Suspend Stubbing**: Inside `runTest { ... }`, call `whenever(mock.suspendFn())` directly (`runTest` is already suspending). **NEVER** wrap `runBlocking { ... }` inside `runTest` (blocks test dispatcher and can deadlock under `MainDispatcherRule`).
5. **On-Device Final Class Mocking (`mockito-android`)**: `dexmaker` only supports mocking `final` classes on **API 28+** regardless of Mockito version — annotate any instrumented final-class mock test with `@SdkSuppress(minSdkVersion = 28)`. (Better yet, mock interfaces or write Fakes!)

---

## 2. MockK Reference (Only for Pure-Kotlin Coroutine/Object Modules)
Use MockK (`io.mockk:mockk-jvm:1.14.0` for `src/test/`, `io.mockk:mockk-android` + `mockk-agent` for `src/androidTest/`) ONLY if a module standardizes on MockK (never mix with Mockito in the same module):
- **Suspend functions**: Use `coEvery { ... } returns ...` and `coVerify { ... }` (using plain `every` throws `MockKException: no answer found` because suspend compiles with a `Continuation` param).
- **Mandatory Global Cleanup**: Whenever a JUnit4 test calls `mockkObject`, `mockkStatic`, or `mockkConstructor`, ALWAYS call `unmockkAll()` in `@After` to stop static hooks from poisoning later tests!
- **Relaxation**: Prefer default strict mocks + explicit `every { }` stubs, or `mockk(relaxUnitFun = true)` over `relaxed = true`.
- **Time/inline limits**: Do NOT mock `inline` functions or value classes, and inject `Clock` instead of calling `mockkStatic(System::class)` for timestamps.
