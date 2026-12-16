# Code practices (implementers follow, reviewers mark each line)

Background and examples for every line: the plugin's `reference/android-architecture.md` and the app profile
`.ai-sdlc/profile.md`. CP-21…CP-23 hold the defensive-check, enum-screen and `Extras`-key rules in full.
"Present a plan and wait for confirmation" in those rules is met by the approved plan (lifecycle rule 2).

Plugin-managed: change it in the Ai-SDLC repo (`sdlc-lifecycle learn`); `init --update` refreshes this copy.

## Structure and reuse
- **CP-01** Strings, colours, dimens and styles live in `res/values*`; no hardcoded user-visible text or magic numbers in Java/XML.
- **CP-02** Phone and tablet (`*Tab`, `sw600dp`) share one logic/helper class; no logic copied between them.
- **CP-03** Tool-specific behaviour goes through the project's tool enum (switch getters with a `default`, see CP-22), not `if (tool == X)` in screens. Whenever adding an entry to any central type/tool enum, grep the entire repository for every `switch`/dispatcher on that enum **and** any paired state-sync, navigation-routing, or shared-hub refresh enum/callback so every shared host (tabs, bottom nav, saved-results hub, shared chat empty state) stays complete.
- **CP-04** Before adding a new Fragment/Adapter/BottomSheet, helper, POJO, `SessionManager` key, or drawable/style (`ic_*`, `*cursor*`, `*ripple*`, `*BSD*`), grep the codebase for existing hosts, visible UI copy (`res/values*/strings.xml` and `res/layout*`, since shared hosts/sheets often carry an earlier feature's prefix), drawables, and API payload/response field names (`@SerializedName`) to find existing POJOs, `*ApiHelper` callers, `SessionManager` persistence paths, and reusable UI assets; reuse what exists and record in the design what was considered and why it was or wasn't reused. When reusing an existing host/widget, compare every visible string, asset, and layout ratio against Figma and parameterize cleanly so another feature's copy or UI never leaks through. When passing local file paths into an existing/shared host screen, trace every startup, reset (`Clear All`), cache, and teardown cleanup on that host to verify it never deletes active upstream files before consumption or while the upstream screen remains on the back stack.
- **CP-05** Every new public method, enum getter and `Extras` key has at least one production caller (grep proof in the review).

## Logging and errors
- **CP-06** Logging uses `ObLogger` (imported), never `android.util.Log`; `TAG` is the real class name (see CP-21).
- **CP-07** No empty or log-less `catch` blocks.
- **CP-08** No Bearer tokens, API keys or secrets in logs; temporary diagnostic logs are removed before the task ends.

## Screens
- **CP-09** Every new screen, dialog, and bottom sheet applies system-bar and IME insets the way the project does (see the app profile):
  - When a `BottomSheetDialogFragment` or `DialogFragment` draws its own rounded root background, its dialog `bottomSheetStyle`/container background must be `@android:color/transparent` so two rounded layers never stack.
  - Dark dialogs and dark bottom sheets must match navigation bar color and light button appearance (`setAppearanceLightNavigationBars(false)`) across both 3-button and gesture navigation bars.
  - Never add duplicate `navigationBars()`/`ime()` bottom inset padding on top of a dialog/sheet root whose window already insets above the bar; verify both keyboard-open and keyboard-closed states.
- **CP-10** Text uses the project's own `@font/*` families, weights, and exact Figma hex shades (including softer secondary off-white labels vs pure `#FFFFFF`); size/weight side-by-side pills to fit labels without clipping on narrow screens or scaled fonts. Every `EditText` on a dark or colored fill must set a high-contrast `android:textCursorDrawable`.
- **CP-11** Icons, empty-state illustrations, and images are project drawables exported directly from Figma (including any parent container fill, stroke/gradient border, and corner radius), preserving multi-alpha vector paths without flat `app:tint` washout; never substitute "close enough" existing drawables silently, and use no `@android:drawable/*` and no remote Figma URLs. Touch feedback must match container shape: never apply oval/borderless ripples to rounded-rectangle views (cards, pills, boxes, CTAs)—use `<ripple>` drawables with `<item android:id="@android:id/mask">` matching the container's exact corner radius and surface luminance (light ripple on dark fills, dark ripple on light fills); reserve oval ripples for circular buttons.
- **CP-12** Tap targets that start async/API work, submit, or navigate/finish screens (`startActivity`, `finish`, API calls) have a double-tap guard; never apply a cooldown guard to in-screen controls (`ViewPager`/`ViewPager2` paging, tab switches, chip/option toggles).
- **CP-13** Back handling follows the project's `OnBackPressedCallback` pattern.

## Network, images, lifecycle
- **CP-14** Images load through the project's image loader (`ImageLoader`/`GlideImageLoader`), not raw Glide/Picasso calls.
- **CP-15** API calls use the project's helpers (`MyVolley`, `*ApiHelper`), are tagged, and are cancelled on teardown.
- **CP-16** UI updates from callbacks are guarded with `AppUtils.isValidContext(...)`; handlers/executors are cancelled on teardown.
- **CP-17** Screen state that must survive rotation or process death is saved in `onSaveInstanceState`.
- **CP-18** Gson models keep `@SerializedName` on every field.

## Quality gates
- **CP-19** No new lint errors versus the baseline recorded at the start of the plan.
- **CP-20** Unit tests for new logic exist and were seen failing before the code was written.

## Defensive checks, enum screens, Intent/Bundle keys
- **CP-21** Defensive checks are positive, compound, logged and placed only where needed:
  - Positive check with the logic **inside** the `if`; never a negative check with an early return.
  - Every check has an `else` that logs `ObLogger.e(TAG, "<method>: <variable(s)> is/are <reason>")`; never a silent skip and never vague text (`"null"`, `"error"`, `"check failed"`). A compound check's message names every variable checked.
  - Several checks on one path are **one** compound condition (null → empty → bounds), not nested `if`s.
  - Full descriptive variable names (`itemView`, `itemList`, `position`); never `v`, `a`, `pos`.
  - `ObLogger` is `com.ui.obLogger.ObLogger`, imported (no fully qualified calls, no `android.util.Log`); `private static final String TAG = "<ActualClassName>";` is added if missing.
  - Add a check only for: objects from an Intent/Bundle/API response/adapter callback or a method that can return `null` (null); views from `findViewById` or parameters (null); collection parameters (null + empty); index/position access and `.get(i)` (empty + bounds; adapter positions: null + empty + bounds). Never on locals created with `new` in the same method, on literals/constants, or speculatively.
  ```java
  // ❌ if (v == null) return;  if (data == null || data.isEmpty()) return;  if (pos >= data.size()) return;
  // ✅
  if (itemView != null && itemList != null && !itemList.isEmpty()
          && position >= 0 && position < itemList.size()) {
      // bind logic
  } else {
      ObLogger.e(TAG, "bindItem: null or invalid state — itemView, itemList, or position");
  }
  ```
- **CP-22** Tool/type-driven screens come from one standalone enum file: one constant per tool, one method per property (`getTitle()`, `getDescription()`, `getIcon()`, …) each a `switch (this)` with a mandatory `default` (`""` for strings, `0` for ints/resource ids). Unknown resource ids are `0` and flagged in the report, never invented; no constants that were not requested. Screens/adapters call only `toolType.getX()` (enum parameter null-checked per CP-21), with no hardcoded strings or resource ids, so adding a tool changes only the enum file.
  ```java
  // ❌ titleTextView.setText("Tool One"); iconImageView.setImageResource(R.drawable.ic_tool_one);
  // ✅ titleTextView.setText(toolType.getTitle()); iconImageView.setImageResource(toolType.getIcon());
  public String getTitle() {
      switch (this) {
          case TOOL_1: return "Tool One";
          default:     return "";
      }
  }
  ```
- **CP-23** Every Intent extra and Bundle key is an `Extras.EXTRA_*` constant (`com.core.constants.Extras`, imported; never fully qualified, never a string literal); a missing key is first added to `Extras.java` as a `public static final String`.
  ```java
  // ❌ bundle.putBoolean("is_from_settings", true);
  // ❌ bundle.putBoolean(com.core.constants.Extras.EXTRA_IS_FROM_SETTINGS, true);
  // ✅ bundle.putBoolean(Extras.EXTRA_IS_FROM_SETTINGS, true);
  ```
- **CP-24** When a screen has a scrollable body and a floating/pinned rounded CTA with horizontal margins, constrain the scroll container to the parent bottom (behind the CTA) with bottom scroll clearance (padding/space ≥ CTA height + margin), never `Bottom_toTopOf` the CTA (which clips the side margins opaque).

## Reviewer output
One line per rule, CP-01…CP-24:
`CP-nn PASS|FAIL|N/A <file:line or reason>`
