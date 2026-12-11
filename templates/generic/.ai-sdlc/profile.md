# Project Profile — TODO(user): app name
- **Identifiers:** TODO(user): app/package/bundle ids, or the deploy URL
- **Repos seen:** TODO(user): repo folder name(s)

A profile holds the facts that are true for **this** project only: its stack, its type enum or registry, its shared
screens/components, its logger and key constants, the app state QA must seed, and the history behind its lessons.
The rule files in `.ai-sdlc/rules/` stay project-neutral: when they say "the project's logger" or "the project's
shared hosts", this file says what those are.

## 1. Build            (language, framework, build variants/environments, supported platforms)
TODO(user): stack, build variants or environments, minimum platform versions.

## 2. Type enum/registry and shared multi-type hosts
TODO(user): the enum or registry that drives type-specific screens (CP-03, CP-22) and the screens/components shared by several types.

## 3. Base classes and UI conventions in this project
TODO(user): logger (CP-06, CP-21), keys file (CP-23), safe-area handling (CP-09), fonts (CP-10), navigation/back
handling (CP-13), image loader (CP-14), API helpers (CP-15), small/large screen split (CP-02).

## 4. App state that QA must seed
See `.ai-sdlc/rules/test-environment.md` TE-07…TE-09.

## 5. Live API
TODO(user): API base URLs per environment, auth, test endpoints.

## 6. Lessons (bug → generic rule it became)
