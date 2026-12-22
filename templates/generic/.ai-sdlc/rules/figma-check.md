# Figma check (every task that adds or changes a screen)

The controller, not a helper, signs off each screen.
Plugin-managed: change it in the Ai-SDLC repo (`sdlc-lifecycle learn`); `init --update` refreshes this copy.

## Capture
- **FC-01** Export the full-board Figma overview PNG as `board-overview.png` and export each Figma frame the task touches (figma-bridge `save_screenshots`, or the board PNG) as `<screen>-figma.png`. Before writing layout code, extract a Figma token & geometry table (ratios/sizes, radii, strokes/dashes, hex + opacity, child alignment, exported illustrations).
- **FC-02** Screenshot the same screen on **each device or viewport** `.ai-sdlc/rules/test-environment.md` names (TE-05, e.g. phone and tablet, or mobile and desktop width) as `<screen>-app-<device>.png`.
- **FC-03** Capture every **state** Figma shows: empty, filled, selected, keyboard open (verifying both scroll clearance above floating CTAs and focused input cursor/hint contrast), loading, error, plus a pressed/ripple shape-clipping check and bottom-sheet system navigation bar check. One image set per state.
- **FC-04** Use real test content that matches Figma's sample (same text length, same image ratio) where possible.
- **FC-05** Store everything in `docs/superpowers/visual-checks/task-N/` with a `README.md` holding the table below.

## Compare
- **FC-06** Compare the images at **equal width**, side by side.
- **FC-07** Measure vertical positions as fractions of the content height (Figma frame height minus its status bar; screenshot height minus the OS status bar or browser chrome) **and** compare container aspect ratios (`width:height`) and child bounds numerically against the extracted Figma node geometry (not rough eyeball).
- **FC-08** Check the relative **scale** of text and controls: font sizes, icon sizes and control heights look the same size relative to screen width.
- **FC-09** Check how rows **wrap** and their order (chip rows, button rows): the same items on the same lines as Figma (e.g. 2 / 2 / 3).
- **FC-10** Check full-width rows reach the same left and right margins as Figma.
- **FC-11** Check empty space: no extra **gap** or missing gap between sections, and above fixed bottom buttons.
- **FC-12** Check colours (including off-white secondary label shades vs pure white, and translucent/blur overlays **composited over real busy/bright underlying content** so bright tiles do not wash out dark sheets), corner radii (no double-rounded sheet/dialog layers), strokes/gradient borders, selected/unselected styles, muted separators/empty dashed placeholders, close control contrast, bespoke empty-state/spot illustrations exported directly from Figma, wrapper containers around icons/controls (never export only the inner glyph and drop its parent border/fill/radius, and never flatten multi-opacity icons), inner thumbnail-to-card fill ratio/padding inside grid/list cards, and independent child-group alignment inside composite CTAs/rows/overlays (e.g. centred label + end-aligned badge).
- **FC-13** Check every text string against Figma copy, word for word.
- **FC-14** On the larger device or viewport, check the layout is the project's large-screen version (centred column or its own layout), not a stretched small-screen layout.

## Record
- **FC-15** Per-element table per screen and state (one row per key container/card/CTA/sheet/illustration, never one coarse screen summary): `Element | Figma | <device 1> | <device 2> … | Match (✅/❌) | Note`.
- **FC-16** A row is ✅ only after the controller (and later QA) has **opened** the Figma image and the app image side-by-side (`[Real UI | Figma]`). A helper's ✅ is a claim, not evidence.
- **FC-17** Accepted differences (not ❌): OS status bar clock/battery/icons or browser chrome, OS-owned screens such as a system file picker, live values versus Figma sample values (e.g. a price). Sheet/dialog navigation bar colour mismatches, dark-on-dark nav buttons, and excess bottom inset space are ❌ defects, not accepted differences. Name each accepted item in the Note column.
- **FC-18** Any ❌ goes back to the implementer as a fix round; the task is not complete while one remains.
