# App QA regression cases

Project-owned: `init --update` never overwrites this file. `sdlc-lifecycle learn` adds `AR-nn` cases here from `qa-log.md`. QA runs every case in this file on each feature, alongside the feature's TCs. Each case uses the TC block layout, with an `AR-` id. Priority is `P1` (must pass) or `P2` (should pass); kind is `device | log | parked-by-design`; devices are e.g. `phone`, `tablet` or `phone+tablet`:

```
### AR-01 — <title>          P1 · device · phone+tablet
Source: <where this case came from, e.g. ESC-07 in qa-log.md>
Depends on: <TC/AR id, or none>
Steps: 1. <step> 2. <step>
Expect (screen): <what the screen shows>
Expect (log/request): <the log or request line expected>
```

No cases yet.
