# Tomatimer — Handover

## Status
Purple redesign plus measured alignment pass on `polish/v3` (2026-12-09), awaiting the user's go to release. Live: v1.0.15. Not yet tested on a Mac: distraction nudge, mini-timer drag/click, Esc and 1.2 s guard, call detection, focus restore, notched menu bar alignment.

## Session 2026-11-25
- Agreed scope with the user: menu bar item (not notch), very visible prompts, help returning after distraction. App blocking deferred.
- Build path chosen: GitHub Actions macOS runner (the user has no Xcode; dev box is a Linux VPS).
- Built: timer engine, menu bar ring/countdown, popover with intention field + settings, full-screen phase-end overlay, away-return card, drift reminders with pulsing ring, ⌃⌥P hotkey, launch at login, generated app icon.

## Session 2026-11-25 (round 2: polish)
- User confirmed v1 installed and working.
- Left-click on the menu bar item starts/pauses/resumes; right-click (or ⌥-click) opens the panel (user's explicit spec).
- Menu bar glyph is now a shrinking pie; template glyphs for paused (bars) and idle (tomato outline).
- Panel redesigned: 196 pt dial (ticks, gradient arc, knob, click to toggle), "until hh:mm", phase chip, grouped settings.
- Prompts: entrance spring, pulsing halo, faint dial motif behind full-screen prompts.
- New app icon: Gemini 3 Pro Image via OpenRouter (user preference: use image models for artwork), masked to the macOS grid.
- Added `--snapshot` mode + CI artifact for design review; `polish/**` branches build without releasing.

## Session 2026-11-30 (round 3: review fixes)
- User reported the panel digits "merging": the dial's `.animation(value: fraction)` cross-faded the Text every second. Animation is now scoped to the arc/knob via an animated `shown` copy.
- Ran a UI review agent and a UX review agent; user picked 17 items (all except history log and intention-in-menu-bar).
- User answers: many menu bar items, no Bartender/Ice (so the floating timer defaults on); reads/writes/walks away during focus (away threshold 3 → 15 min, away card defaults to "I was working"); blocks that end while away count toward today.
- Purple redesign (user chose direction A+B from Gemini/GPT concept images: native panel in light mode, twilight glow in dark): violet-indigo gradient palette, dial with gradient ring + raised cap + bloom and no ticks, time centred on the ring by cap height, footer pips as solid shapes, idle menu bar glyph = ring + play, new app icon (scripts/icon-prompt.md). Snapshots render at 2x.
- Built on `polish/v3`: menu bar fixed width + amber shapes + 3 pulses; solid tomato idle glyph; safe Esc, 1.2 s input guard, focus restore, call detection (CoreAudio/CoreMediaIO) on prompts; focus extension; quick pause after an accidental start closes the session (no reminders) but keeps the time (1.0.9 reset the timer; fixed in 1.0.11); reminder hold while idle, 60-min idle/sleep session end, midnight reset; distracting-apps nudge (DistractionMonitor.swift); floating mini-timer (MiniTimer.swift); flatter panel styling, +5 min chip, settings replace the timer view.
- Verified by CI compile + snapshots only. Not yet run on a Mac.

## Session 2026-12-09 (measured visual QA)
- User asked why review missed a dial cap 7 pt inside the ring. Cause: no reviewer ran on the redesign, earlier checks used 1x screenshots and eyeballing, and nothing measured geometric relationships.
- Fixed: ring and cap share one centreline (`Circle().inset(by: line/2)`).
- Added `scripts/check-geometry.py`, run in CI after the snapshots. It fails the build on misalignment over 0.5 pt and covers 202 measurements: dial, digits, header, field, controls, pill labels, footer, mini timer, menu bar, settings rows, cards, overlays.
- An independent reviewer agent (renders and code only, measuring) found 12 more issues. Fixed:
  - header, field, settings and app-list text not cap-centred
  - two SF Symbols low in their circles (new `CentredSymbol` centres on ink)
  - prompt badge frame 1.5×/1.3× (now the circle)
  - "·" separators (now drawn dots)
  - pill height 32 vs 34 circles
  - mini glyph moving at 9:59 (fixed-width digits)
  - menu bar title now flush left
  - effect views masked at exact size with the same path as the clip
  - lighter, opaque paused dial head
- Snapshots lay out with `displayScale 2`, because the CI screen is 1x.
- Known capture artefact: hairlines at capsule tangents and seam dots in `@appkit` renders. `diag-mini-plain-*` shows the same capsule clean in ImageRenderer.
- Documented 1 pt tolerances:
  - AppKit control rows: whole-point frames on the 1x CI screen.
  - Dial band on light teal and grey caps: antialiasing.

## Next steps
- On the Mac, check settings switch rows: on the 1x CI screen the switch body measures about 0.75 pt off its label. An alignment-inset correction did not measurably help, so it was reverted.
- User to test round 3 on the Mac: distraction nudge, mini-timer drag/click, Esc/Return guard, call detection, focus restore.
- App blocking: extend DistractionMonitor with a per-app level (off / nudge / block → `NSRunningApplication.hide()`).
- Not picked this round: 7-day history log, intention in the menu bar.

Last reviewed: 2026-12-09
