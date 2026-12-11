# OptimumBrew Android Architecture & Coding Standards (Canonical Reference)

> Referenced by the project's `.ai-sdlc/rules/code-practices.md` and every implementer and reviewer brief.
> This file is **app-neutral**. App-specific facts (tool enum name, shared hosts, flavors, fonts, base classes) live in the
> project's `.ai-sdlc/profile.md`, which `sdlc-lifecycle` loads.
> **"If the project has it"** means the design step checks the code and records the answer in the design doc. Never assume.

## 1. Centralization, DRY & Phone/Tablet Parity
- Keep configurations, constants (`Constants`, `Extras`, `BuildConfig` URLs, `RemoteConfigManager` if the project has it), XML tokens (`colors.xml`, `dimens.xml`, `styles.xml`, `strings.xml`), and API/business helpers (`AppUtils`, `*ApiHelper`, `SessionManager`) centralized. Avoid hardcoded magic literals.
- Follow `*Activity` / `*ActivityTab` (`sw600dp`, e.g. `BaseFragmentActivity` / `BaseFragmentActivityTab`) conventions with **shared** SRP business/state helpers (zero copy-pasted logic across Phone & `*Tab`); register new layout dirs in the app module's `build.gradle` `sourceSets.main.res.srcDirs`.
- Keep functions/modules small (SRP), cleanly named, and formatted to match repo style, with concise Javadoc/KDoc ("why" comments while preserving existing unrelated docs). Handle errors gracefully (log via `ObLogger.e`, zero swallowed `catch` blocks).
- Maintain zero `lint` regressions (`lint*Debug` `new_errors == 0`) and pass any repo-configured linter/formatter (`ktlint`, `spotless`, `checkstyle` if present).

## 2. Mandatory Android Java Coding Rules
1. **Positive Defensive Checks + `ObLogger`:**
   - Always use positive compound conditions (`!= null`, bounds, `!isEmpty()`) with logic inside the `if` block and `else { ObLogger.e(TAG, "methodName: reason"); }` — **no** negative early returns for checks.
   - Always import `com.ui.obLogger.ObLogger;` (never `android.util.Log`, never fully qualified calls). Define `private static final String TAG = "ActualClassName";`.
2. **Dynamic Screen Enums (the project's tool enum):**
   - Route tool-specific behavior via the project's tool/type enum (named in `.ai-sdlc/profile.md`, e.g. a `ToolType`-style enum) using standalone switch methods with mandatory `default` cases (`""` / `0` / `false`). If the project has no such enum and the feature is type-driven, create one per the enum-driven screen rules in `.ai-sdlc/rules/code-practices.md`.
3. **Bundle & Intent Keys (`Extras`):**
   - Always import `com.core.constants.Extras;` and use `Extras.EXTRA_*` constants — never hardcoded string keys or fully qualified names.
4. **No Dead Code:** Every new public method, enum getter, and `Extras` key must have **more than 0 production callers** (`grep` proof before QA handoff and in Code Review).

## 3. Edge-to-Edge, Insets, Navigation, Typography & Assets
- Apply system-bar and IME insets on every new Fragment/screen: call `hideToolbar()` (if using custom headers), `setLightSystemBars(...)` / `setFragmentStatusBarAppearance(...)` (if the project provides them), and the project's edge-to-edge utility (e.g. `ConfigurationUtils.getInstance().getSystemBarSpacing(...)` if the project has it), else `ViewCompat.setOnApplyWindowInsetsListener` (+ `WindowInsetsAnimationCompat` for IME screens).
- Bottom sheets extend the project's bottom-sheet base class if it has one (e.g. `BSDConfigurationV2`, present in some OB apps).
- Support predictive back via the project's `ActivityConfiguration` (if it provides it) and proper `OnBackPressedCallback` ordering.
- Bind Figma font families and weights to the project's own `@font/*` resources on styled `TextView`s/`Button`s/`EditText`s. Never substitute a different family; flag missing fonts in `spec.md` §6.
- Copy/download static Figma SVG/PNG icons (exported from Figma) into project `res/drawable/` or reuse exact matching project drawables — **zero `@android:drawable/*` placeholders or temporary Figma CDN URLs**.

## 4. Image Loading, API Helpers, Lifecycle & Security
- **Images:** Use `ImageLoader` / `GlideImageLoader` (`obglide`: 3-arg `bindImage`, `cacheImage`, safe `Priority`), preferring the `String` + `RequestListener<Drawable>` overload for remote URLs.
- **APIs:** Use `MyVolley` (`GsonRequest` / `PhotoMultipartRequest`, `CustomError` `400` guest login / `401` token refresh / `INVALID_TOKEN_CODE` / `TOKEN_EXPIRED_CODE`) and tag requests for `cancelAll(tag)` on exit (`onDestroyView` / back-press). If a remote URL must be multipart-uploaded, include an explicit URL-to-File download/cache step first.
- **Lifecycle, State & Security:** Guard callbacks/UI updates with `AppUtils.isValidContext(...)`, cancel polling/`Handler`/Executor tasks on teardown, retain state via `onSaveInstanceState`, guard tap targets with double-tap debounce (`lastTimeClicked`), and preserve Gson models with `@SerializedName` for ProGuard safety. Never log Bearer tokens, API keys, or secrets; remove temporary `[SDLC_DIAG:...]` reopened-bug logs before handoff (while keeping permanent `ObLogger.e` logs), and ensure debug/qa builds have `BuildConfig.DEBUG == true` and `ObLogger.isForceFullyClose == false` when capturing `ObLogger` traces.

## 5. Android Testing & Device Checks
- Follow [android-test-strategy](../skills/android-test-strategy/SKILL.md) ([test-strategy-and-audit-checklist.md](../skills/android-test-strategy/references/test-strategy-and-audit-checklist.md)) and [android-jvm-unit-testing](../skills/android-jvm-unit-testing/SKILL.md): use deterministic Fakes, Mockito 5 (`Strictness.STRICT_STUBS`), Robolectric (`includeAndroidResources = true` + `ShadowLooper.idle()`), `runTest` + `MainDispatcherRule`, and `Turbine`. Never use deprecated test APIs (`androidx.test.runner.AndroidJUnit4`, `InstrumentationRegistry`, `ActivityTestRule`, `IntentsTestRule`, `android.test.*`, `MockitoAnnotations.initMocks`, `runBlockingTest`, AGP 7.2+ `sharedTest`, space-containing Kotlin backtick method names in `androidTest`, or `Thread.sleep`).
- **TDD:** every task writes the failing test first and watches it fail (superpowers:test-driven-development). Pure XML/drawable changes are covered by the task's visual check instead.
- **Visual check:** screens are compared with Figma on the phone and tablet emulators as `.ai-sdlc/rules/figma-check.md` says.
- **Project settings, never hardcoded:** package, flavor, Gradle tasks and emulators come from `.ai-sdlc/rules/test-environment.md` and the app module's `applicationId`.
- Always parse `adb shell am instrument -w -r` output for `INSTRUMENTATION_STATUS_CODE: -[12]$`, capture PNGs via `adb exec-out screencap -p`, filter `ObLogger:D *:S` on debug/qa builds, and restore `wm`/animation/network toggles on exit.
