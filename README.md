# Tomatimer

A small Pomodoro timer for the macOS menu bar. Native Swift, about 1 MB, uses no CPU while idle.

## Install

Paste into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/harayanan/tomatimer/main/install.sh | bash
```

The command downloads the latest build, puts it in `/Applications`, clears the macOS quarantine flag and launches it. Run it again to update.

Manual install: download `Tomatimer.zip` from [Releases](https://github.com/harayanan/tomatimer/releases/latest), unzip, move to Applications, then run `xattr -cr /Applications/Tomatimer.app` once. The app is ad-hoc signed and not notarised, so Gatekeeper blocks it until the flag is cleared.

## What it does

- **Menu bar:** a pie that empties as time runs down, plus the countdown (fixed width, so neighbouring icons don't shift). Violet = focus, teal = break, blue = long break. Paused shows pause bars; idle shows a ring with a play triangle. Amber means a reminder is waiting.
- **Left-click** the menu bar item to start, pause or resume. Pausing keeps the time left; a pause in the first 5 seconds also stops drift reminders until you resume. **Right-click** (or ⌥-click) opens the panel.
- **Floating timer:** a small pill (pie + countdown) that stays on screen during a session, for when the menu bar item is hidden behind the notch. Click to start/pause, right-click for the panel, drag to move. Can be turned off in settings.
- **Panel:** a large dial (click it to pause/resume), the end time, "+5 min", a "What are you working on?" field, reset/skip, today's sessions and settings.
- **End of each phase:** a full-screen overlay on every display with a chime, or a smaller card with no chime when the microphone or camera is in use. Return = primary action, Esc = close without changing anything. Buttons ignore input for 1.2 s so typing in another app doesn't trigger them. Focus returns to the app you were in.
- **Distracting apps:** list apps in settings. During focus, if one stays in front for 10 seconds, a card asks "You're in Slack" with Back to it (hides the app) or This is work (no more nudges for that app this block). App-level only; websites inside a browser are not detected.
- **Away detection:** no keyboard/mouse input for 15+ minutes during focus (or the Mac slept). On return, a card offers "I was working" (keep the time) or "Add back N min". A block that ends while you're away still counts, and the prompt offers the next block first.
- **Drift reminder:** once a session has started, if no timer runs for 5 minutes, the item turns amber (three pulses) and a reminder card appears every 5 minutes. Reminders wait while nobody is at the Mac. After an hour with no input, or at midnight, the session ends on its own.
- **Hotkey:** ⌃⌥P starts and pauses from anywhere.
- **Launch at login:** toggle in settings.

Defaults: 25 / 5 / 15 minutes, long break every 4 blocks, away after 15 minutes. All are adjustable in settings.

## Build

The app is built by GitHub Actions on every push to `main` (`.github/workflows/build.yml`), producing a release with `Tomatimer.zip`. To build locally on a Mac with Command Line Tools: `./build.sh` → `build/Tomatimer.app`.
