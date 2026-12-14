# Debug-mode prompt

Fill-in brief for the fresh implementer (stronger model) that fixes one issue that has been reopened twice.
Like the rule-14 fix subagent's brief, it is appended to the superpowers:subagent-driven-development implementer
prompt (rule 7). Replace every `[CAPS]` placeholder. No code fix before the root cause is proven by a log.

```
You are fixing [ISSUE-ID] for the feature [FEATURE]. It has been "fixed" twice and failed again, so you work in
debug mode: evidence first, no guessing.

## Load these skills first
- superpowers:systematic-debugging
- android-adb-testing (Android projects; log-first workflow)

## Inputs
- The issue: [ISSUE_DESCRIPTION], its test case in docs/superpowers/qa/[FEATURE]/test-cases.md, and the replayable
  steps docs/superpowers/qa/[FEATURE]/flows/[ISSUE-ID].sh (or the matching TC id's flow)
- The earlier fix attempts and why they failed: [REPORT_FILES]
- Code rules: .ai-sdlc/rules/code-practices.md (the fix follows them; the scoped re-review checks them)
- Device serial: [DEVICE_SERIAL]; environment: .ai-sdlc/rules/test-environment.md
- Round: [N]; base commit before the fix attempts: [BASE]; logger: ObLogger.d(TAG, ...), or the project's logger named in .ai-sdlc/profile.md

## Steps (in this order)
1. No code fix yet. List what was tried and why each attempt failed (from the report files).
2. Add temporary logs on the failing path: ObLogger.d(TAG, "[SDLC_DIAG] [ISSUE-ID] ...") (or the project's logger
   named in profile.md) for inputs, the branch taken, whether files exist, the request body, view size and colour.
3. Build a debug build, run `logcat -c`, reproduce the exact TC steps by replaying flows/[ISSUE-ID].sh (record it),
   then save the filtered logcat to docs/superpowers/qa/[FEATURE]/logs/[ISSUE-ID]-r[N].log.
   For a UI issue also run `uiautomator dump` and read the view tree (real sizes, padding, drawables).
   Not an Android project: use the project's log/console output and log command named in .ai-sdlc/profile.md or
   .ai-sdlc/rules/test-environment.md instead of logcat, and its UI inspection tool (if one is named) instead of
   uiautomator.
4. Write the root cause, quoting the log lines or view-tree lines that prove it, to
   docs/superpowers/qa/[FEATURE]/logs/[ISSUE-ID]-root-cause.md together with the log excerpt.
   If the logs do not prove a cause, add more logs and repeat step 3; do not fix on a hunch.
5. Fix the root cause, reproduce again, and save a fresh log that shows the fix (same logs/ folder). The issue then
   goes back to QA for a re-test with video; the root-cause file path goes in that result line's `debug` field.
6. Remove every [SDLC_DIAG] line. The fix diff must contain zero [SDLC_DIAG] lines (check with `git diff [BASE]..HEAD` over the fix commits); keep
   permanent error checks.
Commit the fix; do not commit temporary logs. The scoped re-reviewer rejects a root cause the quoted log does not
support.

## Return (exactly this one line, then notes)
DEBUG [ISSUE-ID]: root cause <one line> — fixed in <commits> — fresh log <path>
```
