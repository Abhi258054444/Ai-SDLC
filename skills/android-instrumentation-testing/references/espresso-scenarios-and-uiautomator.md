# Espresso, ActivityScenario, FragmentScenario, UiAutomator & Managed Devices

> Reference companion for `android-instrumentation-testing`. Synthesized from `skydoves/android-testing-skills` (`instrumentation/*`, `compose/interop`; Apache-2.0) and tailored for OptimumBrew ViewBinding / Phone+Tablet architecture.

---

## 1. `ActivityScenario` & Back Navigation (`OnBackPressedCallback`)
```java
// Java — launching with Extras contract & verifying state + rotation
@RunWith(AndroidJUnit4.class)
@LargeTest
public class EditProfileActivityTest {

    @Test
    public void backPressWithDraft_showsDiscardDialog() {
        Intent intent = new Intent(ApplicationProvider.getApplicationContext(), EditProfileActivity.class);
        intent.putExtra(Extras.EXTRA_IS_EDIT_MODE, true);

        try (ActivityScenario<EditProfileActivity> scenario = ActivityScenario.launch(intent)) {
            onView(withId(R.id.etName)).perform(replaceText("Acme"), closeSoftKeyboard());
            Espresso.pressBack(); // Exercises ActivityConfiguration OnBackPressedCallback
            onView(withText(R.string.discard_changes)).inRoot(isDialog()).check(matches(isDisplayed()));
            scenario.recreate(); // Verifies saved state / configuration change recovery
        }
    }
}
```
- **Rule**: `ActivityScenario` implements `AutoCloseable` (or use `@Rule public ActivityScenarioRule<T> rule = new ActivityScenarioRule<>(T.class);`). Note the FQN is **`androidx.test.ext.junit.rules.ActivityScenarioRule`** (`androidx.test.rule.ActivityScenarioRule` does NOT exist!).
- For activity result contracts (`setResult(RESULT_OK, data)`), use `ActivityScenario.launchActivityForResult(...)` and read `scenario.getResult()` AFTER `finish()`.

---

## 2. `FragmentScenario` (OptimumBrew `BaseFragment` Isolation)
```kotlin
// Kotlin — ALWAYS supply AppCompat themeResId; never rely on EmptyFragmentActivity Holo default!
val args = bundleOf(Extras.EXTRA_IS_EDIT_MODE to true)
val scenario = launchFragmentInContainer<EditProfileFragment>(
    fragmentArgs = args,
    themeResId = R.style.AppTheme,
    factory = customFragmentFactoryOrNull,
)
scenario.moveToState(Lifecycle.State.RESUMED)
scenario.onFragment { fragment -> /* runs safely on main thread */ }
```
- `FragmentScenario` allows `Lifecycle.State.CREATED`, `STARTED`, `RESUMED` as `initialState`, NEVER `DESTROYED` (use `moveToState(DESTROYED)` or `close()` after launch).
- If the fragment uses Jetpack Navigation (`findNavController()`), attach `TestNavHostController` inside `instantiate()` / `withFragment` before testing back-stack/actions.

---

## 3. Espresso Precision (`ViewMatchers`, `RecyclerViewActions`, `IntentsRule`, `IdlingResource`)
- **Dialog / Popup trap**:
  ```java
  onView(withId(R.id.btnConfirm)).inRoot(isDialog()).perform(click());
  onView(withText("Export PNG")).inRoot(isPlatformPopup()).perform(click());
  ```
- **`RecyclerView` vs `AdapterView`**:
  - `RecyclerView`: `onView(withId(R.id.rvTemplates)).perform(RecyclerViewActions.scrollToPosition(8), RecyclerViewActions.actionOnItemAtPosition(8, click()));`
  - Legacy `ListView`/`Spinner`: `onData(allOf(is(instanceOf(String.class)), is("Option"))).inRoot(isPlatformPopup()).perform(click());`
- **Intent verification (`espresso-intents`)**: Use `@Rule public IntentsRule intentsRule = new IntentsRule();` (replaces deprecated `IntentsTestRule`) -> `intending(hasAction(Intent.ACTION_CHOOSER)).respondWith(...)` + `intended(allOf(...))`.
- **`DatePicker` gotcha**: `PickerActions.setDate(year, monthOfYear, dayOfMonth)` expects **1-indexed months (1–12)**, unlike `java.util.Calendar.MONTH` (0–11)! Note `BottomNavigationViewActions` is absent in `espresso-contrib:3.7.0`; click `BottomNavigationView` tabs via `allOf(withId(R.id.nav_tab), isDescendantOfA(withId(R.id.bottomNav)))`.
- **`MyVolley` / `obglide` Async Sync**: Register `CountingIdlingResource` via `IdlingRegistry.getInstance().register(idlingResource)` in `@Before` and `unregister(...)` in `@After` (always increment before enqueue, decrement on `Response.Listener` / `ErrorListener` or `RequestListener`). NEVER replace missing `IdlingResource` with `Thread.sleep(...)`.

---

## 4. UiAutomator (`BySelector` for Cross-App / Share / Permission Flows)
```kotlin
val device = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation())

// Wait deterministically for system permission dialog or external gallery/share chooser
val allowButton = device.wait(Until.findObject(By.textContains("Allow")), 5_000L)
    ?: device.findObject(By.res("com.android.permissioncontroller", "permission_allow_button"))
allowButton?.click()
```
- **Launching external apps / deep links safely**: Prefer `ApplicationProvider.getApplicationContext<Context>().startActivity(intent.addFlags(FLAG_ACTIVITY_NEW_TASK))` (with `<queries>` in test manifest on API 30+) over deprecated `@Discouraged executeShellCommand("am start ...")`.
- **Stale UI trees**: If UI transitions destroy a `UiObject2`, catch `StaleObjectException` and re-query `device.findObject(By...)`.

---

## 5. Gradle Managed Devices (`Phone` + `Tablet *Tab` CI Matrix)
```groovy
android {
    testOptions {
        managedDevices {
            localDevices {
                create("phoneApi34Atd") {
                    device = "Pixel 6"
                    apiLevel = 34
                    systemImageSource = "aosp-atd"   // headless Automated Test Device — faster, minimal services
                }
                create("tabletApi34Atd") {
                    device = "Pixel Tablet"
                    apiLevel = 34
                    systemImageSource = "aosp-atd"
                }
            }
            groups {
                create("phoneAndTab") {
                    targetDevices.add(localDevices.getByName("phoneApi34Atd"))
                    targetDevices.add(localDevices.getByName("tabletApi34Atd"))
                }
            }
        }
    }
}
```
- Run `./gradlew phoneAndTabGroup<Flavor>DebugAndroidTest` (or `-Pandroid.testoptions.manageddevices.emulator.gpu=swiftshader_indirect` on headless CI; use `"google"` or `"google_atd"` instead of `"aosp-atd"` when Google Play Billing / GMS / Firebase Auth flows are tested!).

---

## 6. Future-Proofing Note: Compose Interop (`ComposeView` inside XML)
If a future screen embeds a `ComposeView` inside an XML `Activity`/`Fragment`:
1. Put `androidx.compose.ui:ui-test-manifest` strictly on **`debugImplementation`** (never `androidTestImplementation`).
2. Use `createAndroidComposeRule<HostActivity>(StandardTestDispatcher())` (v2). `EspressoLink` bridges Compose & Espresso idle automatically.
3. **NEVER call `Espresso.onView(...)` inside `rule.runOnIdle { }` or `rule.runOnUiThread { }`** — always call `rule.waitForIdle()`, then `Espresso.onView(...)` on the **test thread** (`EspressoLink` throws if called on main thread).

---

## 6. Open-IME `adjustResize` / `WindowInsetsAnimationCompat` Visibility Pattern
Never rely solely on `closeSoftKeyboard()` when testing `EditText` forms or bottom sheets. Assert the open-IME layout explicitly:
```java
onView(withId(R.id.etTitle)).perform(click(), typeText("Summer Sale"));
scenario.onActivity(activity -> {
    WindowInsetsCompat insets = ViewCompat.getRootWindowInsets(activity.getWindow().getDecorView());
    assertTrue("IME must be visible after EditText click",
            insets != null && insets.isVisible(WindowInsetsCompat.Type.ime()));
});
onView(withId(R.id.llSheetGenerate)).check(matches(isCompletelyDisplayed()));
```
