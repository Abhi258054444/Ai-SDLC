# Test cases: Share flow

### TC-01 — Share button opens the sheet  P1 · device · phone+tablet
Source: spec §5 Testable behaviours "Share sheet"; Figma 100:1
Steps: 1. Open the editor 2. Tap Share
Expect (screen): share sheet is visible

### TC-02 — Share sends the image  P1 · device · phone
Source: spec §5 Testable behaviours "Share image"; Figma 100:2
Depends on: TC-01
Steps: 1. Tap Share 2. Pick a target
Expect (log/request): request has an image part

### TC-03 — Share keeps the caption  P2 · device · phone
Source: spec §5 Testable behaviours "Caption"
Steps: 1. Type a caption 2. Tap Share
Expect (screen): caption is kept

### TC-04 — Title with <b>&"  P2 · log · phone
Source: spec §5 Testable behaviours "Escaping"
Steps: 1. Open the log
Expect (log/request): line present

### TC-05 — Live quality is judged by the user  P2 · parked-by-design · phone
Source: spec §5 Testable behaviours "Quality"
Steps: 1. User reviews output
Expect (screen): looks right

### TC-06 — Share works on both devices  P1 · device · phone+tablet
Source: spec §5 Testable behaviours "Share sheet"
Steps: 1. Open the editor 2. Tap Share
Expect (screen): share sheet is visible

## Coverage
| Behaviour / frame | TC ids |
|---|---|
| Share sheet | TC-01 |
