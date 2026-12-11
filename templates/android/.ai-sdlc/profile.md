# Project Profile — {{APP_NAME}}
- **Packages:** {{PACKAGES}}
- **Repos seen:** `{{APP_NAME}}`

A profile holds the facts that are true for **this** app only: its tool enum, its shared multi-tool hosts, its
flavors, its fonts and base classes, the app state QA must seed, and the history behind its lessons. The rule files
in `.ai-sdlc/rules/` stay app-neutral: when they say "the project's tool enum" or "the project's shared hosts",
this file says what those are. Background for all OptimumBrew-style Android apps: the plugin's
`reference/android-architecture.md`.

## 1. Build            (flavors → packages, minSdk, build types)
- Flavors: {{FLAVORS}}
- TODO(user): flavor → applicationId mapping, minSdk, build types.

## 2. Tool enum and shared multi-tool hosts
TODO(user): the tool enum (CP-03, CP-22) and the Fragments/Activities shared by several tools.

## 3. Base classes and UI conventions in this app
TODO(user): base Activity/Fragment classes, inset handling (CP-09), fonts (CP-10), back handling (CP-13),
image loader (CP-14), API helpers (CP-15), phone/tablet (`*Tab`, `sw600dp`) split (CP-02).

## 4. App state that QA must seed
See `.ai-sdlc/rules/test-environment.md` TE-07…TE-09.

## 5. Live API
TODO(user): API base URLs per build type, auth, test endpoints.

## 6. Lessons (bug → generic rule it became)
