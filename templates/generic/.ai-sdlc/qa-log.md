# QA log (issues that reached the user)

Project-owned: `init --update` never overwrites this file. `sdlc-lifecycle fix` mode appends one `ESC-nn` entry per issue the user found after handoff; `sdlc-lifecycle learn` fills the `Became:` field. Entry format:

```
### ESC-07 — <short issue title>      <date> · <feature>
Type: visual | functional | regression | crash · Found by: user (fix mode)
Should have been caught by: <TC / QA-nn id> (<what>) — missed because: <why>
Fix: <commit/summary> · Reopened: 0 · Became: <QA-nn tightened (learn, vX.Y.Z) | AR-nn | feature-only>
```

## Tally

| Feature | Issues that reached the user |
|---|---|
