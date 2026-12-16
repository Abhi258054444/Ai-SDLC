# Test environment

Used by implementers for builds/tests and by every device check. Unknowns are `TODO(user):` — never guess them.

## Build
- **TE-01** TODO(user): project name, stack, and the build variants/environments with their app identifiers or URLs.
- **TE-02** TODO(user): the build, unit-test and lint commands (e.g. `npm run build`, `npm test`, `npm run lint`).
- **TE-03** TODO(user): what to do when the build cannot reach the network (offline cache, mirror), or "none".
- **TE-04** Record the lint error count at the start of a plan as the baseline (CP-19).

## Devices
- **TE-05** TODO(user): the devices, simulators or browser viewports used for visual checks (FC-02), and how to start each one.
- **TE-06** Use a development/debug build for device checks, so the project's logs are visible.

## App state to seed (through the app's own UI only)
- **TE-07** Paid actions (credits, coins, quotas): TODO(user): what a paid action costs, and how a test account gets enough for one.
- **TE-08** TODO(user): test account logins to use (and whether each device should use a different one).
- **TE-09** Purchase/subscription and first-run (intro/onboarding) flags.
  TODO(user): how to switch them for testing without wiping all app data.
- **TE-10** Try the documented setup steps first (TE-03, TE-05–TE-09). When a check still can't run because of app state or an external limit (credits, login, API, device), record it as a blocker in the ledger (`QA: paused`) so QA can ask the user to unblock; never fake the result.
