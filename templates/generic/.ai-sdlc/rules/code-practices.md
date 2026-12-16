# Code practices (implementers follow, reviewers mark each line)

Project-specific names (logger, keys file, image loader, API helpers, type enum) are in `.ai-sdlc/profile.md`.
"Present a plan and wait for confirmation" in any instruction file is met by the approved plan (lifecycle rule 2).

Plugin-managed: change it in the Ai-SDLC repo (`sdlc-lifecycle learn`); `init --update` refreshes this copy.

## Structure and reuse
- **CP-01** User-visible text, colours, sizes and styles live in the project's resource/theme/translation files; no hardcoded user-visible text or magic numbers in code or markup.
- **CP-02** Variants of one screen (phone/tablet, mobile/desktop) share one logic/helper module; no logic copied between them.
- **CP-03** Type-specific behaviour goes through the project's type enum or registry (see CP-22), not `if (type == X)` in screens. Whenever adding an entry to any central type/feature enum or registry, search the entire repository for every `switch`/dispatcher on that type **and** any paired state-sync, navigation-routing, or shared-hub refresh hook so every shared host (tabs, bottom nav, saved-results hub, shared chat empty state) stays complete.
- **CP-04** Before adding a new screen, component, dialog, helper, model, storage key, or UI asset/style (icons, cursors, ripples, dialog themes), search the codebase for existing hosts, visible UI copy (resource/translation/markup text, since shared components often carry an earlier feature's prefix), reusable UI assets, and any API payload/response field names to find existing models, API helpers, and persistence paths; reuse what exists and record in the design what was considered and why it was or wasn't reused. When reusing an existing host/widget, compare every visible string, illustration, and layout ratio against Figma and parameterize cleanly so another feature's copy or UI never leaks through. When passing local file paths/handles into an existing or downstream host, trace every startup, reset, cache, and teardown cleanup on that host to verify it never deletes upstream files before consumption or while the upstream screen remains in history.
- **CP-05** Every new public function, enum/registry accessor and key constant has at least one production caller (grep proof in the review).

## Logging and errors
- **CP-06** Logging uses the project's logger (see the profile), never raw `print`/`console` output; the log tag is the real class or module name (see CP-21).
- **CP-07** No empty or log-less `catch`/error handlers.
- **CP-08** No bearer tokens, API keys or secrets in logs; temporary diagnostic logs are removed before the task ends.

## Screens
- **CP-09** Every new screen, dialog, and sheet applies safe-area, system-bar, and keyboard insets the way the project does (see the profile):
  - When a modal sheet/dialog draws its own rounded container background, keep its host wrapper transparent so two rounded corners do not layer.
  - Dark sheets/dialogs must set matching bottom/navigation bar color and contrasting light system controls, without stacking duplicate bottom inset padding that leaves dead space below a fixed CTA.
- **CP-10** Text uses the project's own font families, weights, and exact Figma colour shades (distinguishing muted/off-white labels from pure white); size side-by-side chips/pills so labels never clip on narrow viewports or scaled fonts. Editable inputs on dark or coloured fills must set an explicit high-contrast caret/cursor colour.
- **CP-11** Icons, empty-state illustrations, and images are project assets exported directly from Figma (including any parent container fill, stroke/gradient border, and corner radius), preserving multi-opacity paths/layers; never substitute "close enough" existing assets silently, and use no platform stock icons and no remote Figma URLs. Touch/hover feedback must be clipped to each view's exact corner shape (no square/oval highlight bleed on rounded cards, pills, boxes, or CTAs).
- **CP-12** Controls that start async/API work, submit, or navigate/close screens have a double-tap/double-submit guard; never apply a cooldown guard to in-screen controls (carousel/pager steps, tab switches, chip/option toggles).
- **CP-13** Back/navigation handling follows the project's pattern.

## Network, images, lifecycle
- **CP-14** Images load through the project's image loader/component, not ad-hoc calls.
- **CP-15** API calls use the project's API helpers, are identifiable, and are cancelled when their screen is torn down.
- **CP-16** UI updates from async callbacks first check that the screen/component is still alive; timers and background jobs are cancelled on teardown.
- **CP-17** Screen state that must survive rotation, reload or process death is saved the project's way.
- **CP-18** Serialized models map every field name explicitly, so renaming a field cannot break the wire format.

## Quality gates
- **CP-19** No new lint errors versus the baseline recorded at the start of the plan (TE-04).
- **CP-20** Unit tests for new logic exist and were seen failing before the code was written.

## Defensive checks, type-driven screens, data keys
- **CP-21** Defensive checks are positive, compound, logged and placed only where needed:
  - Positive check with the logic **inside** the `if`; never a negative check with an early return.
  - Every check has an `else` that logs an error through the project's logger as `"<method>: <variable(s)> is/are <reason>"`; never a silent skip and never vague text (`"null"`, `"error"`). A compound check's message names every variable checked.
  - Several checks on one path are **one** compound condition (null → empty → bounds), not nested `if`s.
  - Full descriptive variable names (`itemView`, `itemList`, `position`); never `v`, `a`, `pos`.
  - Add a check only for values from navigation arguments, API responses, callbacks, functions that can return null, parameters, and index access. Never on values created in the same function, on literals/constants, or speculatively.
  ```
  // ❌ if (item == null) return;
  // ✅ if (itemList != null && position >= 0 && position < itemList.size()) { ... }
  //    else { logger.error(TAG, "bindItem: itemList or position " + position + " is invalid"); }
  ```
- **CP-22** Type-driven screens come from one enum/registry file: one entry per type, one accessor per property (title, description, icon, …), each with a mandatory default (`""` for text, `0`/empty for numbers and resource ids). Unknown resources use the default and are flagged in the report, never invented; no entries that were not requested. Screens call only the accessors, with no hardcoded strings or resource ids, so adding a type changes only that file.
- **CP-23** Every key used to pass data between screens/components (navigation arguments, route/query params, message or storage keys) is a named constant from the project's keys file (see the profile), imported, never a string literal; a missing key is first added to that file.
- **CP-24** When a screen has a scrollable body and a floating/pinned rounded CTA with side margins, let the scroll container extend behind the CTA to the bottom of the viewport with bottom scroll clearance (at least the CTA height plus margin), rather than clipping the scroll region above the CTA.

## Reviewer output
One line per rule, CP-01…CP-24:
`CP-nn PASS|FAIL|N/A <file:line or reason>`
